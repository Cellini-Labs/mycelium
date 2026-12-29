// Everyone.swift: for "who got in": collects what every chat and page says about it, so that nobody is missed. The
// model only judges.

import Foundation

/// "Maybe Kit Nolan +44 20 7946 0000" is Kit Nolan. WhatsApp writes it so for somebody who is not in the contacts. A
/// number alone stays.
func calledName(_ name: String) -> String {
    let short = name.replacingOccurrences(
        of: "[(]?(\\+|\\b0)\\d[\\d ()-]{6,18}\\d", with: " ", options: .regularExpression
    ).replacingOccurrences(of: "~", with: " ")
        .replacingOccurrences(of: "^\\s*Maybe:?\\s+(?=\\S)", with: "", options: .regularExpression).split(
            whereSeparator: \.isWhitespace
        ).joined(separator: " ")
    return short.filter(\.isLetter).count > 1 ? short : name
}

/// What came of it: these lines are kept when a chat has too many about the same thing.
private let outcome =
    "(i|u|you|he|she|we|they)( am| is| are|['’]?m|['’]?re|r|['’]?s) in|congrat\\w*|gratz|got (in|it)|get in|made it|selected|accepted|qualified|admitted|shortlisted|passed|rejected|waitlist\\w*|did(n['’]?t| not)|i did|me too|same here|on the list|yes+|yeah|yep|yup|no|nope"
private let asking: Set<String> = [
    "who", "whos", "whom", "whose", "all", "else", "everyone", "everybody", "anyone", "anybody", "people", "person",
    "many", "tell", "show", "give", "list", "name", "names", "bro", "pls", "please", "yo", "hey",
    "the", "and", "for", "with", "from", "into", "was", "were", "are", "is", "did", "does", "has", "have", "had",
    "been", "will", "would", "can", "that", "this", "there", "their", "they", "she", "him", "her", "his", "you", "our",
    "not",
    "in", "to", "of", "on", "at", "it", "me", "my", "we", "us", "so", "be", "by", "an", "as", "if", "or", "up", "do",
    "go", "accepted", "selected", "congrats", "congratulations", "table", "then", "also", "still", "really", "actually",
    "ever", "just",
    "lol", "lmao", "omg", "fr", "ngl", "tho", "btw", "idk", "again", "now", "today", "yesterday", "year", "month",
    "week", "last", "friend", "friends", "which", "know", "think", "like", "other", "others", "one", "ones", "how",
    "what", "about", "when",
]

/// "I got in" and "u and Bo got in!!", and not "got in the car". It does not say what for.
private let unnamed =
    "\\b(got|gotten) (in|selected|accepted|picked)(?=\\W*$|\\s*[.!?,;:)\\n]|\\s+(too|also|as well|bro|bruh|guys|lol|omg|yay|yes|fr|btw|and|but|w|with)\\b)|\\b(i|u|you|he|she|we|they)( am| are| is|['’]?m|['’]?re|['’]?s) in(?=\\W*$|\\s*[.!?])|\\b(was|were|am|is|been) (selected|accepted|shortlisted|admitted)\\b|\\bmade it in\\b"

/// What was collected, so that a question does not pay for it twice.
final class Gathered { var last: (key: String, about: [String], found: (text: String, names: [String])?)? }

/// The words that say what a "who" question is about, without the verb: "lark", "fair".
func whatItIsAbout(_ question: String) -> [String] {
    let verbs = Set(
        doneWords.flatMap { [$0.done] + $0.open.split(separator: "|").map(String.init) } + ["get", "getting", "gotten"])
    return question.lowercased().replacingOccurrences(
        of: "\\b(from|in|at) (my|our) \\w+", with: " ", options: .regularExpression
    ).split { !$0.isLetter && !$0.isNumber }.map(String.init).filter {
        $0.count > 1 && !asking.contains($0) && !verbs.contains($0)
    }
}

