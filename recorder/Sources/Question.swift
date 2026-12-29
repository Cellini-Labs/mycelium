// Understands a question: the period, the person, and what it follows on.

import Foundation

// MARK: - Understanding the question

struct Period: Equatable { var from: Date, to: Date, name: String }

struct Question {
    enum Only { case videos, searches }
    var text: String
    var people: [Person] = []
    var choices: [Person] = []  // it could be any of these, so you are asked
    var topic: [String] = []
    var period: Period?
    var only: Only?
    var isDirect = false  // wants one fact, such as "when is …"
    var wantsAll = false  // "what did we talk about", "tell me everything"
    var isFollowUp = false  // goes on about what the question before was about
    var isAnyone = false  // "she", and nothing says who: the choices are just the newest people
    var isGuess = false  // the person comes from the question before, and nothing in the words says so
    var recent: [Person] = []  // who "she" is, also after a question about something else
    var spelling: String?  // the name as you typed it, if it was close to one but not the same
    var wantsTree: Bool { asksForTree(text) }
}

private let treeWords = "\\b(connections?|connected|mind ?map|trees?|related to each other)\\b"

/// The tree is only opened when the question asks for it.
func asksForTree(_ text: String) -> Bool {
    has("\\b(connections?|connected|mind ?map|related to each other)\\b|\\b(as|in|the|a) tree\\b", text)
}

let smallWords = Set(
    """
    hello hey hi ok okay thank thanks a about activities activity ago all also am an and any anything are as at be been bro but by can chat chats chatted conversation \
    conversations could dates did do does doing done during etc ever every everything find for from gave get give had has have he her \
    hers him his how i if in into is it its just know list long look looked many me mention mentioned message messages mine much my \
    of on or our page pages people person please project projects related remember said saw say saying says search searched searches \
    searching see seen send sent she should show so some something spend spending spent still stuff summarise summarize summary talk \
    talked talking talks tell text texted that the their them then there they thing things this those time times to today told topic \
    up us use used using video videos visited was watch watched watching we went were what whats when where which while who whom whose \
    why will with work worked working would write wrote yes you your
    """.split(separator: " ").map(String.init))

/// Words of a conversation, which are never what it is about.
private let chatWords = Set(
    """
    actually again bout abt catch deal describe details explain explained going gone happen happend happened happening happens happend hows info \
    know lately latest life lol man matter mean more much new news now else plz pls prob rn sup tbh thats then update updates upto ur wassup \
    wasup wat wats whatsup whos wsup wut yo dude recently really too very yeah nah story anyone someone somebody getting got just like need needs want wants wanted \
    doing also maybe should no nope one ones
    """.split(separator: " ").map(String.init))

/// Names that a question often means as a word.
let nameWords: Set<String> = [
    "april", "art", "august", "bill", "faith", "grace", "hope", "joy", "june", "mark", "may", "rich", "rose", "summer",
]

func has(_ pattern: String, _ text: String) -> Bool {
    text.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil
}

/// Only if it is plain. "What exams do I have" and "what is due" ask for what is coming.
func isAboutPast(_ text: String) -> Bool {
    has(
        "\\b(did|was|were|had|been|spent|spend|wrote|said|told|saw|seen|went|got|read|heard|made|most|\\w{2,}ed|(how much|how long|screen|my) time|time (in|on))\\b",
        text)
        && !has(
            "\\b(will|gonna|going to|need|needs|should|must|have to|do i have|coming|upcoming|due|next|left|plan(s|ned)?|scheduled?|supposed|expected|deadlines?|exams?|tests?|meetings?|appointments?|class(es)?|lessons?|homework)\\b",
            text)
}

