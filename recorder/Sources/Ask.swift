// Ask.swift: answers a question about what was saved.
// Fixed rules read the question, remember what the conversation is about, and find and count what was saved. Apple's
// model on this Mac writes the answer from the messages (Writer.swift), and picks and sorts them.

import Foundation
import Synchronization

// MARK: - The answer

/// One thing that was saved. `title` and `text` are the saved words.
struct Evidence: Identifiable {
    enum Source {
        case message(account: Int64, id: Int64)
        case video(VideoHit)
        case page(PageHit)
        case place(String)
        case search(String)
    }

    var id: String
    var title: String
    var text: String
    var date: Date
    var seconds = 0.0
    var isPossible = false  // only the words are alike
    var isDayGuessed = false  // worked out from the messages around it
    var when: String { (isDayGuessed ? "probably " : "") + dayAndTime(date) }
    var picture: Int64?  // the saved moment to show with it
    var proof: String?  // the saved line that a sentence of the answer is from
    var byTopic: TopicLabel?  // it does not have the words, and was found only because of its topic
    var source: Source
}

struct AnswerGroup: Identifiable {
    var name: String
    var symbol: String
    var items: [Evidence]
    var seconds = 0.0
    var id: String { name }
}

/// Drawn by Mycelium: a list of everything of one kind, or a table that Claude wrote and code checked. A row opens what
/// was saved.
struct AnswerTable {
    struct Row { var cells: [String], evidence: Evidence? }
    var columns: [String], rows: [Row]
    var isList = false  // the first column is the longest
    var unclear: [Row] = [], unlikely: [Row] = []  // of rows: names for the small line at the end, each with why
    enum Form: String { case table, timeline, bars, connections, rows, steps }
    var form = Form.table  // what the model asks for. See drawn.

    /// Goes into Numbers or Excel as a table.
    var tabbed: String {
        written.map {
            $0.map { $0.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression) }.joined(
                separator: "\t")
        }.joined(separator: "\n")
    }

    var lines: [String] { written.map { $0.joined(separator: " | ") } }
    var written: [[String]] {
        var all =
            form == .steps
            ? rows.enumerated().map { ["\($0 + 1). \($1.cells[0])"] }
            : (form == .rows ? [] : [columns]) + rows.map(\.cells)
        all += unclear.map { ["Not clear: " + $0.cells[0], $0.cells[1]] }
        all += unlikely.map { ["Probably not: " + $0.cells[0], $0.cells[1]] }
        return all
    }
}

extension AnswerGroup {
    var table: AnswerTable {
        let isTimed = !items.allSatisfy(\.isMessage) && name != seenName
        return AnswerTable(
            columns: name == "Chats"
                ? ["Chat", "Last message", "When"]
                : name == sentName
                    ? ["Who", "Message", "When"]
                    : isTimed ? ["Title", "Where", "Last open", "Time open"] : ["Title", "Seen on", "When"],
            rows: items.map {
                .init(
                    cells: [$0.title, $0.text, $0.when]
                        + (isTimed ? [$0.seconds > 0 ? spent($0.seconds) : "not known"] : []), evidence: $0)
            }, isList: true)
    }
}

/// Two things in different groups that share words. Only the words are alike, so it is never shown as certain.
struct EvidenceLink: Identifiable, Equatable {
    var a: String, b: String
    var id: String { a + "|" + b }
}

struct Answer: Identifiable {
    var id = UUID()
    var question: String
    var about = ""  // the middle of the connection tree
    var headline = ""
    var written: [Written] = []  // by the model, and checked
    var notes: [String] = []
    var details: [String] = []  // notes that change nothing, so they wait behind "Show more"
    var lookedAt: [Evidence] = []  // opened for it, but it is not known that the answer rests on it, so it is no source

    /// Probably the answer, but kept from Claude because it can be a password. Only shown here, never sent, copied or
    /// saved.
    var held: [Evidence] = []
    var opinion = ""  // what Claude thinks of it, shown as that and never as something saved
    var footer = ""  // who and which day, if the question left that open
    var readings: [String] = []  // other questions that a vague one could have meant
    var told: String?  // you did not ask but said something, and this is the question it was about
    var saved: Int64?  // its number in Past questions
    var choice: ClaudeChoice?  // what Claude or GPT could read for it
    var chosen: String?  // who was chosen to answer, see `OnlineAI`, or "mac"
    var picked: [Evidence] = []  // the model's choice for a direct question
    var grounds: [Evidence] = []  // all that the answer used, for the next question. Only `picked` is shown.
    var groups: [AnswerGroup] = []
    var links: [EvidenceLink] = []
    var isList = false  // you asked for the list, so all of the groups is shown at once, as tables
    var lists: [[String: String]] = []  // how the lists were looked up, to show them again
    var table: AnswerTable?  // written by Claude, and checked
    var listNote = ""  // what can be missing from a whole list in the groups
    var isSorted = false  // by the model
    var isByRules = false  // no model wrote any of it
    var isUnread = false  // only words were compared, so it is not known if the answer is saved
    var model = "Apple's AI"  // the one that wrote and sorted
    var people: [Person] = []
    var choices: [Person] = []
    var read: Question?  // what the next question goes on from
    var sent: ClaudeUse?  // if Claude or GPT was asked, what went there
    var looked: [String] = []  // what Qwen looked up by itself, see Steps.swift
    var talk: SavedTalk?  // all that was said and looked up until here, see Steps.swift
    var seen: [Evidence] = []  // all that Claude was given, for Past questions
    var isChanged = false  // a check changed or replaced what the model wrote
    var isGuess = false  // nothing saved says it, and it rests on hints
    var thoughts = ""  // its notes for itself, which only it sees again
    var isFromPages: Bool { (picked + grounds).contains { if case .page = $0.source { true } else { false } } }
    var hasConnections: Bool { groups.count > 1 && groups.reduce(0) { $0 + $1.items.count } > 2 }