extension Library {
    /// All chats and pages about something, for a "who" question, and the people with a line that tells what came of
    /// it.
    /// Nil if no word says what it is about, or if nothing has it.
    func everyone(_ question: String, _ from: Date, _ to: Date) -> (text: String, names: [String])? {
        let key = "\(question)\n\(from)\n\(to)"
        if let last = gathered.last, last.key == key { return last.found }
        let found = collect(question, from, to)
        gathered.last = (key, whatItIsAbout(question), found)
        return found
    }

    private func collect(_ question: String, _ from: Date, _ to: Date) -> (text: String, names: [String])? {
        let about = whatItIsAbout(question)
        let topic = Set(about.map(Self.stem))
        guard !topic.isEmpty else { return nil }
        func has(_ text: String) -> Bool { topic.filter { find($0, in: text) != nil }.count * 2 > topic.count }
        let asked = question.lowercased().split { !$0.isLetter }.map(String.init)
        let verbs = doneWords.filter { verb in
            asked.contains(verb.done) || verb.open.split(separator: "|").contains { asked.contains(String($0)) }
        }.map { "\($0.done)|\($0.open)" }
        let telling = "\\b(" + ([outcome] + verbs).joined(separator: "|") + ")\\b"
        // "I got into the fair" can be this one, and "that is fair" is not.
        let short =
            "\\b(the|this|in|into|for|at) ("
            + topic.filter { $0.count > 2 }.map(NSRegularExpression.escapedPattern).joined(separator: "|") + ")"
        func mayHave(_ text: String) -> Bool {
            topic.contains { $0.count > 2 } && text.range(of: short, options: .regularExpression) != nil
        }

        func tells(_ one: Asked) -> Bool {
            one.message.text.range(of: telling, options: [.regularExpression, .caseInsensitive]) != nil
        }

        var given: Set<Int64> = []
        var dates: [Date] = []
        var found: [(title: String, lines: [Asked], strong: Int, more: Int)] = []
        var names: [String] = []
        func add(_ name: String) { if !names.contains(name) { names.append(name) } }
        let friends = people.filter { !$0.isGroup }.map { person in
            (
                name: person.name,
                all: ([person.name] + person.moreNames + person.otherNames).map(Self.parts).filter { !$0.isEmpty }
            )
        }
        let inTime = messages.filter { $0.message.date >= from && $0.message.date < to }.reversed()
        for chat in Dictionary(grouping: inTime, by: { $0.message.chat.map { "group " + $0 } ?? "\($0.account)" })
            .values
        {
            let isItsChat = chat[0].message.chat.map { has($0.lowercased()) } == true
            let hits = Set(
                chat.indices.filter { place in
                    let text = clean(chat[place].message.text).lowercased()
                    return has(text) || mayHave(text) && tells(chat[place])
                })
            guard isItsChat || !hits.isEmpty else { continue }
            var rank: [Int: Int] = [:]  // the lowest is kept first
            func keep(_ place: Int, _ value: Int) {
                if chat.indices.contains(place) { rank[place] = min(rank[place] ?? 9, value) }
            }

            func isNear(_ a: Int, _ b: Int, days: Double) -> Bool {
                abs(chat[a].message.date.timeIntervalSince(chat[b].message.date)) < days * 86_400
            }

            var isAfter: Int?
            for place in chat.indices {
                if hits.contains(place) {
                    isAfter = place
                    keep(place, tells(chat[place]) ? 0 : 2)
                    for near in max(0, place - 3)...min(chat.count - 1, place + 6) where isNear(near, place, days: 2) {
                        keep(near, tells(chat[near]) ? 1 : 3)
                    }
                } else if tells(chat[place]), chat[place].message.text.count < 200,
                    isItsChat || isAfter.map({ isNear($0, place, days: 7) }) == true
                {
                    keep(place, 2)
                }
            }
            let kept = rank.sorted { ($0.value, -$0.key) < ($1.value, -$1.key) }.prefix(60).map(\.key).sorted()
            let lines = kept.map { chat[$0] }
            dates += hits.map { chat[$0].message.date }
            given.formUnion(rank.keys.map { chat[$0].message.id })
            found.append(
                (
                    (chat[0].message.chat.map { "the group " + $0 }) ?? chat[0].name, lines,
                    kept.filter { rank[$0]! < 2 }.count, rank.count - kept.count
                ))
        }
        found.sort { ($0.strong, $0.lines.last!.message.date) > ($1.strong, $1.lines.last!.message.date) }

        func who(_ line: Asked) {
            if line.message.chat == nil || !line.message.isMine { add(line.name) }
            let words = Set(Self.parts(line.message.text))
            let written = Set(line.message.text.split { !$0.isLetter }.map(String.init))
            // "Bo" is a name, and "bo" can be anything.
            for friend in friends
            where friend.all.contains(where: {
                words.contains($0[0]) && ($0[0].count > 2 || written.contains($0[0].capitalized))
            }) { add(friend.name) }
        }

        var text = ""
        var left: [String] = []
        for one in found {
            // Writing out a chat takes long, so not if it cannot fit. A line has at least 50 letters more than its
            // message.
            guard text.utf8.count + one.lines.reduce(0, { $0 + min($1.message.text.utf8.count, 200) + 50 }) < 40_000
            else {
                left.append(one.title)
                continue
            }
            let part =
                "From \(one.title.hasPrefix("the group ") ? "" : "the chat with ")\(one.title), oldest first:\n"
                + lines(one.lines) + "\n"
                + (one.more > 0
                    ? "(\(one.more) more lines about it in this chat are left out. Open the chat for them.)\n" : "")
            guard text.utf8.count + part.utf8.count < 40_000 else {
                left.append(one.title)
                continue
            }
            text += part
            one.lines.filter(tells).forEach(who)
        }

        // A list of results: who on it is somebody the user knows.
        var listed = 0
        for (index, thing) in things.enumerated()
        where listed < 4 && thing.isOpened && !thing.isAIChat && thing.wasOpen(from, to) {
            guard let moments = thing.page?.moments,
                has("\(thing.name) \(thing.key)".lowercased())
                    || moments.contains(where: { has($0.capture.text.lowercased()) })
            else { continue }
            var seen: Set<String> = []
            var sure: [String] = []
            var maybe: [String] = []
            for line in moments.flatMap({ hideSecrets($0.capture.text).split(separator: "\n") })
            where line.count < 300 && seen.insert(line.lowercased()).inserted {
                // Names first: looking for orders to an AI takes much longer, and few lines have a name.
                let words = Set(Self.parts(line))
                guard friends.contains(where: { $0.all.contains { words.contains($0[0]) } }), !speaksToAI(line) else {
                    continue
                }
                let shown = unmarked(String(line.prefix(140)))
                for friend in friends {
                    if friend.all.contains(where: { $0.count > 1 && words.isSuperset(of: $0) }) {
                        sure.append("“\(shown)”: \(friend.name)")
                        add(friend.name)
                    } else if line.count < 80, friend.all.contains(where: { $0[0].count > 2 && words.contains($0[0]) }),
                        maybe.filter({ $0.hasSuffix(": \(friend.name)") }).count < 3
                    {
                        maybe.append("“\(shown)”: \(friend.name)")
                    }
                }
            }
            dates.append(thing.last(from, to))
            guard !sure.isEmpty || !maybe.isEmpty else { continue }
            listed += 1
            text +=
                line(index, from, to)
                + ". Lines on it with the full name of somebody the user knows: \(sure.isEmpty ? "none" : sure.prefix(30).joined(separator: "; "))."
                + (maybe.isEmpty
                    ? ""
                    : " Only the first name is the same, so it can be somebody else: \(maybe.prefix(20).joined(separator: "; ")).")
                + "\n"
        }
        // "I got in", in a chat that never says into what. Around the days when the thing came up it can be this.
        if !dates.isEmpty,
            question.range(
                of: "\\b(got|gets?|getting|gotten|made|make|in|into|selected|accepted|picked|chosen|qualified)\\b",
                options: [.regularExpression, .caseInsensitive]) != nil
        {
            func away(_ one: Asked) -> Double { dates.map { abs($0.timeIntervalSince(one.message.date)) }.min()! }
            let near = inTime.filter {
                !given.contains($0.message.id) && $0.message.text.count < 200
                    && $0.message.text.range(of: unnamed, options: [.regularExpression, .caseInsensitive]) != nil
            }
            .map { (one: $0, away: away($0)) }.filter { $0.away < 14 * 86_400 }.sorted { $0.away < $1.away }.map(\.one)
            if !near.isEmpty {
                // Not the lines around it: they are about anything, such as money or a door code. One that names the
                // thing is above.
                let some = near.prefix(40).sorted { $0.message.date < $1.message.date }
                text +=
                    "From other chats around those days. These do not say what for. Tell who wrote it and that it is not said into what, such as “Kit wrote “i got in”, but not into what”, and never as a fact about “\(about.joined(separator: " "))”:\n"
                    + lines(some) + "\n"
                    + (near.count > 40 ? "(\(near.count - 40) more like these are left out.)\n" : "")
                some.forEach(who)
            }
        }
        guard !text.isEmpty else { return nil }
        return (
            "All that is saved about “\(about.joined(separator: " "))”, from every chat and page. Judge for each person if it is true of them.\n"
                + text
                + (left.isEmpty
                    ? ""
                    : "(There is more in the chats with \(left.prefix(12).joined(separator: ", ")). Look into those too.)"),
            names
        )
    }