/// "yesterday", "last week", "the last 3 days", "on monday", "in december", "25 december". Always in the past.
func findPeriod(in text: String, now: Date = Date()) -> (period: Period, words: Range<String.Index>)? {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = .current
    calendar.firstWeekday = 2
    let today = calendar.startOfDay(for: now)
    let tomorrow = calendar.date(byAdding: .day, value: 1, to: today)!
    func day(_ days: Int) -> Date { calendar.date(byAdding: .day, value: days, to: today)! }
    func found(_ pattern: String) -> Range<String.Index>? {
        text.range(of: "\\b(?:\(pattern))\\b", options: [.regularExpression, .caseInsensitive])
    }

    func number(_ range: Range<String.Index>) -> Int? {
        text[range].split { !$0.isNumber }.first.map { wholeNumber($0) }
    }

    if let words = found("(?:in |over )?(?:the )?(?:last|past) \\d{1,3} (?:days?|weeks?|months?)"),
        let count = number(words), count > 0
    {
        let unit: Calendar.Component = text[words].lowercased().contains("month") ? .month : .day
        let from = calendar.date(
            byAdding: unit, value: -count * (text[words].lowercased().contains("week") ? 7 : 1), to: tomorrow)!
        return (
            Period(
                from: from, to: tomorrow,
                name: "in the last " + text[words].lowercased().split(separator: " ").suffix(2).joined(separator: " ")),
            words
        )
    }
    if let words = found("day before yesterday") {
        return (Period(from: day(-2), to: day(-1), name: "the day before yesterday"), words)
    }
    if let words = found("yesterday") { return (Period(from: day(-1), to: today, name: "yesterday"), words) }
    if let words = found("today|tonight|this morning|this afternoon|this evening") {
        return (Period(from: today, to: tomorrow, name: "today"), words)
    }
    for (name, unit) in [("week", Calendar.Component.weekOfYear), ("month", .month), ("year", .year)] {
        let this = calendar.dateInterval(of: unit, for: now)!
        // On a Monday nobody asks what they did "this week" for only that day. What is coming this week is not in the
        // last 7 days.
        if name == "week", isAboutPast(text), now.timeIntervalSince(this.start) < 2 * 86_400,
            let words = found("this week")
        {
            return (Period(from: day(-6), to: tomorrow, name: "in the last 7 days"), words)
        }
        if let words = found("this \(name)") {
            return (Period(from: this.start, to: this.end, name: "this \(name)"), words)
        }
        if let words = found("last \(name)") {
            return (
                Period(
                    from: calendar.date(byAdding: unit, value: -1, to: this.start)!, to: this.start,
                    name: "last \(name)"), words
            )
        }
    }
    let months = calendar.monthSymbols.indices.map { DateFormatter.english.monthSymbols[$0].lowercased() }
    let month = months.map { $0 == "may" ? "may" : "\($0)|\($0.prefix(3))" }.joined(separator: "|")
    func index(_ words: Range<String.Index>) -> Int {
        months.firstIndex { month in
            text[words].lowercased().split { !$0.isLetter }.contains { $0.count >= 3 && month.hasPrefix($0) }
        }! + 1
    }
    if let words = found(
        "(?:on )?(?:the )?(?:\\d{1,2}(?:st|nd|rd|th)? (?:of )?(?:\(month))|(?:\(month)) \\d{1,2}(?:st|nd|rd|th)?)"),
        let number = number(words)
    {  // \d is also "๑"
        let wanted = DateComponents(month: index(words), day: number)
        if let date = calendar.nextDate(
            after: tomorrow, matching: wanted, matchingPolicy: .strict, direction: .backward)
        {
            return (
                Period(
                    from: date, to: calendar.date(byAdding: .day, value: 1, to: date)!,
                    name: "on \(dayAndMonth(date, now: now))"), words
            )
        }
    }
    if let words = found("(?:in|during) (?:\(month))"),
        let start = calendar.nextDate(
            after: tomorrow, matching: DateComponents(month: index(words), day: 1), matchingPolicy: .strict,
            direction: .backward)
    {
        return (
            Period(
                from: start, to: calendar.date(byAdding: .month, value: 1, to: start)!,
                name: "in \(calendar.monthSymbols[index(words) - 1])"), words
        )
    }
    let days = DateFormatter.english.weekdaySymbols!
    for (index, name) in days.enumerated() {
        guard let words = found("(?:on |last )?\(name)") else { continue }
        let date = calendar.nextDate(
            after: today, matching: DateComponents(weekday: index + 1), matchingPolicy: .nextTime, direction: .backward)!
        return (Period(from: date, to: calendar.date(byAdding: .day, value: 1, to: date)!, name: "on \(name)"), words)
    }
    return nil
}

private extension DateFormatter {
    static let english: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        return formatter
    }()
}

/// One letter wrong, missing, extra or swapped.
func isNearly(_ a: String, _ b: String) -> Bool {
    let a = Array(a)
    let b = Array(b)
    guard abs(a.count - b.count) <= 1, a != b else { return false }
    let start = zip(a, b).prefix { $0 == $1 }.count
    let end = min(zip(a.reversed(), b.reversed()).prefix { $0 == $1 }.count, min(a.count, b.count) - start)
    let left = (a.count - start - end, b.count - start - end)
    return max(left.0, left.1) <= 1 || left == (2, 2) && a[start] == b[start + 1] && a[start + 1] == b[start]
}

