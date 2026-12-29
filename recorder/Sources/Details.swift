// Details.swift: what matters about a person, found in their messages: birthday, where they live, deadlines, calls and
// plans.
//
// It works with fixed rules, in English. Everything found is only "Possibly" until you confirm it, and shows the
// message it came from. Like mentions, it is worked out again each time. Only what you confirm, change or write is
// stored.
// When a rule is not sure, it finds nothing.

import Foundation
import FoundationModels

struct Detail: Codable, Identifiable, Equatable {
    enum Kind: String, Codable, CaseIterable {
        case birthday = "Birthday"
        case home = "Lives in"
        case work = "Works at"
        case school = "Studies at"
        case note = "Note"
        case deadline = "Deadline"
        case call = "Call"
        case plan = "Plan"
        var hasDate: Bool { [.deadline, .call, .plan].contains(self) }

        /// A person has one of these, so the newest message counts, and what you confirmed wins.
        var isSingle: Bool { [.birthday, .home, .work, .school].contains(self) }
    }

    struct Birthday: Codable, Equatable {
        var day: Int, month: Int
        var year: Int?
    }

    var id = UUID().uuidString
    var kind: Kind
    var text = ""
    var date: Date?
    var hasTime = false
    var birthday: Birthday?
    var isYours = false  // you confirmed or wrote it
    // Where it came from. Nil if you wrote it.
    var quote: String?
    var saidByYou: Bool?
    var said: Date?
    var seen: Date?  // the saved moment it was first seen in
    var app: String?
}

private let western = Calendar(identifier: .gregorian)

extension Detail {
    /// The next birthday counts too. Something without a time lasts until the end of its day.
    func next(after now: Date) -> Date? {
        if let birthday {
            let today = western.startOfDay(for: now)
            // Born on 29 February: in other years this gives 1 March.
            return western.nextDate(
                after: today - 1, matching: DateComponents(month: birthday.month, day: birthday.day, hour: 0),
                matchingPolicy: .nextTime)
        }
        guard kind.hasDate, let date else { return nil }
        return hasTime ? (date > now - 3600 ? date : nil) : (date >= western.startOfDay(for: now) ? date : nil)
    }
}

extension [Detail] {
    /// Soonest first. Birthdays only in the last month before them.
    func upcoming(now: Date = Date()) -> [Detail] {
        compactMap { detail in detail.next(after: now).map { (detail, $0) } }
            .filter { $0.0.birthday == nil || $0.1 < now + 31 * 86_400 }
            .sorted { ($0.1, $0.0.id) < ($1.1, $1.0.id) }.map(\.0)
    }
}

// MARK: - Finding a day and a time

private func regex(_ pattern: String) -> NSRegularExpression {
    try! NSRegularExpression(pattern: pattern, options: .caseInsensitive)
}

private extension NSRegularExpression {
    func groups(in text: String) -> [String?]? {
        firstMatch(in: text, range: NSRange(text.startIndex..., in: text)).map { match in
            (0..<match.numberOfRanges).map { Range(match.range(at: $0), in: text).map { String(text[$0]) } }
        }
    }

    func fits(_ text: String) -> Bool { firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil }
}

private let monthNames = ["jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec"]
private let dayNames = ["sun", "mon", "tue", "wed", "thu", "fri", "sat"]
private let monthPattern =
    "(jan(?:uary)?|feb(?:ruary)?|mar(?:ch)?|apr(?:il)?|may|june?|july?|aug(?:ust)?|sept?(?:ember)?|oct(?:ober)?|nov(?:ember)?|dec(?:ember)?)\\b"
