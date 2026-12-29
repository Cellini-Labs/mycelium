// Tests/Lives/Lives.swift: random lives. Made-up people whose truth is known chat, and then things happen in a random
// order: moments are saved and sorted, you answer, name and combine, the app stops halfway, and new rules read
// everything again.
// After each step the same few rules must hold. A failure prints the number of its life, which repeats it exactly.
// It finds only what it can make up: WhatsApp and Instagram, one day, and no two contacts with the same full name.

import CryptoKit
import Foundation
import SQLite3

/// The same numbers for the same seed, on every Mac.
struct Dice: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }

    mutating func chance(_ percent: Int) -> Bool { Int.random(in: 0..<100, using: &self) < percent }
}

struct Life {
    /// A contact or a group, as it really is.
    struct Entity: Hashable { var service: String, name: String, handle: String?, isGroup: Bool }
    struct Said { var token: String, chat: Int, sender: Int?, text: String, minute: Int }  // sender nil: you
    struct Broken: Error { var what: String }

    var dice: Dice
    let file: URL, key = SymmetricKey(size: .bits256)
    var store: Store
    var entities: [Entity] = [], members: [Int: [Int]] = [:]  // of the groups
    var log: [Said] = [], minute = 0

    /// What each saved moment shows, by the number of its row.
    var views: [Int64: [Int]] = [:], unsure: Set<Int64> = []
    var halfLoaded: Set<Int64> = []  // may be left out
    var gone: Set<Int64> = []  // moments that made room
    var steps: [String] = []
    // What you decided. The tests know it by name, never by number.
    var nicknames: [(Int, String)] = [], notes: [(Int, String)] = [], same: [[Int]] = [], apart: [(Int, Int)] = []
    var answers: [(about: Int, message: Int, yes: Bool)] = [], removed: [(Int, String)] = []

    static let names = [
        "Mina Park", "Tariq Aziz", "Lea Moroz", "Omar Lind", "Pim", "Joao Silva", "Kaito Mori", "Zuri Adeyemi",
        "Bjorn Dahl", "Ines Rocha",
    ]
    static let groups = ["Kite club", "Film night", "Flat 12", "Chess friends"]
    static let start = readTime("2026-03-02T06:00")!

    init(seed: UInt64, in folder: URL) throws {
        dice = Dice(state: seed)
        file = folder.appending(path: "life-\(seed)-\(UUID().uuidString).db")
        store = try Store(file: file, key: key)
        for name in Self.names.shuffled(using: &dice).prefix(Int.random(in: 3...7, using: &dice)) {
            if dice.chance(85) { entities.append(Entity(service: "WhatsApp", name: name, handle: nil, isGroup: false)) }
            if dice.chance(50) {
                entities.append(
                    Entity(
                        service: "Instagram", name: name,
                        handle: name.lowercased().replacingOccurrences(of: " ", with: ".") + "7", isGroup: false))
            }
        }
        for name in Self.groups.shuffled(using: &dice).prefix(Int.random(in: 1...3, using: &dice)) {
            let service = dice.chance(75) ? "WhatsApp" : "Instagram"
            let all = entities.indices.filter { entities[$0].service == service && !entities[$0].isGroup }
            guard all.count > 1 else { continue }
            members[entities.count] = Array(all.shuffled(using: &dice).prefix(Int.random(in: 2...4, using: &dice)))
            // Sometimes a group is called like one of your contacts.
            let twin = service == "WhatsApp" && dice.chance(20) ? entities[all.randomElement(using: &dice)!].name : name
            entities.append(Entity(service: service, name: twin, handle: nil, isGroup: true))
        }
    }

    // MARK: What is on the screen