/// `last` is the question before, for "what did she say about …", "what happened" and "and yesterday?".
func readQuestion(_ text: String, people: [Person], last: Question? = nil, now: Date = Date()) -> Question {
    var question = Question(text: text)
    var rest = clean(text).replacingOccurrences(of: "’", with: "'")

    let names = people.map { ($0, NameSearch($0.accounts)) }
    question.people = names.filter { $0.1.hasFullName(rest) || $0.1.hasOtherName(rest) }.map(\.0)
    func firstWord(_ person: Person) -> String {
        person.name.lowercased().split { !$0.isLetter && !$0.isNumber }.first.map(String.init) ?? person.name
    }
    // People type "mina" in a question. Only names that are also common words need a capital, or a word such as "with".
    if question.people.isEmpty {
        question.people = names.filter { person, name in
            let word = firstWord(person)
            let isCommon = smallWords.contains(word) || nameWords.contains(word)
            return name.hasFirstName(rest)
                || word.count >= 2 && word.contains(where: \.isLetter)
                    && has(
                        (isCommon ? "\\b(with|from|to|does|did) " : "(?<![\\p{L}\\p{N}])")
                            + NSRegularExpression.escapedPattern(for: word) + "(?![\\p{L}\\p{N}])", rest)
        }.map(\.0)
    }
    // "minaa" or "taraq". Only next to a word that a person can follow, or a topic could become somebody.
    if question.people.isEmpty,
        let found = rest.lowercased().matches(
            of: #/\b(?:with|about|from|to|is|hows|how's|did|does|and|hey|bout|abt) (\p{L}{4,})/#
        )
        .map({ String($0.1) }).first(where: { word in
            !smallWords.contains(word) && !chatWords.contains(word)
                && names.contains { isNearly(word, firstWord($0.0)) }
        })
    {
        question.people = names.filter { isNearly(found, firstWord($0.0)) }.map(\.0)
        question.spelling = found
    }
    if question.people.count > 1, Set(question.people.map(firstWord)).count < question.people.count {
        (question.choices, question.people) = (question.people, [])
    }
    let lower = rest.lowercased()
    question.isDirect =
        has(
            "^\\W*((and|but|so|then|ok|also|yo|hey|bro) )*(when|whens|where|wheres|who|whos|who's|am|do|should|can|what (do|does|should) (i|he|she|they|we|his|her)|whose|which|is|are|was|were|does|did|has|have|how (much|many|old|far)|what time|what day|what is|what (was|were)|what \\p{L}+ (is|are|was|were|does|did|do)|what's|whats)\\b",
            lower)
        && !has("^\\W*did (i|we) (do|watch|search|visit)\\b", lower)
        && !has(
            "\\b(wh?at'?s? ?s?up|wassup|wh?at'?s (new|going on|happening|the latest)|going on|happen\\w*|how('s| is| are|s)? (he|she|they|things|it going|\\p{L}+( doing)?\\W*$))\\b",
            lower)
    question.wantsAll = has("\\b(talk(ed|ing)?|chat(ted)?|everything|all|summar\\w+|discuss(ed)?)\\b", lower)
    if has("\\b(watch|watched|watching|videos?)\\b", lower) {
        question.only = .videos
    } else if has("\\b(search(ed)?|google[d]?) (for|on|about)?|\\bsearches\\b", lower) {
        question.only = .searches
    }
    // In "when is the call on monday" the day may be the fact that is asked about.
    if let (period, words) = findPeriod(in: rest, now: now) {
        question.period = period
        rest.removeSubrange(words)
    }
    let ownNames: [String] = (question.people + question.choices).flatMap {
        $0.accounts.flatMap { $0.shownNames + ($0.otherNames ?? []) }
    }

    var named: Set<String> = Set(
        ownNames.flatMap { $0.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init) })
    if let spelling = question.spelling { named.insert(spelling) }
    question.topic = rest.lowercased().split { !$0.isLetter && !$0.isNumber && !"'.-+#".contains($0) }.map { word in
        let word = word.trimmingCharacters(in: CharacterSet(charactersIn: "'.-"))
        return word.hasSuffix("'s") ? String(word.dropLast(2)) : word
    }.filter {
        ($0.count > 1 || $0.contains(where: \.isNumber))
            && !smallWords.union(chatWords).contains($0.replacingOccurrences(of: "'", with: "")) && !named.contains($0)
    }

    if asksForTree(text) { question.topic.removeAll { has("^\(treeWords)$", $0) || $0 == "between" } }

    // What it is about, if this question leaves that open.
    if question.people.isEmpty, question.choices.isEmpty {
        let recent = last?.recent ?? []
        let saysWho =
            !recent.isEmpty && has("\\b(we|us)\\b", lower)
            || has(
                "\\b(this|that) (person|guy|girl|friend)\\b|\\b(he|she|him|her|his|they|them|their|hes|shes|theyre)\\b",
                lower)
        let goesOn = has(
            "^\\W*(and|but|so|then|ok|also|what about|wh?at abt|how about|why|when|where|who)\\b|\\b(it|that|this|those|there|then|we|us)\\b|\\bmore\\b|\\bhappen\\w*\\b",
            lower)
        let isAboutYou =
            has("\\b(i|we) (do|did|watch|watched|search|searched|visit|read)\\b|\\bmy day\\b", lower)
            && !has("^\\W*(and|but|what about|how about)\\b", lower) && !has("\\b(it|that|this)\\W*$", lower)
        if let last, question.topic.isEmpty, question.only == nil, !isAboutYou,
            saysWho || question.period == nil || goesOn || lower.split(separator: " ").count <= 3
        {
            (question.people, question.topic) = (saysWho && last.people.isEmpty ? recent : last.people, last.topic)
            if question.period == nil { question.period = last.period }
            question.only = last.only
            question.isFollowUp = true
            // "And what happened?" is about the person, not again about the one word asked for before.
            if !question.people.isEmpty, !question.isDirect, question.period == last.period { question.topic = [] }
        } else if !recent.isEmpty, saysWho || question.isDirect || goesOn, !isAboutYou || saysWho {
            question.people = recent
            question.isFollowUp = true
            question.isGuess = !saysWho
        } else if saysWho {
            question.choices = Array(people.filter { !$0.isGroup }.prefix(6))
            question.isAnyone = true
        }
    }
    question.recent = question.people.isEmpty ? last?.recent ?? [] : question.people
    return question
}

