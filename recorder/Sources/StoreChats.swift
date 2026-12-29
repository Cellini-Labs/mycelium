// Saved people, chats and messages.

import CryptoKit
import Foundation

extension Store {
    // MARK: People memory

    /// Organises the oldest waiting captures. The result and the bookmark are saved together.
    /// Returns false if nothing was waiting.
    func organise(atMost limit: Int = 50) throws -> Bool {
        if var saved = try lock.withLock({ try savedProgress() }), !saved.isCurrent {
            do { try sortAgain(saved) } catch {
                if (error as? StoreError)?.mayPass == true { throw error }
                // Trying again would fail again, and new chats would never be read.
                saved.refusedBy = organiserVersion
                saved.resortProblem =
                    "\((error as? StoreError)?.errorDescription ?? "A saved message or contact is damaged.") Your chats were not sorted again with the newest rules, and nothing was changed."
                try lock.withLock { try write(saved) }
            }
            return true
        }
        return try lock.withLock {
            let saved = try savedProgress()
            guard saved?.isCurrent ?? true else { return true }
            var progress = saved ?? Progress()
            if progress.hasMarkedGuesses != true {
                progress.hasMarkedGuesses = true
                if saved != nil {
                    try together {
                        try markGuesses()
                        try write(progress)
                    }
                }
            }
            let waiting = try rows("SELECT id, data FROM captures WHERE id > \(progress.id) ORDER BY id LIMIT \(limit)")
            guard !waiting.isEmpty else { return false }
            try together {
                var accounts = try readAccounts()
                var changed = false
                var found: Set<Int64> = []
                var places: [String: Int64] = [:]
                var videos: [String: VideoFacts] = [:]
                for row in waiting {
                    progress.id = row.id
                    // One damaged moment must not stop all the others.
                    guard let capture = try? JSONDecoder().decode(Capture.self, from: decrypt(row.data)) else {
                        continue
                    }
                    progress.upTo = capture.date
                    try filePlace(capture, id: row.id, places: &places, videos: &videos)
                    guard let service = chatService(capture) else { continue }
                    let chat = conversation(in: capture, all: true)
                    progress.counts[service, default: .init()].moments += 1
                    guard let chat, !chat.messages.isEmpty else { continue }
                    progress.counts[service]!.readable += 1
                    try file(
                        chat, service: service, date: capture.date, app: capture.bundleID, in: &accounts, found: &found,
                        pairs: &progress.namePairs)
                    changed = true
                }
                if changed { for account in accounts { try write(account) } }
                for (id, facts) in videos { try add(facts, to: id) }
                try write(progress)
            }
            return true
        }
    }

    func write(_ progress: Progress) throws {
        try run(
            "INSERT OR REPLACE INTO progress (id, data) VALUES (1, ?)", blob: encrypt(JSONEncoder().encode(progress)))
    }

    func filePlace(
        _ capture: Capture, id: Int64, places: inout [String: Int64], videos: inout [String: VideoFacts]
    ) throws {
        guard let key = placeKey(bundleID: capture.bundleID, url: capture.url) else { return }
        let place = try places[key] ?? placeID(key, name: showsWebsites(capture.bundleID) ? key : capture.app)
        places[key] = place
        try run("INSERT OR REPLACE INTO capture_places (id, place) VALUES (\(id), \(place))")
        let page = describePage(place: key, url: capture.url)
        // The same facts are shown for every browser
        if page.kind == .video, let id = page.detail, !isUncheckedBrowser(capture.bundleID) {
            videos[id] = (videos[id] ?? .init()).adding(readVideoFacts(in: capture.text))
        }
    }

    func add(_ facts: VideoFacts, to id: String) throws {
        guard facts != VideoFacts() else { return }
        try run(
            "INSERT OR REPLACE INTO videos (mark, data) VALUES (?, ?)",
            blob: mark(["video", id]), encrypt(JSONEncoder().encode((readVideo(id) ?? .init()).adding(facts))))
    }

    // MARK: New rules

    private struct OldMessage { var id: Int64, key: String, account: Int64, message: ChatMessage }

    private func readMessages() throws -> [OldMessage] {
        let owners = try pairs("SELECT id, account FROM messages")
        let marks = Dictionary(
            uniqueKeysWithValues: try rows("SELECT id, substr(mark, 1, 32) FROM messages").map {
                ($0.id, $0.data.base64EncodedString())
            })
        return try rows("SELECT id, data FROM messages").map {
            OldMessage(
                id: $0.id, key: marks[$0.id]!, account: owners[$0.id]!,
                message: try JSONDecoder().decode(ChatMessage.self, from: decrypt($0.data)))
        }
    }

    var usesOldRules: Bool { (try? lock.withLock { try savedProgress() }).map { !$0.isCurrent } ?? false }

    private struct OldMoment { var id: Int64, date: Date, app: String, service: String?, chat: Conversation? }