    /// Every question reads the saved pages again, and an answer keeps all the text of the ones it used. With the text
    /// of the answers before it where that is the same, a long conversation keeps each text only once.
    func sharing(_ earlier: [Answer]) -> Answer {
        var known: [Int64: Found] = [:]
        var new = self
        func each(_ items: inout [Evidence], _ change: (inout Found) -> Void) {
            for index in items.indices {
                guard case .page(var hit) = items[index].source else { continue }
                for one in hit.moments.indices { change(&hit.moments[one]) }
                items[index].source = .page(hit)
            }
        }
        for answer in earlier {
            for case .page(let hit)
                in (answer.picked + answer.grounds + answer.seen + answer.lookedAt + answer.groups.flatMap(\.items))
                .map(\.source)
            {
                for one in hit.moments { known[one.id] = one }
            }
        }

        func share(_ one: inout Found) {
            guard let old = known[one.id], old.capture == one.capture else { return }
            one = old
        }
        each(&new.picked, share)
        each(&new.grounds, share)
        each(&new.seen, share)
        each(&new.lookedAt, share)
        for index in new.groups.indices { each(&new.groups[index].items, share) }
        return new
    }
}

/// Only whole numbers of lines that exist. "7pm" is not one.
func lineNumbers(_ text: some StringProtocol, count: Int) -> [Int] {
    text.split { $0 == "," || $0.isWhitespace || $0 == "[" || $0 == "]" }.compactMap { Int($0) }
        .reduce(into: []) { if (1...max(count, 1)).contains($1), $1 <= count, !$0.contains($1) { $0.append($1) } }
}

func shown(_ text: String) -> String {
    let (words, isShare) = inWords(text)
    return isShare ? words.prefix(1).uppercased() + words.dropFirst() : text
}

func messageEvidence(_ asked: Asked) -> Evidence {
    Evidence(
        id: "message \(asked.message.id)", title: asked.message.isMine ? "You to \(asked.name)" : asked.name,
        text: shown(asked.message.text),
        date: asked.message.date, isDayGuessed: asked.message.isDayGuessed == true,
        source: .message(account: asked.account, id: asked.message.id))
}

/// At most 60 lines and 9,000 characters, because the model cannot read more at once. Oldest first.
private func numbered(_ messages: [Asked]) -> (lines: String, used: [Asked]) {
    var room = 9000
    var used: [Asked] = []
    for one in messages.sorted(by: { ($0.message.date, $0.message.id) > ($1.message.date, $1.message.id) }).prefix(60) {
        room -= min(one.message.text.count, 200) + one.name.count + 8
        guard room > 0 else { break }
        used.insert(one, at: 0)
    }
    // First names, because long ones confuse the model.
    let isShort = Set(used.map { $0.name.split(separator: " ").first }).count == Set(used.map(\.name)).count
    let lines = used.enumerated().map {
        "[\($0 + 1)] \($1.message.isMine ? "You" : isShort ? String($1.name.split(separator: " ").first ?? "Them") : $1.name): \($1.message.text.replacingOccurrences(of: "\n", with: " ").prefix(200))"
    }
    return (lines.joined(separator: "\n"), used)
}

private func pick(_ question: String, from messages: [Asked], _ think: Think) async -> [Evidence] {
    let (lines, used) = numbered(messages)
    guard !used.isEmpty,
        let answer = await think(
            """
            You find evidence in the numbered lines of a chat. Write only the numbers of the lines that answer the question, best first, at \
            most 4, separated by commas. If no line answers it, write NONE.
            """, [], "\(lines)\nQuestion: \(question)")
    else { return [] }
    var numbers = lineNumbers(answer, count: used.count)
    if numbers.isEmpty {  // sometimes it writes the fact itself, such as "7pm". Then only a line with that fact counts.
        let fact = answer.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if fact.count >= 3, fact != "none", Int(fact) == nil {
            numbers = used.indices.filter { used[$0].message.text.lowercased().contains(fact) }.map { $0 + 1 }
        }
    }
    return numbers.prefix(4).map { messageEvidence(used[$0 - 1]) }
}

private func sort(_ messages: [Asked], _ think: Think) async -> [AnswerGroup] {
    let instructions = """
        You sort the numbered lines of a chat by subject. Write one line for each subject: the subject in 1 to 4 words taken from the \
        chat, a colon, then the numbers of its lines. At most 6 subjects. Example: Weekend trip: 4, 5, 9. Leave out greetings and lines \
        without a subject. Write nothing else.
        """
    var groups: [AnswerGroup] = []
    var left = numbered(messages).used
    // It often leaves lines out, so it gets those again.
    for _ in 1...3 where left.count >= 4 {
        let (lines, used) = numbered(left)
        guard let answer = await think(instructions, [], lines) else { break }
        var taken: Set<Int> = []
        for line in answer.split(separator: "\n") {
            guard let colon = line.lastIndex(of: ":"),
                let name = checkedSubjects(String(line[..<colon]), in: lines).first
            else { continue }
            let items = lineNumbers(line[line.index(after: colon)...], count: used.count).filter {
                taken.insert($0).inserted
            }.map { messageEvidence(used[$0 - 1]) }
            guard !items.isEmpty else { continue }
            if let index = groups.firstIndex(where: { $0.name.lowercased() == name.lowercased() }) {
                groups[index].items += items
            } else {
                groups.append(AnswerGroup(name: name, symbol: "bubble.left", items: items))
            }
        }
        guard !taken.isEmpty else { break }
        left = used.indices.filter { !taken.contains($0 + 1) }.map { used[$0] }
    }
    guard !groups.isEmpty else { return [] }
    for index in groups.indices { groups[index].items.sort { $0.date < $1.date } }
    if !left.isEmpty {
        groups.append(AnswerGroup(name: "Other Messages", symbol: "ellipsis.bubble", items: left.map(messageEvidence)))
    }
    return groups
}

private func plural(_ count: Int, _ one: String, _ many: String) -> String {
    count == 1 ? "1 \(one)" : "\(count) \(many)"
}

func list(_ names: [String]) -> String {
    let shown = Array(names.prefix(3)) + (names.count > 3 ? [plural(names.count - 3, "other", "others")] : [])
    return shown.count < 2 ? shown.joined() : shown.dropLast().joined(separator: ", ") + " and " + shown.last!
}