    mutating func save() throws {
        let chat = entities.indices.randomElement(using: &dice)!
        let entity = entities[chat]
        for _ in 0..<Int.random(in: 0...3, using: &dice) {
            minute += 1
            let token = "a\(log.count)z"
            let sender =
                dice.chance(35) ? nil : members[chat]?.randomElement(using: &dice) ?? (entity.isGroup ? nil : chat)
            let first = Self.names.randomElement(using: &dice)!.split(separator: " ")[0]
            let words = [
                "ok then", "\(first) likes the red boat", "\(first) is late", "I live in Krabi\(log.count)",
                "see you there",
            ].randomElement(using: &dice)!
            // A place name must stay whole to be found, so there the token stands in it.
            log.append(
                Said(
                    token: token, chat: chat, sender: sender,
                    text: words.hasPrefix("I live") ? "I live in Krabi\(token)" : "\(words) \(token)", minute: minute))
        }
        let all = log.indices.filter { log[$0].chat == chat }
        guard !all.isEmpty else { return }
        // Usually the newest messages, sometimes further up.
        let end = dice.chance(75) ? all.count : Int.random(in: 1...all.count, using: &dice)
        let size = Int.random(in: 1...8, using: &dice)
        let shown = Array(all[max(0, end - size)..<end])
        minute += 1
        let capture = entity.service == "WhatsApp" ? whatsApp(chat, shown) : instagram(chat, shown)
        try store.save(capture, image: nil)
        let row = Int64(views.count + 1)
        views[row] = shown
        // WhatsApp doesn't say if this is a group when only your own messages are in view.
        if entity.service == "WhatsApp", shown.allSatisfy({ log[$0].sender == nil }) { unsure.insert(row) }
        // Without a link to a profile, an Instagram group looks like a page that is still loading, unless you and two
        // others wrote.
        let senders = Set(shown.map { log[$0].sender })
        if entity.service == "Instagram", entity.isGroup, senders.count < (senders.contains(nil) ? 3 : 4) {
            halfLoaded.insert(row)
        }
        steps.append(
            "save \(entity.isGroup ? "group" : "chat") \(entity.service.prefix(2)) \(entity.name): \(shown.map { log[$0].token })"
        )
    }

    private func whatsApp(_ chat: Int, _ shown: [Int]) -> Capture {
        let entity = entities[chat]
        let lines = shown.map { index in
            let said = log[index]
            let clock = Self.clock(said.minute)
            guard let sender = said.sender else {
                return "Your message, \(said.text), \(clock), Sent to \(entity.name), Read"
            }
            return "message, \(said.text), \(clock), Received from \(entities[sender].name)"
                + (entity.isGroup ? ", Received in \(entity.name)" : "")
        }
        return Capture(
            date: Self.start + Double(minute) * 60, app: "WhatsApp", bundleID: "net.whatsapp.WhatsApp",
            title: "WhatsApp", url: nil,
            text: (["Chats", "Messages in chat with \(entity.name)"] + lines).joined(separator: "\n"))
    }

    private func instagram(_ chat: Int, _ shown: [Int]) -> Capture {
        let entity = entities[chat]
        let link = entity.handle.map { "Open the profile page of \($0)" }
        var lines =
            ["Instagram • Messages", "Home", "me.99's profile picture", "More"]
            + (link.map { [$0, entity.name, entity.handle!] } ?? [entity.name])
            + ["Audio call", "Video call", "Conversation information"]
        for index in shown {
            let who = log[index].sender.map { entities[$0].handle! } ?? "me.99"
            lines +=
                (log[index].sender != nil && link != nil ? [link!] : []) + [log[index].text, "Message actions"]
                + ["React to message from ", "Reply to message from ", "See more options for message from "].map {
                    $0 + who
                }
        }
        return Capture(
            date: Self.start + Double(minute) * 60, app: "Google Chrome", bundleID: "com.google.Chrome",
            title: "Instagram • Messages - Google Chrome",
            url: "https://www.instagram.com/direct/t/\(chat + 70)/", text: lines.joined(separator: "\n"))
    }

    private static func clock(_ minute: Int) -> String { String(format: "%02d:%02d", 6 + minute / 60, minute % 60) }

    // MARK: What is found again

    func accounts(of entity: Int, in all: [Account]) -> [Account] {
        let real = entities[entity]
        return all.filter {
            $0.service == real.service && $0.isGroup == real.isGroup
                && (real.handle != nil ? $0.handle == real.handle : $0.name == real.name)
        }
    }

    func hasTwin(_ entity: Int) -> Bool {
        entities.contains {
            $0 != entities[entity] && $0.service == entities[entity].service && $0.name == entities[entity].name
        }
    }

    /// Everyone you combined with this one.
    func circle(_ entity: Int) -> [Int] { same.first { $0.contains(entity) } ?? [entity] }

    // MARK: What you do