    /// For new rules: reads every message again from the saved moments, and saves the result all in one step. If it
    /// stops halfway, or something you said would be lost, the old result stays as it was. Contacts keep their number,
    /// and with it everything you said about them. Messages and contacts whose moment is already gone, because of the
    /// storage limit, are kept.
    /// What the new rules leave out is still in the copy that is made first.
    private func sortAgain(_ saved: Progress) throws {
        // Reading takes the longest, so saving and the window don't have to wait for it.
        var moments: [OldMoment] = []
        var last: Int64 = 0
        while case let batch = try lock.withLock({
            try rows("SELECT id, data FROM captures WHERE id > \(last) AND id <= \(saved.id) ORDER BY id LIMIT 200")
        }), !batch.isEmpty {
            last = batch.last!.id
            for row in batch {
                guard let capture = try? JSONDecoder().decode(Capture.self, from: decrypt(row.data)) else {
                    throw StoreError("A saved moment is damaged.")
                }
                let service = chatService(capture)
                moments.append(
                    OldMoment(
                        id: row.id, date: capture.date, app: capture.bundleID, service: service,
                        chat: service == nil ? nil : conversation(in: capture, all: true)))
            }
        }
        try lock.withLock {
            guard let now = try savedProgress(), now.version == saved.version, now.id == saved.id else { return }
            // Some may have made room since.
            let there = Set(try rows("SELECT id, x'' FROM captures WHERE id <= \(saved.id)").map(\.id))
            try together { try replaceResult(saved, moments.filter { there.contains($0.id) }) }
        }
    }