private let followRules = """
    You rewrite the last message of a chat with an assistant, so that it can be understood without the chat. The user is "I". Write only the new message, as one short line.
    - Replace "it", "that", "he", "she" and "they" by what they stand for, and add who or what the message is about if it leaves that out. Take names exactly as they are written.
    - "The image", "the page" or "the article" is the one the last answer is about. Say which one it is.
    - Name what the user asked about, and not a detail that only you mentioned, unless the user clearly means that detail.
    - Keep the kind of question, the verb and the words of the user. Keep days, such as "yesterday". Never answer it, and never add anything else.
    - If the message starts something new or already says what it is about, copy it as it is.
    - If it corrects or complains, write what the user wants to know after all.
    - If it asks for nothing, such as "thanks" or "ok cool", write NONE.
    """
private let followExamples: [(ask: String, reply: String)] = [
    (
        "User: whats new with ivo\nYou: Ivo sold his boat and moved to Lund.\n\nLast message: who bought it",
        "who bought the boat of Ivo"
    ),
    (
        "User: how do i fix a flat tire\nYou: Take off the wheel, and put a new tube in the tire.\nIt came from: Fix a Flat Tire in Ten Minutes\n\nLast message: show me the picture",
        "show me the picture of the page Fix a Flat Tire in Ten Minutes"
    ),
    (
        "User: whats new with ivo\nYou: Ivo sold his boat and moved to Lund.\n\nLast message: what did i watch today",
        "what did i watch today"
    ),
    (
        "User: how was darts on friday\nYou: You beat Ann and Olga, and lost to Kim.\n\nLast message: who did i beat",
        "who did i beat at darts on friday"
    ),
    (
        "User: what did i do for cooking\nYou: You spent 2h on cooking. You had the video “Easy bread” (20m) and the page “Knife skills” (9m) open.\n\nLast message: how long did i spend on it",
        "how long did i spend on cooking"
    ),
    ("User: when is the rent due\nYou: The rent is due on 3 May.\n\nLast message: ok thanks", "NONE"),
]

/// The question in words that need no conversation: "did I win" becomes "did I win the chess game". Only Qwen is good
/// enough at this. Nil if nothing is asked, and unchanged if the model says something odd.
func standalone(_ text: String, earlier: [Answer], think: Think) async -> String? {
    guard !earlier.isEmpty else { return text }
    let past = earlier.suffix(3).map { one in
        "User: \(one.question)\nYou: \(one.headline.prefix(300))"
            + (one.isFromPages ? "\nIt came from: \((one.picked + one.grounds)[0].title)" : "")
    }.joined(separator: "\n")
    guard let reply = await think(followRules, followExamples, "\(past)\n\nLast message: \(text)") else { return text }
    let new = reply.trimmingCharacters(in: CharacterSet(charactersIn: " \"“”\n")).replacingOccurrences(
        of: "^Last message: ", with: "", options: .regularExpression)
    if new == "NONE" { return nil }
    return new.isEmpty || new.contains("\n") || new.count > text.count + 160 || !hasOnlyKnown(new, in: [past, text])
        ? text : new
}
