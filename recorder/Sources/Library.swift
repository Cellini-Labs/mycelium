// Everything that was looked up for one question, as Claude or Qwen may read it.

import Foundation

// MARK: - Library

/// Joins lists that are ordered in different ways: what is high in one, or fairly high in both, comes first. Reciprocal
/// rank fusion.
func fuse(_ lists: [[String]]) -> [String] {
    var scores: [String: Double] = [:]
    for list in lists {
        for (place, id) in list.prefix(50).enumerated() { scores[id, default: 0] += 1 / Double(61 + place) }
    }
    return scores.sorted { ($0.value, $1.key) > ($1.value, $0.key) }.map(\.key)
}

/// What is said there is about something, and not the thing itself.
let aiChats: Set<String> = [
    "claude.ai", "chatgpt.com", "gemini.google.com", "app com.anthropic.claudefordesktop", "app com.openai.chat",
]

/// Pages of the user, which other people can write into, too.
let ownPages = [
    "calendar.google.com": "Your calendar", "mail.google.com": "Your mail", "outlook.live.com": "Your mail",
    "outlook.office.com": "Your mail",
    "docs.google.com": "Your document", "sheets.google.com": "Your sheet", "slides.google.com": "Your slides",
    "drive.google.com": "Your Drive", "keep.google.com": "Your notes",
]

struct Library {
    /// One page, video, search or window, however often it was open.
    struct Thing {
        var id: String, key: String, name: String, item: Item
        var visits: [Visit] = []
        var page: PageHit?
        var picture: Int64?  // the words of one saved picture, see PictureWords.swift

        /// Not a list beside a chat and not the words of a picture, which are only something to read.
        var isOpened: Bool { picture == nil && page?.isBeside != true }
        var place: String { visits.first?.placeName ?? (page!.isWeb ? key : page!.moments[0].capture.app) }
        var last: Date { max(visits.map(\.start).max() ?? .distantPast, page?.moments[0].capture.date ?? .distantPast) }

        /// What is said there is about something, and not the thing itself: talk about a film matches a question better
        /// than the film's page.
        var isAIChat: Bool { aiChats.contains(key) }
        func wasOpen(_ from: Date, _ to: Date) -> Bool {
            visits.contains { $0.end > from && $0.start < to }
                || page?.moments.contains { $0.capture.date >= from && $0.capture.date < to } == true
        }

        /// The last time in these days.
        func last(_ from: Date, _ to: Date) -> Date {
            (visits.filter { $0.end > from && $0.start < to }.map { max($0.start, from) }
                + (page?.moments.map(\.capture.date).filter { $0 >= from && $0 < to } ?? [])).max() ?? last
        }

        func seconds(_ from: Date, _ to: Date) -> Double {
            // Of a visit across midnight, each day gets its part.
            visits.filter { $0.end > from && $0.start < to }.reduce(0) { sum, one in
                let all = one.end.timeIntervalSince(one.start)
                let part = min(one.end, to).timeIntervalSince(max(one.start, from))
                return sum + (all > 0 ? one.seconds * part / all : one.seconds)
            }
        }
    }

    var messages: [Asked] = []  // newest first
    var timed: [Visit] = []  // also of chats, but only for how long
    var notTimed = ""  // what is missing from it, in words
    var answers: [Int64: Int64] = [:]  // which message a reply answers
    var questions: PasswordQuestions?, chatWindows: [Capture] = [], windowsSince = Date.distantPast  // see mayUse
    var checkingLimit = Duration.seconds(1), checked = Duration.zero, unchecked = 0
    var waiting: Task<Library, Never>?  // the check of the words in pictures, see `use`
    let gathered = Gathered()

    /// Has a number, and one of the next 30 messages with a number is hidden from Claude
    var overtaken: Set<Int64> = []
    var textSince = Date.distantPast  // of older pages, only the title, the address and the time are here
    var held: [Int64: String] = [:]  // the text of those messages, which only this Mac may show
    var hidden: Set<String> = []  // passwords that must not go out in an older answer either
    var things: [Thing] = []  // newest first
    let people: [Person], now: Date

    /// Of all of them. Asking each person again for every line took a minute in a long history.
    var names: [String] = []