private let dayFirst = regex("(?<![\\d:.])(\\d{1,2})(?:st|nd|rd|th)?(?: of)? \(monthPattern)\\.?(?:,? (\\d{4}))?")
private let monthFirst = regex("\\b\(monthPattern)\\.? (\\d{1,2})(?:st|nd|rd|th)?(?![\\d:])(?:,? (\\d{4}))?")
private let isoDay = regex("\\b(\\d{4})-(\\d\\d)-(\\d\\d)\\b")
private let nearDay = regex("\\b(day after tomorrow|today|tonight|tomorrow|tmrw?|tmw)\\b")
// "sun" and "sat" are ordinary words, so the short ones need "on" or "by" before them.
private let weekday = regex(
    "\\b(?:(next) )?(sunday|monday|tuesday|wednesday|thursday|friday|saturday)\\b|\\b(?:on|by|this|(next)) (sun|mon|tues?|wed|thu(?:rs?)?|fri|sat)\\b"
)
private let inDays = regex("\\bin (\\d{1,2}|an?|two|three|four|five|six) (day|week)s?\\b")
private let halfDay = regex("\\b(\\d{1,2})(?:[:.](\\d\\d))? ?([ap])\\.?m\\b")
private let clock24 = regex("\\b(1[3-9]|2[0-3])[:.](\\d\\d)\\b")
private let atHour = regex("\\b(?:at|by) (\\d{1,2})(?:[:.](\\d\\d))?\\b(?! ?%)")

struct When: Equatable { var date: Date, hasTime: Bool, day: Int, month: Int, year: Int? }

/// Finds one day in a message. `said` is when it was sent. If that is not known, only a full date such as "12 January"
/// counts.
func findWhen(in text: String, said: Date?, seen: Date) -> When? {
    let base = western.startOfDay(for: said ?? seen)
    func make(_ day: Int?, _ month: Int?, _ year: Int?) -> (Date, Int?)? {
        guard let day, let month, (1...12).contains(month), (1...31).contains(day) else { return nil }
        // Years in the Thai calendar are 543 higher.
        let year = year.map { $0 > 2400 ? $0 - 543 : $0 }
        let first = year ?? western.component(.year, from: base)
        for year in first...(year == nil ? first + 1 : first) {
            let parts = DateComponents(year: year, month: month, day: day)
            guard let date = western.date(from: parts), western.component(.day, from: date) == day else { continue }
            if date >= base { return (date, nil) }
        }
        return year.flatMap { western.date(from: DateComponents(year: $0, month: month, day: day)) }.map { ($0, year) }
    }

    func month(_ name: String?) -> Int? {
        name.flatMap { name in monthNames.firstIndex { name.lowercased().hasPrefix($0) } }.map { $0 + 1 }
    }

    func number(_ text: String?) -> Int? { text.map { wholeNumber($0) } }
    func later(_ days: Int) -> Date { western.date(byAdding: .day, value: days, to: base)! }

    var day: Date?
    var year: Int?
    var isEvening = false
    if let found = dayFirst.groups(in: text) {
        (day, year) = make(number(found[1]), month(found[2]), number(found[3])) ?? (nil, nil)
        year = number(found[3])
    } else if let found = monthFirst.groups(in: text) {
        (day, year) = make(number(found[2]), month(found[1]), number(found[3])) ?? (nil, nil)
        year = number(found[3])
    } else if let found = isoDay.groups(in: text) {
        day = make(number(found[3]), number(found[2]), number(found[1]))?.0
        year = number(found[1])
    } else if said != nil {
        if let word = nearDay.groups(in: text)?[1]?.lowercased() {
            day = later(["today": 0, "tonight": 0, "day after tomorrow": 2][word] ?? 1)
            isEvening = word == "tonight"
        } else if let found = weekday.groups(in: text),
            let index = dayNames.firstIndex(of: String((found[2] ?? found[4]!).lowercased().prefix(3)))
        {
            let today = western.component(.weekday, from: base) - 1
            // "Sunday", said on a Sunday, can be today or in a week.
            guard index != today else { return nil }
            var days = (index - today + 7) % 7
            // "Next Friday", said on a Wednesday, is the one in next week. Weeks start on Monday.
            if found[1] != nil || found[3] != nil, (today + 6) % 7 + days < 7 { days += 7 }
            day = later(days)
        } else if let found = inDays.groups(in: text) {
            let words = ["a": 1, "an": 1, "two": 2, "three": 3, "four": 4, "five": 5, "six": 6]
            day = later(
                (words[found[1]!.lowercased()] ?? number(found[1]) ?? 0) * (found[2]!.lowercased() == "week" ? 7 : 1))
        }
    }

    var hour: Int?
    var minute = 0
    if let found = halfDay.groups(in: text), let value = number(found[1]), (1...12).contains(value) {
        (hour, minute) = (value % 12 + (found[3]!.lowercased() == "p" ? 12 : 0), number(found[2]) ?? 0)
    } else if let found = clock24.groups(in: text) {
        (hour, minute) = (number(found[1]), number(found[2])!)
    } else if text.range(of: "\\bnoon\\b", options: [.regularExpression, .caseInsensitive]) != nil {
        hour = 12
    } else if isEvening, let found = atHour.groups(in: text), let value = number(found[1]), (5...11).contains(value) {
        // Otherwise "at 7" can be morning or evening, so the time stays open
        (hour, minute) = (value + 12, number(found[2]) ?? 0)
    }
    if minute > 59 { (hour, minute) = (nil, 0) }
    // "Call me at 7pm" is about the day it was sent.
    if day == nil, let hour, let said,
        let time = western.date(bySettingHour: hour, minute: minute, second: 0, of: base), time > said
    {
        day = base
    }
    guard let day else { return nil }
    let parts = western.dateComponents([.day, .month], from: day)
    let date = hour.flatMap { western.date(bySettingHour: $0, minute: minute, second: 0, of: day) }
    return When(
        date: date ?? day, hasTime: date != nil, day: parts.day!, month: parts.month!,
        year: year.map { $0 > 2400 ? $0 - 543 : $0 })
}

