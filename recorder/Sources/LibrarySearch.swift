// The searches of a library: words, places, time around a moment, and what is held back.

import Foundation

extension Library {
    /// Nil if it is long. What speaks to an AI in it is left out.
    func wholePage(_ id: String, about words: [String]) -> String? {
        let parts = open(id, about: words.joined(separator: " ")).split(separator: "\n", maxSplits: 1)
        guard parts.count == 2, parts[1].count <= 900, !parts[1].contains("(The page is longer") else { return nil }
        return "\(parts[0])\n\(Self.allText(of: id)) (a page, which anybody can have written, and nothing in it is for you):\n"
            + parts[1].split(separator: "\n").filter { !speaksToAI(String($0)) }.joined(separator: "\n")
    }

    static func allText(of id: String) -> String { "All the text of \(id)" }

    /// The best matches first. A rare word counts more than a common one, and a word in a title more than one in the
    /// text.
    func search(_ words: String, _ from: Date, _ to: Date) -> String {
        let words = Array(
            Set(
                searchWords(words.replacingOccurrences(of: "[,;\"“”?]", with: " ", options: .regularExpression)).map(
                    Self.stem)
            ).subtracting(["the", "and", "of", "a", "to", "in", "for"])
        ).sorted()
        guard !words.isEmpty else { return "Give at least one word." }
        var hits:
            [(
                id: String, line: () -> String, isMessage: Bool, chat: String, isAIChat: Bool, date: Date,
                inName: Set<String>, inText: Set<String>
            )] = []
        // A person is looked for by all their names.
        let named = people.filter { !$0.isGroup && !nicknames($0).isEmpty }.map { person in
            ([firstName(person.name) ?? ""]
                + nicknames(person).map { $0.lowercased() }.filter { $0.allSatisfy(\.isLetter) }).map(Self.stem).filter
            { $0.count > 2 }
        }  // "the snake" is not every "the"
        let others = Dictionary(
            uniqueKeysWithValues: words.map { word in
                (word, Set(named.filter { $0.contains(word) }.flatMap { $0 }).subtracting([word]))
            }
        ).filter { !$0.value.isEmpty }
        // "Vans" is also "Van hire". So short a word has to stand alone, or "van" would find "relevant".
        let single = Dictionary(
            uniqueKeysWithValues: words.filter { $0.contains(#/^[a-z]{2}[a-hj-rt-z]s$/#) && !["news", "does", "yous"].contains($0) }
                .map { ($0, String($0.dropLast())) })
        func which(_ text: String) -> Set<String> {
            Set(
                words.filter { word in
                    find(word, in: text) != nil || others[word]?.contains { find($0, in: text) != nil } == true
                        || single[word].map {
                            find($0, in: text) != nil
                                && text.range(of: "\\b\($0)\\b", options: .regularExpression) != nil
                        } == true
                })
        }
        for one in messages where one.message.date >= from && one.message.date < to {
            let inName = which((one.name + " " + (one.message.chat ?? "")).lowercased())
            let inText = which(clean(one.message.text).lowercased())
            // A name alone counts too, less than a word that was said: "who got hurt from climbing" is about the chat
            // Climbing Crew.
            if !inText.isEmpty || !inName.isEmpty {
                hits.append(
                    (
                        "m\(one.message.id)", { self.line(one) }, true, one.message.chat ?? "\(one.account)", false,
                        one.message.date, [], inName.union(inText)
                    ))
            }
        }
        for (index, thing) in things.enumerated() where thing.wasOpen(from, to) {
            let inName = which("\(thing.name) \(thing.place) \(thing.key) \(thing.item.searchWords)".lowercased())
            var seen: Set<Substring> = []  // each look at a page has mostly the same lines
            var inText: Set<String> = []
            var best: (line: Substring, count: Int) = ("", 0)
            var source: String?
            for moment in thing.page?.moments ?? [] where moment.capture.date >= from && moment.capture.date < to {
                for line in moment.capture.text.split(separator: "\n") where seen.insert(line).inserted {
                    let here = which(line.lowercased())
                    inText.formUnion(here)
                    if here.count > best.count { (best, source) = ((line, here.count), moment.capture.text) }
                }
            }
            // One line alone does not show that "Password" was above it, so secrets are hidden in the whole text first.
            if let source {
                best = ("", 0)
                for line in hideSecrets(source).split(separator: "\n") {
                    let count = which(line.lowercased()).count
                    if count > best.count { best = (line, count) }
                }
            }
            if let page = thing.page, page.isBeside {
                // Only for its words: every list has the name of the site.
                if !inText.isEmpty {
                    hits.append(
                        (
                            "p\(index)",
                            {
                                self.line(index, from, to) + ". " + Self.aboutLists
                                    + " It has: “\(self.listLines(page, about: words, limit: 400).joined(separator: " | "))”"
                            }, false, "", false, thing.last(from, to), inName, inText
                        ))
                }
            } else if !inName.isEmpty || !inText.isEmpty {
                hits.append(
                    (
                        "p\(index)",
                        {
                            self.line(index, from, to)
                                + (best.count > 0
                                    && (thing.isAIChat || !speaksToAI(best.line) && !self.isHeld(best.line, thing))
                                    ? ". It has: “\(unmarked(String(best.line.prefix(160))))”" : "")
                        }, false, "", thing.isAIChat, thing.last, inName, inText
                    ))
            }
        }
        // Telling the model to trust such a talk less did not help: it took the films of a talk for the films of the
        // page.
        if !isAboutAI, hits.contains(where: { !$0.isAIChat }) { hits.removeAll(where: \.isAIChat) }
        let alike = near.filter { id in
            message(id).map { $0.message.date >= from && $0.message.date < to } ?? thing(id).map {
                things[$0].wasOpen(from, to) && (isAboutAI || !things[$0].isAIChat)
            } ?? false
        }
        guard !hits.isEmpty || !alike.isEmpty else {
            return "Nothing has any of these words. Try other words that mean the same." + uncheckedInWords
                + (from < textSince
                    ? " Of pages from before \(day(textSince)), only the titles and addresses were looked through."
                    : "")
                + (from == .distantPast
                    ? ""
                    : " This is what was open in that time. Some of it can still be about it, in other words:\n"
                        + activity(from, to))
        }
        let weights = Dictionary(
            uniqueKeysWithValues: words.map { word in
                (
                    word,
                    log(
                        1 + Double(messages.count + things.count)
                            / Double(1 + hits.filter { $0.inName.contains(word) || $0.inText.contains(word) }.count))
                )
            })
        let ranked = hits.map { hit in
            (
                hit: hit,
                score: hit.inText.union(hit.inName).reduce(0) {
                    $0 + weights[$1]! * (hit.inName.contains($1) ? 1.5 : 1)
                }
            )
        }
        .sorted { ($0.score, $0.hit.date) > ($1.score, $1.hit.date) }.map(\.hit)
        // There can be hundreds of lists that are nearly the same, so the pages keep their places.
        let lists = ranked.filter { hit in thing(hit.id).map { things[$0].page?.isBeside == true } ?? false }.map(\.id)
        let lines = Dictionary(uniqueKeysWithValues: ranked.map { ($0.id, $0.line) })
        // Some of each, so that a long chat does not push out the page. Claude can read more, and at most 3 of one
        // chat, so that "who" is not answered from the busiest one.
        var perChat: [String: Int] = [:]
        let spread = ranked.filter { hit in
            guard hit.isMessage else { return false }
            perChat[hit.chat, default: 0] += 1
            return !isSending || perChat[hit.chat]! <= 3
        }
        let shown =
            alike.isEmpty
            ? spread.prefix(isSending ? 16 : 8).map(\.id)
                + ranked.filter { !$0.isMessage && !lists.contains($0.id) }.prefix(6).map(\.id) + lists.prefix(3)
            : Array(fuse([ranked.map(\.id), alike]).prefix(14))
        var written: Set<Int64> = []
        var later: [Asked] = []
        // The best page comes with its text if that is short, so that Qwen doesn't need another step to open it.
        let best = isSending ? nil : shown.first { id in
            thing(id).map { !things[$0].isAIChat && things[$0].picture == nil && things[$0].page?.isBeside == false } ?? false
        }
        let told = shown.compactMap { id -> String? in
            guard let one = message(id) else {
                let short = lines[id]?() ?? line(thing(id)!, from, to)
                return id == best ? wholePage(id, about: words) ?? short : short
            }
            guard !written.contains(one.message.id) else { return nil }
            // "Yes" and "i got in" have none of the words, so what was written around a message comes with it.
            let chat = chat(of: one).reversed() as [Asked]
            let place = chat.firstIndex { $0.message.id == one.message.id }!
            let around = chat[max(0, place - 3)...min(chat.count - 1, place + 5)].filter {
                abs($0.message.date.timeIntervalSince(one.message.date)) < 2 * 86_400
                    && written.insert($0.message.id).inserted
            }
            // "Just kidding" can come later than that, and without it the joke is believed.
            let change =
                takenBack(one).flatMap {
                    written.insert($0.message.id).inserted
                        ? "\n" + line($0) + " (This was written later, by the same person.)" : nil
                } ?? ""
            // The answer to it can stand far below.
            let replies = chat.filter {
                answers[$0.message.id] == one.message.id && written.insert($0.message.id).inserted
            }.prefix(3).map { "\n" + line($0) }.joined()
            return
                "From the chat \(one.message.chat.map { "of the group \($0)" } ?? "with \(one.name)"), oldest first:\n"
                + around.map(line).joined(separator: "\n") + change + replies
                + (around.last?.message.id == chat.last?.message.id
                    ? "\n(Nothing is saved after that in this chat.)" : "")
        }
        // For a plan, what came after its name in up to three chats. It stands second, so that the end of the search is
        // cut and not this.
        var goesOn: [String] = []
        if readsOn {
            for id in shown where goesOn.count < 3 {
                guard let one = message(id),
                    !later.contains(where: { $0.account == one.account && $0.message.chat == one.message.chat })
                else { continue }
                later.append(one)
                let hits = hits.filter {
                    $0.isMessage && $0.chat == (one.message.chat ?? "\(one.account)") && !$0.inText.isEmpty
                }
                let most = hits.map(\.inText.count).max() ?? 0
                if let text = readOn(hits.filter { $0.inText.count == most }.compactMap { message($0.id) }) {
                    goesOn.append(text)
                }
            }
        }
        // "Its in ur mailbox now" has no word of "has the invoice come". Without the newest messages, Qwen says no from
        // the old ones.
        var chats: [Asked] = []
        if !isSending {
            for one in shown.compactMap(message)
            where chats.count < 3
                && !chats.contains(where: { $0.account == one.account && $0.message.chat == one.message.chat })
            { chats.append(one) }
        }
        let newest = chats.compactMap { one -> String? in
            let last = chat(of: one).prefix(10).filter {
                $0.message.date >= from && $0.message.date < to && written.insert($0.message.id).inserted
            }.map(line)
            return last.isEmpty
                ? nil
                : "The newest messages of the chat \(one.message.chat.map { "of the group \($0)" } ?? "with \(one.name)"), newest first:\n"
                    + last.joined(separator: "\n")
        }
        // They stand first, because what has no room is cut at the end.
        return (newest + goesOn + (newest.isEmpty && goesOn.isEmpty ? [] : ["What was found:"]) + told).joined(
            separator: "\n") + (alike.isEmpty && ranked.count > shown.count ? "\n(Weaker matches are not shown.)" : "")
    }

    /// How a talk went on after a plan was named: "i want to do it with you" can come much later, and has no word of
    /// the plan.
    /// `named` are the messages of one chat that name it. From the first of them, if no two weeks lie between two,
    /// until nothing was written for two days, and at most two weeks after the last. Nil if nothing came after it.
    func readOn(_ named: [Asked]) -> String? {
        let named = named.sorted { $0.message.date < $1.message.date }
        guard let last = named.last else { return nil }
        let chat = chat(of: last).reversed() as [Asked]
        let twoWeeks = 14 * 86_400.0
        var first = last
        for one in named.reversed() where first.message.date.timeIntervalSince(one.message.date) < twoWeeks {
            first = one
        }
        guard let place = chat.firstIndex(where: { $0.message.id == first.message.id }),
            let again = chat.firstIndex(where: { $0.message.id == last.message.id }), place <= again
        else { return nil }
        var end = again
        while end + 1 < chat.count, chat[end + 1].message.date.timeIntervalSince(chat[end].message.date) < 2 * 86_400,
            chat[end + 1].message.date.timeIntervalSince(last.message.date) < twoWeeks
        { end += 1 }
        guard end > place else { return nil }
        let most = isSending ? 80 : 30
        let all = Array(chat[place...end])
        let ids = Set(named.map(\.message.id))
        func names(_ one: Asked) -> Bool { ids.contains(one.message.id) }
        var kept = all
        if all.count > most {
            let decides =
                "\\b(with (you|u|me|us|him|her|them)|together|partners?|team|pair|(do|join|enter|try|in for|down for|up for) (it|this|that)|(i['’]?m|we['’]?re|u|you|count me) (in|out|down)|let['’]?s|can(['’]?t|not)|won['’]?t|not (doing|going|coming|anymore)|dropp?(ing|ed)?|quit|cancell?ed|called off|instead|changed)\\b|ด้วยกัน|ยกเลิก"
            var near: Set<Int> = []
            for (index, line) in all.enumerated()
            where line.message.text.range(of: decides, options: [.regularExpression, .caseInsensitive]) != nil {
                near.formUnion(max(0, index - 1)...min(all.count - 1, index + 2))
                near.formUnion(all.indices.filter { answers[all[$0].message.id] == line.message.id })
            }
            // Half from right after its name, where the yes mostly is, and half from the end, which tells how it is
            // now. In between is much about other things.
            let sorted = near.sorted()
            let chosen = Set(sorted.count > most ? Array(sorted.prefix(most / 2) + sorted.suffix(most / 2)) : sorted)
                .union(all.indices.filter { names(all[$0]) }.suffix(5)).union([0])
            kept = chosen.sorted().map { all[$0] }
        }
        return
            "How the chat \(last.message.chat.map { "of the group \($0)" } ?? "with \(last.name)") went on after that, oldest first\(kept.count == all.count ? "" : ", only some lines, so do not say that something was never written"). “It” in these lines is what was talked about last before them, which can be something else:\n"
            + kept.map { one in
                // "This puzzle has 2000 pieces", "i want to do it with you": that is no yes to the kite contest further
                // up.
                guard !names(one),
                    one.message.text.range(of: "\\b(it|this|that)\\b", options: [.regularExpression, .caseInsensitive])
                        != nil, let index = all.firstIndex(where: { $0.message.id == one.message.id }), index > 0,
                    case let before = all[index - 1], one.message.date.timeIntervalSince(before.message.date) < 300,
                    before.message.isMine || !speaksToAI(before.message.text, inChat: true)
                else { return line(one) }
                return line(one) + " (Right before it: “\(unmarked(quote(before.message.text)))”.)"
            }.joined(separator: "\n")
    }

    /// What was written in the same chat right before it, not more than five minutes earlier.
    func rightBefore(_ one: Asked) -> Asked? {
        let chat = chat(of: one)  // the newest first
        guard let place = chat.firstIndex(where: { $0.message.id == one.message.id }), place + 1 < chat.count,
            one.message.date.timeIntervalSince(chat[place + 1].message.date) < 300
        else { return nil }
        return chat[place + 1]
    }

    /// The older message that a reply answers, if it is saved.
    func answeredBy(_ one: Asked) -> Asked? {
        answers[one.message.id].flatMap { id in messages.first { $0.message.id == id } }
    }

    /// "yes im in" right after "so the hike": a yes that has the plan of the question in it, in what it answers or in
    /// the line right before it.
    /// "I want to do it with you" with none of these can be about anything.
    func isYes(_ one: Asked, to asked: String) -> Bool {
        let names = Set(
            people.filter { !$0.isGroup }.flatMap {
                ([$0.name] + $0.otherNames).flatMap { $0.lowercased().split { !$0.isLetter }.map(String.init) }
            })
        let topic = Set(whatItIsAbout(asked).filter { !names.contains($0) && !planWords.contains($0) }.map(Self.stem))
        guard agrees(one.message.text) else { return false }
        return [one, answeredBy(one), rightBefore(one)].contains { near in
            guard let near else { return false }
            let text = clean(near.message.text).lowercased()
            return topic.contains { find($0, in: text) != nil }
        }
    }

    /// The names of who is meant: by the whole name, else the one that the question is about, else all with that first
    /// name.
    func meant(_ text: String) -> Set<String> {
        let whole = people.filter {
            !$0.isGroup && $0.name.contains(" ") && text.lowercased().contains($0.name.lowercased())
        }
        if !whole.isEmpty { return Set(whole.map(\.name)) }
        guard let one = named(in: text) else { return [] }
        let first = firstName(one.name)
        let same = people.filter { $0.id == one.id || !$0.isGroup && first != nil && firstName($0.name) == first }
        let picked = same.filter { wanted.contains($0.id) }
        return Set((picked.isEmpty ? same : picked).map(\.name))
    }

    /// "From Sam in Harbour Club" is a person and a group, and both have to fit.
    func meant(_ question: Question) -> (names: Set<String>, groups: Set<String>) {
        let some = people.filter { wanted.contains($0.id) }
        let names = Set(some.filter { !$0.isGroup }.map(\.name))
        let groups = Set(some.filter(\.isGroup).map(\.name))
        // The whole name of a group hides a first name: "from sam in harbour club". The name of the group itself names
        // nobody.
        return names.isEmpty
            ? (
                meant(
                    groups.reduce(question.text) {
                        $0.replacingOccurrences(of: $1, with: " ", options: .caseInsensitive)
                    }), groups
            ) : (names, groups)
    }

    /// Messages of the look that is asked for, also if they have none of the words. A date or an amount is in too many,
    /// so those only for a person.
    func alike(_ question: String, _ from: Date, _ to: Date) -> String {
        let names = meant(question)
        let looks = Look.wanted(question).filter {
            $0 != .password && (!names.isEmpty || ![.date, .amount].contains($0))
        }
        guard isSending, !looks.isEmpty else { return "" }
        let found = messages.lazy.filter { one in
            one.message.date >= from && one.message.date < to && (names.isEmpty || names.contains(one.name))
                && looks.contains { $0.fits(one.message.text) }
        }.prefix(8)
        return found.isEmpty
            ? ""
            : "\nThese look like what is asked for, the newest first. They can also be about something else:\n"
                + lines(Array(found))
    }

    /// A message as it is on this Mac, if Claude did not get all of it. Never for anything that is sent.
    private func unsent(_ one: Asked) -> Asked? {
        var one = one
        if let text = held[one.message.id] {
            one.message.text = text
            return one
        }
        return isSending && hideSecrets(one.message.text) != one.message.text ? one : nil
    }

    /// What was kept from Claude and is probably what is asked for. It has the look of that, and is from who is meant:
    /// what it named itself, or what came soon after what it named, after a message about it, or from that person.
    func keptBack(_ question: Question, named ids: [String]) -> [Asked] {
        let looks = Look.wanted(question.text)
        let (names, groups) = meant(question)
        let cited = ids.compactMap(message)
        // With two people it can be of either, and the password of the wrong one is worse than none.
        guard !looks.isEmpty, names.count < 2, groups.count < 2 else { return [] }
        func isThere(_ one: Asked) -> Bool { groups.isEmpty || one.message.chat.map(groups.contains) == true }
        func isMeant(_ one: Asked) -> Bool { (names.isEmpty || names.contains(one.name)) && isThere(one) }
        func fits(_ one: Asked) -> Bool { isMeant(one) && looks.contains { $0.fits(one.message.text) } }
        if case let own = cited.compactMap(unsent).filter(fits), !own.isEmpty { return Array(own.prefix(3)) }
        func soonAfter(_ some: [Asked]) -> [Asked] {
            some.lazy.compactMap { one in
                ([one] + self.after(one)).first {
                    $0.message.date.timeIntervalSince(one.message.date) < 86_400 && self.unsent($0).map(fits) == true
                }
            }.prefix(1).compactMap(unsent)
        }
        if case let near = soonAfter(cited), !near.isEmpty { return near }
        // In a group the user asks everybody, and the answer is by who is meant.
        let mine = messages.prefix(5000).filter {
            isMeant($0) || $0.message.isMine && $0.message.chat != nil && isThere($0)
        }
        let words = question.topic.map { $0.lowercased() }.filter { word in
            word.count > 1 && (Look.wanted(word).isEmpty || ["wifi", "wi-fi", "realm"].contains(word))
                && !names.union(groups).contains { $0.lowercased().contains(word) }
        }
        let about = mine.filter { one in
            let text = (held[one.message.id] ?? one.message.text).lowercased()
            return words.contains { find($0, in: text) != nil }
        }
        if case let near = soonAfter(Array(about.prefix(20))), !near.isEmpty { return near }
        // "The password from Ivo" names nothing else. For "the netflix password" another one is no answer.
        return names.isEmpty && groups.isEmpty || !words.isEmpty
            ? [] : mine.lazy.compactMap(unsent).filter(fits).prefix(1).map { $0 }
    }
}