    /// The ids that are nearest to the question by meaning, the nearest first. Empty without a model for that, and then
    /// only words count.
    var near: [String] = []

    /// The topic of each visit that was sorted into one, and the categories that you chose yourself, for lists.
    private(set) var topics: [Int64: String] = [:], categories: [String: Category] = [:]

    /// The question is about a talk with an AI, so that talk is not left out of a search.
    var isAboutAI = false

    /// Nil if it may not look in saved pictures.
    var pictures: PictureReader?
    var wanted: Set<Person.ID> = []  // who the question is about, or was picked
    var readsOn = false  // the question is about a plan, see `readOn`
    var closer: Set<String> = []  // the pictures that were read once more for this question

    /// The days of the question, for the time that is shown with an item.
    var shownFrom = Date.distantPast, shownTo = Date.distantFuture

    let isSending: Bool  // to Anthropic or OpenAI
    let writer: String  // who gets it

    /// `sending` is what may go to Claude, and nil if all stays here. Without chats, neither messages nor names of
    /// people are in it, nor any page or window of a chat app. `chosen` is who is meant: somebody else with exactly
    /// that name is called another one, in every line.
    init(
        store: Store, memory: PeopleMemory, blocked: Set<String>, sending: ClaudeChoice? = nil, chosen: Person? = nil,
        asksForServer: Bool = false, most: Int = 3000, mostRead: Int = 10_000, now: Date
    ) throws {
        (isSending, writer) = (sending != nil, sending?.maker.name ?? "Claude")
        let withChats = sending?.sendsChats ?? true
        let withLists = withChats && sending.map { $0.sendsLists == true } ?? true
        let withMail = sending?.sendsMail ?? true
        let hidden = blocked.union(alwaysBlocked)
        self.now = now
        var memory = withChats ? memory : PeopleMemory()
        memory.hide(hidden)
        // A check that takes "Maybe" for a first name says that a right sentence is wrong, and a number is no name to
        // show.
        people = memory.people.map { person in
            var person = person
            for index in person.accounts.indices where !person.accounts[index].isGroup {
                let name = person.accounts[index].name
                let short = calledName(name)
                if short != name {
                    person.accounts[index].name = short
                    person.accounts[index].otherNames = (person.accounts[index].otherNames ?? []) + [name]
                }
            }
            if let chosen, person.id != chosen.id, person.name.lowercased() == chosen.name.lowercased() {
                for index in person.accounts.indices { person.accounts[index].name += " (another one)" }
            }
            return person
        }
        self.names = people.map(\.name)
        let names = Dictionary(
            uniqueKeysWithValues: people.flatMap { person in person.accounts.map { ($0.id, person.name) } })
        let saved = try store.everyMessage(hiding: hidden).filter { names[$0.account] != nil }
        let members = memberNames(in: saved.map(\.message), contacts: people)
        let channels = Set(saved.filter { $0.message.sender != nil }.map(\.account))  // there a reply can name anybody
        messages = saved.map { one in
            Asked(
                account: one.account, message: one.message,
                name: one.message.sender.flatMap { members[$0] } ?? names[one.account]!)
        }
        .sorted { ($0.message.date, $0.message.id) > ($1.message.date, $1.message.id) }
        answers = replyTargets(messages)
        // The quote is as the app showed it, so it can be a password whose message is hidden, and nothing around it
        // says so. Only the message it was found in is told, after that is hidden. In a conversation, what Qwen reads
        // here can go to Claude later.
        for index in messages.indices where messages[index].message.reply != nil {
            messages[index].message.reply!.text = ""
            if channels.contains(messages[index].account) { messages[index].message.reply!.by = nil }
            if let by = messages[index].message.reply!.by,
                case let words = Set(by.lowercased().split { !$0.isLetter && !$0.isNumber }),
                words.isEmpty
                    || !people.contains(where: { person in
                        !person.isGroup
                            && ([person.name] + person.otherNames).contains {
                                words.isSubset(of: $0.lowercased().split { !$0.isLetter && !$0.isNumber })
                            }
                    })
            {
                messages[index].message.reply!.by = nil
            }
        }
        if sending != nil {
            for places in Dictionary(
                grouping: messages.indices, by: { messages[$0].message.chat ?? "\n\(messages[$0].account)" }
            ).values {
                // A wrong guess can put the answer before its question
                func hasDay(_ one: Asked) -> Bool { one.message.sent != nil && one.message.isDayGuessed != true }
                let old = places.reversed().filter { hasDay(messages[$0]) }
                let saved = places.sorted { messages[$0].message.id < messages[$1].message.id }
                let byDate = hideAnnounced(
                    old.map { (messages[$0].message.text, messages[$0].message.date, true) }, addresses: asksForServer)
                let bySaving = hideAnnounced(
                    saved.map { (messages[$0].message.text, messages[$0].message.seen, hasDay(messages[$0])) },
                    bySaving: true, addresses: asksForServer)
                var numbers: Set<Int> = []
                for (place, text) in Array(zip(old, byDate)) + Array(zip(saved, bySaving)) where text == hiddenMark {
                    if text != messages[place].message.text, messages[place].message.text.contains(where: \.isNumber) {
                        numbers.insert(place)
                    }
                    if text != messages[place].message.text {
                        self.hidden.insert(messages[place].message.text)
                        held[messages[place].message.id] = messages[place].message.text
                    }
                    messages[place].message.text = text
                }
                // "The kite is 300", and then a hidden "1450": the first can be out of date. The newest comes first
                // here.
                for (index, place) in places.enumerated()
                where !numbers.isEmpty && !numbers.contains(place)
                    && messages[place].message.text.contains(where: \.isNumber)
                    && places[max(0, index - 30)..<index].contains(where: numbers.contains)
                { overtaken.insert(messages[place].message.id) }
            }
        }

        var found: [Found] = []
        var all: [String: Thing] = [:]
        // Known limit: the newest 3,000 moments, some days of use. Look through the older ones without opening them
        // once there are years of data.
        // A chat whose messages are saved by themselves is no page (see groupPages), so it does not count, and only its
        // list is kept.
        var others = 0
        var read = 0
        var lastRead: [Date] = []  // of 20, because one can have been saved while the clock of the Mac was wrong
        var windows: [Found] = []
        var onlyText: Set<Int64> = []  // all of chats, also those that are not in `found`, to see what was asked there
        // Four at once, because to see that it is one takes longer than all the rest.
        try store.newestFirst(
            atOnce: 4, only: { chatService($0) != nil && conversation(in: $0)?.messages.isEmpty == false }
        ) { row, isChat in
            read += 1
            lastRead = lastRead.suffix(19) + [row.capture.date]
            if mayBeChat(row.capture), !isHidden(row.capture, blocked: hidden) {
                windows.append(row)
                if !isChat { onlyText.insert(row.id) }
            }
            if !isChat || withLists && row.capture.aside != nil, !isHidden(row.capture, blocked: hidden),
                withChats || !mayBeChat(row.capture) && !row.capture.mayHavePictureWords,
                withMail || !isMailOrAITalk(app: row.capture.bundleID, url: row.capture.url)
            {
                found.append(row)
                if !isChat { others += 1 }
            }
            let goesOn = others < most && read < mostRead
            if !goesOn { textSince = row.capture.date }
            return goesOn
        }
        windowsSince = Task.isCancelled ? .distantFuture : textSince == .distantPast ? .distantPast : lastRead.max()!
        chatWindows = windows.map(\.capture)  // as they were saved, for the check of the words in pictures
        if isSending {
            // The question can stand right before the oldest one.
            if textSince > .distantPast {
                try store.newestFirst(from: textSince - 1800, to: textSince) { row in
                    if row.id < windows.last?.id ?? .max, mayBeChat(row.capture),
                        !isHidden(row.capture, blocked: hidden)
                    {
                        windows.append(row)
                    }
                    return true
                }
            }
            found = withoutPasswords(found, windows, onlyText, addresses: asksForServer)
        }
        // The lists beside the chats are only here if they may be shown. Each stays apart with its own time, or a note
        // would lose its name.
        if withLists {
            var last: [String: String] = [:]
            for one in found.reversed() {  // the oldest first
                guard let aside = one.capture.aside,
                    let place = placeKey(bundleID: one.capture.bundleID, url: one.capture.url),
                    last.updateValue(aside, forKey: place) != aside
                else { continue }
                var capture = one.capture
                // See PageHit.isBeside
                (capture.text, capture.aside, capture.onlyNew) = (withheld(aside), withheld(aside), nil)
                let name =
                    "List beside the chat on \(place), \(writeTime(capture.date).prefix(19).replacingOccurrences(of: "T", with: " "))"
                all[place + "\n" + name] = Thing(
                    id: place + "\n" + name, key: place, name: name, item: item(capture),
                    page: PageHit(
                        id: place + "\n" + name, key: place, name: name, moments: [Found(id: one.id, capture: capture)])
                )
            }
        }
        let without = [withChats ? nil : "chat apps", withMail ? nil : "mail and talks with an AI"].compactMap { $0 }
        if !without.isEmpty {
            notTimed =
                "\n(The time does not have \(without.joined(separator: ", ")), because the user did not include them. Tell the user so, if it is about the time or what was used most.)"
        }
        timed = try store.visits(from: now - 366 * 86_400, to: now + 60).filter { visit in
            !hidden.contains(visit.app) && !isUncheckedBrowser(visit.app) && (withChats || !isChat(visit))
                && (withMail || !isMailOrAITalk(app: visit.app, url: visit.address))
        }
        let visits = timed.filter { $0.kind != .chat }
        let items = Items(found, visits)
        let pages = groupPages(found, items: items)
        let real = realItems(pages.map(\.id) + items.visits.map(\.id))
        for page in pages {
            // A moment while a page loaded belongs to the visit with its title.
            let id = real[page.id] ?? page.id
            all[id] = Thing(id: id, key: page.key, name: page.name, item: page.item!, page: page)
        }
        for (visit, one) in zip(visits, items.visits) {
            let id = real[one.id] ?? one.id
            let name = items.names[id] ?? (one.isInRow ? nil : one.name)
            all[id, default: Thing(id: id, key: visit.place, name: name ?? one.unnamed, item: one)].visits.append(visit)
            if all[id]!.item.name == nil, !one.isInRow, let name { (all[id]!.name, all[id]!.item) = (name, one) }
        }
        let named = Dictionary(
            uniqueKeysWithValues: try store.topics().filter { sending == nil || !$0.isPrivate }.map { ($0.id, $0.name) }
        )
        topics = try store.topicLabels(of: all.values.flatMap(\.visits)).compactMapValues { label in
            let names = label.topics.compactMap { named[$0] }
            return names.isEmpty ? nil : names.joined(separator: ", ")
        }
        categories = Dictionary(try store.places().map { ($0.key, $0.category) }) { $1 }
        things = all.sorted { ($0.value.last, $0.key) > ($1.value.last, $1.key) }.map(\.value)
    }