    /// Only on what is shown at this moment, like you would.
    mutating func decide() throws {
        let memory = try store.people()
        let shown = entities.indices.filter { accounts(of: $0, in: memory.accounts).count == 1 }
        guard let entity = shown.randomElement(using: &dice) else { return }
        let person = memory.people.first {
            $0.accounts.contains { $0.id == accounts(of: entity, in: memory.accounts)[0].id }
        }!
        let ids = person.accounts.map(\.id)
        let about = entities[entity].name + (entities[entity].isGroup ? " (group)" : "")
        switch Int.random(in: 0..<7, using: &dice) {
        case 0:
            let name = "Nick\(["bo", "la", "mi", "ro", "tu"].randomElement(using: &dice)!)\(nicknames.count)x"
            try store.editAccounts { $0.addName(name, to: ids) }
            nicknames.append((entity, name))
            steps.append("nickname \(name) for \(about)")
        case 1:
            let note = "note \(notes.count)"
            try store.editAccounts { $0.keep(Detail(kind: .note, text: note), on: ids) }
            notes.append((entity, note))
            steps.append("\(note) for \(about)")
        case 2, 3:
            guard !entities[entity].isGroup,
                let other = shown.filter({ !entities[$0].isGroup && !circle(entity).contains($0) }).randomElement(
                    using: &dice)
            else { return }
            let (a, b) = (
                accounts(of: entity, in: memory.accounts)[0].id, accounts(of: other, in: memory.accounts)[0].id
            )
            let one = circle(entity)
            let two = circle(other)
            if dice.chance(60) {
                try store.editAccounts { $0.combine(a, b) }
                same = same.filter { $0 != one && $0 != two } + [one + two]
                apart.removeAll { one.contains($0.0) && two.contains($0.1) || two.contains($0.0) && one.contains($0.1) }
                steps.append(
                    "combine \(about) \(entities[entity].service) and \(entities[other].name) \(entities[other].service)"
                )
            } else {
                try store.editAccounts { $0.keepApart(a, b) }
                apart.append((entity, other))
                steps.append(
                    "not the same: \(about) \(entities[entity].service) and \(entities[other].name) \(entities[other].service)"
                )
            }
        case 4:
            let own = Dictionary(uniqueKeysWithValues: try ids.map { ($0, try store.messages(accounts: [$0])) })
            guard let detail = person.details(from: own).filter({ $0.quote != nil }).randomElement(using: &dice) else {
                return
            }
            try store.editAccounts { $0.remove(detail, from: ids) }
            removed.append((entity, detail.text))
            steps.append("remove “\(detail.text)” of \(about)")
        default:
            guard !person.isGroup,
                let mention = try store.mentions(of: person, accounts: memory.accounts).filter({
                    $0.certainty == .possible
                }).sorted(by: { $0.id < $1.id }).randomElement(using: &dice),
                let message = log.firstIndex(where: { mention.message.text.contains($0.token) })
            else { return }
            let yes = dice.chance(50)
            try store.editAccounts { $0.decide(mention.key, about: ids, yes) }
            answers.append((entity, message, yes))
            steps.append("\(yes ? "yes" : "no"): “\(log[message].text)” about \(about)")
        }
    }

    /// The saved result is marked as made by older rules, so everything is read again.
    mutating func olderRules() throws {
        var progress = try store.people().progress
        guard progress.id > 0 else { return }
        progress.version = 1
        let sealed = try AES.GCM.seal(JSONEncoder().encode(progress), using: key).combined!.map {
            String(format: "%02x", $0)
        }.joined()
        try sql("UPDATE progress SET data = x'\(sealed)'")
        steps.append("new rules")
        // Older rules took some groups for people.
        if dice.chance(50), let group = members.keys.sorted().filter({ !hasTwin($0) }).randomElement(using: &dice) {
            let ids = accounts(of: group, in: try store.people().accounts).map(\.id)
            guard !ids.isEmpty else { return }
            try store.editAccounts {
                for index in $0.indices where ids.contains($0[index].id) { $0[index].isGroup = false }
            }
            steps.append("the old rules had taken \(entities[group].name) for a person")
        }
    }

    /// The oldest moments made room. What was already read from them stays.
    mutating func makeRoom() throws {
        let progress = try store.people().progress
        guard progress.version == organiserVersion else { return }
        let old = views.keys.sorted().filter { $0 <= progress.id && !gone.contains($0) }.prefix(
            Int.random(in: 1...4, using: &dice))
        guard let last = old.last else { return }
        try sql("DELETE FROM captures WHERE id <= \(last)")
        gone.formUnion(old)
        steps.append("moments up to \(last) made room")
    }

    private func sql(_ text: String) throws {
        var db: OpaquePointer?
        defer { sqlite3_close(db) }
        guard sqlite3_open(file.path, &db) == SQLITE_OK, sqlite3_exec(db, text, nil, nil, nil) == SQLITE_OK else {
            throw Broken(what: "the test could not write: \(text.prefix(40))")
        }
    }

    // MARK: The rules

