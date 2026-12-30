// Counting.swift: how many times somebody wrote something, and how long something was open.
//
// A model that reads 14 messages counts 12, and it adds minutes wrong. So code counts and adds. For messages no model is
// needed. For time the model only says which titles are about it: "Endgames Made Easy" is about chess, and no word of it
// says so.

import Foundation

/// "How many times did Rune say he is late" is Rune and "late". "How many messages did I send Mina" is all of them.
struct AskedCount: Equatable {
    var isMine: Bool
    var words: [String]
}

/// Days that `findPeriod` reads only half ("since Monday" is Monday alone), and "not". Then nothing is counted by code.
private let unclear =
    "\\b(since|between|until|till|before|after|during|not|never|yet)\\b|n['’]t\\b|\\b(did|has|have|is|was|do|does)nt\\b|\\bfrom\\b.*\\b(to|until)\\b|\\band (today|yesterday|this|last|on)\\b|\\b(last|this|every|each|at|in the) (night|morning|evening|afternoon)\\b|\\btonight\\b"
/// Messages of one app alone are not counted here.
private let messageApps =
    "\\b(whatsapp|insta(gram)?|ig|telegram|discord|imessage|messenger|slack|signal|line|teams|sms|dms?|snap(chat)?|tiktok|twitter|reddit|linkedin|e?mails?|groups?)\\b"

/// Nil if it asks for something else, or for more than two words: that is a meaning, which nobody can count by words.
func askedCount(_ question: Question) -> AskedCount? {
    let text = question.text.lowercased().replacingOccurrences(of: "’", with: "'")
    let start = "\\bhow (?:many times|often) (?:did|has|have|do|does) (.+?) (?:ever |already )?"
    let verbs = "(?:say|said|tell|told|write|wrote|written|text|texted|mention|mentioned)\\b(.*)"
    let all = "\\bhow many (?:messages|msgs|texts) (?:did|has|have) (.+?) (?:send|sent|write|wrote|written|text|texted)\\b(.*)"
    func parts(_ pattern: String) -> [String]? {
        guard let regex = try? NSRegularExpression(pattern: pattern),
            let found = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text))
        else { return nil }
        return (1...2).map { Range(found.range(at: $0), in: text).map { String(text[$0]) } ?? "" }
    }

    let times = parts(start + verbs)
    guard let found = times ?? parts(all), !question.isGuess, question.choices.isEmpty else { return nil }
    // "First" and "back" change what "text" means.
    guard !has(unclear + "|" + messageApps + "|\\b(first|back)\\b", text), question.people.count < 2,
        question.people.first?.isGroup != true
    else { return nil }
    let who = found[0].split { !$0.isLetter }.map(String.init)
    let isMine = who == ["i"]
    let names = question.people.flatMap { ([$0.name] + $0.otherNames).flatMap { $0.lowercased().split { !$0.isLetter } } }
        .map(String.init)
    if isMine {
        // "How often did I say Rune is late" is not only what was written to Rune.
        guard
            names.isEmpty
                || has(
                    "\\b(tell|told|text|texted|send|sent|write|wrote|messages?|to) (to )?("
                        + names.map(NSRegularExpression.escapedPattern).joined(separator: "|") + ")\\b", text)
        else { return nil }
    } else {
        // Only the one who is named between "did" and the verb: "did my mom tell Rune" is about the mother.
        // "He" is the one from the question before, so not if a name stands here: "did he tell Rune" is about another.
        let isNamed = text.split { !$0.isLetter }.contains { names.contains(String($0)) }
        guard !names.isEmpty, !who.isEmpty,
            who.allSatisfy(names.contains) || (who == ["he"] || who == ["she"]) && !isNamed,
            !has("\\b(tell|told|text|texted|send|sent|write|wrote) (to )?(his|her|their|my|your|the|a|some\\w*|every\\w*|any\\w*|other|people|them|him)\\b", text)
        else { return nil }
    }
    let small: Set = [
        "he", "hes", "she", "shes", "im", "am", "word", "words", "something", "anything", "messages", "message",
        "ago", "days", "day", "weeks", "months", "far", "total",
    ]
    // Words of the days asked about are no words to look for.
    let days = question.period == nil ? "" : "|^(\\d+(st|nd|rd|th)?|mon|tues?|wednes|thurs?|fri|satur|sun)(day)?$|^(january|february|march|april|may|june|july|august|september|october|november|december)$"
    let words = whatItIsAbout(found[1]).filter {
        !names.contains($0) && !small.contains($0) && $0.range(of: "^$" + days, options: .regularExpression) == nil
    }
    guard times == nil ? words.isEmpty : (1...2).contains(words.count) else { return nil }
    return AskedCount(isMine: isMine, words: words)
}