    /// Gives pages the numbers that they had in this conversation. False if one of them, or a message, is not here any
    /// more.
    mutating func keep(_ pages: [Int: String], messages ids: Set<String>) -> Bool {
        let known = Set(messages.map { "m\($0.message.id)" })
        guard ids.isSubset(of: known), pages.keys.allSatisfy({ things.indices.contains($0) }) else { return false }
        let numbers = Dictionary(uniqueKeysWithValues: pages.map { ($0.value, $0.key) })
        var kept: [Int: Thing] = [:]
        var rest: [Thing] = []
        for thing in things { if let number = numbers[thing.id] { kept[number] = thing } else { rest.append(thing) } }
        guard kept.count == pages.count else { return false }
        var next = rest.makeIterator()
        things = things.indices.map { kept[$0] ?? next.next()! }
        return true
    }

    // MARK: What Qwen reads

    /// At the end, because the numbers of the others are used already.
    mutating func add(_ found: Found) { if mayUse(found.capture) { things += parts(of: found) } }

    /// Those that are checked already.
    mutating func addChecked(_ all: [Found]) { things += fourAtOnce(all, parts).flatMap { $0 } }

    /// Before anything is looked up, and before anything else gets a number.
    mutating func finishPictures() async {
        guard let done = await waiting?.value else { return }
        (things, questions, checked, unchecked, waiting) = (
            done.things, done.questions, done.checked, done.unchecked, nil
        )
    }