    /// Everything that was read is in its own place once, and everything you decided is still about the same one.
    func check() throws {
        let memory = try store.people()
        let all = try store.everyMessage()
        let byID = Dictionary(uniqueKeysWithValues: memory.accounts.map { ($0.id, $0) })
        func fail(_ what: String) -> Broken { Broken(what: what) }
        let read = views.filter { $0.key <= memory.progress.id && !halfLoaded.contains($0.key) }
        let isDone = memory.waiting == 0
        // A group and a contact with one name: if only your own messages are in view, nothing tells which of them it
        // is.
        let unclear = Set(read.filter { unsure.contains($0.key) }.flatMap(\.value).filter { hasTwin(log[$0].chat) })
        // Before somebody else's message was in view, a group can still look like a person.
        let known = Set(read.filter { !unsure.contains($0.key) }.flatMap(\.value).map { log[$0].chat })

        var found: [Int: [(account: Account, message: ChatMessage)]] = [:]
        for (id, message) in all {
            guard let account = byID[id] else { throw fail("“\(message.text)” belongs to nobody") }
            guard let index = log.firstIndex(where: { message.text.contains($0.token) }) else {
                throw fail("“\(message.text)” was never said")
            }
            found[index, default: []].append((account, message))
            if unclear.contains(index) { continue }
            let said = log[index]
            let chat = entities[said.chat]
            let owner = entities[said.sender ?? said.chat]
            guard account.service == owner.service,
                owner.handle != nil ? account.handle == owner.handle : account.name == owner.name,
                message.isMine == (said.sender == nil)
            else {
                throw fail(
                    "“\(said.text)” by \(said.sender == nil ? "you" : owner.name) in \(chat.name) went to \(account.name)"
                )
            }
            guard isDone, known.contains(said.chat) else { continue }
            guard account.isGroup == owner.isGroup, message.chat == (chat.isGroup ? chat.name : nil) else {
                throw fail(
                    "“\(said.text)” in the \(chat.isGroup ? "group" : "chat") \(chat.name) is saved \(account.isGroup ? "in the group" : "with the person") \(account.name), chat \(message.chat ?? "none")"
                )
            }
        }
        if isDone {
            for index in Set(read.values.joined()).sorted() where !unclear.contains(index) {
                guard found[index]?.count == 1 else {
                    throw fail(
                        "“\(log[index].text)” in \(entities[log[index].chat].name) is saved \(found[index]?.count ?? 0) times"
                    )
                }
            }
            for index in entities.indices where known.contains(index) {
                let real = accounts(of: index, in: memory.accounts)
                guard real.count == 1 else {
                    throw fail(
                        "\(entities[index].isGroup ? "the group" : "the contact") \(entities[index].name) is there \(real.count) times"
                    )
                }
            }
            let names = memory.accounts.filter { account in
                !entities.indices.contains { accounts(of: $0, in: [account]).count == 1 }
            }
            for account in names
            where
                !(account.service == "WhatsApp"
                && entities.indices.contains {
                    entities[$0].name == account.name && (!known.contains($0) || hasTwin($0))
                })
            {
                throw fail("there is \(account.isGroup ? "a group" : "a contact") \(account.name) that doesn't exist")
            }
        }

        // What you decided holds at every moment, also halfway. While a group still looks like a person, it is looked
        // up by name.
        func now(_ entity: Int) -> [Account] {
            let exact = accounts(of: entity, in: memory.accounts)
            return exact.isEmpty && !hasTwin(entity)
                ? memory.accounts.filter { $0.service == entities[entity].service && $0.name == entities[entity].name }
                : exact
        }

        func person(_ entity: Int) throws -> [Account] {
            guard let one = now(entity).first else { throw fail("\(entities[entity].name), whom you changed, is gone") }
            return memory.accounts.filter { $0.person == one.person }
        }
        for (entity, name) in nicknames {
            guard try person(entity).contains(where: { ($0.otherNames ?? []).contains(name) }) else {
                throw fail("the nickname \(name) of \(entities[entity].name) is lost")
            }
        }
        for (entity, note) in notes {
            guard try person(entity).contains(where: { ($0.details ?? []).contains { $0.text == note } }) else {
                throw fail("\(note) of \(entities[entity].name) is lost")
            }
        }
        for circle in same {
            guard try Set(circle.map { try person($0)[0].person }).count == 1 else {
                throw fail("\(circle.map { entities[$0].name }) are not combined any more")
            }
        }
        for (a, b) in apart {
            let (one, other) = (try person(a), try person(b))
            guard
                one.contains(where: { x in other.contains { x.separate.contains($0.id) || $0.separate.contains(x.id) } }
                )
            else {
                throw fail("your “not the same person” for \(entities[a].name) and \(entities[b].name) is lost")
            }
        }
        for one in memory.people where one.accounts.count > 1 {
            let real = one.accounts.compactMap { account in
                entities.indices.first { accounts(of: $0, in: [account]).count == 1 }
            }
            guard Set(real).isSubset(of: circle(real.first ?? -1)) else {
                throw fail("\(one.accounts.map(\.name)) are combined, but you never did that")
            }
        }
        if isDone {
            let keys = Dictionary(grouping: all, by: { $0.message.key ?? "" })
            // The newest answer about a message counts.
            var last: [String: (about: Int, message: Int, yes: Bool)] = [:]
            for answer in answers { last["\(circle(answer.about).min()!) \(answer.message)"] = answer }
            for answer in last.values where !unclear.contains(answer.message) {
                guard let key = found[answer.message]?.first?.message.key else { continue }
                let saved = try person(answer.about).compactMap { $0.mentions?[key] }
                guard saved.contains(answer.yes) else {
                    throw fail(
                        "your \(answer.yes ? "yes" : "no") to “\(log[answer.message].text)” about \(entities[answer.about].name) is lost"
                    )
                }
            }
            for account in memory.accounts {
                for (key, yes) in account.mentions ?? [:] {
                    for (_, message) in keys[key] ?? [] {
                        guard answers.contains(where: { message.text.contains(log[$0.message].token) && $0.yes == yes })
                        else { throw fail("\(account.name) has an answer to “\(message.text)” that you never gave") }
                    }
                }
            }
            for (entity, text) in removed {
                let accounts = try person(entity)
                let own = Dictionary(
                    uniqueKeysWithValues: try accounts.map { ($0.id, try store.messages(accounts: [$0.id])) })
                guard
                    !Person(id: accounts[0].person, accounts: accounts).details(from: own).contains(where: {
                        $0.text == text
                    })
                else { throw fail("“\(text)” of \(entities[entity].name) is back after you removed it") }
            }
        }
        // Blocked apps never show up.
        for app in ["net.whatsapp.WhatsApp", "com.google.Chrome"] {
            guard try store.everyMessage(hiding: [app]).allSatisfy({ $0.message.app != app }) else {
                throw fail("a blocked app shows up")
            }
        }
    }