/// Videos, pages, searches and windows, with their time.
func activity(_ results: SearchResults, _ only: Question.Only?) -> [AnswerGroup] {
    var groups: [AnswerGroup] = []
    func add(_ name: String, _ symbol: String, _ items: [Evidence]) {
        if !items.isEmpty {
            groups.append(
                AnswerGroup(name: name, symbol: symbol, items: items, seconds: items.reduce(0) { $0 + $1.seconds }))
        }
    }
    if only != .searches {
        add(
            "Videos", "play.rectangle",
            results.videos.map { video in
                Evidence(
                    id: "video " + video.id, title: video.name, text: video.facts?.channel ?? "YouTube",
                    date: video.visits[0].start,
                    seconds: video.visits.reduce(0) { $0 + $1.seconds }, byTopic: results.onlyTopic(video.visits),
                    source: .video(video))
            })
    }
    if only == nil {
        var items: [String: Evidence] = [:]
        for hit in results.pages {
            items[hit.id] = Evidence(
                id: hit.id, title: hit.name, text: hit.isWeb ? hit.key : hit.moments[0].capture.app,
                date: hit.moments[0].capture.date, source: .page(hit))
        }
        let real = realItems(results.visits.map { item($0).id } + items.keys)
        for visit in results.visits where ![.video, .search, .chat].contains(visit.kind) {
            let opened = item(visit)
            let id = real[opened.id] ?? opened.id
            let name = results.names[id] ?? (opened.isInRow ? nil : opened.name) ?? opened.unnamed
            var item =
                items[id]
                ?? Evidence(
                    id: id, title: name, text: visit.placeName, date: visit.start, byTopic: results.byTopic[visit.id],
                    source: .place(visit.place))
            if results.byTopic[visit.id] == nil { item.byTopic = nil }
            item.seconds += visit.seconds
            item.date = max(item.date, visit.start)
            items[id] = item
        }
        let sorted = items.values.sorted { ($0.seconds, $0.date, $0.id) > ($1.seconds, $1.date, $1.id) }
        add("Web Pages", "globe", sorted.filter { !$0.id.hasPrefix("app ") })
        add("Apps and Documents", "macwindow", sorted.filter { $0.id.hasPrefix("app ") })
    }
    if only != .videos {
        add(
            "Web Searches", "magnifyingglass",
            results.searches.map {
                Evidence(
                    id: "search \($0.id)", title: $0.detail ?? "", text: $0.placeName, date: $0.start,
                    byTopic: results.byTopic[$0.id], source: .search($0.place))
            })
    }
    return groups
}

/// For a drawing of what is connected: "fair" in "affair" connects nothing.
func withWholeWords(_ groups: [AnswerGroup], _ topic: [String]) -> [AnswerGroup] {
    // Thai has no spaces between words.
    let words = topic.filter { $0.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber) } }
    func fits(_ item: Evidence) -> Bool {
        var text = item.title + "\n" + item.text
        if case .page(let hit) = item.source { text += "\n" + hit.moments.map(\.capture.text).joined(separator: "\n") }
        return words.contains {
            text.range(of: "(?<![\\p{L}\\p{N}])" + $0, options: [.regularExpression, .caseInsensitive]) != nil
        }
    }
    return words.count < topic.count || words.isEmpty
        ? groups
        : groups.compactMap { group in
            var group = group
            group.items.removeAll { $0.byTopic == nil && !fits($0) }
            group.seconds = group.items.reduce(0) { $0 + $1.seconds }
            return group.items.isEmpty ? nil : group
        }
}

/// Leaves out what only happens to have the words somewhere. What has them in its name stays without asking.
private func onlyRelated(_ groups: [AnswerGroup], _ question: Question, _ think: Think) async -> [AnswerGroup] {
    func near(_ item: Evidence) -> String? {
        guard case .page(let hit) = item.source else { return nil }
        return hit.moments.lazy.flatMap { $0.capture.text.split(separator: "\n") }.first { line in
            question.topic.contains { matches([$0], in: line.lowercased()) }
        }.map { String($0.prefix(120)) }
    }
    let unsure = groups.flatMap(\.items).filter { item in
        if case .message = item.source { return false }
        return item.byTopic == nil && !matches(question.topic, in: "\(item.title) \(item.text)".lowercased())
    }
    guard !unsure.isEmpty else { return groups }
    // Known limit: only the first 40 are looked at and the rest is left out. Ask in parts if a topic has more.
    let asked = Array(unsure.prefix(40))
    let lines = asked.enumerated().map {
        "\($0 + 1). “\($1.title.prefix(100))”, \($1.text)" + (near($1).map { ". It has: “\($0)”" } ?? "")
    }.joined(separator: "\n")
    guard
        let reply = await think(
            """
            You get a numbered list of pages and apps, and a question. Write only the numbers of those that are really about what the question asks for, separated by commas. \
            A page that only has the same word in a menu, an advert, a button or somebody's post is not about it. If none is, write NONE.
            """, [], "\(lines)\n\nQuestion: \(question.text)")
    else { return groups }
    let kept = Set(lineNumbers(reply, count: asked.count).map { asked[$0 - 1].id })
    let out = Set(unsure.map(\.id)).subtracting(kept)
    return groups.compactMap { group in
        var group = group
        group.items.removeAll { out.contains($0.id) }
        group.seconds = group.items.reduce(0) { $0 + $1.seconds }
        return group.items.isEmpty ? nil : group
    }
}

/// Words that say something, to notice that a chat and a page may be about the same.
private func strongWords(_ text: String) -> Set<String> {
    Set(
        text.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init).filter {
            $0.count >= 4 && !smallWords.contains($0)
        })
}

