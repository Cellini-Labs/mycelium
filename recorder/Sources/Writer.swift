// Writer.swift: writes a direct answer in plain sentences from saved messages.
// Apple's model on this Mac writes them, and fixed rules check them. In tests with made-up chats it swapped people,
// joined facts and copied from its own example, so a sentence that its messages do not support is left out.

import Foundation
import FoundationModels

/// What the model is asked, after some turns that came before. Nil if it cannot answer.
typealias Think =
    @Sendable (_ instructions: String, _ turns: [(ask: String, reply: String)], _ text: String) async -> String?

@Sendable func thinkOnThisMac(_ instructions: String, _ turns: [(ask: String, reply: String)], _ text: String) async
    -> String?
{
    guard SystemLanguageModel.default.isAvailable else { return nil }
    func segment(_ text: String) -> [Transcript.Segment] { [.text(.init(content: text))] }
    let past = turns.flatMap {
        [
            Transcript.Entry.prompt(.init(segments: segment($0.ask))),
            .response(.init(assetIDs: [], segments: segment($0.reply))),
        ]
    }
    let session = LanguageModelSession(
        model: SystemLanguageModel(guardrails: .permissiveContentTransformations),
        transcript: Transcript(
            entries: [.instructions(.init(segments: segment(instructions), toolDefinitions: []))] + past))
    return try? await session.respond(
        to: text, options: GenerationOptions(sampling: .greedy, maximumResponseTokens: 250)
    ).content
}

struct Asked { var account: Int64, message: ChatMessage, name: String }

/// One sentence of an answer, and the messages it comes from.
struct Written: Equatable {
    var text: String, messages: [Int64]
    var evidence: [String] = []  // the ids of the items in `picked` that this sentence is from, see Steps.swift
}