    /// What there is, without the numbers.
    func picture() throws -> [String] {
        let byID = Dictionary(uniqueKeysWithValues: try store.people().accounts.map { ($0.id, $0) })
        // Your own messages in a group and a chat with one name can go to either, see `check`.
        return try store.everyMessage().filter { one in
            !(one.message.isMine
                && entities.indices.contains { entities[$0].name == byID[one.account]?.name && hasTwin($0) })
        }.map {
            "\($0.message.text) \($0.message.chat ?? "-") \(byID[$0.account]?.name ?? "nobody") \(byID[$0.account]?.isGroup ?? false)"
        }.sorted()
    }

    mutating func run(steps count: Int) throws {
        for _ in 0..<count {
            switch Int.random(in: 0..<20, using: &dice) {
            case 0..<9: try save()
            case 9..<12:
                while try store.organise() {}
                steps.append("sort")
            case 12:
                _ = try store.organise(atMost: Int.random(in: 1...3, using: &dice))
                steps.append("sort a little")
            case 13:
                store.close()
                store = try Store(file: file, key: key)
                steps.append("quit and open")
            case 14: try olderRules()
            case 15: try makeRoom()
            default: try decide()
            }
            try check()
        }
        while try store.organise() {}
        steps.append("sort")
        try check()
        // Reading everything again loses nothing. It can add what was skipped before the app showed that a chat is a
        // group. After that nothing changes.
        var before = try picture()
        for round in 1...2 {
            try olderRules()
            while try store.organise() {}
            steps.append("sort")
            try check()
            let after = try picture()
            guard after == before || round == 1 && Set(before).isSubset(of: after) else {
                steps +=
                    Set(before).subtracting(after).map { "only before: " + $0 }
                    + Set(after).subtracting(before).map { "only after: " + $0 }
                throw Broken(what: "sorted twice, the result is another one")
            }
            before = after
        }
    }
}

/// Gives back what went wrong, or nil.
func live(_ seed: UInt64, steps: Int = 40, in folder: URL) -> (what: String, steps: [String])? {
    do {
        var life = try Life(seed: seed, in: folder)
        do { try life.run(steps: steps) } catch let error as Life.Broken { return (error.what, life.steps) } catch {
            return ("\(error)", life.steps)
        }
        life.store.close()
        return nil
    } catch { return ("\(error)", []) }
}
