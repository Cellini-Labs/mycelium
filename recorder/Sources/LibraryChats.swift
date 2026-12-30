// The chats of a library: who said what, answers with "yes", and time in apps.

import Foundation

extension Library {
    func chat(of one: Asked) -> [Asked] {
        messages.filter {
            one.message.chat == nil
                ? $0.account == one.account && $0.message.chat == nil : $0.message.chat == one.message.chat
        }
    }

    /// What was written soon after a message in the same chat, by anybody, the oldest first.
    func after(_ one: Asked) -> [Asked] {
        Array(chat(of: one).reversed().drop { $0.message.id != one.message.id }.dropFirst().prefix(30))
    }

    /// "did i get in??" by Rita, or "did rita get in" by anybody, and then "yes" by somebody else, says as plainly as
    /// "you got in" that Rita got in, and nothing else.
    private func saidYes(to asked: Asked, in cited: [Asked], _ sentence: String) -> Bool {
        func words(_ text: some StringProtocol) -> [String] {
            text.lowercased().split { !$0.isLetter }.map(String.init)
        }

        func isBy(_ one: Asked, _ other: Asked) -> Bool {
            one.account == other.account && one.message.isMine == other.message.isMine
        }
        guard
            let found = asked.message.text.lowercased().firstMatch(
                of: #/\b(?:did|have|has|had|am|are|is|was|were) (\p{L}+)\b([^?\n]*)/#)
        else { return false }
        let question = words(found.2)
        let told = words(sentence)
        // The next one by somebody else, if nothing else was asked in between.
        let next = after(asked)
        let first = next.firstIndex { !isBy($0, asked) }.flatMap { place in
            next[..<place].contains {
                $0.message.text.contains("?")
                    || $0.message.text.range(
                        of: "\\b(can|do|did|are|is|what|when) (we|u|you|i|he|she|they)\\b",
                        options: [.regularExpression, .caseInsensitive]) != nil
            } ? nil : next[place]
        }
        return cited.contains { yes in
            guard
                answers[yes.message.id] == asked.message.id
                    || yes.message.reply == nil && first?.message.id == yes.message.id, !isBy(yes, asked),
                yes.message.date.timeIntervalSince(asked.message.date) < 2 * 86_400,
                yes.message.text.range(
                    of: "^\\W*(yes+|yeah+|yep|yup|yea|ya|sure did|u did|you did|i did)\\b",
                    options: [.regularExpression, .caseInsensitive]) != nil,
                yes.message.text.range(
                    of:
                        "\\b(tomorrow|tmrw?|tonight|later|soon|next|will|gonna|going to|once|when|if|but|maybe|probably|think|hope|wish|almost|not|no|\\w+n['’]?t|jk|kidding|right)\\b",
                    options: [.regularExpression, .caseInsensitive]) == nil,
                takenBack(yes) == nil
            else { return false }
            func name(_ one: Asked) -> String { one.message.isMine ? "you" : words(one.name).first ?? "?" }
            let who = found.1 == "i" ? name(asked) : ["you", "u", "ya"].contains(found.1) ? name(yes) : String(found.1)
            guard let place = told.firstIndex(of: who),
                !told.contains(where: { ["not", "never", "didn", "hasn", "wasn"].contains($0) }),
                told[(place + 1)...].prefix(6).contains(where: { one in
                    question.prefix(3).contains { isOneDeed($0, one) }
                })
            else { return false }
            // "Did I get the job" says nothing about the science fair.
            func things(_ all: some Sequence<String>) -> Set<String> {
                Set(
                    all.filter { one in
                        one.count > 2 && one != who && !Self.smallInYes.contains(one)
                            && !doneWords.contains {
                                $0.done == one || $0.open.split(separator: "|").contains(Substring(one))
                            }
                    }.map(Self.stem))
            }
            let (asks, tells) = (
                things(question),
                things(told[(place + 1)...].prefix { !["because", "since", "as", "so", "when"].contains($0) })
            )
            return asks.isEmpty || tells.isEmpty || !asks.isDisjoint(with: tells)
        }
    }
    private static let smallInYes: Set<String> = [
        "the", "into", "for", "this", "that", "then", "and", "with", "from", "his", "her", "their", "your", "you",
        "yes", "said", "too", "also", "already", "yet", "really", "actually", "bro", "lol", "there", "today",
        "yesterday",
    ]

    /// If these messages show that it was done, and do not only plan it.
    func proof(_ sentence: String, _ cited: [Asked], _ question: String) -> Proof {
        if isSending, cited.contains(where: { saidYes(to: $0, in: cited, sentence) }) { return .sure }
        guard cited.contains(where: isCongratulation) else {
            return saysItWasDone(sentence, cited.map(\.message.text)) ? .no : .sure
        }
        // "Is Pia in the choir?" "Yes.": a yes says nothing that could be held against the congratulation. "Did she get
        // in?" is looked at in isProven.
        if askedDeed(question) == nil, cited.allSatisfy(isCongratulation),
            sentence.range(of: saysYes + "(ครับ|ค่ะ|คะ)?\\W*$", options: [.regularExpression, .caseInsensitive]) != nil
        {
            return .no
        }
        return congratulationProof(sentence, question, cited, names: names, after: after)
    }

    /// The messages a sentence names. "Mina got in. You congratulated Mina (m1)": without one of its own, it rests on
    /// the congratulation.
    func sources(of part: some StringProtocol, in whole: String) -> [Asked] {
        func named(_ text: String) -> [Asked] { text.matches(of: #/\b[mp]\d+\b/#).compactMap { message(String($0.0)) } }
        return String(part).contains(#/\b[mp]\d+\b/#) ? named(String(part)) : named(whole).filter(isCongratulation)
    }

    /// A message and what was written right after it, to judge for yourself.
    func quoted(_ one: Asked) -> (text: String, all: [Asked]) {
        let next = isCongratulation(one) ? Array(after(one).prefix(3)) : []
        func says(_ one: Asked) -> String { "“\(quote(one.message.text))”" }
        let start = one.message.isMine ? "You wrote to \(one.message.chat ?? one.name): " : "\(one.name) wrote: "
        return (
            start + says(one)
                + (next.isEmpty
                    ? ""
                    : " After that, "
                        + next.map { ($0.message.isMine ? "you" : $0.name) + " wrote " + says($0) }.joined(
                            separator: ", and ") + "."),
            [one] + next
        )
    }

    /// What the same person wrote soon after a message, if it takes the message back or changes it.
    func takenBack(_ one: Asked) -> Asked? {
        return after(one).prefix(10).first {
            $0.account == one.account && $0.message.isMine == one.message.isMine
                && $0.message.text.range(of: Self.change, options: [.regularExpression, .caseInsensitive]) != nil
        }
    }
    static let change =
        "\\b(kidding|joking|joked?|jk|correction|actually|instead|i meant|my mistake|wrong|never ?mind|nvm|scrap that|forget (it|that)|changed?|moved|postponed|cancell?ed|not \\d)\\b|ล้อเล่น|เปลี่ยน|เลื่อน|ยกเลิก"

    /// Messages with a number or a day about the same thing as the question, the newest first. A page is held against
    /// them.
    /// A link is something that others wrote, and the digits of its address say nothing.
    func written(about question: Question) -> [Asked] {
        let words = Set(question.topic.filter { $0.count > 2 }.map(Self.stem))
        guard !words.isEmpty else { return [] }
        let isDay =
            question.text.range(
                of: "\\b(when|(what|which) (day|date|time)|until)\\b", options: [.regularExpression, .caseInsensitive])
            != nil
        let found = messages.compactMap { one -> (one: Asked, count: Int)? in
            let (text, isShare) = inWords(clean(one.message.text))
            let low = text.lowercased()
            let count = words.count { find($0, in: low) != nil }
            return !isShare && count >= min(2, words.count)
                && (isDay
                    ? Look.date.fits(low)
                        || low.range(
                            of: "\\b(at|by|until|till|from) \\d{1,2}\\b|\\b\\d{1,2}([:.]\\d{2}| ?[ap]m)\\b",
                            options: .regularExpression) != nil
                    : low.range(
                        of: "\\d|(mon|tues|wednes|thurs|fri|satur|sun)day|tomorrow", options: .regularExpression) != nil)
                ? (one, count) : nil
        }
        // Those with the most of its words, so that three about something else do not take the place of the right one.
        return found.enumerated().sorted { ($1.element.count, $0.offset) < ($0.element.count, $1.offset) }.prefix(3)
            .sorted { $0.offset < $1.offset }.map(\.element.one)
    }

    /// A price on a page that was open after somebody wrote another one: "a hall ticket is 20 euros" on the 15th, and 25
    /// on the page of the hall on the 26th. Only the newest such page, and only lines that have every word of the
    /// question themselves: on the page of the hall tickets, parking has a price too.
    /// `said` is what the model answered, and `cited` are its messages. The old price has to be in both.
    /// shortcut: prices only. For days, what a friend wrote about their own party counts more than any page.
    func newerPrice(_ question: Question, said: String, cited: [Asked]) -> (
        lines: [String], page: Evidence, date: Date, old: Asked
    )? {
        // What somebody sells has no page, and a question with two parts would lose one of them.
        guard question.people.isEmpty, question.choices.isEmpty,
            has("\\b(how much (is|are|does|do|for)|(price|cost) (of|for))\\b", question.text),
            !has(
                "\\b(i|we|my|our|me|owe|paid|his|hers?|their|theirs|your|yours|and|or|when|where|who|why|which)\\b|,|\\?.*\\w|(?<!\\b(what|how|it|that))['’]s\\b",
                question.text)
        else { return nil }
        /// "1,200" and "1200" are one amount, and so are "20" and "20.00".
        func amounts(_ text: String) -> Set<String> {
            let text = text.replacingOccurrences(
                of: "(?<=\\d)[.,\u{a0}\u{202f}](?=\\d{3}(\\D|$))", with: "", options: .regularExpression)
            return Set(
                text.matches(of: #/\d+(?:[.,]\d+)*/#).map {
                    String($0.0).replacingOccurrences(of: "[.,]0?0$", with: "", options: .regularExpression)
                })
        }
        let words = question.topic.filter { !has("^(costs?|prices?|much|pay|euros?|dollars?)$", $0) }
        let told = amounts(said).subtracting(words)  // the 17 of "nova phone 17" is no price
        guard words.count > 1,
            let old = cited.filter({ !amounts($0.message.text).isDisjoint(with: told) }).max(by: {
                $0.message.date < $1.message.date
            })
        else { return nil }
        let before = amounts(old.message.text).intersection(told)
        let price =
            "[$€£฿¥₹] ?\\d+([.,]\\d+)*|\\d+([.,]\\d+)* ?([$€£฿¥₹]|(eur|euros?|usd|dollars?|baht|thb|pounds?|gbp|kr|sek|nok|dkk|inr|rupees?|yen)\\b)"
        func hasAll(_ text: String) -> Bool {
            words.allSatisfy { word in
                // The 17 of "nova phone 17" is no other number, and "xl" no part of a word.
                let isWhole = word.count < 4 || word.contains(where: \.isNumber)
                guard word.utf8.allSatisfy({ $0 < 128 }) else { return find(word, in: text) != nil }
                return has(
                    "\\b" + NSRegularExpression.escapedPattern(for: isWhole ? word : Self.stem(word)) + (isWhole ? "\\b" : ""),
                    text)
            }
        }
        var best: (lines: [String], id: String, date: Date)?
        for (index, thing) in things.enumerated() where thing.picture == nil && !thing.isAIChat {
            guard let page = thing.page, page.isWeb, !page.isBeside, !speaksToAI(thing.name) else { continue }
            // The newest look with a price counts, and not an older one of the same page.
            for moment in page.moments where moment.capture.date > max(old.message.date, best?.date ?? .distantPast) {
                // Hiding secrets is slow, and most pages have none of the words.
                guard hasAll(moment.capture.text) else { continue }
                let lines = hideSecrets(moment.capture.text).split(separator: "\n")
                var found: [String] = []
                for place in lines.indices {
                    let line = lines[place], text = String(line)
                    guard line.count < 120,
                        hasAll(
                            text.replacingOccurrences(
                                of: price, with: " ", options: [.regularExpression, .caseInsensitive])),
                        !speaksToAI(line), !isHeld(line, thing)
                    else { continue }
                    if has(price, text) {
                        found.append(text)
                    } else if place + 1 < lines.endIndex, case let next = String(lines[place + 1]), next.count < 20,
                        has("^\\W*(\(price))\\W*$", next)
                    {
                        found.append("\(text): \(next)")  // it often stands alone on the next line
                    }
                }
                if !found.isEmpty { best = (found, "p\(index)", moment.capture.date) }
            }
        }
        guard let best, let page = evidence(best.id) else { return nil }
        var lines: [String] = []
        for line in best.lines where !lines.contains(line) { lines.append(line) }
        // It still has the old price, also as "1 200 kr". And of many prices nobody knows which one is meant.
        let isSame = lines.contains { line in
            let joined = line.replacingOccurrences(of: "(?<=\\d) (?=\\d{3}\\b)", with: "", options: .regularExpression)
            return !amounts(line).union(amounts(joined)).isDisjoint(with: before)
        }
        return isSame || lines.count > 3 ? nil : (lines, page, best.date, old)
    }

    /// If a message says another number or day than an answer about the same thing. Nearly all words of the question
    /// have to be in it, because "the school party is on the 3rd" does not say when the school holiday ends.
    func disagrees(_ one: Asked, with answer: String, _ question: Question) -> Bool {
        let words = Set(question.topic.filter { $0.count > 2 }.map(Self.stem))
        let text = inWords(clean(one.message.text)).text.lowercased()
        guard words.count(where: { find($0, in: text) != nil }) >= max(min(2, words.count), words.count - 1) else {
            return false
        }
        let said = saidDays(text, on: one.message.date)
        let other = saidDays(answer, on: now)
        for (mine, theirs) in [(said.months, other.months), (said.weekdays, other.weekdays)]
        where !mine.isEmpty && mine.isDisjoint(with: theirs) && (!theirs.isEmpty || said.numbers.isEmpty) {
            return true
        }
        return !said.numbers.isSubset(of: other.numbers)
    }

    /// If all pages that an answer names are windows of a chat, of which only the text or the picture is saved. Then it
    /// is what somebody wrote, too.
    func isFromChats(_ answer: String) -> Bool {
        let some = answer.matches(of: #/\bp\d+\b/#).compactMap { thing(String($0.0)) }
        return !some.isEmpty && some.allSatisfy { things[$0].page?.moments.contains { isChat($0.capture) } == true }
    }

    func open(_ id: String, about words: String) -> String {
        if let message = message(id) {
            let chat = chat(of: message).reversed() as [Asked]
            let place = chat.firstIndex { $0.message.id == message.message.id }!
            return chat[max(0, place - 12)...min(chat.count - 1, place + 20)].map(line).joined(separator: "\n")
        }
        guard let index = thing(id) else { return "There is no \(id). Use an id from a result, such as m12 or p3." }
        guard var page = things[index].page else {
            return line(index, .distantPast, .distantFuture)
                + (things[index].last < textSince
                    ? "\nIt is older than the pages whose text was looked through, so its text is not here. Say that, and not that it was not saved."
                    : "\nIts text was not saved.")
        }
        // Of a picture, Claude gets only the lines near the words, and not all that was in the window.
        if isSending, things[index].picture != nil {
            let lines = shown(page.moments[0].capture.text.components(separatedBy: "\n"), things[index])
            let about = searchWords(words).filter { $0.count > 2 }.map(Self.stem)
            let counts = lines.map { line in
                let low = line.lowercased()
                return about.filter { find($0, in: low) != nil }.count
            }
            let best = counts.max() ?? 0
            let near =
                best == 0
                ? []
                : lines.indices.filter { place in
                    (max(0, place - 2)...min(lines.count - 1, place + 2)).contains { counts[$0] == best }
                }.prefix(24).map { lines[$0] }
            return line(index, .distantPast, .distantFuture) + "\n"
                + (near.isEmpty
                    ? "None of its lines has these words. Open it with other words in “about”."
                    : near.joined(separator: "\n") + "\n(These are only the lines near those words.)")
        }
        if page.isBeside {
            return line(index, .distantPast, .distantFuture) + "\n" + Self.aboutLists + "\n"
                + listLines(page, about: searchWords(words).filter { $0.count > 2 }.map(Self.stem), limit: 3000).joined(
                    separator: "\n")
        }
        // Before it is cut into lines, or a password could lose the word above it that gives it away.
        page.moments = page.moments.map { moment in
            var capture = moment.capture
            capture.text = hideSecrets(capture.text)
            return Found(id: moment.id, capture: capture)
        }
        let about = searchWords(words).filter { $0.count > 3 }
        var text = pageForClaude(page, about: about, limit: isSending ? 12_000 : 3000)
        if text.utf8.count > text.count * 3 / 2 {
            text = pageForClaude(page, about: about, limit: isSending ? 6000 : 1500)
        }
        let isAll = text.count >= pageForClaude(page, about: about, limit: .max).count
        text = text.split(separator: "\n").filter { !isHeld($0, things[index]) }.joined(separator: "\n")
        return line(index, .distantPast, .distantFuture) + "\n" + text
            + (isAll
                ? ""
                : "\n(The page is longer, and “(…)” is where something was left out. For another part, open it with “about”. \(isSending ? "" : " If a lot fits, name 10 at most and say that there is more."))")
    }

    func chat(_ name: String, about: String = "", _ from: Date, _ to: Date) -> String {
        let wanted = clean(name).lowercased()
        let first = { (one: String) in one.lowercased().split(separator: " ").first.map(String.init) ?? "" }
        var fits = people.filter { person in ([person.name] + person.otherNames).contains { $0.lowercased() == wanted }
        }
        if fits.isEmpty { fits = people.filter { $0.isFound(by: searchWords(wanted)) } }
        if fits.isEmpty { fits = people.filter { isNearly(first($0.name), first(wanted)) } }
        guard !fits.isEmpty else {
            return
                "No chat with “\(name)”. There are chats with: \(people.prefix(30).map(\.name).joined(separator: ", "))."
        }
        // The same name twice, such as on WhatsApp and with a number alone, is read together.
        guard fits.count == 1 || Set(fits.map { $0.name.lowercased() }).count == 1 && !fits[0].isGroup else {
            return "This can be \(fits.prefix(6).map(\.name).joined(separator: " or ")). Use the full name."
        }
        let own = Set(fits.flatMap { $0.accounts.map(\.id) })
        // A group is every message in it. A person is the chat of two, and what they said in groups.
        let all = messages.filter {
            (own.contains($0.account) || fits[0].isGroup && $0.message.chat == fits[0].name) && $0.message.date >= from
                && $0.message.date < to
        }
        if let talks = talks(with: fits[0], own, about, from, to) { return talks }
        let most = isSending ? 120 : 40
        guard !all.isEmpty else { return "No messages with \(fits[0].name) in that time." }
        return "Chat with \(fits[0].name), oldest first"
            + (all.count > most ? ", the newest \(most) of \(all.count). Use search for older ones" : "") + ":\n"
            + all.prefix(most).reversed().map(line).joined(separator: "\n")
    }

    /// Every talk with somebody that names a thing or another person, with the lines around it. "He ranted for an hour"
    /// is part of it too. Nil if none does.
    func talks(with person: Person, _ own: Set<Int64>, _ about: String, _ from: Date, _ to: Date) -> String? {
        let topic = Set(whatItIsAbout(about).map(Self.stem))
        guard !topic.isEmpty else { return nil }
        // Somebody the user knows can be written about by another name.
        func first(_ name: String) -> String? { name.lowercased().split { !$0.isLetter }.first.map(String.init) }
        let meant = people.filter { one in
            ([one.name] + nicknames(one)).compactMap(first).contains { topic.contains(Self.stem($0)) }
        }
        let others = Set(meant.flatMap { [$0.name] + $0.otherNames }.compactMap(first).filter { $0.count > 2 })
        func place(_ one: Asked) -> String { one.message.chat.map { "group " + $0 } ?? "\(one.account)" }
        let theirs = Set(
            messages.filter { own.contains($0.account) || person.isGroup && $0.message.chat == person.name }.map(place))
        var talks: [[Asked]] = []
        for chat in Dictionary(
            grouping: messages.reversed().filter {
                theirs.contains(place($0)) && $0.message.date >= from && $0.message.date < to
            }, by: place
        ).values {
            var kept: Set<Int> = []
            for (index, one) in chat.enumerated() {
                let text = clean(one.message.text).lowercased()
                guard
                    topic.filter({ find($0, in: text) != nil }).count * 2 > topic.count
                        || !others.isDisjoint(with: text.split { !$0.isLetter }.map(String.init))
                else { continue }
                // It goes on as long as "he", "she" or "they" comes up again soon.
                for step in [-1, 1] {
                    var last = index
                    var end = index + step * 6
                    var next = index + step
                    while chat.indices.contains(next), abs(next - last) <= 10,
                        abs(chat[next].message.date.timeIntervalSince(chat[next - step].message.date)) < 3 * 3600
                    {
                        if chat[next].message.text.range(
                            of: "\\b(he|she|they)(['’]?(s|re|ll|d))?\\b|\\b(him|his|her|hers|them|their)\\b",
                            options: [.regularExpression, .caseInsensitive]) != nil
                        {
                            (last, end) = (next, step > 0 ? max(end, next + 3) : min(end, next - 3))
                        }
                        next += step
                    }
                    for near in stride(from: index, through: end, by: step) {
                        guard chat.indices.contains(near),
                            near == index
                                || abs(chat[near].message.date.timeIntervalSince(chat[near - step].message.date)) < 3
                                    * 3600
                        else { break }
                        kept.insert(near)
                    }
                }
                kept.formUnion(chat.indices.filter { answers[chat[$0].message.id] == one.message.id })
            }
            for index in kept.sorted() {
                if kept.contains(index - 1),
                    chat[index].message.date.timeIntervalSince(chat[index - 1].message.date) < 3 * 3600
                {
                    talks[talks.count - 1].append(chat[index])
                } else {
                    talks.append([chat[index]])
                }
            }
        }
        talks = talks.filter { talk in
            talk[0].message.chat == nil || person.isGroup
                || talk.contains { own.contains($0.account) && !$0.message.isMine }
        }.sorted { $0[0].message.date > $1[0].message.date }
        guard !talks.isEmpty else { return nil }
        // The newest ones first, until there is no room.
        var parts: [String] = []
        var size = 0
        // The newest talk about a plan can end long before it was agreed.
        let goesOn =
            readsOn
            ? readOn(
                talks.joined().filter { one in
                    place(one) == place(talks[0][0])
                        && topic.filter { find($0, in: clean(one.message.text).lowercased()) != nil }.count * 2
                            > topic.count
                }) : nil
        for talk in talks {
            let part = (talk[0].message.chat.map { "In the group \($0):\n" } ?? "") + lines(talk)
            guard parts.isEmpty || size + part.utf8.count < (isSending ? 40_000 : 6_000) else { break }
            parts.append(part)
            size += part.utf8.count
        }
        return
            "What was written with \(person.name) about “\(about)”, \(talks.count) talk\(talks.count == 1 ? "" : "s"), oldest first"
            + (parts.count < talks.count ? ", without the \(talks.count - parts.count) oldest" : "")
            + ". “He”, “she” or “they” in them is probably who the talk is about, unless the lines show somebody else.\n"
            + parts.reversed().joined(separator: "\n(Later.)\n") + (goesOn.map { "\n" + $0 } ?? "")
    }

    /// "What did I talk to Ana about Kit", as the chat to read and what for.
    func talkedAbout(_ question: Question) -> (name: String, about: String)? {
        guard
            let found = question.text.firstMatch(
                of:
                    #/(?i)^(.*\b(?:talk\w*|say|said|discuss\w*|chat\w*|tell|told|text\w*|speak|spoke|mention\w*|wr[io]te|written)\b.*?)\babout\b(.+)$/#
            )
        else { return nil }
        var about = String(found.2)
        var who = named(in: String(found.1))
        if let end = about.range(of: "\\s(with|to)\\s.+$", options: [.regularExpression, .caseInsensitive]),
            let person = named(in: String(about[end]))
        {
            who = person
            about.removeSubrange(end)
        }
        let words = Set(about.lowercased().split { !$0.isLetter }.map(String.init))
        guard let person = who ?? question.people.first(where: { firstName($0.name).map(words.contains) != true })
        else { return nil }
        about = about.trimmingCharacters(in: .whitespaces.union(.punctuationCharacters))
        return whatItIsAbout(about).isEmpty ? nil : (person.name, about)
    }

    /// The numbers of Websites and Apps. Those of the pages are less, because not all of the time has a page.
    func appTimes(_ from: Date, _ to: Date) -> String {
        let all = Dictionary(grouping: timed.filter { $0.end > from && $0.start < to }, by: \.placeName).map {
            name, visits in
            (
                name,
                visits.reduce(0) { sum, one in
                    let whole = one.end.timeIntervalSince(one.start)
                    let part = min(one.end, to).timeIntervalSince(max(one.start, from))
                    return sum + (whole > 0 ? one.seconds * part / whole : one.seconds)
                }
            )
        }.filter { $0.1 >= 1 }.sorted { ($0.1, $1.0) > ($1.1, $0.0) }
        return all.isEmpty
            ? ""
            : appTimesTitle + ": "
                + all.prefix(40).map { "\(withheld($0.0).prefix(60)) \(spent($0.1))" }.joined(separator: "; ") + "."
    }

    func activity(_ from: Date, _ to: Date) -> String {
        let times = appTimes(from, to)
        let open = things.indices.filter { things[$0].isOpened && things[$0].wasOpen(from, to) }.sorted {
            (things[$0].seconds(from, to), $1) > (things[$1].seconds(from, to), $0)
        }
        let said = messages.filter { $0.message.date >= from && $0.message.date < to }
        // What is planned for one day is written in a chat or on a page of another day.
        var planned: [String] = []
        if to != .distantFuture, to.timeIntervalSince(from) <= 90_000 {
            let day = from.formatted(english.day().month(.wide)).lowercased().split(separator: " ")
            let names = ["\(day[0]) \(day[1])", "\(day[1]) \(day[0])", "\(day[0]) \(day[1].prefix(3)) "]
            func has(_ text: String) -> Bool {
                let text = " " + text.lowercased() + " "
                return names.contains { text.contains(" " + $0) }
            }
            // "Sunday" in a message is the first Sunday after it.
            let weekday = from.formatted(english.weekday(.wide)).lowercased()
            func means(_ one: Asked) -> Bool {
                from > one.message.date && from.timeIntervalSince(one.message.date) < 7 * 86_400
                    && find(weekday, in: one.message.text.lowercased()) != nil
            }
            planned =
                messages.filter { has($0.message.text) || means($0) }.prefix(6).flatMap { one -> [String] in
                    // "Bring it on the 29th" says nothing without the message before it.
                    guard
                        one.message.text.range(
                            of: "\\b(it|that|them|there|then|this)\\b", options: [.regularExpression, .caseInsensitive])
                            != nil,
                        let before = chat(of: one).drop(while: { $0.message.id != one.message.id }).dropFirst().first
                    else { return [line(one)] }
                    return [line(before), line(one)]
                }
                + things.indices.compactMap { index in
                    things[index].page?.moments.lazy.filter { moment in
                        let text = moment.capture.text.lowercased()
                        return names.contains { text.contains($0.trimmingCharacters(in: .whitespaces)) }
                    }
                    .flatMap { hideSecrets($0.capture.text).split(separator: "\n") }.first {
                        has(String($0)) && !speaksToAI($0) && !isHeld($0, things[index])
                    }.map { line(index, .distantPast, .distantFuture) + ". It has: “\($0.prefix(160))”" }
                }.prefix(6)
            if !planned.isEmpty { planned.insert("Written about that day:", at: 0) }
        }
        guard !open.isEmpty || !said.isEmpty || !planned.isEmpty || !times.isEmpty else {
            return "Nothing was saved in that time, and nothing is written about it." + notTimed + began(from)
                + unsaved(from, to)
        }
        let chats = Dictionary(grouping: said) { $0.message.chat ?? $0.name }.sorted {
            ($0.value.count, $1.key) > ($1.value.count, $0.key)
        }
        return
            ((times.isEmpty ? [] : [times]) + open.prefix(20).map { line($0, from, to) }
            + (open.count > 20 ? ["(\(open.count - 20) more were open for a shorter time.)"] : [])
            + chats.prefix(8).map { name, some in
                "Chat with \(name), \(some.count) messages, the last: " + line(some[0])
            } + planned).joined(separator: "\n") + notTimed + began(from) + unsaved(from, to)
    }

    /// Adding up is done here, because a model gets sums wrong.
    func time(_ ids: [String], _ from: Date, _ to: Date) -> String {
        let some = Set(ids.compactMap(thing))
        guard !some.isEmpty else { return "Give the ids of pages, such as p3." }
        return
            "\(some.sorted().map { "p\($0)" }.joined(separator: ", ")) were open for \(spent(some.reduce(0) { $0 + things[$1].seconds(from, to) })) together."
    }

    /// The first person with a saved chat whose name is in this text.
    func named(in text: String) -> Person? {
        let words = Set(text.lowercased().split { !$0.isLetter }.map(String.init))
        return people.first { person in
            let first = person.name.lowercased().split { !$0.isLetter }.first.map(String.init) ?? ""
            return !person.isGroup && first.count > 2 && words.contains(first)
        }
            ?? {  // by a nickname, or the first name of another account, if only one person has it and it is no everyday word
                let fits = people.filter { person in
                    !person.isGroup
                        && (nicknames(person).contains { name in
                            let parts = name.lowercased().split { !$0.isLetter }.map(String.init)
                            return parts.joined().count > 2 && words.isSuperset(of: parts)
                                && !parts.allSatisfy { smallWords.contains($0) || nameWords.contains($0) }
                        }
                            || person.moreNames.contains {
                                words.contains($0.lowercased().split { !$0.isLetter }.first.map(String.init) ?? "")
                            })
                }
                return fits.count == 1 ? fits[0] : nil
            }()
    }

    /// Names that you added, without numbers and addresses.
    func nicknames(_ person: Person) -> [String] {
        person.otherNames.filter {
            $0.contains(where: \.isLetter) && contactDetails(in: $0).isEmpty
                && $0.lowercased() != person.name.lowercased()
        }
    }

    /// For Claude: which names are of one person, also those of joined accounts. All other names of who is asked about,
    /// and else only one that stands whole in the question or in a found message. A page can name anybody, so it never
    /// brings one along.
    func namesOfOne(asked: String, found: String = "") -> String {
        func spaced(_ text: String) -> String {
            " " + text.lowercased().split { !$0.isLetter && !$0.isNumber }.joined(separator: " ") + " "
        }
        let question = spaced(asked)
        let told = spaced(found.split(separator: "\n").filter { $0.contains(#/\[m\d+\]/#) }.joined(separator: "\n"))
        return people.compactMap { person in
            let all = person.moreNames.filter { contactDetails(in: $0).isEmpty }.reduce(into: nicknames(person)) {
                if !$0.contains($1) { $0.append($1) }
            }
            guard !person.isGroup, !all.isEmpty else { return nil }
            let first = firstName(person.name) ?? ""
            let isCommon = first.count < 3 || smallWords.contains(first) || nameWords.contains(first)
            let isAsked =
                question.contains(spaced(person.name)) || !isCommon && question.contains(" \(first) ")
                || all.contains { question.contains(spaced($0)) }
            let known = isAsked ? all : all.filter { told.contains(spaced($0)) }
            return known.isEmpty ? nil : "One person: \(past(([person.name] + known).joined(separator: ", ")))\n"
        }.prefix(20).joined()
    }

    /// The messages of a person, the newest first.
    func messages(with person: Person) -> [Asked] {
        let own = Set(person.accounts.map(\.id))
        return messages.filter { own.contains($0.account) }
    }

    /// The only one of them with a message about this. Nil if it is nobody, or more than one.
    func onlyOne(of choices: [Person], about topic: [String]) -> Person? {
        let words = topic.filter { $0.count > 2 }.map(Self.stem)
        guard !words.isEmpty else { return nil }
        let fits = choices.filter { person in
            messages(with: person).contains { one in
                let text = one.message.text.lowercased()
                return words.filter { find($0, in: text) != nil }.count * 2 >= words.count
            }
        }
        return fits.count == 1 ? fits[0] : nil
    }

    /// The newest thing you said about somebody, always in your words: if it is a yes is for you and Claude to read,
    /// not for a list of words.
    func wasTold(_ name: String) -> String? {
        guard let first = firstName(name), first.count > 1 else { return nil }
        // Two people called Ana: then it has to have more of the name than that.
        let isShared = people.filter { !$0.isGroup && firstName($0.name) == first }.count > 1
        let rest = name.lowercased().split { !$0.isLetter }.dropFirst()
        return statements.first { one in
            let words = one.words.lowercased().split { !$0.isLetter }
            return words.contains(Substring(first)) && (!isShared || rest.contains(where: words.contains))
        }.map { "you told me\($0.date.map { " on " + dayAndMonth($0) } ?? ""): “\(clean($0.words).prefix(80))”" }
    }

    func isHeld(_ line: Substring, _ thing: Thing) -> Bool {
        guard let asked, !thing.isAIChat, thing.page?.isBeside != true, ownPages[thing.key] == nil,
            thing.page?.isWeb == true,
            let first = asked.name.lowercased().split(whereSeparator: { !$0.isLetter }).first, first.count > 2
        else { return false }
        return line.lowercased().split { !$0.isLetter }.contains(first)
    }

    /// The pages of these ids that say something about the person of the question.
    func held(_ ids: [String]) -> [String] {
        ids.compactMap(thing).map { things[$0] }.filter { one in
            one.page?.moments.contains { $0.capture.text.split(separator: "\n").contains { isHeld($0, one) } } == true
        }.map(\.name)
    }

    /// Without the phone number of somebody who has a name.
    func withNames(_ text: String, _ question: String) -> String {
        // "Nora's new number is …" is the answer.
        guard text.contains(#/\d{3}/#),
            question.range(
                of: "\\b(numbers?|phones?|call|whatsapp|contact|reach|ring)\\b",
                options: [.regularExpression, .caseInsensitive]) == nil,
            text.range(
                of: "\\b(numbers?|phone)\\b[^.\\d]{0,25}\\b(is|was|to)\\W*\\d",
                options: [.regularExpression, .caseInsensitive]) == nil
        else { return text }
        var text = text
        for person in people where !person.isGroup && contactDetails(in: person.name).isEmpty {
            for number in Set(([person.name] + person.otherNames + person.accounts.map(\.key)).flatMap(contactDetails))
            where number.count > 7 && !number.contains("@") {
                let pattern =
                    (number.hasPrefix("+") ? "\\+" : "(?<![\\d+])")
                    + number.filter(\.isNumber).map(String.init).joined(separator: "[ ()-]*") + "(?!\\d)"
                if text.localizedCaseInsensitiveContains(person.name.split(separator: " ")[0]) {
                    text = text.replacingOccurrences(
                        of: ",? (from|by|with|using)( the number)? \(pattern),?| ?\\(\(pattern)\\)|, \(pattern)(?=,)",
                        with: "", options: .regularExpression)
                } else {
                    text = text.replacingOccurrences(
                        of: pattern, with: NSRegularExpression.escapedTemplate(for: person.name),
                        options: .regularExpression)
                }
            }
        }
        return text
    }

    /// If all pages that an answer names are the user's own.
    func isOwn(_ answer: String) -> Bool {
        let some = answer.matches(of: #/\bp\d+\b/#).compactMap { thing(String($0.0)) }
        return !some.isEmpty && some.allSatisfy { ownPages[things[$0].key] != nil }
    }
}