    /// If a sentence says that somebody got in, and the messages only say "i got in": what was written, or "Probably"
    /// if the thing came up in that chat in the same week. Nil if a message close by names it.
    func saysNotWhat(_ sentence: String, _ from: [Asked], _ question: String) -> String? {
        let known = Set(people.flatMap { Self.parts($0.name) })
        let last = gathered.last?.about ?? []
        let topic = Set((last.isEmpty ? whatItIsAbout(question) : last).filter { !known.contains($0) }.map(Self.stem))
        guard !topic.isEmpty, !isOpinion(sentence),
            sentence.range(
                of: "\\b(not|n['’]t|never|without)\\b[^.]* (say|said|saying|into what|clear)|\\bnot into what\\b",
                options: [.regularExpression, .caseInsensitive]) == nil, Self.has(Self.claimsIn, sentence)
        else { return nil }
        func names(_ text: String) -> Bool {
            let text = clean(text).lowercased()
            return topic.filter { find($0, in: text) != nil }.count * 2 > topic.count
                || Self.has(
                    "\\b(the|this|in|into|for|at) ("
                        + topic.filter { $0.count > 2 }.map(NSRegularExpression.escapedPattern).joined(separator: "|")
                        + ")", text)
        }
        let bare = from.filter { Self.has(unnamed, $0.message.text) }
        guard let one = bare.first,
            !from.contains(where: { names($0.message.text) || $0.message.chat.map(names) == true })
        else { return nil }
        var isLikely = false
        for one in bare {
            let chat = chat(of: one).reversed() as [Asked]
            let place = chat.firstIndex { $0.message.id == one.message.id }!
            func isNear(_ other: Asked, _ days: Double) -> Bool {
                abs(other.message.date.timeIntervalSince(one.message.date)) < days * 86_400
            }
            if chat[max(0, place - 6)...min(chat.count - 1, place + 3)].contains(where: {
                isNear($0, 2) && names($0.message.text)
            }) {
                return nil
            }
            if chat.contains(where: { isNear($0, 7) && names($0.message.text) }) { isLikely = true }
        }
        if isLikely { return "Probably " + sentence }
        guard bare.count == 1 else {
            return "Maybe " + sentence.trimmingCharacters(in: CharacterSet(charactersIn: "."))
                + ", but they did not write into what."
        }
        return (one.message.isMine ? "You wrote to \(one.message.chat ?? one.name)" : "\(one.name) wrote")
            + ": “\(quote(one.message.text))”, but not into what."
    }