/// "New job starts 4 january" was told as "Sam started a new job on January 4th", days before it.
func notStartedYet(_ text: String, _ sources: [ChatMessage], now: Date) -> String {
    let isComing = sources.contains { one in
        guard one.text.range(of: "\\bstart(s|ing)?\\b", options: [.regularExpression, .caseInsensitive]) != nil,
            one.text.range(of: "\\b(started|began)\\b", options: [.regularExpression, .caseInsensitive]) == nil,
            let day = one.text.firstMatch(
                of: #/(?i)\b(\d{1,2})(?:st|nd|rd|th)?(?: of)? (jan|feb|mar|apr|may|jun|jul|aug|sep|oct|nov|dec)|\b(jan|feb|mar|apr|may|jun|jul|aug|sep|oct|nov|dec)[a-z]* (\d{1,2})\b/#),
            let number = Int(day.1 ?? day.4 ?? ""),
            let month = ["jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec"].firstIndex(
                of: (day.2 ?? day.3 ?? "").lowercased()),
            // The first such day after it was written
            let date = Calendar.current.nextDate(
                after: one.date, matching: DateComponents(month: month + 1, day: number), matchingPolicy: .nextTime)
        else { return false }
        return date > now && date.timeIntervalSince(one.date) < 120 * 86_400
    }
    return isComing
        ? text.replacingOccurrences(of: "\\b(started|began)\\b", with: "starts", options: .regularExpression) : text
}

// MARK: - Messages in words

/// "a link to x.com: “Cat steals a pizza”" instead of a raw address, and "a photo". `isShare` is false for ordinary
/// words.
func inWords(_ message: String) -> (text: String, isShare: Bool) {
    func host(_ address: some StringProtocol) -> String {
        (URL(string: String(address))?.host() ?? "a website").replacingOccurrences(
            of: "^www\\.", with: "", options: .regularExpression)
    }
    let text = message.replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespaces)
    if let found = text.firstMatch(of: #/^(?:[Ll]ink, )?(https?:\/\/\S+?)(?:,? (.+))?$/#),
        found.2 == nil || text.lowercased().hasPrefix("link, ")
    {
        if let rest = found.2, let post = rest.firstMatch(of: #/^(.+?) \(@\w+\) on X, (.+)$/#) {
            return ("a post on X by \(post.1): “\(post.2)”", true)
        }
        return ("a link to \(host(found.1))" + (found.2.map { ": “\($0)”" } ?? ""), true)
    }
    // Instagram's own words for a shared reel, with and without its badge, and what older versions made of them.
    if let found = text.firstMatch(of: #/^(?:Reel by (\S+)|(\S+)(?: Verified)? Clip \2(?: Verified)?(?: Clip)?)$/#) {
        return ("a reel by \(found.1 ?? found.2 ?? "")", true)
    }
    // Apps add to these labels: "HD photo", "View once photo", "3 photos", "Open picture".
    if let found = text.firstMatch(
        of:
            #/^(?:(?:open|view|play) )?(?:(?:HD|SD|live|animated|view once|forwarded|\d+) )*(photo|video|sticker|voice message|audio|document|GIF|image|picture|location|contact|poll)s?(?: attachment)?(?:, (.+))?$/#
            .ignoresCase())
    {
        let kind = found.1.lowercased()
        let name = kind == "gif" ? "GIF" : kind == "audio" ? "audio message" : kind == "picture" ? "photo" : kind
        return ("\("aeiou".contains(name.first!) ? "an" : "a") \(name)" + (found.2.map { ": “\($0)”" } ?? ""), true)
    }
    return (text.replacing(#/https?:\/\/\S+/#) { "(a link to \(host($0.0)))" }, false)
}

/// What a message says, to stand between quotation marks: no raw address, and never cut in the middle of a word.
func quote(_ message: String, _ most: Int = 200) -> String {
    let text = inWords(clean(message)).text
    guard text.count > most else { return text }
    let start = text.prefix(most)
    return (start.lastIndex(of: " ").map { start[..<$0] } ?? start).trimmingCharacters(
        in: CharacterSet(charactersIn: " ,;:-")) + "…"
}

/// "Mina sent you a photo."
func whatWasSent(_ asked: Asked, _ name: String) -> String {
    "\(asked.message.isMine ? "You" : name) sent \(asked.message.isMine ? name : "you") \(inWords(asked.message.text).text)."
}

/// "tomorrow" was true when it was written, so it becomes the day it meant.
/// `clock` is when it was written, also if only the day is a guess: "gimme 15" gets the time that it means.
func withDays(_ text: String, sent: Date?, clock: Date? = nil) -> String {
    var text =
        text
        + (clock.flatMap { afterWait(text, from: $0) }.map { " (if counted from this message: around \($0))" } ?? "")
    guard let sent else { return text }
    let calendar = Calendar(identifier: .gregorian)
    func day(_ days: Int) -> String {
        let parts = calendar.dateComponents(
            [.day, .month], from: calendar.date(byAdding: .day, value: days, to: sent)!)
        return
            "\(parts.day!) \(["January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December"][parts.month! - 1])"
    }
    for (word, days) in [("day after tomorrow", 2), ("tomorrow|tmrw?|tmw", 1), ("today", 0), ("yesterday", -1)] {
        text = text.replacingOccurrences(
            of: "\\b(?:the )?(?:\(word))\\b", with: "on " + day(days), options: [.regularExpression, .caseInsensitive])
    }
    return text.replacingOccurrences(
        of: "\\btonight\\b", with: "on the evening of " + day(0), options: [.regularExpression, .caseInsensitive])
}

/// "gimme 15", "be there in half an hour" or only "20 mins", as a time such as "16:20". Nil if it names no wait, or if
/// that is not sure:
/// "did it in 20 mins", "in 1.5 hours", "1 hour 30" and "im in 11" get none.
// Known limit: only these words. A missing hint costs little, because the model reads the message too, and a wrong one
// is a wrong answer.
private func afterWait(_ text: String, from sent: Date) -> String? {
    let number =
        "(\\d{1,3}|an?(?= ?h)|half an) ?(m|mins?|minutes?|h|hrs?|hours?)\\b(?! ?(\\d|ago|late|and a|or|each|long|max|of))"
    let about = "(?:about |like |around |abt |another |just )?"
    let ahead =
        "(?:^|\\b(?:gimme|give me|gimmie|brb|back|there|here|home|done|ready|free|call\\w*|ring\\w*|phon\\w*|text\\w*|reply\\w*|answer\\w*|com(?:e|ing)|leav(?:e|ing)|start\\w*|see (?:u|you)|online)\\b(?: (?:u|you|back|there|here|home))*) ?"
    let patterns = [
        ahead + "(?:in |within )" + about + number,
        "\\b(?:gimme|give me|gimmie|brb|back|i need|just need) " + about + number, "^\\W*" + about + number + "\\W*$",
        "\\b(?:gimme|give me|gimmie|brb|brb in|back in) " + about
            + "(\\d{1,2})(?=\\W*$|[.,!?)](?!\\d)| (?:ok|okay|pls|plz|please|bro)\\b)",
    ]
    let past =
        "\\b(did|was|were|took|made|got|had|went|came|ran|drove|rode|flew|walked|finished|arrived|reached|called|texted|started|used to|usually|always|every|if|not|never|cant|dont|wont|isnt|cannot|\\w+n['’]t)\\b"
    // Each part of a message for itself: "just left, there in 20 mins". A comma in "1,5 hours" parts nothing.
    for part in text.lowercased().replacing(#/[.,;!?\n]+(?!\d)/#, with: "\n").split(separator: "\n").map({
        $0.trimmingCharacters(in: .whitespaces)
    }) where part.range(of: past, options: .regularExpression) == nil {
        for pattern in patterns {
            guard
                let found = try! NSRegularExpression(pattern: pattern).firstMatch(
                    in: part, range: NSRange(part.startIndex..., in: part))
            else { continue }
            func group(_ index: Int) -> String? {
                index < found.numberOfRanges ? Range(found.range(at: index), in: part).map { String(part[$0]) } : nil
            }
            let count = group(1)!
            let minutes =
                (Double(count) ?? (count == "half an" ? 0.5 : 1)) * (group(2)?.hasPrefix("h") == true ? 60 : 1)
            guard minutes > 0, minutes <= 720 else { return nil }
            let then = sent + minutes * 60
            return clockTime(then) + (Calendar.current.isDate(then, inSameDayAs: sent) ? "" : " the next day")
        }
    }
    return nil
}

/// The message as the model reads it: who told whom, and when. With `names`, of all people, it is for Claude: then the
/// user is "the user", because "you" is also in the messages.
func messageLine(_ asked: Asked, _ name: String, names: [String]? = nil, now: Date = Date(), hasYear: Bool = false) -> String {
    /// With its year, if it is so old that the day alone could be taken for one of this year. Qwen gets it always,
    /// because it took last week for last year.
    func day(_ date: Date) -> String {
        let style = english.weekday(.abbreviated).day().month(
            .abbreviated
        ).hour().minute()
        return date.formatted(hasYear || now.timeIntervalSince(date) > 335 * 86_400 ? style.year() : style) + ". "
    }
    let (text, isShare) = inWords(asked.message.text)
    let message = asked.message
    let isGuessed = message.isDayGuessed == true
    let sent = isGuessed ? nil : message.sent  // "tomorrow" gets no date from a guess
    let when =
        message.sent.map {
            (isGuessed ? "Probably " : "")
                + day($0)
        }
        ?? (names == nil
            ? "First on screen "
                + day(message.seen) : "")
    let place = message.chat.map { " in the group \($0)" } ?? ""
    if let names {
        let (from, to) = (
            message.isMine ? "The user" : name, message.chat != nil ? "everyone" : message.isMine ? name : "the user"
        )
        return when + from + (isShare ? " sent \(to)\(place) " : " wrote to \(to)\(place): ")
            + withDays(String(text.prefix(240)), sent: sent, clock: message.sent) + whoIsWho(asked, names)
    }
    let who =
        message.isMine
        ? "You \(isShare ? "sent" : "told") \(message.chat == nil ? name : "everyone")\(place)"
        : "\(name) \(isShare ? "sent" : "told") \(message.chat == nil ? "you" : "everyone")\(place)"
    return when + who + (isShare ? " " : ": ") + withDays(String(text.prefix(240)), sent: sent, clock: message.sent)
}

// MARK: - Writing

private let writerRules = """
    You are the memory of the user. The user is "you". You get messages between the user and other people, oldest first, and answer the user's question in 1 to 3 short plain sentences of your own.
    - Answer the question first. For "what's up with …", "how is …" or "what happened", tell the 2 or 3 things that matter most: news, plans, problems, promises. Leave out small talk.
    - In "Ana told you: my …", "my" and "I" mean Ana. In "You told Ana: my …", they mean the user.
    - A later message replaces an earlier one. If somebody changed their mind or did it, tell how it ended.
    - One sentence for one thing. Never join two messages about different things. Never add a reason, place, name or feeling that is not written.
    - If the messages do not say it, begin with: The saved messages don't say.
    - End each sentence with the numbers of the messages it comes from, like (3).
    """

/// Apple's model gets worse with more rules, and Qwen gets better. On 32 to 39 questions about made-up chats, a
/// complete rewrite and four more rules were not better than these.
private let strongRules = """

    - The last message about something tells how it is now: what was promised may be done, what was moved has a new time, and who was ill may be well. Read to the end before you answer.
    - "we" and "us" in "Ana told you: …" mean Ana and the user, not Ana's family. "he" is the person named just before.
    - When the question is a yes or no question, begin with Yes, No or "The saved messages don't say", then the reason.
    - "When will she reply", "is he coming" or "did she call" can be answered in quite other words, such as "gimme 15" or "omw". Then say what was written and when, and the time that it means. If that time is over, say so.
    """
private let writerExamples: [(ask: String, reply: String)] = [
    (
        """
        Messages:
        1. Mon 10:00. Ana told you: can you lend me your bike
        2. Mon 10:05. You told Ana: ok, come at 5
        3. Mon 12:00. Ana told you: my brother broke his arm so i can't come
        4. Mon 12:01. You told Ana: oh no. i'll bring it to you
        5. Mon 12:02. Ana sent you a link to komoot.com: “10 best bike routes”
        6. Mon 19:00. You told Ana: left it at your door
        7. Mon 19:10. Ana told you: thx!! i leave on friday, will u come to the station
        8. Mon 19:12. You told Ana: i can't
        9. Mon 19:20. You told Ana: ok i will

        Question: what sup with ana
        """,
        "Ana's brother broke his arm (3). You left your bike at her door (6). Ana leaves on Friday, and you will come to the station (7, 9)."
    ),
    ("Question: does she still need the bike", "No, you already left it at her door, and she thanked you (6, 7)."),
    ("Question: am i going to the station", "Yes, you first said you can't, but then you said you will (8, 9)."),
    (
        "Question: what is her brother called",
        "The saved messages don't say. Ana only wrote that her brother broke his arm (3)."
    ),
    ("Question: what did she send me", "Ana sent you a link called “10 best bike routes” (5)."),
]

/// `earlier` are the questions and answers of this conversation about the same messages. Empty if nothing holds up.
/// `isKnown` is false if it says that the messages do not answer the question.
/// `isStrong` is for Qwen. It can read more and say it in its own words, so fewer checks are needed, and those of
/// Apple's model left out many true sentences.
func write(
    _ question: String, from messages: [Asked], earlier: [(question: String, answer: [Written])] = [],
    now: Date = Date(), isStrong: Bool = false, think: Think
) async -> (sentences: [Written], isKnown: Bool) {
    // Apple's model reads 8,192 tokens at most. Newest first here, because those matter most.
    var room = isStrong ? 12_000 : 6000
    var used: [Asked] = []
    for one in messages.sorted(by: { ($0.message.date, $0.message.id) > ($1.message.date, $1.message.id) }).prefix(
        isStrong ? 80 : 40)
    {
        room -= min(one.message.text.count, 240) + 40
        guard room > 0 else { break }
        used.insert(one, at: 0)
    }
    guard !used.isEmpty else { return ([], false) }
    // First names, because long ones confuse the model.
    func first(_ name: String) -> String { name.split(separator: " ").first.map(String.init) ?? name }
    let isShort = Set(used.map { first($0.name) }).count == Set(used.map(\.name)).count
    let names = used.map { isShort ? first($0.name) : $0.name }
    let lines = zip(used, names).map { messageLine($0, $1, now: now) }
    let today = now.formatted(Date.FormatStyle(locale: Locale(identifier: "en_GB")).weekday(.wide).day().month(.wide))
    let clock = clockTime(now)
    let day = Calendar.current.component(.day, from: now)
    let month = now.formatted(Date.FormatStyle(locale: Locale(identifier: "en_GB")).month(.wide))
    // Today's date is a source only for what today is, or "26 rooms" would be true on the 26th.
    let isToday = "\\btoday\\b[^.0-9]{0,25}(\\b\(day)(st|nd|rd|th)?( of)? \(month)|\\b\(month) \(day)(st|nd|rd|th)?\\b)"
    let chat =
        "This is another chat. Ana is not in it. Today is \(today), and it is \(clock).\nMessages:\n"
        + lines.enumerated().map { "\($0 + 1). \($1)" }.joined(separator: "\n") + "\n\n"

    // What it said before, with the numbers that the messages have now.
    let past = earlier.suffix(3).compactMap { one -> (ask: String, reply: String)? in
        let reply = one.answer.map { sentence in
            let numbers = sentence.messages.compactMap { id in
                used.firstIndex { $0.message.id == id }.map { "\($0 + 1)" }
            }
            return sentence.text.dropLast() + (numbers.isEmpty ? "." : " (\(numbers.joined(separator: ", "))).")
        }.joined(separator: " ")
        return reply.isEmpty ? nil : ("Question: " + one.question, reply)
    }

    var turns = writerExamples + past
    if !past.isEmpty { turns[writerExamples.count].ask = chat + turns[writerExamples.count].ask }
    guard
        let reply = await think(
            isStrong ? writerRules + strongRules : writerRules, turns,
            (past.isEmpty ? chat : "") + "Question: " + question)
    else { return ([], false) }

    var kept: [Written] = []
    var loose: [Written] = []
    var isKnown = true
    let parts = reply.replacingOccurrences(
        of: "(?<=[.!?)])\\s+(?=[\\p{Lu}“\"])", with: "\n", options: .regularExpression
    ).split(separator: "\n").map(String.init)
    for part in parts {
        let cited = part.firstMatch(of: #/\(([0-9, ]+)\)/#).map { lineNumbers($0.1, count: used.count) } ?? []
        var text = part.replacingOccurrences(of: "\\s*\\([0-9, ]+\\)", with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
        if let last = text.last, !".!?”\"".contains(last) { text += "." }
        if isStrong {
            let sources = cited.map { $0 - 1 }
            text = notStartedYet(text, sources.map { used[$0].message }, now: now)
            let share = !sources.isEmpty && sources.allSatisfy { inWords(used[$0].message.text).isShare }
            let isUnsaid =
                text.range(
                    of: "\\b(don['’]t|do not|doesn['’]t|not) (say|mention)",
                    options: [.regularExpression, .caseInsensitive]) != nil
            guard
                hasOnlyKnown(
                    text.replacingOccurrences(
                        of: isToday, with: "today", options: [.regularExpression, .caseInsensitive]),
                    in: lines + [question]), !saysDone(text, sources.map { used[$0].message.text }),
                !mixesOwners(text, sources.map { used[$0].message }), !kept.contains(where: { $0.text == text })
            else { continue }
            if share { text = sources.map { whatWasSent(used[$0], names[$0]) }.joined(separator: " ") }
            if sources.isEmpty, !isUnsaid {
                loose.append(Written(text: text, messages: []))
            } else {
                kept.append(Written(text: text, messages: sources.map { used[$0].message.id }))
            }
            continue
        }
        if text.range(of: "saved messages don['’]t say", options: [.regularExpression, .caseInsensitive]) != nil {
            isKnown = false
            continue
        }
        if !isKnown, text.lowercased().contains(" called ") { continue }
        guard let sources = support(of: text, in: used, lines, names, cited: cited) else { continue }
        // A photo or link in its own words: what is on it is not known, and nobody "saw" or "did" what its title says.
        if sources.allSatisfy({ inWords(used[$0].message.text).isShare }) {
            text = sources.map { whatWasSent(used[$0], names[$0]) }.joined(separator: " ")
        } else if saysDone(text, sources.map { used[$0].message.text })
            || mixesOwners(text, sources.map { used[$0].message })
        {
            continue
        }
        guard !kept.contains(where: { $0.text == text }) else { continue }
        kept.append(Written(text: text, messages: sources.map { used[$0].message.id }))
    }
    if kept.isEmpty { kept = loose }  // a summary of the whole chat often has no numbers
    return (kept, isKnown && !kept.isEmpty)
}

// MARK: - Checking

let plainWords = Set(
    """
    the and that this with from for you your yours she her hers his him they them their was were are not said told asked asks only just then than but have has had \
    will would can could there here about because what when where who which want wants wanted says does did don doesn didn haven hasn been being also now still yet \
    again later first saved messages message say sent send shared link post photo mentioned agreed promised home goes going leaves needs need asking wrote \
    after before until since while over both another other things thing something anything nothing planning plan plans suggested offered replied responded coming \
    come make made take took get got give gave know think some more much very really already soon back out off into onto one two three first second and wasn weren isn aren won might \
    may maybe should must confirmed currently video sticker document voice shows showing talking talked chatting chatted reminded however though although
    """.split(separator: " ").map(String.init))

/// "my birthday" in a message from Mina is hers, and "your apron" in a message from you is not yours.
func mixesOwners(_ sentence: String, _ messages: [ChatMessage]) -> Bool {
    func owned(_ whose: String, _ text: String) -> Set<String> {
        Set(
            text.lowercased().matches(of: #/\b(my|your)((?: \p{L}+){1,2})/#).filter { $0.1 == whose }.flatMap {
                $0.2.split(separator: " ").map(String.init)
            }.filter { $0.count >= 3 && !plainWords.contains($0) })
    }
    let yours = owned("your", sentence)
    guard !yours.isEmpty else { return false }
    let theirs = messages.reduce(into: Set<String>()) { $0.formUnion(owned($1.isMine ? "your" : "my", $1.text)) }
    let mine = messages.reduce(into: Set<String>()) { $0.formUnion(owned($1.isMine ? "my" : "your", $1.text)) }
    return !yours.intersection(theirs).subtracting(mine).isEmpty
}

/// "i'll send it" is not "you sent it", and "can i have your apron" is not "you gave the apron".
func saysDone(_ sentence: String, _ messages: [String]) -> Bool {
    func has(_ pattern: String, _ text: String) -> Bool {
        text.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil
    }
    let done =
        "\\b(sent|gave|lent|paid|finished|booked|bought|made|took|got|brought|used|printed|picked|confirmed|received|passed|called(?! [“\"]?(?-i:\\p{Lu}))|(?<!\\d[^.]{0,20})left)\\b"  // not "is called Luna" or "3 days are left"
    let open =
        "\\b(will|would|should|might|may|could|asked|asks|asking|wants?|wanted|needs?|plans?|planned|promised|offered|agreed|not|haven't|hasn't|didn't)\\b|n['’]t\\b"
    let notYet =
        "\\b(i ?['’]?ll|gonna|going to|tomorrow|tmrw?|tonight|can (i|you|u|we)|could (i|you|u|we)|will (you|u)|did (you|u)|do (you|u)|have (you|u))\\b"
    return has(done, sentence) && !has(open, sentence) && !messages.isEmpty && messages.contains { has(notYet, $0) }
        && !messages.contains { has(done + "|\\bdone\\b", $0) && !has(notYet, $0) }
}

private func words(_ text: String) -> [String] {
    text.lowercased().replacingOccurrences(of: "['’]\\p{L}+", with: "", options: .regularExpression).split {
        !$0.isLetter && !$0.isNumber
    }
    .map { $0.replacingOccurrences(of: "^(\\d+)(st|nd|rd|th)$", with: "$1", options: .regularExpression) }
}

/// Every number and name of the sentence is in the lines.
func hasOnlyKnown(_ sentence: String, in lines: [String]) -> Bool {
    func numbers(_ text: String) -> Set<String> {
        Set(text.replacing(#/(\d),(\d)/#) { "\($0.1)\($0.2)" }.matches(of: #/\d+/#).map { String($0.0) })
    }
    let all = Set(lines.flatMap(words))
    let known = lines.reduce(into: Set<String>()) { $0.formUnion(numbers($1)) }
    let days = Set(
        "january february march april may june july august september october november december monday tuesday wednesday thursday friday saturday sunday"
            .split(separator: " ").map(String.init))
    let names = sentence.replacing(#/^\P{L}*\p{L}+/#, with: "").matches(of: #/\b\p{Lu}\p{L}+/#).map {
        $0.0.lowercased()
    }
    return numbers(sentence).isSubset(of: known)
        && !names.contains { word in
            !days.contains(word) && !plainWords.contains(word) && !all.contains { isSame($0, word) }
        }
}

private func isSame(_ a: String, _ b: String) -> Bool {
    a == b || a.first!.isLetter && min(a.count, b.count) >= 4 && a.prefix(4) == b.prefix(4)
}

/// The messages that a sentence comes from. Nil if they do not support it: a number or name that is not there, two or
/// more unknown words, or words of one person that the other one wrote.
private func support(of sentence: String, in used: [Asked], _ lines: [String], _ names: [String], cited: [Int])
    -> [Int]?
{
    let said = lines.map { Set(words($0)) }
    let all = said.reduce(into: Set<String>()) { $0.formUnion($1) }
    let nameParts = Set(names.flatMap(words))
    let telling = words(sentence).filter {
        !plainWords.contains($0) && ($0.count >= 4 || $0.contains(where: \.isNumber)) && !nameParts.contains($0)
    }
    let unknown = telling.filter { word in !all.contains { isSame($0, word) } }
    guard unknown.count < 2, !unknown.contains("called") || telling.count > 2,
        !unknown.contains(where: { $0.contains(where: \.isNumber) })
    else { return nil }
    // A name in the middle of the sentence.
    let own = sentence.replacing(#/^\P{L}*\p{L}+/#, with: "").matches(of: #/\b\p{Lu}\p{L}+/#).map { $0.0.lowercased() }
    guard !own.contains(where: { word in !all.contains { isSame($0, word) } && !plainWords.contains(word) }) else {
        return nil
    }

    // The day of a message is in each line, so it does not say which message is meant.
    let texts = used.map { Set(words(withDays(inWords($0.message.text).text, sent: $0.message.sent))) }
    let score = texts.map { text in Set(telling).filter { word in text.contains { isSame($0, word) } }.count }
    let most = score.max() ?? 0
    let near = Set(cited.flatMap { [$0 - 2, $0 - 1, $0] })
    if most == 0 { return cited.isEmpty ? nil : cited.map { $0 - 1 } }

    let start = sentence.lowercased()
    if let match = start.firstMatch(
        of:
            #/^(?:yes, |no, )?(\p{L}+) (?:asked|said|told|wrote|sent|shared|mentioned|suggested|offered|promised|wants|needs|will|moved|has|is)\b/#
    ) {
        let isYou = match.1 == "you"
        let isOther = ["he", "she", "they"].contains(match.1) || names.contains { words($0).first == String(match.1) }
        let speakers = Set(score.indices.filter { score[$0] == most }.map { used[$0].message.isMine })
        let isSpeech = start.contains(
            #/^(?:yes, |no, )?\p{L}+ (?:asked|said|told|wrote|sent|shared|mentioned|suggested|offered|promised)\b/#)
        if isSpeech, isYou || isOther, !speakers.contains(isYou) { return nil }
    }

    var sources = cited.map { $0 - 1 }.filter { score[$0] > 0 }
    if !sources.contains(where: { score[$0] == most }),
        let best = score.indices.filter({ score[$0] == most }).max(by: {
            (near.contains($0) ? 1 : 0, $0) < (near.contains($1) ? 1 : 0, $1)
        })
    {
        sources.append(best)
    }
    // An answer such as "no, monday" shares no word with the sentence, but it is beside the question that does.
    sources += cited.map { $0 - 1 }.filter { one in score[one] == 0 && sources.contains { abs($0 - one) == 1 } }
    return Array(Set(sources)).sorted()
}
