// Checks of a finished answer: does it follow from what was found, and does it say so honestly?

import Foundation
import NaturalLanguage

let saysYes = "^\\W*((yes|yep|yeah|yup|yea)\\b|ใช่|ได้|ถูกต้อง)"
let appTimesTitle = "Time in each app and on each website"
func hasDuration(_ text: String) -> Bool {
    text.contains(#/\b\d+ ?(h|m|s|hrs?|hours?|mins?|minutes?|secs?|seconds?)\b/#)
}

/// "The price is not saved": that has no source, and no saved picture says it.
func saysNothingSaved(_ text: String) -> Bool {
    !text.contains("“")
        && text.range(
            of: isUnsaid
                + "|\\b(is|are|was|were)(n['’]t| not) (there|saved|shown|visible|readable|in (what|the|your) (was )?saved)\\b|\\bnothing (is |was )?saved\\b|^\\W*(there (is|are|was|were) (no|nothing)|I (don['’]t|do not) have (that|it))\\b",
            options: [.regularExpression, .caseInsensitive]) != nil
}

/// `claudeKnows` skips the first word, because it has a capital in every sentence.
func beginsWithName(_ text: String) -> Bool {
    guard let start = text.firstIndex(where: \.isLetter) else { return false }
    let tagger = NLTagger(tagSchemes: [.nameType])
    tagger.string = text
    return tagger.tag(at: start, unit: .word, scheme: .nameType).0 == .personalName
}

/// An answer that begins with not knowing, or with what is missing: "Nothing saved gives a reason, but …". "Nothing
/// came of it" is an answer.
func givesUp(_ text: String) -> Bool {
    let missing =
        "^\\W*(nothing|no(?!,)|none of the) ?(saved |other )?(messages?|pages?|chats?|reasons?|records?|data)?\\b[^.“]{0,60}\\b(saved|says?|said|gives?|given|shows?|explains?|tells?|mentions?|points? to|found)\\b"
    let own =
        "^\\W*I(['’]m| am) not sure|^\\W*I (don['’]t|do not) (know|see)|^\\W*I (can(['’]t|not)|could(n['’]t| not)|did(n['’]t| not)) (find|tell|see|say)|^\\W*I found (no|nothing)\\b|^\\W*(it|that|this|the reason|why)\\b[^.“]{0,40}\\b(is|was)(n['’]t| not) (saved|said|written|clear|known|explained)\\b"
    return saysNothingSaved(text)
        || text.range(of: isUnsaid + "|" + missing + "|" + own, options: [.regularExpression, .caseInsensitive]) != nil
}
let isUnsaid = "^\\W*(The|Your) saved data (doesn|does not)"
let mostRemembered = 60_000  // bytes. After that, a question costs more than its answer gets better.
let notDone =
    "is not clearly said by the messages that you name: it is only planned, asked for or promised there, or a congratulation that is not clearly about it. Tell what they say, or write “Guess:” in place of “Answer:”."

/// "…, so the sentence is right and I'm keeping it" was said to a check, and not to the user.
func withoutTalkOfChecks(_ text: String) -> String {
    let own =
        "\\b(the|my|that|this|your) (sentence|wording) (is|was|stays?|stands?|still) ?(right|correct|true|fine|good|as it)?\\b|(?<!(said|says|wrote|that|told you|texted) )\\bI(['’]m| am|['’]ll| will|['’]ve| have)? ?(keep(ing)?|kept|stand by) (it|this|that|them|the (sentence|answer|wording)|my (sentence|answer|wording))\\b|\\bmy (last|previous|earlier|first) answer\\b"
    func has(_ part: String) -> Bool { part.range(of: own, options: [.regularExpression, .caseInsensitive]) != nil }
    guard has(text),
        !text.contains("“")
            || has(text.replacingOccurrences(of: "“[^”]*”|\"[^\"]*\"", with: "", options: .regularExpression))
    else { return text }
    // "I'm keeping my answer: Hugo got in."
    if let colon = text.range(of: ": "), has(String(text[..<colon.lowerBound])), !has(String(text[colon.upperBound...]))
    {
        return String(text[colon.upperBound...])
    }
    // Only the end of the sentence goes, from the comma on.
    var parts = text.components(separatedBy: ", ")
    while let last = parts.last, has(last) { parts.removeLast() }
    return parts.isEmpty || parts.contains(where: has) ? "" : parts.joined(separator: ", ") + "."
}

/// If an answer says with whom the user does something: "You are doing it with Ana", or "Yes" to "am I doing it with
/// Ana".
/// "You talked with Ana about the flat" is none.
func namesPartner(_ answer: String, _ question: String) -> Bool {
    func has(_ pattern: String, _ text: String) -> Bool { text.range(of: pattern, options: .regularExpression) != nil }
    let question = question.lowercased()
    guard !has("\\b(talk|chat|spoke|speak|text|wrot|writ|call)\\w*\\b", question),
        has(
            whoAsks + "|\\b(partner|teammate)s?\\b|\\bwith who|^\\W*(am|are|was|were|will) (i|we)\\b.*\\bwith\\b",
            question),
        !has("^\\W*(No\\b|The saved data|Nobody|Nothing|I['’]m not|You (are|were)(n['’]t| not))", answer)
    else { return false }
    return has("\\b(with \\p{Lu}|partner|together)", answer) || has("^\\W*Yes\\b", answer)
}

func speaksOfPaying(_ text: String) -> Bool {
    text.range(of: "\\b(pay|paid|spen[dt]|owe)", options: [.regularExpression, .caseInsensitive]) != nil
}

/// Words of a question about a plan that don't say which plan.
let planWords: Set = [
    "am", "doing", "going", "coming", "joining", "taking", "entering", "partner", "partners", "teammate", "teammates",
    "team", "together", "still", "plan", "plans", "planning", "with",
]

/// "yes im in". "Sorry i cant do it with you" and "wanna do it with me?" are no yes.
func agrees(_ whole: String) -> Bool {
    let text = whole.replacingOccurrences(
        of: "\\b(partners?|team|pair)\\b", with: "", options: [.regularExpression, .caseInsensitive])  // "bring a partner"
    func has(_ pattern: String) -> Bool {
        text.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil
    }
    // "My partner for the cup is Fern" and "Fern is my partner".
    let isNamed =
        whole.range(
            of: "\\bmy (partner|teammate) for( \\w+){1,5} is \\w+\\W*$|\\bis (my|ur|your) (partner|teammate)\\b",
            options: [.regularExpression, .caseInsensitive]) != nil
    return (has(togetherWords) || isNamed) && !saysNo(text)
        && !has(
            "\\?\\s*$|^\\W*((so|hey|yo|and|or|but|ok(ay)?) )*(wanna|want to|do (u|you)|does|did|can|could|should|shall|will|would|are|r|is|who|how about|what about)\\b"
        )
}

/// What a message has in it if two do something together, or one of them says yes to it.
let togetherWords =
    "\\b(with|together|partners?|team|pair|join\\w*|both|we|us|let['’]?s|yes+|yea+h?|yep|yup|yay|sure|ok(ay)?|deal|(i['’]?m|am|we['’]?re|count me) (in|down|coming|going|doing)|do it|of course|definitely)\\b|ด้วยกัน|ได้|ไป"

/// "Who am I doing the chess cup with", "is Ana still coming to the hike", "did Theo say yes".
let asksPlan =
    "\\bsa(y|id) yes\\b|\\bin for\\b|\\bdropp?(ed|ing)? out\\b|\\bstill (on|in|up)\\b|\\bcancell?ed\\b|\\bwith\\b|\\b(partner|teammate)s?\\b|\\bteam\\b|\\btogether\\b|\\b(agree|plan)\\w*\\b|\\b(am|are|is|was|were|who['’]?s|whos)\\b.*\\b(doing|going|coming|joining|taking|entering)\\b"
let whatISaw = "\\bi (just |have |had |already )?(looked at|look at|saw|seen|opened|read|watched|found|visited)\\b"
let whoAsks =
    "^\\W*(\\p{L}+ ){0,5}(who([’']?s)?\\b(?!( is)? (my|the|that|this)\\b)|which (of (my|the|our|them|these|those)\\b|(people|friends|ones)\\b)|every(one|body) (that|who)\\b)"
func firstName(_ name: String) -> String? { name.lowercased().split { !$0.isLetter }.first.map(String.init) }

/// Says itself that it is not certain.
func isOpinion(_ text: String) -> Bool {
    text.range(
        of:
            "\\b(almost certainly|(most |very )?(probably|likely)|maybe|perhaps|might|may (be|have)|seems?|seemed|sounds?|sounded|looks? like|looked like|i think|i['’]d say|my (guess|reading)|not sure|unclear|not clear)\\b",
        options: [.regularExpression, .caseInsensitive]) != nil
}
let onlyLikely = "is likely, and not sure."
let noHint =
    "names no message or page that hints at it. Name the hints, look for some, or say that there is nothing to go on."
let tooPrivate =
    "is a guess about something private. Never guess about health, religion, politics, or who somebody loves. Say only that it is not saved."
func unsure(_ text: String, _ word: String) -> String {
    word + " "
        + (text.range(of: "^(You|Your|Yes|Yep|Yeah|Yup|Yea|No|The|It|She|He|They)\\b", options: .regularExpression)
            != nil ? text.prefix(1).lowercased() + text.dropFirst() : text)
}

func sentences(_ text: String) -> [String] {
    text.replacingOccurrences(of: "(?<=[.!?)])\\s+(?=\\p{Lu})", with: "\n", options: .regularExpression).split(
        separator: "\n"
    ).map(String.init)
}

/// The answer after a check. Nil if the reply is about the check: without the marks, or if it does not begin with
/// something saved, and the old one did.
func corrected(_ reply: String, instead old: String) -> String? {
    guard let found = reply.firstMatch(of: #/<answer>([\s\S]+?)</answer>/#) else { return nil }
    let new = String(found.1).replacingOccurrences(of: "Answer:", with: "").trimmingCharacters(
        in: .whitespacesAndNewlines)
    // "The note is right that this is weak, so I corrected it" is said to the check, and not to the user.
    let toCheck =
        "\\b(the|this|that|your|a) (note|check|checker|correction|objection|remark|feedback|sentence|wording)s?\\b|\\bI(['’]ve| have|['’]m| am)? ?(just |now |also )?(correct(ed|ing)?|fix(ed|ing)?|chang(ed|ing)|revis(ed|ing)|rewr(ote|itten|iting)|reword(ed|ing)|remov(ed|ing)|re-?check(ed)?|double-?checked|looked again|kept|keeping|overstated|misread|misstated|was wrong)\\b|\\b(my|the) (first|earlier|previous|last|original|old|corrected|revised) (answer|reply|version|claim)\\b|\\b(apolog(y|ies|i[sz]e)|my (mistake|bad)|good (catch|point)|you['’]?( a)?re right)\\b|^\\W*(I['’]m |so )?sorry\\b"
    func talks(_ text: String) -> Bool {
        text.replacingOccurrences(of: "“[^”]*”|\"[^\"]*\"", with: "", options: .regularExpression).range(
            of: toCheck, options: [.regularExpression, .caseInsensitive]) != nil
    }

    func begins(_ text: String) -> Bool { sentences(text).first?.contains(#/\b[mp]\d+\b/#) == true }
    let before = (old.components(separatedBy: "Answer:").last ?? old).trimmingCharacters(in: .whitespacesAndNewlines)
    // "I was wrong" can be what it thinks of the user's story.
    var toUser = new
    _ = takeOpinion(from: &toUser)
    return new.isEmpty || talks(toUser) && !talks(before)
        || begins(before) && !begins(new)
            && new.range(of: isUnsaid + "|^\\W*(Yes|No|Probably|Maybe|Almost)\\b", options: .regularExpression) == nil
        ? nil : new
}

func withoutIDs(_ text: some StringProtocol) -> String {
    text.replacingOccurrences(of: "\\s*[(\\[](?:[mp]\\d+[,; ]*(?:and )?)+[)\\]]", with: "", options: .regularExpression)
        // "(2 minutes, p14)" and "(p14, 2 minutes)"
        .replacingOccurrences(
            of: "[,;]? *(?:and )?\\b[mp]\\d+(?:[,; ]+(?:and )?[mp]\\d+)*(?=[)\\]])", with: "",
            options: .regularExpression
        )
        .replacingOccurrences(of: "(?<=[(\\[])(?:[mp]\\d+[,; ]+)+", with: "", options: .regularExpression)
        .trimmingCharacters(in: .whitespaces)
}

private let formWords: Set<String> = [
    "list", "lists", "listed", "table", "tables", "spreadsheet", "spreadsheets", "row", "rows", "column", "columns",
    "bullet", "bullets", "points", "csv",
]

/// They name no topic, person, place or time.
private let fillerWords = Set(
    "show give make put turn write can could would you u pls plz please me us it that this them those these of in into as a an the to form format again now bro man ok okay and but just i want wanna instead out get with thing same"
        .split(separator: " ").map(String.init))
let wholeWords: Set<String> = [
    "all", "everything", "every", "one", "full", "whole", "complete", "entire", "rest", "tell", "name", "send",
]

/// "Give me in list" or "show me all of them in a table" is about what was just listed. With any other word it is a new
/// question:
/// "compare the two ropes in a table" got the videos of the question before.
func wantsSameList(_ question: String) -> Bool {
    let words = question.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init)
    return words.contains {
        formWords.contains($0)
            || ["all", "every", "everything", "full", "whole", "complete", "entire", "rest"].contains($0)
    }
        && words.allSatisfy { formWords.contains($0) || fillerWords.contains($0) || wholeWords.contains($0) }
}

/// "Show me that in a list" and "as a table please": nothing but words for the form, so it can only be the last answer
/// again. Not if any other word is in it, also "all" and "more": then it can be another question.
func onlyAnotherForm(_ question: String) -> Bool {
    let words = question.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init)
    return words.contains(where: formWords.contains)
        && words.allSatisfy { formWords.contains($0) || fillerWords.contains($0) }
}

/// "It is already shown, so I haven't repeated it" is no answer to somebody who asks for the list, and it stands right
/// below.
func withoutExcuse(_ said: String) -> String {
    var parts = said.components(separatedBy: "Answer:")
    parts[parts.count - 1] = parts.last!.replacingOccurrences(
        of:
            "[^.!?\\n]*\\b(already (been )?(shown|listed|given|above|below)|(haven['’]t|have not|didn['’]t|did not|won['’]t|will not|don['’]t) repeat(ed)?)\\b[^.!?\\n]*[.!?]?",
        with: "", options: [.regularExpression, .caseInsensitive])
    return parts.joined(separator: "Answer:")
}

/// "Which 3 apps did I use most" and "my top 5 videos": the answer has them, and all the others are not asked for.
func asksForFew(_ question: String) -> Bool {
    let number = "(\\d{1,2}|two|three|four|five|six|seven|eight|nine|ten)"
    return question.range(
        of:
            "\\btop \(number)\\b|\\b(which|what|the|my) \(number) \\b.*\\b(most|least|longest|best|biggest|last|latest|newest|first)\\b|\\b(last|latest|first|newest|most \\w+|longest) \(number)\\b(?! (hours?|days?|weeks?|months?|minutes?))",
        options: [.regularExpression, .caseInsensitive]) != nil
}

/// "Which page had the price", "when did it start" and "did I": one thing is asked for, and a list was only the way to
/// it. Only if this is plain, because a list too many is better than one that is missing.
func asksForOne(_ question: String) -> Bool {
    func has(_ pattern: String) -> Bool {
        question.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil
    }
    return has(
        "^\\W*(?:(?:and|so|but|yo|bro|ok|hey|wait|lol) )*(when|where|why|how (much|long|old|far|do|does|did|is|was|come)|what time|what['’]?s the|what (is|was) the|did|do|does|is|was|has|have|had|can|could|should|will|(the )?(cheapest|best|last|latest|first|longest|oldest|newest)|(which|what) (?!(?:\\w+ ){0,2}\\w+s\\b)(?:\\w+ ){1,3}(had|has|was|is|did|said|says|costs?)|(which|what) (?!(?:\\w+ ){0,1}\\w+s\\b)(?:\\w+ ){1,2}(did|do|have) (i|we|you|he|she|they))\\b|\\bwh(ich|at) one\\b"
    )
        && !has("\\b(all|every|everything|each|list)\\b")
}

/// If a saved line has every number of a sentence, or one of its names if it has no number. "Bram paid 40" is not in a
/// message of Ana.
func hasExactly(_ line: String, _ sentence: String, names: [String], of owner: String) -> Bool {
    let line = " " + line.lowercased() + " "
    func has(_ word: String) -> Bool {
        line.range(
            of: "(?<![\\p{L}\\p{N}])" + NSRegularExpression.escapedPattern(for: word.lowercased())
                + "(?![\\p{L}\\p{N}])", options: .regularExpression) != nil
    }
    let numbers = sentence.matches(of: #/\d+(?:[:.,]\d+)*/#).map { String($0.0) }
    let words = sentence.split { !$0.isLetter }.map(String.init)
    let first = Set(names.compactMap(firstName))
    if !numbers.isEmpty {
        let people = words.map { $0.lowercased() }.filter(first.contains)
        let from = Set(owner.lowercased().split { !$0.isLetter }.map(String.init))
        return numbers.allSatisfy(has) && (people.isEmpty || people.contains { has($0) || from.contains($0) })
    }
    return words.enumerated().contains { place, word in
        word.count > 2 && (place > 0 && word.first!.isUppercase || first.contains(word.lowercased())) && has(word)
    }
}

/// Words between “ and ” are the exact ones. If nothing has them, they stay, but not as a quote.
func withoutFalseQuotes(_ text: String, in given: [String]) -> String {
    func plain(_ text: some StringProtocol) -> String {
        text.lowercased().split { !$0.isLetter && !$0.isNumber }.joined(separator: " ")
    }
    let known = given.map(plain)
    return text.replacing(#/“([^”\n]+)”/#) { found in
        let parts = found.1.replacing("...", with: "…").split(separator: "…").map(plain)
        return plain(found.1).split(separator: " ").count < 3
            || parts.allSatisfy { part in known.contains { $0.contains(part) } } ? String(found.0) : String(found.1)
    }
}

/// The sentences that state something and have no saved item behind them. An opinion, a question back, what you told
/// Ask and what was only counted need none.
func unmatched(_ answer: Answer, _ library: Library) -> String? {
    guard !answer.isGuess, answer.told == nil, answer.groups.isEmpty,
        !answer.looked.contains(where: { $0.hasPrefix("count_days") || $0.hasPrefix("add_time") })
    else { return nil }
    func words(_ text: String) -> Set<Substring> {
        Set(text.lowercased().split { !$0.isLetter }.filter { $0.count > 2 && !smallWords.contains(String($0)) })
    }
    let told = library.statements.reduce(into: Set<Substring>()) { $0.formUnion(words($1.words)) }
    let rows = (answer.table.map { $0.rows + $0.unclear + $0.unlikely } ?? [])
    let hasAppTimes = answer.looked.contains { $0.hasPrefix("activity") }
    let bare = answer.written.filter { one in
        one.evidence.isEmpty && one.messages.isEmpty && !isOpinion(one.text) && !saysNothingSaved(one.text)
            && !(hasAppTimes && hasDuration(one.text)) && !one.text.hasSuffix("?")
            && words(one.text).isDisjoint(with: told)
            && one.text.range(
                of: isUnsaid
                    + "|^\\W*I\\b|\\b(hidden|not saved)\\b|^\\W*(there (is|are|was|were)( no|n['’]t| not)|no|none|nothing|nobody)\\b|(\\b(no|not|never|nothing|nobody)|n['’]t)\\b.*\\b(wr[io]te|written|sa(y|id|ys|ved)|mention\\w*|f[io]u?nd|t[eo]ld?l?|about)\\b|\\b(makes|adds? up to|comes to|in total|in all|altogether)\\b",
                options: [.regularExpression, .caseInsensitive]) == nil
    }
    guard let first = bare.first, !rows.contains(where: { $0.evidence != nil }) else { return nil }
    return bare.count == answer.written.count
        ? "I couldn’t match this to a saved item."
        : "I couldn’t match this part to a saved item: “\(first.text.prefix(80))”"
}

/// What Claude thinks of it, from "Opinion:" until the next line of the form, and the answer without it.
func takeOpinion(from said: inout String) -> String {
    guard
        let found = said.firstMatch(
            of:
                #/(?m)^[^\w\n]*Opinion:[ \t]*([\s\S]*?)(?=\n\W*(?:Answer|Rows|Table|Timeline|Bars|Connections|Steps|Not clear|Probably not|Meant|Or|Told|List):|(?![\s\S]))/#
        )
    else { return "" }
    let view = found.1.replacing(#/\s*\n\s*/#, with: " ").replacingOccurrences(of: "**", with: "").trimmingCharacters(
        in: .whitespaces)
    said.removeSubrange(found.range)
    return view
}

/// "not clear" or "probably not", for the small line at the end.
func asideOf(_ line: String) -> String? {
    line.range(of: "^\\W*(Not clear|Unclear|Probably not):", options: [.regularExpression, .caseInsensitive]).map {
        line[$0].lowercased().contains("clear") ? "not clear" : "probably not"
    }
}

/// Two sources that do not rest on each other: a page that says who got in and has the name, and a message with that
/// person or by the user that says it too. That is a plain yes. A question is no source, and neither is a list of
/// everybody who applied: false if that is all there is, and nil if this can't tell.
func agree(_ cited: [String], on name: String, in text: String, _ library: Library) -> Bool? {
    func has(_ pattern: String, _ text: String) -> Bool {
        text.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil
    }
    guard let first = firstName(name), first.count > 2 else { return nil }
    // Of two with this first name, the whole name has to stand there, and two with the same whole name can't be told
    // apart.
    let namesakes = library.people.filter { !$0.isGroup && firstName($0.name) == first }
    let exact = namesakes.filter { text.lowercased().contains($0.name.lowercased()) }
    guard namesakes.count < 2 || exact.count == 1 else { return nil }
    let person = namesakes.count == 1 ? namesakes[0] : exact.first
    let called = namesakes.count > 1 ? person!.name.lowercased() : first
    func names(_ line: String) -> Bool {
        has("(?<!\\p{L})" + NSRegularExpression.escapedPattern(for: called) + "(?!\\p{L})", line)
    }
    let told = cited.compactMap { library.message($0) }
    let pages = cited.compactMap { id in
        library.thing(id).flatMap { index in
            library.things[index].page.map {
                (
                    title: library.things[index].name,
                    all: library.things[index].name + "\n" + pageForClaude($0, about: [], limit: .max)
                )
            }
        }
    }
    let later = "\\b((?-i:will|may)|shall|later|soon|if|can|to be|until|pending)\\b"
    let applied =
        "\\b(appl(y|ied|icants?|ications?)|regist\\w+|candidates?|nominees?|waitlist\\w*|waiting list|rejected|not (selected|accepted|admitted))\\b"
    guard !told.contains(where: { saysNo($0.message.text) }),
        told.contains(where: { one in
            (person?.accounts.contains { $0.id == one.account } == true || names(one.message.text))
                && !has(
                    "\\?|^\\W*(did|do|does|have|has|are|is|was|were|am|who|what|when|if)\\b|\\b(did|have|are|were) (u|you|i|he|she|they)\\b",
                    one.message.text)
                && has(
                    "\\b(yes+|yea+h*|yep|yup|ya+y+|congrat\\w*|made it|(got|get|gets|gotten|getting) (\\w+ )?in(to)?(?! (class|bed|trouble|the (car|bus|shower|house)))|accepted|selected|admitted|chosen|picked|qualified|won)\\b|\\b(i['’]?m|am|are|is|was|were|all) in\\W*$",
                    one.message.text)
        })
    else {
        return pages.contains { has(applied, $0.all) }
            && has("\\b(got|in|into|accepted|selected|admitted|list(ed)?|made it)\\b", text) ? false : nil
    }
    return pages.contains { title, all in
        all.split(separator: "\n").contains { names(String($0)) }
            // "Selected swimmers will be told later" names nobody who got in.
            && (all.split(separator: "\n").contains {
                has(
                    "\\b(got in|(?<!not )(?<!be )(accepted|selected|admitted|qualified|chosen)|winners?|finalists?)\\b",
                    String($0)) && !has(later, String($0))
            } || has("\\bresults?\\b", title) && !has(later, title))
            && !has(applied, all)
    } ? true : nil
}

/// If it asks who got in, and the line does not say that nobody did, or that it is not sure.
private func asksForEverybody(_ question: String, _ line: String) -> Bool {
    func has(_ pattern: String, _ text: String) -> Bool {
        text.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil
    }
    return has("\\b(who\\w*|people|friends|ones|every(one|body))\\b", question)
        && has(
            "\\b(got|get|gets|gotten|getting|made it) (in|into)\\b|\\bmade it\\b|\\b(accepted|selected|admitted|qualified|chosen|picked)\\b",
            question)
        && !has(
            "\\b(most|least|best|worst|first|or|\\w{3,}est|not|never|fail\\w*|miss(ed|es|ing)?)\\b|n['’]?t\\b|"
                + notYet, question)
        && !has("\\b(nobody|none|no one|no-one|noone|not|no|never|yet|only|just)\\b|n['’]t\\b|" + notYet, line)
        && !saysNo(line) && !isOpinion(line)
}

/// If its reason says a sure yes.
func isSure(_ row: AnswerTable.Row) -> Bool {
    func has(_ pattern: String, _ text: String) -> Bool {
        text.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil
    }
    if row.cells[1].hasPrefix("you told me") { return false }  // Claude may name them, and the app never does
    return !row.cells[0].isEmpty
        && has(
            "\\b(got|made it|accepted|selected|admitted|qualified|chosen|picked|yes|congratulated|wrote it|on the (\\w+ )?list|list has)\\b",
            row.cells[1])
        && !isOpinion(row.cells[1]) && !saysNo(row.cells[1])
        && !has(
            "\\b(may|could|hop(e|es|ed|ing)|wish\\w*|wants?|wanted|waiting|waitlist\\w*|if|guess\\w*|think|thinks|thought|only|asks?|appl(y|ied|ying|icants?))\\b|"
                + notYet, row.cells[1])
}

/// Something that is said, and not asked or wished for: "bro Bo also got in".
func isStatement(_ text: String) -> Bool {
    // "It was Sam right" asks.
    text.range(
        of:
            "\\b(right|correct|yeah|yes|no|huh|eh|innit|or not|(isn|wasn|didn|doesn|aren)['’]?t (it|he|she|they|i|we|that))\\W*((bro|man|lol|tho)\\W*)*$",
        options: [.regularExpression, .caseInsensitive]) == nil
        && text.split(whereSeparator: \.isWhitespace).count > 2
        && text.range(
            of:
                "\\?|^\\W*((bro|no|and|ok|but|so|uh|hey|man|pls|please)\\W+)*(wh?ats?|who\\w*|how|when|where|which|why|do|did|does|is|are|was|were|can|could|will|would|show|give|tell|list|make|find|open|search|explain|try|im talking|i['’]?m talking|i mean|the)\\b",
            options: [.regularExpression, .caseInsensitive]) == nil
}

/// "Almost got in", "will get in", "got in last year" and "accepted, then rejected" are no "got in".
private let notYet =
    "\\b(reject\\w*|den(y|ied)|declin\\w*|almost|nearly|(?-i:will)|wait\\w*|reserves?|standby|backup|last|previous(ly)?|used to)\\b"

/// The first line of an answer to "who got in": what Claude wrote, and everybody whose row says a sure yes and who
/// isn't named in it.
/// Any other question keeps the line of Claude: "Sam is coming" with a row "Kit, at work" does not mean that Kit comes
/// too.
func withEverybody(_ line: String, _ rows: [AnswerTable.Row], _ question: String) -> String {
    func has(_ pattern: String, _ text: String) -> Bool {
        text.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil
    }
    guard asksForEverybody(question, line) else { return line }
    let firsts = rows.compactMap { firstName($0.cells[0]) }
    func isNamed(_ name: String) -> Bool {
        let first = firstName(name) ?? name.lowercased()
        let called = firsts.filter { $0 == first }.count > 1 ? name : first
        return has("(?<!\\p{L})" + NSRegularExpression.escapedPattern(for: called) + "(?!\\p{L})", line)
    }
    let sure = rows.filter(isSure).map { $0.cells[0] }
    let missing = sure.filter { !isNamed($0) }
    guard !missing.isEmpty else { return line }
    if !rows.contains(where: { isNamed($0.cells[0]) }) {
        let numbers = ["Two", "Three", "Four", "Five", "Six", "Seven", "Eight", "Nine", "Ten"]
        // "Some got in." and a wrong count say less than the names.
        if sure.count == rows.count, sure.count > 1,
            has("^\\W*(\\d+|some|several|many|a few|these|they|here|\(numbers.joined(separator: "|")))\\b", line)
        {
            return "\(sure.count < 11 ? numbers[sure.count - 2] : "\(sure.count)") people: \(list(sure))."
        }
        return line.trimmingCharacters(in: CharacterSet(charactersIn: " .:!")) + ": \(list(missing))."
    }
    return line.trimmingCharacters(in: CharacterSet(charactersIn: " .!")) + ", and also \(list(missing))."
}

/// The same, with "maybe" for each person who stands only in a saved picture. They never count as sure.
func withPictured(_ line: String, _ rows: [AnswerTable.Row], _ question: String) -> String {
    func has(_ pattern: String, _ text: String) -> Bool {
        text.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil
    }
    let pictured = rows.filter { $0.cells[1].hasPrefix(inPicture) }.map { $0.cells[0] }
    let others = rows.filter { !$0.cells[1].hasPrefix(inPicture) }
    guard !pictured.isEmpty else { return withEverybody(line, rows, question) }
    let firsts = rows.compactMap { firstName($0.cells[0]) }
    func pattern(_ name: String) -> String {
        let first = firstName(name)
        let isAlone = first.map { one in firsts.filter { $0 == one }.count < 2 } ?? false
        return "(?<!\\p{L})(" + NSRegularExpression.escapedPattern(for: name)
            + (isAlone ? "|" + NSRegularExpression.escapedPattern(for: first!) : "") + ")(?!\\p{L})"
    }
    let asksForAll = asksForEverybody(question, line)
    if asksForAll, !rows.contains(where: { has(pattern($0.cells[0]), line) }) {
        let sure = others.map { $0.cells[0] }
        let numbers = ["One", "Two", "Three", "Four", "Five", "Six", "Seven", "Eight", "Nine", "Ten"]
        guard others.allSatisfy(isSure) else { return line + " Maybe \(list(pictured)): seen only in a saved picture." }
        if sure.isEmpty { return "Maybe \(list(pictured)), seen in a saved picture." }
        return
            "\(sure.count < 11 ? numbers[sure.count - 1] : "\(sure.count)") \(sure.count == 1 ? "person" : "people"), and maybe \(pictured.count == 1 ? "one" : "\(pictured.count)") more: \(list(sure)), and maybe \(list(pictured)), seen in a saved picture."
    }

    var text = withEverybody(line, rows, question)
    var added: [String] = []
    for name in pictured {
        if let range = text.range(of: pattern(name), options: [.regularExpression, .caseInsensitive]) {
            guard !text[..<range.lowerBound].lowercased().hasSuffix("maybe ") else { continue }
            text.replaceSubrange(
                range,
                with: (range.lowerBound == text.startIndex ? "Maybe " : "maybe ") + text[range]
                    + (text.contains("picture") ? "" : " (seen in a saved picture)"))
        } else if asksForAll {
            added.append(name)
        }
    }
    return added.isEmpty
        ? text
        : text.trimmingCharacters(in: CharacterSet(charactersIn: " .!"))
            + ", and maybe \(list(added)), seen in a saved picture."
}

/// If all that is named for this person is a saved picture. Who else is known from a chat or page that is named too, is
/// not marked.
func isOnlyInPicture(_ name: String, _ cited: [String], _ library: Library) -> Bool {
    let others = cited.filter { library.evidence($0)?.picture == nil }
    guard others.count < cited.count else { return false }
    guard let first = firstName(name) else { return others.isEmpty }
    // "Sam Lee" in a chat says nothing about "Sam Park" in a picture.
    let words =
        "(?<!\\p{L})((?i:\(NSRegularExpression.escapedPattern(for: name)))(?!\\p{L})|(?i:\(NSRegularExpression.escapedPattern(for: first)))(?!\\p{L})(?! \\p{Lu}\\p{Ll}))"
    func has(_ text: String) -> Bool { text.range(of: words, options: .regularExpression) != nil }
    return !others.contains { id in
        if let one = library.message(id) { return has(one.name) || has(one.message.text) }
        guard case .page(let hit)? = library.evidence(id)?.source else { return false }
        return ([hit.name] + hit.moments.map(\.capture.text)).contains(where: has)
    }
}
let inPicture = "In a saved picture"

/// "Bo Berg and maybe Mina Park (seen in a saved picture) got in".
private func markPictures(_ text: String, _ cited: [String], _ question: String, _ library: Library) -> String {
    var text = text
    let written = text.matches(of: #/\p{Lu}[\p{L}'’-]+(?: \p{Lu}[\p{L}'’-]+)+/#).map { String($0.0) }.filter {
        !question.lowercased().contains($0.lowercased()) && !$0.hasPrefix("In ")
    }

    var known = library.names
    for name in library.names { if let first = name.split(separator: " ").first { known.append(String(first)) } }
    known.removeAll { $0.count < 2 || $0.first?.isUppercase != true }
    var done: Set<String> = []
    for name in (written + known).sorted(by: { $0.count > $1.count })
    where !done.contains(where: { $0.contains(name) }) && isOnlyInPicture(name, cited, library) {
        guard
            let range = text.range(
                of: "(?<![\\p{L}\\p{N}])(?<!maybe )(?<!Maybe )" + NSRegularExpression.escapedPattern(for: name)
                    + "(?![\\p{L}\\p{N}])", options: .regularExpression)
        else { continue }
        done.insert(name)
        let isFirst = range.lowerBound == text.startIndex
        text.replaceSubrange(
            range,
            with: (isFirst ? "Maybe " : "maybe ") + name
                + (text.lowercased().contains("picture") ? "" : " (seen in a saved picture)"))
    }
    return text
}

/// "Yes", "Paid" or "Not known": one or two words of which only the first is large can be anything, and a table needs
/// them.
func isPlain(_ cell: String) -> Bool {
    [
        "yes", "no", "not known", "unknown", "done", "open", "paid", "not paid", "bought", "not bought", "none",
        "today", "yesterday", "tomorrow",
    ].contains(cell.lowercased())
}

/// "Is it 1,450?" is no proof that it is 1,450. A day may come from the question, and so may a number that is told to
/// be wrong or not saved.
private func repeatsNumber(_ sentence: String, of question: String, _ given: [String]) -> Bool {
    func numbers(_ text: String) -> Set<String> {
        Set(
            text.replacingOccurrences(of: "(?<=\\d),(?=\\d)", with: "", options: .regularExpression).matches(
                of: #/\d+/#
            ).map { String($0.0) })
    }
    let months = "(jan|feb|mar|apr|may|jun|jul|aug|sep|oct|nov|dec)[a-z]*"
    let days = "\\b\\d{1,2}(st|nd|rd|th)?( of)? \(months)|\(months) \\d{1,2}\\b|\\b20\\d\\d\\b"
    let asked = numbers(
        question.replacingOccurrences(of: days, with: "", options: [.regularExpression, .caseInsensitive]))
    guard sentence.range(of: "n['’]t\\b|\\b(not|no)\\b", options: [.regularExpression, .caseInsensitive]) == nil else {
        return false
    }
    return !numbers(sentence).intersection(asked).isSubset(
        of: given.reduce(into: Set<String>()) { $0.formUnion(numbers($1)) })
}

/// Leaves out a sentence with a number or name that no result has. Nil if nothing is left.
func checked(
    _ reply: String, _ question: Question, given: [String], looked: [String], earlier: [Answer], isGuess: Bool,
    _ library: Library, dropped: inout [(text: String, why: String)]
) -> Answer? {
    var answer = Answer(question: question.text, read: question)
    var ids: [String] = []
    (answer.looked, answer.isGuess) = (looked, isGuess)
    // The notes make it think before it answers. Its own way of thinking took 90 seconds for a short page.
    var reply = reply.replacingOccurrences(of: "**", with: "")
    // Now and then it writes its answer again and again.
    if let start = reply.range(of: "Answer:") {
        answer.thoughts = reply[..<start.lowerBound].replacingOccurrences(of: "Notes:", with: "").trimmingCharacters(
            in: .whitespacesAndNewlines)
        reply = reply[start.upperBound...].components(separatedBy: "Answer:")[0].trimmingCharacters(
            in: .whitespacesAndNewlines)
        // After an empty line Qwen goes on about other things. Claude gives each person a paragraph or a line with a
        // dash, and all of them count.
        if library.isSending {
            reply = reply.replacingOccurrences(
                of: "(?m)^\\s*([-*•]|\\d{1,2}[.)])\\s+", with: "", options: .regularExpression)
        } else {
            reply = reply.components(separatedBy: "\n\n")[0]
        }
    } else if reply.hasPrefix("Notes:") {
        return nil
    }
    let mayCite = Set(
        given.flatMap { $0.matches(of: #/(?m)(?:^|, the last: |\(This answers )\[([mp]\d+)\]/#).map { String($0.1) } }
            + (earlier.last?.grounds ?? []).compactMap {
                library.name($0)?.split(separator: " ").first.map(String.init)
            })
    let given = given.map { $0.replacingOccurrences(of: "\\[[mp]\\d+\\]", with: "[]", options: .regularExpression) }
    let known = given + given.map(thaiNumbers) + [question.text] + earlier.suffix(3).map(\.headline)
    let seen = mayCite.sorted()
    let timed =
        looked.last { $0.hasPrefix("add_time") }?.matches(of: #/\bp\d+\b/#).map { String($0.0) }.filter {
            library.evidence($0) != nil
        } ?? []
    let opened = Array(
        Set(looked.compactMap { $0.firstMatch(of: #/^open .*id: (p\d+)$/#).map { String($0.1) } } + timed)
    ).sorted()
    var proofs: [String: String] = [:]
    let parts = reply.replacingOccurrences(
        of: "(?<=[.!?”)])\\s+(?=[\\p{Lu}“\"])", with: "\n", options: .regularExpression
    ).split(separator: "\n")
    func citedIn(_ part: Substring) -> [String] {
        part.matches(of: #/\b[mp]\d+\b/#).map { String($0.0) }.filter { mayCite.contains($0) }
    }
    for (place, part) in parts.enumerated() {
        // Only what it was given can prove anything. "Kit got in. You told Kit yes (m3)": the reason after it has the
        // message for both.
        var cited = citedIn(part)
        if cited.isEmpty, library.isSending, let next = parts[(place + 1)...].first(where: { !citedIn($0).isEmpty }) {
            cited = citedIn(next)
        }

        var text = withoutIDs(part)
        // "As p14 shows": the user has never seen that number. A product with such a name stands in the saved text.
        for id in Set(cited)
        where text.range(of: "\\b\(id)\\b", options: .regularExpression) != nil
            && !known.contains(where: { $0.range(of: "\\b\(id)\\b", options: .regularExpression) != nil })
        {
            let name =
                id.hasPrefix("m")
                ? "a message" : library.evidence(id).map { "“\(library.title($0.title, $0.text))”" } ?? "a page"
            text = text.replacingOccurrences(
                of: "\\b\(id)\\b", with: NSRegularExpression.escapedTemplate(for: name), options: .regularExpression)
        }
        text = library.withNames(withoutTalkOfChecks(text), question.text)
        if library.isSending { text = text.replacing(#/^([^|“”]{1,60}?) \| /#) { "\($0.1): " } }
        if let last = text.last, !".!?”\"".contains(last) { text += "." }
        guard text.count > 1, answer.written.count < (library.isSending ? 60 : 6),
            !answer.written.contains(where: { $0.text == text })
        else { continue }
        // For Claude only a person that no result has is left out. All else that fails is told with how sure it is.
        var doubt: String?
        var isQuote = false
        // The time it is now is told to Qwen, but is no source: with it, "9 rooms" would be true at 21:00.
        let isKnown = claudeKnows(text, in: known) && !repeatsNumber(text, of: question.text, given)
        // A number that nothing has: one that can be counted from the sources is only not sure, and else the source
        // tells its own.
        if !isKnown, library.isSending, claudeKnows(text.replacing(#/\d+/#, with: ""), in: known) {
            let messages = cited.compactMap { library.message($0) }
            let lines = cited.compactMap { id in
                library.message(id) == nil ? library.proof(of: text, in: id)?.line : nil
            }
            let unknown = text.replacing(#/(\d),(\d)/#) { "\($0.1)\($0.2)" }.matches(of: #/\d+/#).map { String($0.0) }
                .filter { !claudeKnows("Is \($0)", in: known) }
            if !unknown.isEmpty,
                canBeCounted(
                    unknown, in: text, from: messages.map(\.message.text) + lines,
                    written: messages.map(\.message.date), things: Set(citedIn(Substring(reply))).count)
            {
                doubt = "Maybe"
            } else if let own = messages.first(where: { $0.message.text.contains(where: \.isNumber) }) {
                (text, isQuote) = (library.quoted(own).text, true)
            } else if let line = lines.first(where: { $0.contains(where: \.isNumber) }) {
                (text, isQuote) = (
                    "What is saved: “\(unmarked(line.replacingOccurrences(of: "</?[A-Za-z!][^<>]{0,300}>|`+|\\*\\*|^\\s*#+\\s", with: "", options: .regularExpression)).prefix(200))”.",
                    true
                )
            }
        }
        guard isKnown || doubt != nil || isQuote else {
            dropped.append(
                (String(part), "has a name or number that no result has. Use only what the results say, or look it up.")
            )
            continue
        }
        let isOpen = isGuess || library.isSending && isOpinion(text)
        if isOpen, text.range(of: privateMatters, options: [.regularExpression, .caseInsensitive]) != nil {
            dropped.append((String(part), tooPrivate))
            continue
        }
        // "I'll send it" is not sent, and "my birthday" of Mina is not yours.
        let from =
            cited.isEmpty && library.isSending
            ? library.sources(of: part, in: reply) : cited.compactMap { library.message($0) }
        let told = from.map { one in
            var message = one.message
            message.text = message.text.replacingOccurrences(
                of: "\\bur\\b", with: "your", options: [.regularExpression, .caseInsensitive])
            return message
        }
        if !library.isSending, !isOpen, library.isOnlyOffered(text, cited: cited) {
            dropped.append(
                (
                    String(part),
                    "names something that the page only suggests, under words such as “You may also like”. The user did not choose, need or buy it."
                ))
            continue
        }

        var proof =
            isOpen
            ? .sure : library.proof(text, cited.isEmpty ? library.sources(of: part, in: reply) : from, question.text)
        // Who said what in a talk is told by the messages themselves.
        let isTalk =
            looked.contains { $0.hasPrefix("chat about") } && !from.isEmpty
            && text.range(
                of:
                    "\\b(said|says|told|asked|wrote|talked|mentioned|replied|answered|joked|complained|ranted|called|thought|wanted|discussed)\\b",
                options: .regularExpression) != nil
        if library.isSending, isQuote {
            proof = .sure
        } else if library.isSending, let own = library.denial(text, from, question.text) {
            (text, proof) = (own, .sure)
        } else if library.isSending, let own = library.saysNotWhat(text, from, question.text) {
            (text, proof) = (own, .sure)
        } else if library.isSending {
            if !isOpen, !isTalk {
                let agreed = library.named(in: text).flatMap { agree(cited, on: $0.name, in: text, library) }
                if agreed == true, !mixesOwners(text, told) {
                    doubt = nil
                } else if agreed == false {
                    doubt = "Maybe"
                } else if proof == .no || mixesOwners(text, told)
                    || mixesPeople(text, from, names: library.names) != nil
                {
                    doubt = "Maybe"
                } else if proof == .likely {
                    doubt = doubt ?? "Probably"
                }
            }
            // "I hope I get in" is no hint that they did: then their own words are told in its place.
            let isOnlyHoped =
                !from.isEmpty
                && from.allSatisfy {
                    $0.message.text.range(
                        of:
                            "\\b(hop(e|ing)|wish|want|will|i['’]?ll|gonna|going to|if|plan(s|ning)?|apply(ing)?|applied|try(ing)?)\\b|\\?\\W*$",
                        options: [.regularExpression, .caseInsensitive]) != nil
                }
            if proof == .no, !isOpen, !isTalk, isOnlyHoped {
                text = library.quoted(from[0]).text
            } else if let doubt, !isOpinion(text) {
                text = unsure(text, doubt)
            }
            proof = .sure
        }
        guard !answer.written.contains(where: { $0.text == text }) else { continue }
        guard proof == .sure else {
            dropped.append((String(part), proof == .no ? notDone : onlyLikely))
            continue
        }
        guard library.isSending || !mixesOwners(text, told) else {
            dropped.append(
                (String(part), "says that something is the user's, and in the messages it is somebody else's."))
            continue
        }
        if library.isSending, saysNothingSaved(text) {
            answer.written.append(Written(text: text, messages: []))
            continue
        }
        ids += cited.filter { !ids.contains($0) }
        // The items that say the most of this sentence. More than two is a pile that nobody reads. If it does not say
        // where it is from, that is looked for in the pages it was given, and one word in common is not enough.
        // Sometimes it names another message of the right chat, so all that it was given from that chat are looked at.
        let chats = Set(cited.compactMap { library.message($0)?.account })
        let given = seen.filter { id in library.message(id).map { chats.contains($0.account) || cited.isEmpty } == true
        }
        let sources = Array(
            Set(cited + given + (cited.isEmpty ? (opened.isEmpty ? seen.filter { $0.hasPrefix("p") } : opened) : []))
        ).sorted()
        var fits: [(id: String, line: String?, count: Int, isCited: Bool)] = []
        for id in sources {
            let found = library.proof(of: text, in: id)
            fits.append((id, found?.line, found?.count ?? 0, cited.contains(id)))
        }
        let most = fits.filter(\.isCited).map(\.count).max() ?? 0
        // Another message has to say two words more than the named one, or the model is right about it.
        // "I haven't sent it yet" shares the most words with "you sent it", and says the opposite.
        func isAgainst(_ id: String) -> Bool { library.message(id).map { contradicts($0.message.text, text) } ?? false }
        let hasClean = fits.contains { $0.isCited && $0.count > 0 && !isAgainst($0.id) }
        var best = fits.filter {
            $0.isCited
                ? !(hasClean && isAgainst($0.id)) : $0.count > (cited.isEmpty ? 1 : most + 1) && !isAgainst($0.id)
        }.sorted { ($0.count, $0.isCited ? 1 : 0) > ($1.count, $1.isCited ? 1 : 0) }.prefix(cited.isEmpty ? 1 : 2)
        if best.first?.isCited == false { best = best.prefix(1) }
        if library.isSending {
            if !cited.isEmpty {
                if most > 0 { best = best.filter(\.isCited).prefix(2) }
            } else {
                // Claude named nothing. Only one thing that has the exact name or number is taken for it, and nothing
                // is better than a guess.
                let exact = fits.filter {
                    $0.count > 1 && !isAgainst($0.id)
                        && hasExactly(
                            $0.line ?? "", text, names: library.names, of: library.evidence($0.id)?.title ?? "")
                }.sorted { $0.count > $1.count }
                best = exact.count > 1 && exact[0].count == exact[1].count ? [] : exact.prefix(1)
            }
        }
        // "Edda pays 160 euros": her message that she got into the class does not make its price what she pays. If she
        // wrote something about paying, such as "i'll pay half", that is told in her words beside those of the page.
        var person = library.named(in: text)
        var paying: Asked?
        var isPagePrice = false
        if !library.isSending, best.contains(where: { $0.id.hasPrefix("p") }), speaksOfPaying(text) {
            if person == nil, text.range(of: "^\\W*(she|he|they)\\b", options: [.regularExpression, .caseInsensitive]) != nil {
                person = library.named(in: question.text)
            }
            let price = Library.prices(text)
            let wrote = cited.compactMap { library.message($0) }
            if let person, !price.isEmpty, !library.hasNumber(of: text, person),
                !wrote.contains(where: { !price.isDisjoint(with: Library.numbers($0.message.text)) })
            {
                best = best.filter { $0.id.hasPrefix("p") }
                isPagePrice = text.range(of: "\\b(page|site|website|says)\\b", options: [.regularExpression, .caseInsensitive]) == nil
                paying = wrote.first { !$0.message.isMine && $0.name == person.name && speaksOfPaying($0.message.text) }
            }
        }
        // What a web page says about somebody you know is told as the words of that page, and not as a fact.
        if !best.isEmpty, best.allSatisfy({ library.evidence($0.id)?.picture != nil }) {
            if !text.lowercased().contains("picture") { text = "In a saved picture: \(text)" }
        } else if let page = best.first.flatMap({ library.evidence($0.id) }), best.allSatisfy({ $0.id.hasPrefix("p") }),
            !(library.isSending && fits.contains { $0.isCited && $0.count > 0 && $0.id.hasPrefix("m") }),
            let person, case .page(let hit) = page.source, hit.isWeb, !hit.isAIChat,
            !hit.isBeside, isPagePrice || !text.contains(page.title)
        {
            // Claude says whose page it is, or that is added.
            if library.isSending {
                let place = library.evidence(best[0].id)?.text ?? hit.key
                if !text.lowercased().contains(place.lowercased()),
                    text.range(
                        of: "\\b(page|site|website|post|article|list|blog|news|results)\\b",
                        options: [.regularExpression, .caseInsensitive]) == nil
                {
                    text = "A page on \(place) says: \(text)"
                }
            } else {
                text =
                    ownPages[hit.key].map { text.lowercased().contains($0.lowercased()) ? text : "\($0) says: \(text)" }
                    // The price of a class is not what your friend pays.
                    ?? (library.names(person, page: best[0].id, proving: text, best[0].line)
                        ? "The page “\(library.title(page.title, hit.key))” says: \(text)" : nil)
                    ?? library.pageLine(for: text, in: best[0].id).map { line in
                        let name = library.title(page.title, hit.key)
                        return "The page “\(name)” says: “\(line)”."
                            + (paying != nil || library.hasNumber(of: text, person)
                                ? "" : " I found no message from \(person.name) that says so.")
                    } ?? "The page “\(library.title(page.title, hit.key))” says this, not \(person.name): \(text)"
            }
        }
        if let paying {
            text += " \(paying.name) wrote: “\(quote(paying.message.text))”."
            best.append((id: "m\(paying.message.id)", line: nil, count: 0, isCited: true))
        }
        if library.isSending, library.named(in: question.text) == nil,
            question.text.range(of: whoAsks, options: [.regularExpression, .caseInsensitive]) != nil
        {
            text = markPictures(text, cited, question.text, library)
        }
        for one in best where proofs[one.id] == nil { proofs[one.id] = one.line }
        ids += best.map(\.id).filter { !ids.contains($0) }
        answer.written.append(
            Written(
                text: text, messages: best.compactMap { library.message($0.id)?.message.id },
                evidence: best.compactMap { library.evidence($0.id)?.id }))
    }
    // "Bring the blue folder", from a chat, needs no "a page recommends the gold one for 39": that is how a planted
    // advert gets in.
    let pages = Set(
        ids.compactMap { id in
            library.evidence(id).flatMap { one in
                if case .page(let hit) = one.source, hit.isWeb, !hit.isAIChat, ownPages[hit.key] == nil {
                    one.id
                } else {
                    nil
                }
            }
        })
    func isAdvert(_ one: Written) -> Bool {
        !one.evidence.isEmpty && one.messages.isEmpty && pages.isSuperset(of: one.evidence)
            && one.text.range(
                of:
                    "\\b(recommend\\w*|suggest\\w*|advis\\w*|advertis\\w*|offers?|on sale|discount|buy|order|you (should|could|can|may) (also )?(get|use|try|bring|take|visit|call))\\b",
                options: [.regularExpression, .caseInsensitive]) != nil
    }
    if answer.written.contains(where: { !$0.messages.isEmpty }) { answer.written.removeAll(where: isAdvert) }
    // A guess without a hint is made up.
    if isGuess, ids.isEmpty, let first = answer.written.first {
        dropped.append((first.text, noHint))
        return nil
    }
    guard !answer.written.isEmpty else { return nil }
    answer.headline = answer.written.map(\.text).joined(separator: " ")
    // It is what it opened last, if no saved line has the words of the answer.
    if ids.isEmpty { ids = timed }
    if ids.isEmpty, let opened = looked.last?.firstMatch(of: #/^open .*id: ([mp]\d+)$/#) { ids = [String(opened.1)] }
    answer.grounds = ids.prefix(8).compactMap { id in
        var item = library.evidence(id)
        item?.proof = proofs[id]
        return item
    }
    // What was looked through without finding anything proves nothing.
    if answer.headline.range(of: "^(The|Your) saved data (doesn|does not|don)", options: .regularExpression) != nil,
        answer.written.count == 1
    {
        answer.written[0].evidence = []
        answer.written[0].messages = []
        return answer
    }
    let wanted = answer.written.flatMap(\.evidence)

    /// What was added up is where the time is from
    let isProven = !library.isSending || !wanted.isEmpty || !timed.isEmpty && ids == timed
    if !isProven, !answer.written.allSatisfy({ saysNothingSaved($0.text) || hasDuration($0.text) }) {
        answer.lookedAt = Array(answer.grounds.prefix(3))
    }
    answer.picked =
        !isProven
        ? []
        : Array(
            (wanted.isEmpty ? Array(answer.grounds.prefix(2)) : answer.grounds.filter { wanted.contains($0.id) })
                .prefix(4))
    let shown = Set(answer.picked.map(\.id))
    for index in answer.written.indices { answer.written[index].evidence.removeAll { !shown.contains($0) } }
    return answer
}

/// "บ่ายสี่" is 4 in the afternoon, and an answer with "16:00" or "4 PM" has not made that up.
func thaiNumbers(_ text: String) -> String {
    let words = ["หนึ่ง", "สอง", "สาม", "สี่", "ห้า", "หก", "เจ็ด", "แปด", "เก้า", "สิบ", "สิบเอ็ด", "สิบสอง"]
    var numbers = words.indices.filter { text.contains(words[$0]) }.map { $0 + 1 }
    if text.contains("บ่ายโมง") { numbers.append(1) }
    if text.contains("เที่ยง") { numbers.append(12) }
    return numbers.map { "\($0) \($0):00 \($0):30 \($0 + 12):00 \($0 + 12):30" }.joined(separator: " ")
}

/// If a message denies a sentence, doubts it, asks about it, or only plans it. Then it is no proof of it.
func contradicts(_ message: String, _ sentence: String) -> Bool {
    func has(_ pattern: String, _ text: String) -> Bool {
        text.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil
    }
    // "You told Ana that you would go, but it is not saved whether you went" is proven by the plan.
    if has("\\bnot saved\\b|n['’]t say\\b|\\bnot sure\\b", sentence) { return false }
    let doubt =
        "\\b(maybe|perhaps|might|not sure|unsure|nearly|almost|i think|i thought|dunno|probably|supposed|forgot|if|whether|asked|will|going to|plan\\w*|want\\w*)\\b|\\?|['’]ll\\b"
    return saysNo(message) != saysNo(sentence) || saysItWasDone(sentence, [message])
        || has(doubt, message) && !has(doubt, sentence)
}

/// If a line says that something is not so, or not done yet.
func saysNo(_ text: String) -> Bool {
    let open =
        "(missing|cancell?ed|incomplete|un(finished|paid|sent|done|read|signed|solved|answered|confirmed|available|sold|used))"
    // "Not cancelled" is a yes.
    let text = text.replacingOccurrences(
        of: "(\\b(not|never|no longer)|n['’]t)( (yet|been|be|really))* \(open)\\b", with: "",
        options: [.regularExpression, .caseInsensitive])
    return text.range(
        of:
            "\\b(not|no|never|without|cannot|yet to|still (have|has|needs?) to|\(open))\\b|n['’]t\\b|\\b((have|has|had|do|does|did|is|are|was|were|could|would|should|must)nt|havnt|hvnt|didn|dint|cant|wont|aint|nope)\\b",
        options: [.regularExpression, .caseInsensitive]) != nil
}