    private func replaceResult(_ saved: Progress, _ moments: [OldMoment]) throws {
        typealias Name = [String]
        var accounts = try readAccounts()
        var progress = Progress()
        (progress.id, progress.upTo) = (saved.id, saved.upTo)
        let old = try readMessages()
        // Whether the moment is there that something was first seen in. Not "since the oldest one": a clock can have
        // been wrong.
        let dates = Set(moments.map(\.date))
        guard try accounts.count == number("SELECT count(*) FROM accounts") else {
            throw StoreError("A saved contact is damaged.")
        }
        // The first copy stays, so an unfinished update can't replace it with a worse one.
        if try number("SELECT count(*) FROM old_progress") == 0 {
            for (table, columns) in [
                ("accounts", "id, data"), ("messages", "id, account, mark, data"), ("progress", "id, data"),
            ] {
                try run("INSERT INTO old_\(table) (\(columns)) SELECT \(columns) FROM \(table)")
            }
        }

        // 1. What the apps themselves said about every saved chat.
        var chats: [(chat: Conversation, service: String, date: Date, app: String)] = []
        var groups: Set<Name> = []
        var people: Set<Name> = []
        var likelyPeople: Set<Name> = []
        var writers: [Name: Set<String>] = [:]
        var inGroup: [Name: Set<String>] = [:]
        var withPerson: [Name: Set<String>] = [:]  // the messages that were surely there
        func words(_ isMine: Bool, _ text: String) -> String { "\(isMine) \(text)" }
        for moment in moments {
            guard let service = moment.service else { continue }
            progress.counts[service, default: .init()].moments += 1
            guard let chat = moment.chat, !chat.messages.isEmpty else { continue }
            progress.counts[service]!.readable += 1
            chats.append((chat, service, moment.date, moment.app))
            let name = [service, chat.key]
            let others = chat.isChannel ? [] : chat.messages.compactMap(\.sender)
            let said = chat.messages.map { words($0.isMine, $0.text) }
            if chat.isGroup || !chat.isCertain && service != "Discord" {
                writers[name, default: []].formUnion(others.map(contactKey).filter { $0 != chat.key })
            }
            if chat.isGroup {
                groups.insert(name)
                for writer in others { people.insert([service, contactKey(writer)]) }
            } else if chat.isCertain {
                people.insert(name)
            } else if chat.isLikelyPerson {
                likelyPeople.insert(name)
            }
            if chat.isGroup {
                inGroup[name, default: []].formUnion(said)
            } else if chat.isCertain || chat.isLikelyPerson {
                withPerson[name, default: []].formUnion(said)
            }
        }
        // Two others wrote in it, but never at the same time.
        for (name, others) in writers where others.count > 1 && !likelyPeople.contains(name) { groups.insert(name) }

        // 2. Read them again.
        for one in old where dates.contains(one.message.seen) { try run("DELETE FROM messages WHERE id = \(one.id)") }
        let merged = accounts.mergeNumbers()
        for (gone, stays) in merged {
            try run("UPDATE messages SET account = \(stays) WHERE account = \(gone)")
            try run("DELETE FROM accounts WHERE id = \(gone)")
        }
        // Messages without a moment still tell which chats were groups.
        let kept = Set(
            old.filter { !dates.contains($0.message.seen) }.compactMap { one in
                accounts.first { $0.id == one.account }.map { [$0.service, one.message.chat ?? ""] }
            })
        let ofAccount = Dictionary(grouping: old) { merged[$0.account] ?? $0.account }
        let edited = Set(accounts.filter(accounts.isEdited).map(\.id))
        let alike = Dictionary(grouping: accounts) { [$0.service, $0.key] }.mapValues(\.count)
        for index in accounts.indices {
            let name = [accounts[index].service, accounts[index].key]
            let isGroup = groups.contains(name)
            let isAlone = alike[name] == 1
            // Instagram shows a group's own button. Without it, and with one other writer, it was a page that was still
            // loading.
            let isHalf =
                accounts[index].service == "Instagram" && writers[name] != nil && dates.contains(accounts[index].first)
            if dates.contains(accounts[index].first) { accounts[index].isProven = nil }

            /// What you said about a contact never goes to a group of the same name, or the other way round. So every
            /// message must fit.
            func mayBecome(group: Bool) -> Bool {
                guard edited.contains(accounts[index].id), group || !dates.contains(accounts[index].first) else {
                    return true
                }
                return (ofAccount[accounts[index].id] ?? []).allSatisfy { one in
                    // You already saw it as a message in this group. Without a moment that is all there is.
                    let wasInGroup = one.message.chat == accounts[index].name
                    if group && wasInGroup || !dates.contains(one.message.seen) { return group == wasInGroup }
                    return (group ? inGroup : withPerson)[name]?.contains(words(one.message.isMine, one.message.text))
                        ?? false
                }
            }
            // If there is both a person and a group, this one stays what it was. Without any sign as well.
            guard isGroup != (people.contains(name) || !isGroup && (isHalf || likelyPeople.contains(name))),
                isAlone
            else {
                // What others wrote in a group is saved with them, never with the group.
                if !isGroup, !people.contains(name), kept.contains([accounts[index].service, accounts[index].name]),
                    isAlone,
                    (ofAccount[accounts[index].id] ?? []).allSatisfy(\.message.isMine), mayBecome(group: true)
                {
                    accounts[index].isGroup = true
                }
                continue
            }
            if mayBecome(group: isGroup) { accounts[index].isGroup = isGroup }
        }
        let before = accounts
        var found: Set<Int64> = []
        var unclear: [Name: Set<String>] = [:]
        for one in chats
        where try !file(
            one.chat, service: one.service, date: one.date, app: one.app, in: &accounts, found: &found,
            pairs: &progress.namePairs) && one.service != "Instagram"
        {
            unclear[[one.service, one.chat.key], default: []].formUnion(
                one.chat.messages.map { words($0.isMine, $0.text) })
        }

        /// Puts an old message back, and gives its key.
        func keep(_ one: OldMessage, with account: Account) throws -> String {
            var message = one.message
            if account.isGroup {
                message.chat = message.chat ?? account.name
            } else if message.chat == account.name {
                message.chat = nil
            }
            let (words, minute) = fingerprint(message, account: account.id)
            try run(
                "INSERT OR IGNORE INTO messages (account, mark, data) VALUES (\(account.id), ?, ?)",
                blob: words + minute, encrypt(JSONEncoder().encode(message)))
            return words.base64EncodedString()
        }
        // Your own words to somebody who is called like a group: nothing in view tells which one it was, so they stay
        // where they were.
        var there = Set(try readMessages().map { [String($0.account), words($0.message.isMine, $0.message.text)] })
        for one in old where dates.contains(one.message.seen) {
            let id = merged[one.account] ?? one.account
            let said = words(one.message.isMine, one.message.text)
            guard !there.contains([String(id), said]), let account = accounts.first(where: { $0.id == id }),
                unclear[[account.service, account.key]]?.contains(said) == true
            else { continue }
            _ = try keep(one, with: account)
            there.insert([String(id), said])
        }

        // 3. What you said about a message moves along with it.
        var answered: Set<String> = []
        for account in accounts {
            answered.formUnion((account.mentions ?? [:]).keys)
            answered.formUnion((account.removedDetails ?? []).map(messageKey))
            answered.formUnion((account.details ?? []).map { messageKey($0.id) })
        }

        var new = Dictionary(grouping: try readMessages()) { words($0.message.isMine, $0.message.text) }
        let known = Set(new.values.joined().map(\.key))
        var moved: [String: String] = [:]
        for one in old where answered.contains(one.key) && !known.contains(one.key) && moved[one.key] == nil {
            let id = merged[one.account] ?? one.account

            /// "ok" is said by many people on many days. Without a time it must be the only one of this contact, and
            /// with another contact both times must be known.
            let same = (new[words(one.message.isMine, one.message.text)] ?? []).filter { other in
                guard let a = one.message.sent, let b = other.message.sent else { return other.account == id }
                return abs(a.timeIntervalSince(b)) < 60
            }
            // One moment shows one chat, so if both were first seen in the same one, it is that message.
            let exact = same.filter { $0.message.seen == one.message.seen && $0.message.app == one.message.app }
            let own = same.filter { $0.account == id }
            if let match = exact.count == 1
                ? exact[0] : own.count == 1 ? own[0] : own.isEmpty && same.count == 1 ? same[0] : nil
            {
                moved[one.key] = match.key
            } else if let account = accounts.first(where: { $0.id == id }) {
                moved[one.key] = try keep(one, with: account)  // it isn't clear which one it is now, or the new rules leave it out
            }
        }
        accounts.moveAnswers(moved)

        // 4. Contacts that the old rules made up go. What you changed stays.
        new = Dictionary(grouping: try readMessages()) { "\($0.account)" }
        for account in accounts
        where dates.contains(account.first) && !found.contains(account.id) && new["\(account.id)"] == nil
            && !accounts.isEdited(account)
        {
            try run("DELETE FROM accounts WHERE id = \(account.id)")
            accounts.removeAll { $0.id == account.id }
        }

        // 5. Is everything that you said still there? Otherwise nothing of this counts.
        let after = Dictionary(uniqueKeysWithValues: accounts.map { ($0.id, $0) })
        let keys = Set(new.values.joined().map(\.key))
        let oldKeys = Set(old.map(\.key))
        for one in before where before.isEdited(one) {
            guard let now = after[one.id], now.otherNames == one.otherNames, now.separate == one.separate,
                now.person == one.person || one.link == nil,
                now.details?.count == one.details?.count, now.removedDetails?.count == one.removedDetails?.count,
                now.mentions?.count == one.mentions?.count,
                (one.mentions ?? [:]).allSatisfy({
                    now.mentions?[moved[$0.key] ?? $0.key] == $0.value
                        && (!oldKeys.contains($0.key) || keys.contains(moved[$0.key] ?? $0.key))
                })
            else { throw StoreError("Something you said about a contact would have been lost.") }
        }
        for account in accounts { try write(account) }
        try write(progress)
    }