/// Two strong words in common, or everything that a page or search is called. The topic itself does not count: all of
/// them have it.
func findLinks(in groups: [AnswerGroup], topic: [String]) -> [EvidenceLink] {
    func words(_ item: Evidence) -> (all: Set<String>, isMessage: Bool) {
        let all = { if case .message = item.source { item.text } else { item.title } }()
        let isMessage = { if case .message = item.source { true } else { false } }()
        return (strongWords(all).filter { word in !topic.contains { word.contains($0) } }, isMessage)
    }
    let items = groups.enumerated().flatMap { index, group in
        group.items.prefix(12).map { (group: index, item: $0, words: words($0)) }
    }

    var links: [EvidenceLink] = []
    for (index, one) in items.enumerated() where !one.words.all.isEmpty {
        for other in items[(index + 1)...]
        where other.group != one.group && !(one.item.isPossible && other.item.isPossible) {
            let shared = one.words.all.intersection(other.words.all)
            guard !shared.isEmpty else { continue }
            if shared.count >= 2 || !one.words.isMessage && shared == one.words.all
                || !other.words.isMessage && shared == other.words.all
            {
                links.append(EvidenceLink(a: one.item.id, b: other.item.id))
            }
        }
    }
    return Array(links.prefix(12))
}

/// Questions that one look at a chat or page often answers wrongly: "did I get in", where a group says "u got in", who
/// of many, what a page and a chat say, how often, how much, and what is left to do.
func needsLookups(_ question: String) -> Bool {
    askedDeed(question) != nil || [.music, .videos].contains(asksForList(question))
        || [whoAsks, whatISaw, "\\bhow (often|much|many (times|days))\\b|\\bfirst\\b",
            "\\bwhy (was|did|were|am) i\\b|\\bi (need|have) to\\b|\\bhave ?n['’]?t i\\b|\\buntil when\\b"].contains {
            question.range(of: $0, options: [.regularExpression, .caseInsensitive]) != nil
        }
}

/// The quick way read something, names it, and doesn't say that it isn't there. What it wrongly takes for not sure is
/// only slower.
func isSure(_ answer: Answer) -> Bool {
    guard !answer.isUnread, !answer.written.isEmpty,
        answer.isFromPages || answer.written.contains(where: { !$0.messages.isEmpty })
    else { return false }
    // Without a name, a page about the same can be newer than the chat.
    if answer.people.isEmpty, !answer.isFromPages,
        answer.groups.contains(where: { $0.items.contains { if case .page = $0.source { true } else { false } } })
    {
        return false
    }
    let unsaid =
        "(n['’]?t|\\bnot|\\bnever|\\bcannot)( \\w+)? (says?|said|shown?|mention(ed)?|tell|told|know|known|clear|sure|specif(y|ied)|stated?|give|given|confirm(ed)?|explain(ed)?|saved|record(ed)?|includes?|contain|found|find|written|see|there)\\b"
        + "|\\bno \\w+ (was|were|is|has been) (given|set|named|mentioned|saved|said|shared)\\b|\\bthere (is|was|are|were)n['’]t\\b|(n['’]t|\\bnot) in (the|your|any) \\w+|\\b(nobody|no one) (has |ever )?(wrote|written|said|says|mentioned|told)\\b"
        + "|\\bnothing\\b|\\bno (\\w+ )?(messages?|mention|records?|information|info|details?|word|sign|evidence|indication|answer)\\b|\\b(unclear|unknown|unsure|uncertain)\\b|\\bonly (asked|mentioned|said|offered|told|wrote)\\b"
    return answer.headline.range(of: unsaid, options: [.regularExpression, .caseInsensitive]) == nil
}

/// Only the plain question. "Where does Nora's sister live" and "where does Nora want to live" ask for something else.
func isPlainFact(_ question: Question) -> Bool {
    let person = question.people[0]
    let plain: Set<String> = [
        "when", "whens", "where", "wheres", "what", "whats", "which", "day", "date", "is", "s", "does", "do", "was",
        "the", "of", "on", "in", "at", "a", "she", "he", "they", "her", "his", "their", "hers",
        "birthday", "bday", "b", "born", "live", "lives", "living", "work", "works", "working", "study", "studies",
        "studying", "school", "college", "university", "go", "to",
        "can", "could", "you", "u", "now", "currently", "again", "pls", "please", "bro", "hey", "yo", "and", "so",
        "tell", "me", "know",
    ]
    let names = Set(
        (person.accounts.flatMap(\.shownNames) + person.otherNames).flatMap {
            $0.lowercased().split { !$0.isLetter }.map(String.init)
        })
    return question.text.lowercased().replacingOccurrences(of: "’", with: "'").split(whereSeparator: {
        !$0.isLetter && !$0.isNumber
    }).map(String.init)
        .allSatisfy({
            plain.contains($0) || names.contains($0) || $0.hasSuffix("s") && names.contains(String($0.dropLast()))
                || question.spelling?.lowercased().contains($0) == true
        })
}

/// Birthday, home, work and school are found by fixed rules, or confirmed by you, so no model has to answer those.
func knownFact(_ question: Question, _ messages: [Asked], hiding hidden: Set<String>, now: Date) -> (
    text: String, source: Asked?
)? {
    let person = question.people[0]
    let asked = (question.text + " " + question.topic.joined(separator: " ")).lowercased()
    func kind(_ asked: String) -> Detail.Kind? {
        if has("\\bwhen(s|'s)?\\b|what day|what date", asked), has("birthday|b-?day|\\bborn\\b", asked) {
            return .birthday
        }
        if !has("\\bwhere(s|'s)?\\b", asked) || has("\\b(i|we|my|did)\\b", asked) { return nil }
        if has("\\b(live|lives|living)\\b", asked) { return .home }
        if has("\\b(work|works|working)\\b", asked) { return .work }
        return has("\\b(study|studies|studying|school|college|university)\\b", asked) ? .school : nil
    }
    // The topic can be from the question before: "where does she work" after "where does Nora live" is about work.
    guard let kind = kind(question.text.lowercased()) ?? kind(asked) else { return nil }
    let details = person.details(
        from: Dictionary(grouping: messages, by: \.account).mapValues { $0.map(\.message) }, hiding: hidden)
    guard let detail = details.first(where: { $0.kind == kind }) else { return nil }
    let source = messages.first { $0.message.text == detail.quote }
    guard kind != .birthday else {
        return detail.next(after: now).map {
            ("\(person.name)'s birthday is on \($0.formatted(.dateTime.day().month(.wide))).", source)
        }
    }
    return ("\(person.name) \(kind.rawValue.lowercased()) \(detail.text).", source)
}