    /// What somebody wrote themselves, if it says the opposite of a sentence: "i got rejected", "nah", or "jk" after
    /// it.
    func denial(_ sentence: String, _ from: [Asked], _ question: String) -> String? {
        guard let (no, words) = denier(sentence, from, question) else { return nil }
        func says(_ one: Asked) -> String { "“\(quote(one.message.text))”" }
        func who(_ one: Asked) -> String { one.message.isMine ? "you" : one.name }
        // "Nah" alone says nothing without what was asked.
        let before =
            no.message.id != words.message.id
            ? no
            : words.message.text.split(separator: " ").count < 4
                ? chat(of: words).drop { $0.message.id != words.message.id }.dropFirst().first {
                    words.message.date.timeIntervalSince($0.message.date) < 2 * 86_400 && who($0) != who(words)
                } : nil
        let own =
            before.map {
                quoted($0).text.components(separatedBy: " After that, ")[0]
                    + " Then \(who(words)) wrote \(says(words))."
            } ?? quoted(words).text
        // "Ana and Rex got in": what Ana wrote still counts.
        func place(_ one: Asked) -> String { one.message.chat.map { "\($0) \(one.name)" } ?? "\(one.account)" }
        let others = from.contains {
            place($0) != place(no) && !$0.message.text.contains("?") && denier(sentence, [$0], question) == nil
        }
        return others ? sentence + " But this is saved too: " + own : own
    }