/// "How long did I watch chess videos this week" is the videos, and what of them is about "chess videos".
/// Nil if it is about a whole site or app, or about all of them: their time is measured already.
func askedTime(_ question: Question, places: [String]) -> (kind: Listed, about: String)? {
    let text = question.text.lowercased()
    guard
        let found = text.firstMatch(
            of:
                #/\bhow (?:long|much time|many (?:hours|minutes)) (?:did|have|has|do) i (?:just |ever |actually )?(watch|watched|spend|spent|read|look|looked|study|studied|learn|learned)\b(.*)/#
        )
    else { return nil }
    let kinds: Set = [
        "video", "videos", "vids", "watch", "watching", "watched", "reading", "read", "page", "pages", "article",
        "articles", "looking", "look", "time", "stuff", "things", "something", "movies", "films", "shows", "during",
        "spend", "spent", "learning", "studying", "whole", "day", "days", "weekend", "hours",
    ]
    // The time of all that, or of an app, is measured and stands in no title.
    let measured =
        "\\b(phone|laptop|mac|macbook|computer|pc|ipad|tablet|screen|apps?|websites?|sites?|online|offline|internet|web|total|altogether|work|working|texting|chatting|talking|messaging|calls?|calling|scrolling|gaming|coding|shorts?|reels?|tiktoks?|feeds?|each|every|all)\\b"
    guard !has(unclear + "|" + measured, text) else { return nil }
    let words = whatItIsAbout(String(found.2)).filter { word in
        !kinds.contains(word) && !word.contains(where: \.isNumber)
            && (question.period == nil || word.range(of: "day$|^(january|february|march|april|may|june|july|august|september|october|november|december)$", options: .regularExpression) == nil)
    }
    guard !words.isEmpty,
        !places.contains(where: { place in words.contains { $0.count > 2 && place.lowercased().contains($0) } })
    else { return nil }
    let isWatched = found.1.hasPrefix("watch") || text.contains("watching") || text.contains("video")
    return (isWatched ? .videos : .everything, words.joined(separator: " "))
}