/// "I only have 4 messages with Mina, all from 25 Dec."
private func howLittle(_ messages: [Asked], _ name: String, _ now: Date) -> String? {
    guard messages.count <= 12, let newest = messages.map(\.message.date).max(),
        let oldest = messages.map(\.message.date).min()
    else { return nil }
    let isOneDay = Calendar.current.isDate(newest, inSameDayAs: oldest)
    return "I only have \(plural(messages.count, "message", "messages")) with \(name) saved, "
        + (isOneDay
            ? "\(messages.count > 1 ? "all " : "")from \(dayAndMonth(newest, now: now))."
            : "from \(dayAndMonth(oldest, now: now)) to \(dayAndMonth(newest, now: now)).")
}

/// What you did, in a sentence made by fixed rules.
func told(_ groups: [AnswerGroup]) -> String? {
    func quoted(_ item: Evidence) -> String {
        "“\(item.title)”" + (item.seconds >= 60 ? " (\(spent(item.seconds)))" : "")
    }

    func items(_ group: String, _ count: Int) -> [Evidence] {
        Array(groups.first { $0.name == group }?.items.prefix(count) ?? [])
    }
    let opened =
        items("Videos", 2).map { ($0.seconds, "the video " + quoted($0)) }
        + items("Web Pages", 2).map { ($0.seconds, "the page " + quoted($0)) }
        + items("Apps and Documents", 2).map { ($0.seconds, "\(quoted($0)) in \($0.text)") }
    var parts: [String] = []
    if !opened.isEmpty { parts.append("You had " + list(opened.sorted { $0.0 > $1.0 }.prefix(3).map(\.1)) + " open.") }
    let searches = items("Web Searches", 3)
    if !searches.isEmpty { parts.append("You searched for " + list(searches.map { "“\($0.title)”" }) + ".") }
    return parts.isEmpty ? nil : parts.joined(separator: " ")
}