    func parts(of found: Found) -> [Thing] {
        var capture = found.capture
        (capture.pictureWords, capture.pictureBeside) = (
            capture.pictureWords.map(withheld), capture.pictureBeside.map(withheld)
        )
        return pictureHits(Found(id: found.id, capture: capture)).map { hit in
            Thing(
                id: hit.id, key: hit.key, name: hit.name, item: item(hit.moments[0].capture), page: hit,
                picture: found.id)
        }
    }

    /// Each part of a picture, and if it has one of the words, the best line with the lines around: a name often stands
    /// above or under what was written.
    func pictureLines(_ id: Int64, _ words: [String]) -> [(text: String, has: Bool)] {
        things.indices.filter { things[$0].picture == id }.map { pictureLine($0, words) }
    }

    /// Lines of a page or picture as a model may have them.
    func shown(_ lines: [String], _ thing: Thing) -> [String] {
        withoutOrders(hideSecrets(withheld(lines.joined(separator: "\n"))).split(separator: "\n")).filter {
            !isHeld($0, thing)
        }.map { unmarked(String($0.prefix(160))) }
    }

    private func pictureLine(_ index: Int, _ words: [String]) -> (text: String, has: Bool) {
        let lines = withoutOrders(hideSecrets(things[index].page!.moments[0].capture.text).split(separator: "\n"))
            .filter { !isHeld($0, things[index]) }
        let counts = lines.map { line in
            let low = line.lowercased()
            return words.filter { find(Self.stem($0), in: low) != nil }.count
        }
        guard let most = counts.max(), most > 0, let at = counts.firstIndex(of: most) else {
            return (line(index, .distantPast, .distantFuture), false)
        }
        let around = lines[max(0, at - 2)...min(lines.count - 1, at + 2)].map { unmarked(String($0.prefix(160))) }
            .joined(separator: " / ")
        return (line(index, .distantPast, .distantFuture) + ". It has: “\(around)”", true)
    }