    /// Its messages, which are all your own, now belong to a group.
    private func makeGroup(_ index: Int, in accounts: inout [Account]) throws {
        accounts[index].isGroup = true
        let id = accounts[index].id
        var moved: [String: String] = [:]
        for one in try readMessages() where one.account == id {
            var message = one.message
            message.chat = accounts[index].name
            let (words, minute) = fingerprint(message, account: id)
            try run("DELETE FROM messages WHERE id = \(one.id)")
            try run(
                "INSERT INTO messages (account, mark, data) VALUES (\(id), ?, ?)", blob: freeMark(words + minute),
                encrypt(JSONEncoder().encode(message)))
            moved[one.key] = words.base64EncodedString()
        }
        accounts.moveAnswers(moved)
    }

    /// Returns false if it was left out, because nothing says whose chat it is.
    @discardableResult
    func file(
        _ chat: Conversation, service: String, date: Date, app: String, in accounts: inout [Account],
        found: inout Set<Int64>, pairs: inout [String: Date]?
    ) throws -> Bool {
        // A group and a person can have the same name, and are never the same entry.
        func index(of key: String, isGroup: Bool) -> Int? {
            accounts.firstIndex { $0.service == service && $0.key == key && $0.isGroup == isGroup }
        }

        /// In a group Discord gives only a name, and in a chat of two also its number. One person of that name is taken
        /// for the same.
        func sameInDiscord(_ key: String, _ name: String) -> Int? {
            let alike = accounts.indices.filter {
                service == "Discord" && accounts[$0].service == service && !accounts[$0].isGroup
                    && accounts[$0].name == name
            }
            guard alike.count == 1, !key.hasPrefix("chat-") || !accounts[alike[0]].key.hasPrefix("chat-") else {
                return nil
            }
            return alike[0]
        }

        func find(key: String, name: String, handle: String? = nil, isGroup: Bool = false) throws -> Int {
            if let index = index(of: key, isGroup: isGroup) ?? (isGroup ? nil : sameInDiscord(key, name)) {
                if key.hasPrefix("chat-"), service == "Discord" { accounts[index].key = key }
                found.insert(accounts[index].id)
                accounts[index].apps.insert(app)
                // In a group Instagram gives only the user name. The chat with that person gives the real one.
                if name != handle || accounts[index].name.isEmpty { accounts[index].name = name }
                accounts[index].handle = handle
                accounts[index].first = min(accounts[index].first, date)
                accounts[index].last = max(accounts[index].last, date)
                return index
            }

            var account = Account(
                service: service, key: key, name: name, handle: handle, isGroup: isGroup, apps: [app], first: date,
                last: date)
            try run("INSERT INTO accounts (data) VALUES (?)", blob: encrypt(JSONEncoder().encode(account)))
            account.id = try number("SELECT last_insert_rowid()")
            accounts.append(account)
            found.insert(account.id)
            if !isGroup { accounts.joinIfProven(account.id) }
            return accounts.count - 1
        }
        let person = index(of: chat.key, isGroup: false)
        let group = index(of: service == "Discord" ? contactKey(chat.name) : chat.key, isGroup: true)
        var chat = chat
        // The chat with that other name was opened. So what was seen before may have been a change between the two.
        if pairs != nil { pairs = pairs!.filter { !$0.key.hasSuffix("\n" + chat.key) } }
        if let label = chat.label {
            if try isOther(chat, label, service: service, own: person, in: accounts, date: date, pairs: &pairs) {
                return false
            }
            // At the top of the window it was not clear that this is a name, but it was seen as one before.
            if chat.isLabelUnclear, let person, accounts[person].labels?.contains(contactKey(label)) == true {
                for index in chat.messages.indices where chat.messages[index].text.hasPrefix(label + ":\n") {
                    chat.messages[index].text.removeFirst(label.count + 2)
                }
            }
        }
        if !chat.isCertain {
            // Nothing in view says which one it is, and there is both a person and a group with this name.
            if group != nil,
                person != nil
                    || accounts.contains(where: { !$0.isGroup && $0.service == service && $0.name == chat.name })
            {
                return false
            }
            // Instagram: a page that is still loading. Discord: its top was not read, or more than one other name is in
            // view.
            if group == nil, service == "Instagram" || service == "Discord" && person == nil { return false }
        }
        let isGroup = chat.isGroup || !chat.isCertain && group != nil
        // Until the first message from somebody else, a group looks like a person. It may also be somebody with the
        // same name, so what you said about them stays with them.
        if isGroup, group == nil, let person, accounts[person].isProven != true, !accounts.isEdited(accounts[person]),
            try rows("SELECT id, data FROM messages WHERE account = \(accounts[person].id)").allSatisfy({
                try JSONDecoder().decode(ChatMessage.self, from: decrypt($0.data)).isMine
            })
        {
            try makeGroup(person, in: &accounts)
        }
        let main = try find(
            key: isGroup && service == "Discord" ? contactKey(chat.name) : chat.key, name: chat.name,
            handle: chat.handle, isGroup: isGroup)
        if chat.isCertain { accounts[main].isProven = true }
        var under: String?
        if let label = chat.label, !chat.isLabelUnclear {
            accounts[main].labels = (accounts[main].labels ?? []).union([contactKey(label)])
            // It waited for a minute, or was accepted before this was kept. The messages keep it, so that a mistake can
            // be found and undone.
            let waited = pairs?.removeValue(forKey: chat.key + "\n" + contactKey(label)) != nil
            if waited || chat.isLabelOther, accounts[main].secondNames?.contains(label) != true {
                accounts[main].secondNames = (accounts[main].secondNames ?? []) + [label]
            }
            if accounts[main].secondNames?.contains(label) == true { under = label }
        }

        var seenNow: Set<Int64> = []
        // Those with their time first, then those with only a clock: one that says less must not take their place.
        let dated = try withDays(
            chat,
            account: { sender in
                sender.flatMap { isGroup ? index(of: contactKey($0), isGroup: false) : nil }.map { accounts[$0].id }
                    ?? accounts[main].id
            }, group: isGroup ? chat.name : nil, date: date)
        let without = dated.filter { $0.sent == nil }
        for message in dated.filter({ $0.sent != nil && !$0.isDayGuessed }) + dated.filter(\.isDayGuessed)
            + without.filter({ clockMinutes($0.time) != nil }) + without.filter({ clockMinutes($0.time) == nil })
        {
            // A bot or a notice in a chat of two: not the words of that person.
            if !isGroup, !chat.isCertain, service == "Discord", let sender = message.sender, sender != chat.name {
                continue
            }

            var index = main
            if let sender = message.sender, isGroup, !chat.isChannel {
                index = try find(key: contactKey(sender), name: sender, handle: service == "Instagram" ? sender : nil)
                accounts[index].isProven = true
            }
            if !message.isMine, !chat.isChannel { accounts[index].said.formUnion(contactDetails(in: message.text)) }
            var new = ChatMessage(
                text: message.text, isMine: message.isMine, chat: isGroup ? chat.name : nil,
                time: message.time, sent: message.sent, seen: date, app: app, reply: message.reply)
            if chat.isChannel { new.sender = message.sender }
            if message.isDayGuessed { new.isDayGuessed = true }
            new.under = under
            if service == "Instagram", isGroup { try takeOutQuote(new, account: accounts[index].id, in: &accounts) }
            try save(&new, account: accounts[index].id, seenNow: &seenNow)
        }
        return true
    }