/// `earlier` are the answers of this conversation, oldest first.
func answer(
    _ question: Question, earlier: [Answer] = [], store: Store, memory: PeopleMemory, blocked: Set<String>,
    think model: @escaping Think = thinkOnThisMac,
    hasLookups: Bool = false, isStrong: Bool = false, now: Date = Date()
) async throws -> Answer {
    var answer = Answer(question: question.text, people: question.people, choices: question.choices, read: question)

    /// An AI read something. Without one, only words were compared, and that is no "your messages don't say".
    let isRead = Mutex(false)
    let think: Think = { rules, turns, text in
        let said = await model(rules, turns, text)
        if said != nil { isRead.withLock { $0 = true } }
        return said
    }
    let period = question.period
    let topic = question.topic.joined(separator: " ")
    let when = period.map { " " + $0.name } ?? ""
    // Qwen can read pages. A named person is asked about the chat, and "they" after an article are the ones in the
    // article.
    // "Luma" is not a misspelled "Uma" if that word was on the screen.
    let isWord =
        try isStrong
        && question.spelling.map { try !store.search($0, limit: 1, hiding: blocked.union(alwaysBlocked)).isEmpty }
            ?? false
    let isNamed = isStrong && !isWord && !readQuestion(question.text, people: memory.people, now: now).people.isEmpty
    let isOnPage =
        isStrong && !isNamed && question.only == nil && !isAboutActivity(question.text)
        && wantsToSee(question.text) == nil && !question.wantsTree
        && (isAboutPage(question.text) || isWord || earlier.last?.isFromPages == true
            || isAboutSummary(question.text) && question.people.isEmpty)
    func fromPages() async throws -> Answer? {
        var question = question
        if isWord, let word = question.spelling {
            (question.people, question.recent, question.topic, question.spelling) = (
                [], [], [word] + question.topic, nil
            )
        }
        return try await readPages(
            question, earlier: earlier, store: store, blocked: blocked.union(alwaysBlocked),
            from: period?.from ?? now - 366 * 86_400, to: period?.to ?? now + 60, now: now, think: think)
    }
    // "Show me the image" after an answer from a page is the picture of that page.
    let wanted = wantsToSee(question.text)
    let showsPage = has(
        "^\\W*(show|open|see|let me see|can i see)\\b.*\\b(page|article|site|website)\\b", question.text)
    if isStrong, !isNamed, showsPage || wanted?.isInChat == false,
        question.people.isEmpty || question.isGuess && earlier.last?.isFromPages == true,
        let seen = try await readPages(
            question, earlier: earlier, store: store, blocked: blocked.union(alwaysBlocked),
            from: period?.from ?? now - 366 * 86_400, to: period?.to ?? now + 60, now: now, wantsPicture: true,
            think: think)
    {
        return seen
    }
    if isOnPage, let read = try await fromPages() { return read }
    if !question.choices.isEmpty {
        answer.headline = "Who do you mean?"
        return answer
    }
    guard !question.people.isEmpty || !topic.isEmpty || period != nil || question.only != nil else {
        answer.headline = "What would you like to know? You can ask about a person, a topic or a day."
        answer.read = nil
        return answer
    }

    // Reading and decrypting everything takes a moment, so it is done off the main thread.
    let accounts = Dictionary(uniqueKeysWithValues: memory.accounts.map { ($0.id, $0) })
    let owners = Dictionary(memory.people.flatMap { person in person.accounts.map { ($0.id, person.name) } }) { a, _ in
        a
    }
    let hidden = blocked.union(alwaysBlocked)
    let from = period?.from ?? now - 366 * 86_400
    let to = period?.to ?? now + 60
    func messages(_ mayUse: (Int64) -> Bool) throws -> [Asked] {
        let all = try store.everyMessage(hiding: hidden).filter {
            mayUse($0.account) && accounts[$0.account] != nil
                && (period == nil || $0.message.date >= from && $0.message.date < to)
        }
        let members = memberNames(in: all.map(\.message), contacts: memory.people)
        return all.map {
            Asked(
                account: $0.account, message: $0.message,
                name: $0.message.sender.flatMap { members[$0] } ?? owners[$0.account] ?? accounts[$0.account]!.name)
        }
        .sorted { ($0.message.date, $0.message.id) > ($1.message.date, $1.message.id) }
    }

    func about(_ words: [String], _ all: Bool, _ message: Asked) -> Bool {
        let text = clean(message.message.text).lowercased()
        return all ? matches(words, in: text) : words.contains { matches([$0], in: text) }
    }

    if !question.people.isEmpty {
        let own = Set(question.people.flatMap { $0.accounts.map(\.id) })
        let name = list(question.people.map(\.name))
        let all = try messages(own.contains)
        answer.about = name
        guard !all.isEmpty else {
            answer.headline = "No messages with \(name) are saved\(when)."
            return answer
        }
        if wantsToSee(question.text) != nil {
            if let shown = try showPictures(
                question, from: all, last: earlier.last, showsClosest: !question.isGuess, accounts: accounts,
                store: store, hiding: hidden, now: now)
            {
                return shown
            }
            if !question.isGuess {
                answer.headline = "I found no photo, reel or link like that with \(name)\(when)."
                return answer
            }
        }

        var chosen = all
        // Of "when is she going to text me back" only "back" is left, and that says nothing about which messages are
        // meant.
        let telling = question.topic.filter { !plainWords.contains($0) }
        if !telling.isEmpty {
            chosen = all.filter { about(question.topic, true, $0) }
            if chosen.isEmpty { chosen = all.filter { about(telling, false, $0) } }
        }
        // "When is the call?" after a question about Mina can also be about something else.
        if question.isGuess, chosen.isEmpty {
            var other = question
            (other.people, other.isGuess) = ([], false)
            let result = try await answerWithoutPerson(
                other, store: store, memory: memory, blocked: blocked, think: think, isStrong: isStrong, now: now)
            if result.groups.contains(where: { $0.name.hasPrefix("Chat with ") }) { return result }
        }
        if let spelling = question.spelling { answer.notes.append("I read “\(spelling)” as \(name).") }
        let past = earlier.reversed().prefix { $0.read?.people.map(\.id) == question.people.map(\.id) }.reversed().map {
            (question: $0.question, answer: $0.written)
        }
        let isOpen = !question.isDirect && question.topic.isEmpty && !question.wantsAll
        if question.isDirect, question.people.count == 1, isPlainFact(question),
            let known = knownFact(question, all, hiding: hidden, now: now)
        {
            answer.headline = known.text
            answer.written = [Written(text: known.text, messages: known.source.map { [$0.message.id] } ?? [])]
            answer.picked = known.source.map { [messageEvidence($0)] } ?? []
            answer.isByRules = true
            return answer
        }
        // The newest ones, whatever they say, because they tell how it is now: "gimme 15" answers "when will she
        // reply". Then the messages with the same words and the ones around them, until as many are chosen as `write`
        // reads.
        let same = Set(chosen.prefix(15).map(\.message.id))
        let places = all.indices.filter { same.contains(all[$0].message.id) }
        var wanted = Set(all.indices.prefix(isStrong ? 30 : 12))
        for place in places where wanted.count < (isStrong ? 75 : 35) {
            wanted.formUnion(max(0, place - 3)...min(all.count - 1, place + 2))
        }
        let near =
            chosen.count == all.count || chosen.isEmpty || isStrong && all.count <= 80
            ? all : wanted.sorted().map { all[$0] }
        var asked = question.text.trimmingCharacters(in: .whitespacesAndNewlines)
        var pool = near
        if question.isFollowUp, isOpen, !past.isEmpty {
            // "Tell me what happened": what was not told yet, or the same from the start if that was all.
            let told = Set(past.flatMap { $0.answer.flatMap(\.messages) })
            let left = near.filter { !told.contains($0.message.id) }
            if left.count >= 6 { (asked, pool) = ("What else happened?", left) }
        }

        var said = await write(
            asked, from: pool, earlier: pool.count == near.count ? past : [], now: now, isStrong: isStrong, think: think
        )
        func isUnsaid(_ said: (sentences: [Written], isKnown: Bool)) -> Bool {
            !said.isKnown
                || said.sentences.contains {
                    $0.text.contains("messages don't say") || $0.text.contains("messages don’t say")
                }
        }
        if isUnsaid(said), near.count < all.count, !hasLookups {
            let more = await write(asked, from: all, earlier: past, now: now, isStrong: isStrong, think: think)
            if !isUnsaid(more) || said.sentences.isEmpty { said = more }
        }
        // "What's the curry recipe?" after a question about Mina is about a page.
        if isStrong, question.isGuess, isUnsaid(said), !question.topic.isEmpty {
            var other = question
            (other.people, other.recent, other.isGuess) = ([], [], false)
            if let read = try await readPages(
                other, earlier: earlier, store: store, blocked: hidden, from: from, to: to, now: now, think: think)
            {
                return read
            }
        }
        // In a short chat a link or photo is news too, and the model often leaves it out.
        if isOpen, !said.sentences.isEmpty, all.count <= 12 {
            let told = Set(said.sentences.flatMap(\.messages))
            let missing = all.reversed().filter { inWords($0.message.text).isShare && !told.contains($0.message.id) }
                .prefix(2)
            said.sentences =
                missing.map { Written(text: whatWasSent($0, $0.name), messages: [$0.message.id]) } + said.sentences
        }
        let byID = Dictionary(all.map { ($0.message.id, $0) }) { a, _ in a }
        if !said.sentences.isEmpty {
            answer.written = said.sentences
            answer.headline =
                (said.isKnown || isOpen ? "" : "I'm not sure. The closest I found: ")
                + said.sentences.map(\.text).joined(separator: " ")
            answer.picked = Set(said.sentences.flatMap(\.messages)).compactMap { byID[$0] }.sorted {
                ($0.message.date, $0.message.id) < ($1.message.date, $1.message.id)
            }.map(messageEvidence)
            if isOpen, question.isFollowUp, !past.isEmpty, pool.count == all.count, all.count <= 12 {
                answer.picked = all.reversed().map(messageEvidence)
                answer.notes.append("That is everything I have with \(name). Here it is in order.")
            }
        } else if question.isDirect || chosen.isEmpty {
            answer.picked = await pick(question.text, from: near, think)
            answer.headline =
                answer.picked.first.map {
                    "\($0.title.hasPrefix("You to ") ? "You wrote to \(name)" : "\($0.title) wrote"): “\($0.text)”"
                }
                ?? "Your saved messages with \(name)\(when) don't say."
        }
        if said.sentences.isEmpty, answer.picked.isEmpty, question.isDirect || chosen.isEmpty, !isRead.withLock({ $0 })
        {
            func shared(_ one: Asked) -> Int { question.topic.count { about([$0], true, one) } }
            let closest = (chosen.isEmpty ? all : chosen).enumerated().sorted {
                (shared($1.element), $0.offset) < (shared($0.element), $1.offset)
            }.prefix(3)
            answer.picked = closest.sorted { $0.offset > $1.offset }.map { messageEvidence($0.element) }
            answer.isUnread = true
            answer.headline = "I couldn't work that out. No AI on this Mac answered."
            answer.notes.append(
                question.topic.isEmpty || chosen.isEmpty
                    ? "These are the newest messages with \(name)\(when)."
                    : "These messages with \(name)\(when) share the most words with your question.")
        }
        if isOpen, let person = question.people.first, question.people.count == 1 {
            let next = person.details(
                from: Dictionary(grouping: all, by: \.account).mapValues { $0.map(\.message) }, hiding: hidden
            ).upcoming(now: now).prefix(3)
            answer.notes += next.map { detail in
                let day =
                    dayAndMonth(detail.next(after: now)!, now: now)
                    + (detail.hasTime
                        ? " at " + detail.next(after: now)!.formatted(date: .omitted, time: .shortened) : "")
                return "\(detail.isYours ? "" : "Possibly coming up: ")\(detail.kind.rawValue.lowercased()), \(day)"
                    + (detail.text.isEmpty ? "." : ": “\(detail.text)”")
            }
        }
        if let little = howLittle(all, name, now) {
            answer.notes.append(little)
        } else if all.count > (isStrong ? 80 : 40), question.period == nil, question.topic.isEmpty {
            answer.notes.append(
                "I read the newest \(isStrong ? 80 : 40) of \(all.count) messages. A day or a topic in the question helps."
            )
        }
        // Asked for everything, or there is no answer in words: then all messages, by subject.
        guard question.wantsAll && !question.isDirect || answer.headline.isEmpty else { return answer }
        guard !chosen.isEmpty else {
            if answer.headline.isEmpty { answer.headline = "Your saved messages with \(name)\(when) don't say." }
            return answer
        }
        let newest = chosen[0].message.date
        let oldest = chosen.last!.message.date
        let days =
            Calendar.current.isDate(newest, inSameDayAs: oldest)
            ? "on \(dayAndMonth(newest, now: now))"
            : "from \(dayAndMonth(oldest, now: now)) to \(dayAndMonth(newest, now: now))"
        let count =
            "\(plural(chosen.count, "message", "messages")) with \(name)\(question.topic.isEmpty ? "" : " about \(topic)"), \(days)."
        if answer.headline.isEmpty {
            answer.headline = count
        } else if chosen.count > 12 {
            answer.notes.insert(count, at: 0)
        }
        answer.groups = await sort(chosen, think)
        answer.isSorted = !answer.groups.isEmpty
        if answer.isSorted {
            answer.notes.append(
                "About \(list(answer.groups.map(\.name).filter { $0 != "Other Messages" }.map { $0.lowercased() })).")
            let shown = answer.groups.reduce(0) { $0 + $1.items.count }
            if shown < chosen.count {
                answer.notes.append(
                    "These are the newest \(shown). The other \(chosen.count - shown) are in the full chat.")
            }
            // Pages that share words with a subject. Only the words are alike, so they are marked.
            let visits = try store.memories(from: from, to: to) { !hidden.contains($0.app) }.visits.filter {
                $0.kind != .chat && $0.title != nil
            }
            for index in answer.groups.indices {
                let words = strongWords(answer.groups[index].name)
                var seen: Set<String> = []
                let alike = visits.filter {
                    strongWords($0.title!).intersection(words).count >= min(2, max(words.count, 1))
                        && seen.insert($0.place + $0.title!).inserted
                }
                answer.groups[index].items += alike.prefix(3).map {
                    Evidence(
                        id: "\(answer.groups[index].name) visit \($0.id)", title: $0.title!, text: $0.placeName,
                        date: $0.start, seconds: $0.seconds, isPossible: true, source: .place($0.place))
                }
            }
            answer.links = findLinks(in: answer.groups, topic: question.topic)
        } else {
            let calendar = Calendar.current
            answer.groups = Dictionary(grouping: chosen) { calendar.startOfDay(for: $0.message.date) }.sorted {
                $0.key > $1.key
            }.prefix(10).map { day, messages in
                AnswerGroup(
                    name: dayAndMonth(day, now: now), symbol: "calendar",
                    items: messages.reversed().map(messageEvidence))
            }
        }
        return answer
    }

    if wantsToSee(question.text)?.isInChat == true,
        let shown = try showPictures(
            question, from: messages { _ in true }, last: earlier.last, accounts: accounts, store: store,
            hiding: hidden, now: now)
    {
        return shown
    }

    // "Who is …" about something that no message has.
    if isStrong, !isOnPage, !topic.isEmpty, question.only == nil, !isAboutActivity(question.text),
        wantsToSee(question.text) == nil,
        try !messages({ _ in true }).contains(where: { about(question.topic, true, $0) }),
        let read = try await fromPages()
    {
        return read
    }

    // A topic, a day, or both.
    var topics = topic
    var results = try SearchResults.find(topics, store: store, blocked: blocked, from: from, to: to)
    var said =
        question.only == nil
        ? try messages { _ in true }.filter { question.topic.isEmpty || about(question.topic, true, $0) } : []
    if question.topic.count > 1, results.isEmpty, said.isEmpty {
        topics = question.topic.joined(separator: ",")
        results = try SearchResults.find(topics, store: store, blocked: blocked, from: from, to: to)
        said = question.only == nil ? try messages { _ in true }.filter { about(question.topic, false, $0) } : []
        if !results.isEmpty || !said.isEmpty {
            answer.notes.append("Nothing has all of these words, so this shows what has any of them.")
            answer.isUnread = true  // one shared word is no answer
        }
    }
    answer.about =
        topic.isEmpty
        ? (period?.name.replacingOccurrences(of: "^(on|in) ", with: "", options: .regularExpression) ?? "Everything")
        : topic
    answer.about = answer.about.prefix(1).uppercased() + answer.about.dropFirst()
    answer.groups = activity(results, question.only)
    var people: [String] = []
    for one in said where !people.contains(one.name) { people.append(one.name) }
    answer.groups += people.map { name in
        AnswerGroup(
            name: "Chat with \(name)", symbol: "bubble.left",
            items: said.filter { $0.name == name }.reversed().map(messageEvidence))
    }
    // The word "image" is on many pages that are not about images.
    if question.wantsTree, !topic.isEmpty { answer.groups = withWholeWords(answer.groups, question.topic) }
    if isStrong, !topic.isEmpty { answer.groups = await onlyRelated(answer.groups, question, think) }
    if !topic.isEmpty { answer.links = findLinks(in: answer.groups, topic: question.topic) }
    var inWriting = ""
    if !said.isEmpty {
        if topic.isEmpty {
            // A day or a week: the people you wrote with most, each in a sentence or two.
            var parts: [String] = []
            for name in people.sorted(by: { a, b in
                said.filter { $0.name == a }.count > said.filter { $0.name == b }.count
            }).prefix(3) {
                let told = await write(
                    "What happened with \(name)?",
                    from: said.filter { $0.name == name && !inWords($0.message.text).isShare }, now: now,
                    isStrong: isStrong, think: think
                ).sentences.prefix(2)
                answer.written += told
                if !told.isEmpty { parts.append(told.map(\.text).joined(separator: " ")) }
            }
            inWriting = parts.joined(separator: "\n")
        } else {
            // With the messages around them, because an answer often does not repeat the word.
            let everything = try messages { _ in true }
            let found = Set(said.prefix(12).map(\.message.id))
            let around = Dictionary(grouping: everything, by: \.account).values.flatMap { chat in
                Set(
                    chat.indices.filter { found.contains(chat[$0].message.id) }.flatMap {
                        max(0, $0 - 2)...min(chat.count - 1, $0 + 1)
                    }
                ).map { chat[$0] }
            }
            // "Is the match still on": the newest messages of those chats can say it in other words.
            let ids = Set(around.map(\.message.id))
            let newest = said.reduce(into: [Int64]()) { if !$0.contains($1.account) { $0.append($1.account) } }.prefix(
                isStrong ? 3 : 0
            )
            .flatMap { chat in everything.lazy.filter { $0.account == chat }.prefix(10) }.filter {
                !ids.contains($0.message.id)
            }
            answer.written = await write(
                question.isDirect ? question.text : "What was said about \(topic)?", from: around + newest, now: now,
                isStrong: isStrong, think: think
            ).sentences
            inWriting = answer.written.map(\.text).joined(separator: " ")
            if question.isDirect, answer.written.isEmpty {
                answer.picked = await pick(question.text, from: said, think)
            }
        }
        let used = Set(answer.written.flatMap(\.messages))
        if question.isDirect, !used.isEmpty {
            answer.picked = try messages { _ in true }.filter { used.contains($0.message.id) }.reversed().map(
                messageEvidence)
        }
    }

    let subject = topic.isEmpty ? "" : " on \(topic)"
    let counted = answer.groups.reduce(0) { $0 + $1.seconds }
    let seconds = question.only == nil ? results.seconds : counted
    var parts =
        question.isDirect && !inWriting.isEmpty
        ? [inWriting]
        : answer.picked.first.map {
            [
                "\($0.title) wrote: “\($0.text)”".replacingOccurrences(
                    of: "^You to (.+?) wrote", with: "You wrote to $1", options: .regularExpression)
            ]
        } ?? []
    if seconds >= 60 {
        parts.append(
            "You spent \(spent(seconds))\(subject)\(when)\(question.only == .videos ? " with videos open" : "").")
    }
    let isAboutTime = seconds >= 60 && has("\\bhow (long|much time)\\b", question.text)
    if !isAboutTime, let told = told(answer.groups) { parts.append(told) }
    if isAboutTime {
    } else if !question.isDirect, !inWriting.isEmpty {
        parts.append(inWriting)
    } else if !people.isEmpty, answer.picked.isEmpty {
        parts.append(
            "\(topic.isEmpty ? (said.count == 1 ? "There is" : "There are") : "It came up in") \(plural(said.count, "message", "messages")) with \(list(people))\(seconds < 60 ? when : "")."
        )
    }
    if parts.isEmpty, !answer.groups.isEmpty {
        parts.append("Here is what I found\(topic.isEmpty ? "" : " about \(topic)")\(when).")
    }
    if answer.groups.isEmpty {
        parts.append("I found nothing saved\(topic.isEmpty ? "" : " about “\(topic)”")\(when).")
        answer.notes = ["Only what was on this Mac's screen while recording was on is saved."]
        answer.isUnread = true
    } else if answer.groups.contains(where: { $0.items.contains { $0.byTopic?.isChosen == false } }) {
        answer.notes.append("Some of this was sorted into the topic by AI, which can be wrong.")
    }
    if results.visits.contains(where: { item($0).isFeed }) { answer.details.append(feedNote) }
    if !answer.groups.isEmpty, seconds >= 60 {
        answer.details.append("Time is how long it was in front. It can't tell if you really watched or read it.")
    }
    answer.headline = parts.joined(separator: topic.isEmpty ? "\n" : " ")
    return answer
}

/// Inside `answer` that name is the answer itself.
private func answerWithoutPerson(
    _ question: Question, store: Store, memory: PeopleMemory, blocked: Set<String>, think: @escaping Think,
    isStrong: Bool, now: Date
) async throws -> Answer {
    try await answer(
        question, store: store, memory: memory, blocked: blocked, think: think, isStrong: isStrong, now: now)
}