    /// The list as it was, without joining or sorting, because only the order tells whose words they are. If it is
    /// long, or for a search, only the lines around those with one of the words.
    func listLines(_ page: PageHit, about words: [String], around: Int = 4, limit: Int = .max) -> [String] {
        let lines = withoutOrders(hideSecrets(page.moments[0].capture.text).split(separator: "\n")).filter {
            !speaksToAI($0, inChat: true)
        }.map { unmarked(String($0)) }
        guard lines.reduce(0, { $0 + $1.count + 1 }) > limit else { return lines }
        var shown: Set<Int> = []
        var room = limit
        for index in lines.indices where words.contains(where: { find($0, in: lines[index].lowercased()) != nil }) {
            for near in max(0, index - around)...min(lines.count - 1, index + around)
            where !shown.contains(near) && room > lines[near].count {
                shown.insert(near)
                room -= lines[near].count + 1
            }
        }
        if shown.isEmpty {
            for index in lines.indices {
                guard room > lines[index].count else { break }
                shown.insert(index)
                room -= lines[index].count + 1
            }
        }
        return shown.sorted().flatMap { (shown.contains($0 - 1) || $0 == 0 ? [] : ["(…)"]) + [lines[$0]] }
    }
    static let aboutLists =
        "This is the list beside the chat, not the chat itself: names, short notes and previews of other chats, as they were at that time. If it is not clear who wrote something, say so."

    func day(_ date: Date) -> String {
        date.formatted(english.weekday(.abbreviated).day().month(.abbreviated).year().hour().minute())
    }

    func line(_ one: Asked) -> String {
        "[m\(one.message.id)] " + (one.message.sent == nil ? "Day not known. " : "")
            // A chain letter in a group can speak to an AI too.
            + (!one.message.isMine && speaksToAI(one.message.text, inChat: true)
                ? "\(one.name) sent words that try to steer an AI. They are left out."
                : unmarked(messageLine(one, one.name, names: names, now: now, hasYear: !isSending)) + answered(one))
            + (overtaken.contains(one.message.id) ? " (A later message with a number is hidden here.)" : "")
    }