    /// Another name than the one on top is above the messages. Do they belong to somebody else, because the page was
    /// just changing? A page changes in a moment. So two names that are seen together again after a minute, without the
    /// other chat in between, are one chat.
    // Known limit: from "Sam" to "Sam Lee" is not noticed if the chat with Sam was never saved. And what was in view in
    // that first minute is saved only when it is in view again.
    private func isOther(
        _ chat: Conversation, _ label: String, service: String, own: Int?, in accounts: [Account], date: Date,
        pairs: inout [String: Date]?
    ) throws -> Bool {
        let key = contactKey(label)

        /// Is one of the messages in view there already?
        func holds(_ account: Account) throws -> Bool {
            try chat.messages.contains { one in
                let message = ChatMessage(
                    text: one.text, isMine: one.isMine, chat: nil, time: one.time, sent: one.sent, seen: date, app: "",
                    reply: one.reply)
                return try sameWords(fingerprint(message, account: account.id).words).contains {
                    message.canBe($0.message)
                }
            }
        }
        let others = accounts.indices.filter { index in
            accounts[index].service == service && !accounts[index].isGroup && index != own
                && accounts[index].person != own.map { accounts[$0].person }
                && (accounts[index].key == key || accounts[index].labels?.contains(key) == true)
        }.map { accounts[$0] }
        if try others.contains(where: holds) { return true }
        if let own, accounts[own].labels?.contains(key) == true { return false }
        // Two strangers can both be "Maybe Sam".
        if chat.isLabelOther || !others.isEmpty && !label.hasPrefix("Maybe ") {
            if chat.isLabelUnclear { return true }
            let pair = chat.key + "\n" + key
            let first = min(pairs?[pair] ?? date, date)  // the clock can have been wrong
            pairs = (pairs ?? [:]).merging([pair: first]) { $1 }
            return date.timeIntervalSince(first) < 60
        }
        guard chat.isLabelUnclear else { return false }
        // "shopping list:" is no name. Anything else waits until the real name is in view, or a message that is known.
        return try label.first?.isLowercase != true && own.map { try !holds(accounts[$0]) } ?? true
    }