// MARK: - Finding details

private let theirBirthday = regex(
    "\\b(my (birthday|b-?day)\\b(?! (party|present|gift|dinner|lunch|trip|wish|month|week))|i was born on)")
private let yourBirthday = regex(
    "\\byour (birthday|b-?day)\\b(?! (party|present|gift|dinner|lunch|trip|wish|month|week))")
private let wish = regex("^\\W*(happy|hbd) ?(birthday|b-?day)?\\b")
private let otherWish = regex("belated|advance|early|late|\\bto (me|your|my|the|him|her|them)\\b|yesterday|tomorrow")
private let deadline = regex(
    "\\b(due|deadline|submit|submission|hand (it )?in|turn (it )?in|(finish|done|finished|ready) by)\\b")
private let call = regex("\\b(call|ring|phone|facetime|video ?call|zoom)\\b")
private let plan = regex(
    "\\b(meet|meeting|see you|dinner|lunch|breakfast|brunch|party|hang ?out|come over|appointment|exam|interview|flight|presentation|practice|trip|concert|movie|match|tournament|wedding)\\b"
)
private let notPlanned = regex(
    "\\b(can'?t|cannot|won'?t|don'?t|didn'?t|doesn'?t|isn'?t|not|never|cancel\\w*|postpone\\w*|was|were|had|if|yesterday|last)\\b"
)
private let notTrue = regex("\\b(if|wish|want|would|used to|when|maybe|not|never|don'?t|lol|jk)\\b")
private let nameEnd =
    "(?=$|[,.!?;:)(\\n]| (?:btw|now|and|with|since|for|because|but|so|last|next|this|in|near|at|as|again|today|then|lol|haha|too|rn|tho|though|on|from|right|soon|until|while|these|part|full)\\b)"
private let namePattern =
    "(?!(?:the|my|your|his|her|their|our|this|that|here|there|it|home|night|noon|least|all|once|some|bed|work|school|nights|weekends)\\b)(\\p{L}[\\p{L}\\p{N} '&-]{1,40}?)"
    + nameEnd
private let facts: [(Detail.Kind, NSRegularExpression)] = [
    (.home, regex("\\bi(?:'m| am)? (?:live in|living in|(?:just )?moved to) " + namePattern)),
    (.work, regex("\\bi(?:'m| am)? (?:work|working) (?:at|for) " + namePattern)),
    (.school, regex("\\bi(?:'m| am)? (?:study|studying) at " + namePattern)),
]
private let filler = regex(
    "^(?:(?:ok(?:ay)?|btw|hey|so|and|also|yo|bro|oh|ah|hi|well|pls|please|but|yes|yeah|no)[, ]+)+")

/// Most messages say nothing of this kind, so this quick look comes first.
private let worthReading = regex(
    "birthday|b-?day|hbd|born|due|deadline|submi|\\bin\\b|\\bby\\b|\\bat\\b|\\bfor\\b|\\bto\\b|call|ring|phone|facetime|zoom|meet|see you|dinner|lunch|br(eakfast|unch)|party|hang|come over|appointment|exam|interview|flight|presentation|practice|trip|concert|movie|match|tournament|wedding"
)