    /// "yes" says nothing without what it answers, which can stand far above it. Those words belong to who wrote them
    /// first.
    func answered(_ one: Asked) -> String {
        guard let reply = one.message.reply else { return "" }
        // Hidden already, if it had to be
        let old = answers[one.message.id].flatMap { id in messages.first { $0.message.id == id } }
        let isMine = old?.message.isMine ?? reply.isMine
        let writer = isMine == true ? "the user" : old?.name ?? reply.by
        let words = String(
            clean(hideSecrets(old?.message.text ?? "")).split(whereSeparator: \.isWhitespace).joined(separator: " ")
                .prefix(160))
        return
            " (This answers \(old.map { "[m\($0.message.id)], " } ?? "")an older message\(writer.map { " by \($0)" } ?? "")"
            + (words.isEmpty || isMine != true && speaksToAI(words, inChat: true) ? "" : ": “\(unmarked(words))”") + ")"
    }

    func lines(_ some: [Asked]) -> String { some.map(line).joined(separator: "\n") }

    /// A title that is an address can hold a link that signs somebody in, so only its site goes to Anthropic.
    func title(_ name: String, _ place: String) -> String { isSending && hasAddress(name) ? place : name }

    /// An older answer, for the next question. It can quote such a title.
    func past(_ answer: String) -> String {
        guard isSending else { return answer }
        return withoutAddresses(withoutHidden(hideSecrets(answer)))
    }

    /// `found` as Claude may have it: without the passwords of the saved messages, and without those that were asked
    /// for in a chat of which only the text of the window is saved: those are `shown`. `windows` are all chats around
    /// that time, of any app.
    private func withoutPasswords(_ found: [Found], _ windows: [Found], _ shown: Set<Int64>, addresses: Bool = false)
        -> [Found]
    {
        func app(_ one: Found) -> String {
            placeKey(bundleID: one.capture.bundleID, url: one.capture.url) ?? one.capture.bundleID
        }

        var texts: [Int64: String] = [:]
        for (_, some) in Dictionary(grouping: windows, by: app) where some.contains(where: { shown.contains($0.id) }) {
            let some = some.sorted { $0.capture.date < $1.capture.date }
            for (index, text) in hideInWindows(
                some.map { ($0.capture.text, $0.capture.date, shown.contains($0.id)) }, addresses: addresses)
            { texts[some[index].id] = text }
        }
        // On another page an ordinary word stays, or a page about sunflowers would lose them after "sunflower" was a
        // password.
        let all = hidden.map { $0.lowercased() }
        let unusual = all.filter { $0.contains(where: \.isNumber) && $0.contains(where: \.isLetter) }
        return found.map { one in
            var text = texts[one.id] ?? one.capture.text
            let low = text.lowercased()
            if (shown.contains(one.id) ? all : unusual).contains(where: { find($0, in: low) != nil }) {
                text = markPasswords(text, shown.contains(one.id) ? hidden : Set(unusual))
            }
            guard text != one.capture.text else { return one }
            var capture = one.capture
            capture.text = text
            return Found(id: one.id, capture: capture)
        }
    }

    private func withoutHidden(_ text: String) -> String { markPasswords(text, hidden) }

    /// A list beside a chat or a picture can show a message that is hidden in the chat itself.
    /// Everything is cleaned at once: each line by itself took 7 seconds for 1,000 pictures.
    func withheld(_ text: String) -> String { isSending ? wordsFromPicture(text, passwords: hidden) : text }

    func line(_ index: Int, _ from: Date, _ to: Date) -> String {
        let thing = things[index]
        let seconds = thing.seconds(from, to)
        let what = thing.picture != nil ? "saved picture of" : thing.isOpened ? thing.item.what : "list"
        return
            "[p\(index)] \(what)\(thing.isAIChat ? " of a chat with an AI" : "") “\(thing.isAIChat || !speaksToAI(thing.name) ? unmarked(String(title(thing.name, thing.place).prefix(120))) : thing.place)” \(thing.key.hasPrefix("app ") ? "in" : "on") \(thing.place), last open \(day(thing.last(from, to)))"
            + (seconds > 0 ? ", open for \(spent(seconds))" : thing.isOpened ? ", time not known" : "")
    }