    /// Before days were marked as guesses, one could be recognised by its time in WhatsApp Web: "08:05", and not "Today
    /// at 08:05". The day stays.
    private func markGuesses() throws {
        let accounts = Set(try readAccounts().filter { $0.service == "WhatsApp" }.map(\.id))
        for one in try rows("SELECT id, data FROM messages") {
            guard var message = try? JSONDecoder().decode(ChatMessage.self, from: decrypt(one.data)),
                message.sent != nil, message.isDayGuessed == nil,
                showsWebsites(message.app),
                message.time.wholeMatch(of: #/\d{1,2}[:.]\d\d(?: ?[AaPp]\.?[Mm]\.?)?/#) != nil,
                try accounts.contains(number("SELECT account FROM messages WHERE id = \(one.id)"))
            else { continue }
            message.isDayGuessed = true
            try run("UPDATE messages SET data = ? WHERE id = \(one.id)", blob: encrypt(JSONEncoder().encode(message)))
        }
    }

    /// Before replies were kept, one between two others in an Instagram group was saved with its quote as if both were
    /// their words.
    /// That message is corrected where it stands, with its time, its first day and what you said about it. Nothing is
    /// deleted.
    // Known limit: without the same time on both, if two could be meant, or if the reply is there already, both stay
    // until the chats are sorted again.
    private func takeOutQuote(_ new: ChatMessage, account id: Int64, in accounts: inout [Account]) throws {
        // First whether the reply is there already, because that is quick and nearly always so.
        guard let sent = new.sent, let reply = new.reply, let by = reply.by, !reply.text.isEmpty,
            try sameWords(fingerprint(new, account: id).words).isEmpty
        else { return }
        let fitting = try rows("SELECT id, data FROM messages WHERE account = \(id)").compactMap {
            row -> (id: Int64, message: ChatMessage)? in
            guard let old = try? JSONDecoder().decode(ChatMessage.self, from: decrypt(row.data)), old.reply == nil,
                old.chat == new.chat, old.isMine == new.isMine,
                let end = old.text.firstIndex(of: "\n"), old.text[..<end].hasSuffix(" replied to " + by),
                old.text[end...] == "\n\(reply.text)\n\(new.text)"
            else { return nil }
            return (row.id, old)
        }
        guard fitting.count == 1, case var one = fitting[0].message, one.sent == sent else { return }
        let before = fingerprint(one, account: id).words
        (one.text, one.reply) = (new.text, reply)
        let (words, minute) = fingerprint(one, account: id)
        try run(
            "UPDATE messages SET mark = ?, data = ? WHERE id = \(fitting[0].id)", blob: words + minute,
            encrypt(JSONEncoder().encode(one)))
        accounts.moveAnswers([before.base64EncodedString(): words.base64EncodedString()])
    }

    /// The same message is on screen many times, and is saved once. If something about it was out of view before, such
    /// as its day or what it answers, that is added. `seenNow` holds what was already found in this look: "ok" twice on
    /// one screen is two messages.
    func save(_ new: inout ChatMessage, account id: Int64, seenNow: inout Set<Int64>) throws {
        let (words, minute) = fingerprint(new, account: id)
        let all = try sameWords(words)
        let same = all.filter { !seenNow.contains($0.id) && new.canBe($0.message) }
        // Without a time several can fit. Then it is one of them, but nothing is added to any. With one, those that fit
        // have none, and nothing tells them apart, so any of them can take it.
        let exact = same.first { new.sent != nil && $0.message.sent == new.sent }
        if var old = exact ?? same.first {
            seenNow.insert(old.id)
            let isSeen = new.sent != nil && new.isDayGuessed != true
            let isSure = isSeen || same.count == 1
            let before = old.message
            // A day that was seen also takes the place of a guessed one.
            let isBetter = isSure && new.sent != nil && (before.sent == nil || isSeen && before.isDayGuessed == true)
            if isBetter {
                (old.message.sent, old.message.time, old.message.isDayGuessed) = (new.sent, new.time, new.isDayGuessed)
            }
            if isSure, before.reply?.text.isEmpty ?? true, let reply = new.reply { old.message.reply = reply }
            // Saved before the name was kept, or before it was above it
            if isSure, before.under == nil { old.message.under = new.under }
            guard isBetter || old.message.reply != before.reply || old.message.under != before.under else { return }
            let mark = old.message.sent != before.sent ? try freeMark(words + minute) : nil
            let data = try encrypt(JSONEncoder().encode(old.message))
            return try mark.map {
                try run("UPDATE messages SET data = ?, mark = ? WHERE id = \(old.id)", blob: data, $0)
            } ?? run("UPDATE messages SET data = ? WHERE id = \(old.id)", blob: data)
        }
        try run(
            "INSERT INTO messages (account, mark, data) VALUES (\(id), ?, ?)", blob: freeMark(words + minute),
            encrypt(JSONEncoder().encode(new)))
        seenNow.insert(try number("SELECT last_insert_rowid()"))
    }

    private func sameWords(_ words: Data) throws -> [(id: Int64, message: ChatMessage)] {
        try rows(
            "SELECT id, data FROM messages WHERE mark BETWEEN ?1 AND ?2 ORDER BY id DESC", blob: words,
            words + Data(repeating: 255, count: 40)
        ).compactMap { row in
            (try? JSONDecoder().decode(ChatMessage.self, from: decrypt(row.data))).map { (row.id, $0) }
        }
    }

    /// The first half stands for the words, and the second for the minute it was sent, if that is known. A number
    /// follows if there is already one with both.
    private func freeMark(_ mark: Data) throws -> Data {
        var free = mark
        var count: UInt32 = 0
        while try !rows("SELECT id, x'' FROM messages WHERE mark = ?", blob: free).isEmpty {
            count += 1
            free = mark + withUnsafeBytes(of: count.bigEndian) { Data($0) }
        }
        return free
    }

    /// An app shows the day only above the first message of it. When that is scrolled away, the messages in view that
    /// were saved with their day tell it: between them and the others no other day began. At least two must agree, and
    /// one of them must be more than just "ok", because the same words can be sent at the same minute of another day.
    /// It stays marked as a guess.
    private func withDays(_ chat: Conversation, account: (String?) -> Int64, group: String?, date: Date) throws
        -> [Conversation.Message]
    {
        var all = chat.messages
        for block in Set(all.filter { $0.sent == nil }.map(\.block)) {
            let members = all.indices.filter { all[$0].block == block }
            let clocks = members.map { clockMinutes(all[$0].time) }
            // Not on Instagram: without the time above them there is no clock either, and the same words in the same
            // order prove too little.
            guard clocks.allSatisfy({ $0 != nil }),
                zip(clocks, clocks.dropFirst()).allSatisfy({ ($0 ?? 0) <= ($1 ?? 0) })
            else { continue }
            var found: [Date] = []
            var letters = 0
            for index in members {
                let one = all[index]
                let new = ChatMessage(
                    text: one.text, isMine: one.isMine, chat: group, time: one.time, sent: nil, seen: date, app: "",
                    reply: one.reply)
                let known = try sameWords(fingerprint(new, account: account(one.isMine ? nil : one.sender)).words)
                    .filter { new.canBe($0.message) }.compactMap(\.message.sent)
                guard known.count == 1 else { continue }
                found.append(Calendar.current.startOfDay(for: known[0]))
                letters = max(letters, one.text.count)
            }
            guard let day = found.first, Set(found).count == 1, found.count > 1, letters >= 12 else { continue }
            for (index, clock) in zip(members, clocks) {
                if let sent = Calendar.current.date(
                    bySettingHour: clock! / 60, minute: clock! % 60, second: 0, of: day), sent <= date + 120
                {
                    (all[index].sent, all[index].isDayGuessed) = (sent, true)
                }
            }
        }
        return all
    }

    /// The words, and the minute if that is known.
    private func fingerprint(_ message: ChatMessage, account: Int64) -> (words: Data, minute: Data) {
        (
            mark(
                [String(account), "\(message.isMine)", message.chat ?? "", message.text]
                    + (message.sender.map { [$0] } ?? [])),
            message.sent.map { mark(["\(Int($0.timeIntervalSince1970))"]) } ?? Data()
        )
    }

    /// A keyed fingerprint: the same words always give the same one, and it says nothing without the key.
    func mark(_ parts: [String]) -> Data {
        Data(HMAC<SHA256>.authenticationCode(for: Data(parts.joined(separator: "\u{0}").utf8), using: markKey))
    }

    /// Stands for a chat's number in Discord. Without the key nobody can find the number by trying all of them.
    /// In letters, so that it can't look like a card itself.
    func discordChat(_ number: String) -> String {
        "chat-"
            + mark(["discord", number]).prefix(8).map {
                String(UnicodeScalar(97 + $0 / 16)) + String(UnicodeScalar(97 + $0 % 16))
            }.joined()
    }

    func people() throws -> PeopleMemory {
        try lock.withLock {
            let progress = try readProgress()
            return PeopleMemory(
                accounts: try readAccounts(), progress: progress,
                waiting: Int(try number("SELECT count(*) FROM captures WHERE id > \(progress.id)")))
        }
    }

    /// The last one sent comes first. If that is not known, the time it was first seen counts.
    func newestMessage() throws -> Int64 {
        try lock.withLock { try rows("SELECT max(id), x'' FROM messages") }.first?.id ?? 0
    }

    func messages(accounts: [Int64], limit: Int = .max, hiding blocked: Set<String> = []) throws -> [ChatMessage] {
        let ids = accounts.map(String.init).joined(separator: ",")
        let (owners, saved, marks) = try lock.withLock {
            (
                try pairs("SELECT id, account FROM messages WHERE account IN (\(ids))"),
                try rows("SELECT id, data FROM messages WHERE account IN (\(ids))"),
                try rows("SELECT id, substr(mark, 1, 32) FROM messages WHERE account IN (\(ids))")
            )
        }
        let keys = Dictionary(uniqueKeysWithValues: marks.map { ($0.id, $0.data.base64EncodedString()) })
        let all = saved.compactMap { row in
            var message = try? message(row)  // one damaged message doesn't hide the others
            message?.key = keys[row.id]
            return message
        }.filter { !blocked.contains($0.app) }
        return Array(
            try withoutButtonWords(all.map { (owners[$0.id]!, $0) }).map(\.message).sorted {
                ($0.date, $0.id) > ($1.date, $1.id)
            }.prefix(limit))
    }

    func message(_ row: (id: Int64, data: Data)) throws -> ChatMessage {
        var message = try JSONDecoder().decode(ChatMessage.self, from: decrypt(row.data))
        message.id = row.id
        return message
    }

    /// What was said about a person in other chats, last sent first.
    func mentions(of person: Person, accounts: [Account], hiding blocked: Set<String> = []) throws -> [Mention] {
        findMentions(of: person, accounts: accounts, messages: try everyMessage(hiding: blocked))
            .sorted { ($0.message.date, $0.id) > ($1.message.date, $1.id) }
    }

    /// Every message with its account, in no order.
    // Known limit: reads every message each time. Keep an index once this takes longer than a second or so.
    func everyMessage(hiding blocked: Set<String> = []) throws -> [(account: Int64, message: ChatMessage)] {
        let (owners, saved, marks) = try lock.withLock {
            (
                try pairs("SELECT id, account FROM messages"), try rows("SELECT id, data FROM messages"),
                try rows("SELECT id, substr(mark, 1, 32) FROM messages")
            )
        }
        let keys = Dictionary(uniqueKeysWithValues: marks.map { ($0.id, $0.data.base64EncodedString()) })
        return try withoutButtonWords(
            saved.compactMap { row in
                guard var message = try? message(row) else { return nil }
                message.key = keys[row.id]
                return (account: owners[row.id]!, message: message)
            }.filter { !blocked.contains($0.message.app) })
    }

    /// Older versions saved the words of buttons with some messages. What is saved stays as it is, and is only shown
    /// without them. Such a message is often there once more, saved without the buttons at another look, so then only
    /// that one is shown.
    private func withoutButtonWords(_ all: [(account: Int64, message: ChatMessage)]) throws -> [(
        account: Int64, message: ChatMessage
    )] {
        let accounts = Dictionary(uniqueKeysWithValues: try lock.withLock { try readAccounts() }.map { ($0.id, $0) })
        var good: [(account: Int64, message: ChatMessage)] = []
        var cleaned: [(account: Int64, message: ChatMessage)] = []
        for one in all {
            guard let account = accounts[one.account] else {
                good.append(one)
                continue
            }
            guard let message = withoutAppButtons(one.message, of: account) else { continue }
            if message.text == one.message.text { good.append(one) } else { cleaned.append((one.account, message)) }
        }
        guard !cleaned.isEmpty else { return good }
        let texts = Set(cleaned.map(\.message.text))
        var same = Dictionary(grouping: good.indices.filter { texts.contains(good[$0].message.text) }) {
            good[$0].message.text
        }
        for one in cleaned {
            if let index = same[one.message.text]?.first(where: {
                let other = good[$0]
                return other.account == one.account && other.message.isMine == one.message.isMine
                    && other.message.chat == one.message.chat && one.message.canBe(other.message)
            }) {
                if (good[index].message.reply?.text ?? "").isEmpty {
                    good[index].message.reply = one.message.reply ?? good[index].message.reply
                }
                continue
            }
            same[one.message.text, default: []].append(good.count)
            good.append(one)
        }
        return good
    }

    /// When the last message of each account was sent. One in a group counts for the group and for who wrote it.
    // Known limit: reads every message each time, because days are corrected and accounts merged later. See
    // everyMessage.
    func lastMessages(accounts: [Account], hiding blocked: Set<String>) throws -> [Int64: Date] {
        let (owners, saved) = try lock.withLock {
            (try pairs("SELECT id, account FROM messages"), try rows("SELECT id, data FROM messages"))
        }
        let services = Dictionary(uniqueKeysWithValues: accounts.map { ($0.id, $0.service) })
        let groups = Dictionary(accounts.filter(\.isGroup).map { ($0.service + "\n" + $0.name, $0.id) }) { first, _ in
            first
        }

        var last: [Int64: Date] = [:]
        for row in saved {
            guard let message = try? message(row), !blocked.contains(message.app), let owner = owners[row.id] else {
                continue
            }
            let group = message.chat.flatMap { groups[(services[owner] ?? "") + "\n" + $0] }
            for id in [owner, group].compactMap({ $0 }) { last[id] = max(last[id] ?? .distantPast, message.date) }
        }
        return last
    }

    /// Reads, changes and saves in one step, so the organiser cannot get in between.
    func editAccounts(in table: String = "accounts", _ change: (inout [Account]) -> Void) throws {
        try lock.withLock {
            try together {
                var accounts = try readAccounts(from: table)
                change(&accounts)
                for account in accounts { try write(account, to: table) }
            }
        }
    }

    /// Names that wait for a minute can come from an app that is blocked now.
    func forgetWaitingNames() throws {
        try lock.withLock {
            guard var progress = try savedProgress(), progress.namePairs != nil else { return }
            progress.namePairs = nil
            try write(progress)
        }
    }

    func readProgress() throws -> Progress {
        let saved = try savedProgress()
        return saved?.isCurrent == true ? saved! : Progress()
    }

    private func savedProgress() throws -> Progress? {
        try rows("SELECT id, data FROM progress").first.map {
            try JSONDecoder().decode(Progress.self, from: decrypt($0.data))
        }
    }

    /// A damaged one is left out, so that it doesn't stop all the others.
    func readAccounts(from table: String = "accounts") throws -> [Account] {
        try rows("SELECT id, data FROM \(table) ORDER BY id").compactMap { row in
            var account = try? JSONDecoder().decode(Account.self, from: decrypt(row.data))
            account?.id = row.id
            return account
        }
    }
}