/// `messages` are those of one account. In a group, only what this person wrote is about them.
func findDetails(in messages: [ChatMessage]) -> [Detail] {
    var found: [Detail] = []
    var seen: Set<String> = []
    for message in messages.sorted(by: { ($0.date, $0.id) > ($1.date, $1.id) }) where worthReading.fits(message.text) {
        let plain = message.text.replacingOccurrences(of: "’", with: "'")
        let sentences = plain.replacingOccurrences(of: "([.!?])\\s+", with: "$1\n", options: .regularExpression).split(
            separator: "\n"
        ).map(String.init)
        func add(_ kind: Detail.Kind, _ text: String = "", when: When? = nil) {
            var detail = Detail(
                kind: kind, text: text, quote: message.text, saidByYou: message.isMine, said: message.sent,
                seen: message.seen, app: message.app)
            var same = kind.rawValue
            if kind == .birthday, let when {
                detail.birthday = .init(
                    day: when.day, month: when.month,
                    year: when.year.flatMap { $0 < western.component(.year, from: message.date) ? $0 : nil })
            } else if let when {
                (detail.date, detail.hasTime) = (when.date, when.hasTime)
                same += " \(when.year ?? 0) \(when.month) \(when.day)" + (kind == .plan ? text : "")
            }
            // The newest message comes first, so an older one about the same thing is left out.
            guard seen.insert(same).inserted else { return }
            // The day belongs to it: "call me on Sunday" can be said every week, and each is another call.
            detail.id = "\(message.key ?? String(message.id)) \(same)"
            found.append(detail)
        }
        for sentence in sentences {
            let when = findWhen(in: sentence, said: message.sent, seen: message.seen)
            if message.isMine ? yourBirthday.fits(sentence) && message.chat == nil : theirBirthday.fits(sentence) {
                if let when, !notTrue.fits(sentence) { add(.birthday, when: when) }
                continue
            }
            if message.isMine, message.chat == nil, let sent = message.sent, let words = wish.groups(in: sentence),
                words[2] != nil || words[1]?.lowercased() == "hbd", !otherWish.fits(sentence)
            {
                let day = western.dateComponents([.day, .month], from: sent)
                add(.birthday, when: When(date: sent, hasTime: false, day: day.day!, month: day.month!, year: nil))
                continue
            }
            if let when,
                !notPlanned.fits(
                    sentence.replacingOccurrences(
                        of: "don't forget|why not", with: "", options: [.regularExpression, .caseInsensitive]))
            {
                var words = filler.stringByReplacingMatches(
                    in: sentence, range: NSRange(sentence.startIndex..., in: sentence), withTemplate: ""
                )
                .trimmingCharacters(in: .whitespaces)
                if words.count > 90 { words = words.prefix(88) + "…" }
                words = words.prefix(1).uppercased() + words.dropFirst()
                if deadline.fits(sentence) {
                    add(.deadline, words, when: when)
                } else if call.fits(sentence) {
                    add(.call, words, when: when)
                } else if plan.fits(sentence) {
                    add(.plan, words, when: when)
                }
            }
            guard !message.isMine, !notTrue.fits(sentence), !sentence.hasSuffix("?") else { continue }
            for (kind, pattern) in facts {
                guard let name = pattern.groups(in: sentence)?[1]?.trimmingCharacters(in: .whitespaces), name.count > 1
                else { continue }
                let isPlain = name == name.lowercased()
                add(
                    kind,
                    isPlain
                        ? name.split(separator: " ").map {
                            ["a", "an", "of", "and"].contains($0)
                                ? String($0) : $0.prefix(1).uppercased() + $0.dropFirst()
                        }.joined(separator: " ") : name)
            }
        }
    }
    return found
}