    /// "cancelled" and "cancel" are one word, and so are "flats" and "flat".
    static func stem(_ word: String) -> String {
        if let verb = ["flies": "fly", "tries": "try", "cries": "cry", "dries": "dry"][word] { return verb }
        let short = word.replacingOccurrences(
            of: "(ing|(?<=l)led|ed|es|s|'s|’s)$", with: "", options: .regularExpression)
        return short.count >= 4 ? short : word
    }

    /// The last time that anything was saved.
    var newest: Date {
        max(messages.map(\.message.date).max() ?? .distantPast, things.map(\.last).max() ?? .distantPast)
    }

    /// A day of the year before that is older than all that is saved, as the same day one year later.
    func nearYear(_ day: String) -> String {
        guard let year = Int(day.prefix(4)), let date = readTime(day),
            let oldest = (messages.map(\.message.date) + things.map(\.last)).min(), date < oldest,
            let next = readTime("\(year + 1)" + day.dropFirst(4)), next < now + 200 * 86_400
        else { return day }
        return "\(year + 1)" + day.dropFirst(4)
    }

    /// Days before the first recording were not empty, and it must not say so.
    func began(_ from: Date) -> String {
        guard
            let first =
                (things.flatMap { thing in thing.visits.map(\.start) + (thing.page?.moments.map(\.capture.date) ?? []) })
                .min(), Calendar.current.startOfDay(for: first) > from
        else { return "" }
        return
            "\n(The screen is saved since \(day(first)). What was done before that is not known. Tell the user since when it is saved.)"
    }

    /// When nothing was saved in these days, in words: "not found" is not "did not happen". Whole days, or for one day
    /// at least 2 hours between 8:00 and 22:00. Nil without a gap. Why is not known: the app does not write down when
    /// it was paused.
    func gaps(_ from: Date, _ to: Date) -> String? {
        let calendar = Calendar.current
        let end = min(to, now)
        let saved = things.flatMap { thing in
            thing.visits.map { ($0.start, $0.end) }
                + (thing.page?.moments.map { ($0.capture.date, $0.capture.date) } ?? [])
        }.sorted { $0.0 < $1.0 }
        guard let first = saved.first?.0, from < end, end.timeIntervalSince(from) < 32 * 86_400 else { return nil }
        var found: [String] = []
        if end.timeIntervalSince(from) > 86_400 + 3600 {
            var day = max(calendar.startOfDay(for: from), calendar.startOfDay(for: first))
            while day < end {
                let next = calendar.date(byAdding: .day, value: 1, to: day)!
                if next <= end, !saved.contains(where: { $0.1 >= day && $0.0 < next }) {
                    found.append("on " + day.formatted(english.weekday(.abbreviated).day().month(.abbreviated)))
                }
                day = next
            }
        } else {
            let day = calendar.startOfDay(for: from)
            let last = min(end, day + 22 * 3600)
            var free = max(from, first, day + 8 * 3600)
            for one in saved where one.1 > free {
                if one.0 >= last { break }
                if one.0.timeIntervalSince(free) >= 7200 { found.append("from \(clock(free)) to \(clock(one.0))") }
                free = max(free, one.1)
            }
            if last.timeIntervalSince(free) >= 7200 { found.append("from \(clock(free)) to \(clock(last))") }
            if !found.isEmpty {
                found[0] =
                    "on " + day.formatted(english.weekday(.abbreviated).day().month(.abbreviated)) + " " + found[0]
            }
        }
        return found.isEmpty
            ? nil
            : found.prefix(4).joined(separator: ", ") + (found.count > 4 ? " and \(found.count - 4) more times" : "")
    }

    func unsaved(_ from: Date, _ to: Date) -> String {
        gaps(from, to).map {
            "\n(Nothing was saved \($0). Something can have happened then that is not known. A message sent in that time was seen later.)"
        } ?? ""
    }

    func clock(_ date: Date) -> String {
        date.formatted(Date.FormatStyle(locale: Locale(identifier: "en_GB")).hour().minute())
    }

    /// What you told Ask yourself about this. It is no proof, and it counts as said by you. The newest first.
    var statements: [Statement] = []

    /// The person that the question is about. What a web page says about them is held back, because anybody can have
    /// written it, and a plain lie has no words that a list could find. Nil if the question asks about a page, and for
    /// Claude, which weighs whose page it is.
    var asked: Person?
}