/// "What song did I listen to on YouTube": what was open says it, and an AI knows from the titles which of it is music.
/// Gives the site that was named, or "". Nil for "why" and the like, for what somebody else sent, and for "the most": that is more than which ones.
func askedMusic(_ question: Question) -> String? {
    let text = question.text.lowercased().replacingOccurrences(of: "’", with: "'")
    let days = "^((mon|tues|wednes|thurs|fri|satur|sun)day|january|february|march|april|may|june|july|august|september|october|november|december|repeat)$"
    guard question.people.isEmpty, question.choices.isEmpty,
        has("\\b(i|i've|im|i'm)\\b", text), has("\\b(listen|play|hear)(ed|ing)?\\b|\\bheard\\b", text),
        has("\\b(songs?|music|tracks?|tunes?|podcasts?|albums?|playlists?)\\b|\\blisten(ed|ing)? to\\b", text),
        !has("^\\W*((and|so|but|hey|yo|ok|bro) )*(did|do|have|had|was|were|am|is|can|could|should)\\b", text),
        !has(unclear + "|\\b(how|why|when|where|who|whose|most|longest|first|should|could|would|will|shall|want|need|for|sent|send|recommend\\w*|told|say|says|said|about|like|game|instrument|guitar|piano)\\b", text)
    else { return nil }
    let site = text.matches(of: #/\b(?:on|in|from) ([a-z]{4,})\b/#).map { String($0.1) }.first { !has(days, $0) }
    return site ?? ""
}

extension Library {
    /// The songs that the model named, the newest first. Without a model (`ids` is nil), what can be one.
    func music(
        _ ids: Set<String>?, _ open: (site: String, missing: String?, groups: [(group: AnswerGroup, lines: [String])]),
        _ question: Question
    ) -> Answer {
        let groups = open.groups
        let some = groups.flatMap { one in
            zip(one.group.items, one.lines).filter { line in ids?.contains { line.1.hasPrefix("[\($0)]") } == true }
                .map(\.0)
        }.sorted { $0.date > $1.date }
        var answer = Answer(question: question.text, read: question)
        // It can also name what is not in the list, and then nothing is known.
        let isUnknown = some.isEmpty && ids?.isEmpty != true
        let missing = open.missing.map { "Nothing that can be music was open on \($0). " } ?? ""
        if some.isEmpty {
            let isSure = !groups.contains { $0.group.name == videoName }
            answer.headline =
                missing
                + (!isUnknown
                    ? "None of what was open looks like that by its title."
                    : isSure
                        ? "This is what was open on music sites and in music apps."
                        : "These were open. I can't tell which of the videos are music.")
            answer.isByRules = isUnknown
            answer.groups = groups.map(\.group)
        } else {
            let names = some.prefix(3).map {
                "“\(unmarked(String($0.title.prefix(80))))” (\($0.text), \($0.when))"
            }
            let rest = some.count - names.count
            answer.headline =
                missing + (missing.isEmpty ? "You opened " : "Elsewhere you opened ")
                + (rest > 0 || names.count == 1
                    ? names.joined(separator: ", ") + (rest > 0 ? ", and \(rest) more" : "")
                    : names.dropLast().joined(separator: ", ") + " and " + names.last!) + "."
            answer.groups = [
                AnswerGroup(
                    name: "Opened", symbol: "play.rectangle", items: some, seconds: some.reduce(0) { $0 + $1.seconds })
            ]
            answer.details = ["Which of them are music was judged by their titles."]
        }
        answer.written = [Written(text: answer.headline, messages: [], evidence: some.prefix(20).map(\.id))]
        let count = groups.reduce(0) { $0 + $1.lines.count }
        if !isUnknown, count > 120 {
            answer.notes = ["Only the first 120 of \(count) things that were open were looked at, so there can be more."]
        }
        return answer
    }

    /// Everything that can be music. If nothing was open on the site that was named (`missing`), on all of them.
    func music(on site: String, _ question: Question)
        -> (site: String, missing: String?, groups: [(group: AnswerGroup, lines: [String])]) {
        let days = question.period.map { ($0.from, $0.to) } ?? (.distantPast, .distantFuture)
        // A link that somebody sent was not open.
        func open(_ site: String) -> [(group: AnswerGroup, lines: [String])] {
            list("music", on: site, days.0, days.1).groups.filter { ![sentName, seenName].contains($0.group.name) }
        }
        let here = site.isEmpty ? [] : open(site)
        guard here.isEmpty else { return (site, nil, here) }
        // "In class" and "from Drake" are no sites.
        let isSite =
            Place(key: site + ".com", name: "").category != .other
            || things.contains { $0.key.lowercased().split { !$0.isLetter && !$0.isNumber }.contains(Substring(site)) }
        return ("", isSite ? site == "youtube" ? "YouTube" : site.capitalized : nil, open(""))
    }

    /// Counts whole words: "later" is not "late", and "loves" and "loved" are "love".
    func countedMessages(_ asked: AskedCount, _ question: Question) -> Answer? {
        let own = Set(question.people.flatMap { $0.accounts.map(\.id) })
        func isSame(_ a: String, _ b: String) -> Bool {
            // "Love" and "loved", but not "car" and "card".
            func isLonger(_ a: String, _ b: String) -> Bool { a + "s" == b || a.hasSuffix("e") && a + "d" == b }
            return Self.stem(a) == Self.stem(b) || isLonger(a, b) || isLonger(b, a)
        }
        let all = messages.filter {
            $0.message.isMine == asked.isMine && (own.isEmpty || own.contains($0.account))
        }
        let some = all.filter { one in
            guard
                question.period.map({ one.message.date >= $0.from && one.message.date < $0.to }) ?? true
            else { return false }
            let text = one.message.text.lowercased().replacingOccurrences(of: "’", with: "'")
            let has = Set(text.split { !$0.isLetter && !$0.isNumber && $0 != "'" }.map(String.init))
            // Thai has no spaces between its words.
            return asked.words.allSatisfy { word in has.contains { isSame($0, word) } || !word.utf8.allSatisfy { $0 < 128 } && text.contains(word) }
        }
        // Without any message of theirs it is not known what they wrote.
        guard !all.isEmpty else { return nil }
        let note =
            "Only saved messages are counted"
            + (asked.words.isEmpty ? "." : ", and only this word: the same in other words is not in it.")
            + (own.isEmpty ? "" : " Messages in groups are not in it.")
        let said = asked.words.map { "“\($0)”" }.joined(separator: " and ")
        let name = question.people.first?.name
        guard let last = some.first, let first = some.last else {
            let whose = asked.isMine ? "that you wrote" + (name.map { " to \($0)" } ?? "") : "from \(name!)"
            let what =
                asked.words.isEmpty ? "is from that time" : "has " + said + (question.period == nil ? "" : " in that time")
            let text = "None of the saved messages \(whose) \(what)."
            var answer = Answer(
                question: question.text, headline: text, isByRules: true, people: question.people, read: question)
            answer.written = [Written(text: text, messages: [])]
            answer.notes = [note]
            return answer
        }
        func day(_ one: Asked) -> String { one.message.date.formatted(english.day().month(.wide)) }
        let days = day(first) == day(last) ? "on \(day(last))" : "from \(day(first)) to \(day(last))"
        let count = "\(some.count) \(some.count == 1 ? "message" : "messages")"
        let text =
            asked.isMine
            ? "You wrote \(asked.words.isEmpty ? "" : "\(said) in ")\(count)\(name.map { " to \($0)" } ?? ""), \(days)."
            : "\(name!) wrote \(asked.words.isEmpty ? "" : "\(said) in ")\(count), \(days)."
        let items = some.map(messageEvidence)
        var answer = Answer(question: question.text, headline: text, isByRules: true, people: question.people, read: question)
        answer.written = [Written(text: text, messages: some.prefix(20).map(\.message.id))]
        answer.groups = [AnswerGroup(name: "Messages", symbol: "bubble.left", items: items)]
        answer.notes = [note]
        return answer
    }

    /// The time of those that the model named, added by code.
    func time(of ids: Set<String>, about: String, _ groups: [(group: AnswerGroup, lines: [String])], _ question: Question) -> Answer {
        let all = groups.filter { ![sentName, seenName, "Chats"].contains($0.group.name) }
        let some = all.flatMap { one in
            zip(one.group.items, one.lines).filter { line in ids.contains { line.1.hasPrefix("[\($0)]") } }.map(\.0)
        }.sorted { $0.seconds > $1.seconds }
        let sum = some.reduce(0) { $0 + $1.seconds }
        var answer = Answer(question: question.text, read: question)
        if some.isEmpty {
            answer.headline = "Nothing that was open then is clearly about “\(about)”."
            answer.groups = all.map(\.group)
        } else {
            let names = some.prefix(3).map { "“\(unmarked(String($0.title.prefix(60))))” \(spent($0.seconds))" }
            let rest = some.count - names.count
            answer.headline =
                some.count == 1
                ? "\(spent(sum)): \(names[0])."
                : "\(spent(sum)) in all: " + names.joined(separator: ", ") + (rest > 0 ? ", and \(rest) more." : ".")
            answer.groups = [AnswerGroup(name: "Opened", symbol: "play.rectangle", items: some, seconds: sum)]
        }
        answer.written = [Written(text: answer.headline, messages: [], evidence: some.prefix(20).map(\.id))]
        // shortcut: two parts of 60 are judged, more only if the lookups get more room.
        let count = groups.reduce(0) { $0 + $1.lines.count }
        if count > 120 { answer.notes = ["Only the first 120 of \(count) things that were open were looked at, so it can be more."] }
        answer.details = [
            "Which of them are about “\(about)” was judged by their titles.",
            "Time is how long it was in front. It can't tell if you really watched or read it.",
        ]
        return answer
    }
}