extension Person {
    /// What you confirmed or wrote, and then what was found. `messages` holds those of each account.
    func details(from messages: [Int64: [ChatMessage]], hiding blocked: Set<String> = []) -> [Detail] {
        let yours = accounts.flatMap { $0.details ?? [] }.filter { !blocked.contains($0.app ?? "") }
        let removed = accounts.reduce(into: Set<String>()) { $0.formUnion($1.removedDetails ?? []) }
        let ids = Set(yours.map(\.id))
        let singles = Set(yours.map(\.kind).filter(\.isSingle))
        var kinds: Set<Detail.Kind> = []
        let found = accounts.flatMap { findDetails(in: (messages[$0.id] ?? []).filter { $0.sender == nil }) }.filter {
            !removed.contains($0.id) && !ids.contains($0.id)
        }
        .sorted { ($0.said ?? $0.seen!) > ($1.said ?? $1.seen!) }
        .filter { detail in
            if detail.kind.isSingle { return !singles.contains(detail.kind) && kinds.insert(detail.kind).inserted }
            return !yours.contains {
                $0.kind == detail.kind && $0.date != nil && detail.date != nil
                    && western.isDate($0.date!, inSameDayAs: detail.date!)
            }
        }
        return yours + found
    }
}

extension [Account] {
    /// Keeps a detail that you confirmed, changed or wrote. It replaces the one with the same number.
    mutating func keep(_ detail: Detail, on ids: [Int64]) {
        var detail = detail
        detail.isYours = true
        let old = firstIndex { ids.contains($0.id) && ($0.details ?? []).contains { $0.id == detail.id } }
        guard
            let index = old ?? firstIndex(where: {
                ids.contains($0.id) && ($0.apps.contains(detail.app ?? "") || detail.app == nil)
            })
                ?? firstIndex(where: { ids.contains($0.id) })
        else { return }
        self[index].details = (self[index].details ?? []).filter { $0.id != detail.id } + [detail]
    }

    /// Removes a detail. One that was found in a message is remembered by its number, or it would come back.
    mutating func remove(_ detail: Detail, from ids: [Int64]) {
        for index in indices where ids.contains(self[index].id) {
            self[index].details?.removeAll { $0.id == detail.id }
            if detail.quote != nil {
                self[index].removedDetails = (self[index].removedDetails ?? []).union([detail.id])
            }
        }
    }

    mutating func bringBackDetails(of ids: [Int64]) {
        for index in indices where ids.contains(self[index].id) { self[index].removedDetails = nil }
    }
}

// MARK: - What you talk about

/// Apple's own language model, which runs on this Mac. It only names subjects. In a test with made-up chats it did that
/// well, but it missed birthdays and mixed up who said what, so it is not used for facts.
@MainActor
enum Subjects {
    private static var known: [String: [String]] = [:]  // in memory only

    static func canRead(_ messages: [ChatMessage]) -> Bool {
        messages.count >= 6 && SystemLanguageModel.default.isAvailable
    }

    static func of(_ messages: [ChatMessage]) async -> [String] {
        guard canRead(messages), let newest = messages.map(\.date).max() else { return [] }
        let chosen = messages.sorted { $0.date > $1.date }.prefix(60)
        let id = "\(chosen.first!.id) \(messages.count) \(newest)"
        if let known = known[id] { return known }
        let chat = String(
            chosen.reversed().map { ($0.isMine ? "Me: " : "Them: ") + $0.text.prefix(300) }.joined(separator: "\n")
                .suffix(6000))
        let session = LanguageModelSession(
            model: SystemLanguageModel(guardrails: .permissiveContentTransformations),
            instructions: """
                You label chats. Write the subjects this chat is about, one on each line, 1 to 4 words each, at most 4 lines. Use only \
                words and things that are in the chat. No names of people, no sentences, no numbering. If the chat is only greetings or \
                small talk, write NONE.
                """)
        guard
            let answer = try? await session.respond(
                to: chat, options: GenerationOptions(sampling: .greedy, maximumResponseTokens: 60))
        else { return [] }
        let subjects = checkedSubjects(answer.content, in: chat)
        known[id] = subjects
        return subjects
    }
}

/// Leaves out what the model made up: at least half of the words must be in the chat.
func checkedSubjects(_ answer: String, in chat: String) -> [String] {
    let chat = clean(chat).lowercased()
    let lines = answer.split(separator: "\n").map { $0.trimmingCharacters(in: CharacterSet(charactersIn: " -•*.\t")) }
    return Array(
        lines.filter { line in
            let words = line.lowercased().split(separator: " ").filter { $0.count > 2 }
            return !words.isEmpty && line != "NONE" && line.count <= 40
                && words.filter { chat.contains($0) }.count * 2 >= words.count
        }.prefix(4))
}