    /// The message that a sentence is held against, and the one that denies it, which can be a later one.
    func denier(_ sentence: String, _ from: [Asked], _ question: String) -> (no: Asked, words: Asked)? {
        guard
            Self.has(Self.claimsIn, sentence) || doneWords.contains(where: { Self.has("\\b\($0.done)\\b", sentence) }),
            !saysNo(sentence),
            !Self.has(
                "\\b(reject\\w*|waitlist\\w*|jok\\w*|kidding|jk|turned down|declined|failed|unlikely|took (it|that) back)\\b",
                sentence)
        else { return nil }
        func isBy(_ one: Asked, _ other: Asked) -> Bool {
            one.account == other.account && one.message.isMine == other.message.isMine
        }
        let refusal =
            "\\b(got|get|was|were|been|am|im|i['’]m|is|just|they) (\\w+ )?(rejected|waitlisted|turned down)\\b|\\brejected (me|us|u|you)\\b|\\b(did ?n['’]?t|did not|dint) (get|make)\\b|\\bnot (in|accepted|selected)\\b|\\bsaid no\\b|^\\W*(rejected|waitlisted)\\b"

        /// "I didnt get any sleep but i got into the art camp": the refusal is about something else, or it was so only
        /// at first.
        func isElsewhere(_ text: String) -> Bool {
            let parts = text.replacingOccurrences(
                of: "\\b(but|and|then|so|because|cuz|although|though)\\b|[,.;!\\n]+", with: "\n",
                options: [.regularExpression, .caseInsensitive]
            ).split(separator: "\n").map(String.init)
            guard
                let yes = parts.lastIndex(where: {
                    Self.has(
                        "\\b(i|we|u|you)( \\w+)? (got|made it|am|was) (in|into|accepted|selected|admitted|picked|chosen)\\b|\\b(im|i['’]m) in\\b",
                        $0)
                        && !Self.has(
                            refusal
                                + "|waitlist|waiting list|\\bnot\\b|n['’]t\\b|\\b(if|hope|wish|thought|almost|nearly)\\b|\\?",
                            $0)
                })
            else { return false }
            let empty = asking.union([
                "get", "got", "made", "make", "didnt", "didn", "rejected", "waitlisted", "turned", "down", "said",
                "first", "any", "even", "accepted", "selected", "though",
            ])
            func things(_ text: String) -> Set<String> {
                Set(
                    text.lowercased().replacingOccurrences(of: "['’]", with: "", options: .regularExpression).split {
                        !$0.isLetter
                    }.map(String.init).filter { $0.count > 2 && !empty.contains($0) }.map(Self.stem))
            }
            let asked = things(sentence).union(things(question)).union((gathered.last?.about ?? []).map(Self.stem))
            let won = things(parts[yes])
            return parts.indices.filter { Self.has(refusal, parts[$0]) }.allSatisfy { place in
                // "and later they said no": when in doubt, their own words are shown
                guard place < yes else { return false }
                let lost = things(parts[place])
                if won.isEmpty || !won.isDisjoint(with: asked),
                    Self.has("\\b(at first|first|then|later|finally|now|after)\\b", text)
                {
                    return true
                }
                return !lost.isEmpty && lost.isDisjoint(with: asked) && lost.isDisjoint(with: won)
            }
        }

        /// Said later, and of nothing else.
        func isTurned(_ text: String) -> Bool {
            isJoke(text)
                || Self.has(
                    "\\b(they|he|she) said no\\b|\\b(got|was|were|been|im|i['’]m) (\\w+ )?(rejected|turned down|waitlisted)\\W*$",
                    text)
        }
        for one in from {
            let text = one.message.text
            let isShort = text.split(separator: " ").count < 5
            let isNo =
                Self.has(Self.claimsIn, sentence) && Self.has(refusal, text) && !isElsewhere(text)
                || isShort && !text.contains("?")
                    && Self.has(
                        "^\\W*(nah+|nope|naw|no+|not (yet|really|me))\\b(?! (way|worries|problem|prob|cap|joke|doubt|kidding|shot))",
                        text)
                    && !Self.has(unnamed, text)
            if isNo,
                !from.contains(where: {
                    isBy($0, one) && $0.message.date > one.message.date && Self.has(Self.claimsIn, $0.message.text)
                        && !Self.has("n['’]?t|\\bnot\\b|reject|\\?", $0.message.text)
                })
            {
                return (one, one)
            }
            if isJoke(text) { return (one, one) }
            if let joke = after(one).prefix(10).first(where: {
                isBy($0, one) && $0.message.date.timeIntervalSince(one.message.date) < 86_400
                    && isTurned($0.message.text)
            }), !Self.has("\\?\\W*$", text) {
                return (one, joke)
            }
        }
        return nil
    }

    /// "Jk bro i wish", "im just kidding about that" and "i got in jk", and not "jk rowling", "just kidding she is
    /// funny" or "not joking".
    private func isJoke(_ text: String) -> Bool {
        let joke = "(jk|(just )?kidding|(just )?joking|(just )?(messing|playing) with (u|you)|sike|psych|i lied)\\b"
        return Self.has(
            "(?<!\\bnot )(?<!\\bno )(?<!n['’]t )(?<!\\baint )\\b\(joke)\\W*((lol|lmao|haha\\w*|bro|man|dude|sorry)\\W*)*$",
            text)
            || Self.has(
                "^\\W*((im|i['’]m|i was|was|lol|lmao|haha\\w*|nah|ok|oh|and|but|sorry|wait|bro|yo|man)\\W+)*\(joke)(?! (rowling|aside)\\b)",
                text)
                && (!Self.has("\\b(kidding|joking|jk) (she|he|they|her|his|their)\\b", text) || saysNo(text)
                    || Self.has("reject|waitlist|turned down", text))
    }
    private static let claimsIn =
        "\\b(got|get|gets|gotten|getting|made it|is|are|was|were|am|been|did|yes)( \\w+)? (in|into|accepted|selected|admitted|chosen|picked|qualified)\\b|^\\W*yes\\b|\\b(got|made it) in(to)?\\b"
    private static func has(_ pattern: String, _ text: String) -> Bool {
        text.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil
    }

    private static func parts(_ name: some StringProtocol) -> [String] {
        name.lowercased().split { !$0.isLetter }.map(String.init)
    }
}
