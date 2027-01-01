// Do the names, numbers and amounts of an answer stand in what was found?

import Foundation

extension Library {
    // MARK: Ids

    func message(_ id: String) -> Asked? {
        id.hasPrefix("m") ? Int64(id.dropFirst()).flatMap { number in messages.first { $0.message.id == number } } : nil
    }

    func thing(_ id: String) -> Int? {
        id.hasPrefix("p") ? Int(id.dropFirst()).flatMap { things.indices.contains($0) ? $0 : nil } : nil
    }

    /// "p3 “Mill Lane 8”", for something that was shown before. The numbers of pages can be other ones now.
    func name(_ evidence: Evidence) -> String? {
        if case .message(_, let id) = evidence.source { return "m\(id)" }
        return things.firstIndex { $0.id == evidence.id }.map {
            "p\($0) “\(title(evidence.title, evidence.text).prefix(80))”"
        }
    }

    func lines(of id: String) -> [String] {
        guard let page = thing(id).flatMap({ things[$0].page }), !page.isBeside else { return [] }
        return pageForClaude(page, about: [], limit: .max).split(separator: "\n").map(String.init)
    }

    static func numbers(_ text: String) -> Set<String> {
        Set(text.replacing(#/(\d),(\d)/#) { "\($0.1)\($0.2)" }.matches(of: #/\d+/#).map { String($0.0) })
    }

    /// Without the days of a month, if there is any other number.
    private static func amounts(_ text: String) -> Set<String> {
        let month = "(jan|feb|mar|apr|may|jun|jul|aug|sep|oct|nov|dec)[a-z]*"
        let plain = numbers(
            text.replacingOccurrences(
                of: "\\b\\d{1,2}(st|nd|rd|th)?( of)? \(month)|\\b\(month) \\d{1,2}\\b", with: "",
                options: [.regularExpression, .caseInsensitive]))
        return plain.isEmpty ? numbers(text) : plain
    }

    /// "Mina pays 160 euros for 6 evenings" is about 160: the number at a currency, else the first after "pays".
    static func prices(_ text: String) -> Set<String> {
        let text = text.replacing(#/(\d)[.,]00\b/#) { "\($0.1)" }
        let money = "[$€£¥฿₹]|\\b(euros?|eur|dollars?|usd|pounds?|gbp|baht|thb|kroner|kronor|krona|kr|nok|sek|dkk|yen|rupees?)\\b"
        let number = "\\d+(?:,\\d{3})*"
        func first(_ pattern: String) -> Set<String> {
            text.range(of: pattern, options: [.regularExpression, .caseInsensitive]).map { found in
                Set(text[found].matches(of: #/\d+(?:,\d{3})*/#).prefix(1).flatMap { numbers(String($0.0)) })
            } ?? []
        }
        let priced = first("(\(money))\\s?\(number)").union(first("\(number)(?:[.,]\\d+)?\\s?(\(money))"))
        return priced.isEmpty ? first("\\b(pay|paid|spen[dt]|owe)\\D*\(number)") : priced
    }

    static func wholeWords(_ text: String) -> Set<String> {
        Set(text.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init))
    }

    /// What a page says with the numbers of the sentence, in its own words: "160 euros for six evenings", and then the
    /// line with its days.
    /// Nil if no line has them all, because one number alone can be about anything.
    func pageLine(for sentence: String, in id: String) -> String? {
        let plain = Self.amounts(sentence)
        let all = Self.numbers(sentence)
        let words = Self.wholeWords(sentence)
        let lines = lines(of: id)
        func best(_ wanted: Set<String>) -> String? {
            guard !wanted.isEmpty else { return nil }
            return lines.filter { wanted.isSubset(of: Self.numbers($0)) }.max {
                Self.wholeWords($0).intersection(words).count < Self.wholeWords($1).intersection(words).count
            }
        }
        guard let first = best(plain) else { return nil }
        let second = best(all.subtracting(Self.numbers(first)))
        return ([first] + (second.map { [$0] } ?? [])).map { String(unmarked($0).prefix(160)) }.joined(separator: " … ")
    }

    /// If the page has their name in the line that proves the sentence, or in the one beside it. Each amount needs such
    /// a line, because a comment by some Mina at the end of the page says nothing about the price at its top.
    func names(_ person: Person, page id: String, proving sentence: String, _ proof: String?) -> Bool {
        let first = person.name.split(separator: " ").first.map(String.init) ?? person.name
        let months: Set<String> = ["april", "may", "june", "august"]
        // "You may" and "14 May" do not name May: then the whole name has to be there.
        let isWord = plainWords.contains(first.lowercased()) || months.contains(first.lowercased())
        let name = isWord ? person.name : first
        guard !isWord || name.contains(" ") else { return false }
        let pattern =
            "(?<!\\p{L})(\(NSRegularExpression.escapedPattern(for: name))|\(NSRegularExpression.escapedPattern(for: name.uppercased())))(?!\\p{L})"
        let all = lines(of: id)
        let amounts = Self.amounts(sentence)
        func isNamed(near index: Int) -> Bool {
            all[max(0, index - 1)...min(all.count - 1, index + 1)].contains {
                $0.range(of: pattern, options: .regularExpression) != nil
            }
        }

        func isBeside(_ isIt: (String) -> Bool) -> Bool { all.indices.contains { isIt(all[$0]) && isNamed(near: $0) } }
        // The proof can be cut, or joined with the heading above it.
        if amounts.isEmpty {
            return proof.map { proof in
                isBeside { line in
                    let line = line.hasPrefix("## ") ? String(line.dropFirst(3)) : line
                    return line == proof
                        || line.count > 19
                            && (line.hasPrefix(proof.prefix(60)) && proof.count > 19 || proof.contains(line.prefix(60)))
                }
            } ?? false
        }
        return amounts.allSatisfy { amount in isBeside { Self.numbers($0).contains(amount) } }
    }

    /// If a message with them, or by them in a group, has one of the numbers. It can be about something else, so it
    /// proves nothing.
    func hasNumber(of sentence: String, _ person: Person) -> Bool {
        let price = Self.prices(sentence)
        let wanted = price.isEmpty ? Self.amounts(sentence) : price
        return messages(with: person).contains { !wanted.isDisjoint(with: Self.numbers($0.message.text)) }
            || messages.contains { $0.name == person.name && !wanted.isDisjoint(with: Self.numbers($0.message.text)) }
    }

    /// If a sentence about the user names something that a shop only suggests, as under "You may also like", and
    /// nothing else that it cites has it.
    func isOnlyOffered(_ sentence: String, cited: [String]) -> Bool {
        guard sentence.range(of: "\\byou(r|['’]ve)?\\b", options: [.regularExpression, .caseInsensitive]) != nil else {
            return false
        }
        let said = Self.wholeWords(sentence)
        var chosen: [Set<String>] = cited.compactMap { message($0).map { Self.wholeWords($0.message.text) } }
        var offered: [Set<String>] = []
        // Known limit: only English headings. A shop in another language is read as before.
        let offers =
            "^\\W*(you (may|might) (also )?(like|enjoy|need)|(others|customers).{0,20} also (bought|viewed|liked).{0,20}|(recommended|suggested|sponsored)( for you| products| items)?|inspired by .{1,30}|similar (items|products))\\W*$"
        let own =
            "^\\W*(your )?(basket|cart|orders?|ordered|bought before|buy again|saved for later|wish ?list|total|checkout)\\b.{0,20}$"
        for id in cited {
            var isOffer = false
            let all = lines(of: id)
            for (index, line) in all.enumerated() {
                if line.range(of: offers, options: [.regularExpression, .caseInsensitive]) != nil {
                    isOffer = true
                    continue
                }
                if line.hasPrefix("## ") || line.range(of: own, options: [.regularExpression, .caseInsensitive]) != nil
                {
                    isOffer = false
                }
                if isOffer {
                    let name = Self.wholeWords(line).filter {
                        $0.count > 2 && $0.allSatisfy(\.isLetter) && !plainWords.contains($0)
                    }
                    // "Delivery" at the end of the page is no plant. One word is a product only with a price.
                    let hasPrice = (line + " " + (index + 1 < all.count ? all[index + 1] : "")).contains(
                        where: \.isNumber)
                    if name.count > 1 || hasPrice,
                        name.isDisjoint(with: ["delivery", "shipping", "returns", "refund", "payment", "checkout"])
                    {
                        offered.append(name)
                    }
                } else {
                    chosen.append(Self.wholeWords(line))
                }
            }
        }
        // Most of the name has to be in the sentence, or "plant" would be every "Plant food".
        return offered.contains { name in
            let named = name.intersection(said)
            return named.count * 2 > name.count && !chosen.contains { named.isSubset(of: $0) }
        }
    }

    /// The saved line that says the most of a sentence, and how many of its words it has. A word that few lines have
    /// counts more.
    func proof(of sentence: String, in id: String) -> (line: String, count: Int)? {
        let small: Set<String> = [
            "the", "and", "you", "your", "are", "was", "were", "for", "from", "that", "this", "with", "has", "have",
            "had", "they", "she", "his", "her", "not", "but", "can", "will", "probably", "did",
            "listed", "under", "page", "section", "shown", "include", "including", "many", "more", "through",
        ]
        let spaced = sentence.replacingOccurrences(of: "[,.;:!“”\"?()]", with: " ", options: .regularExpression)
        var words: Set<String> = []
        for word in searchWords(spaced)
        where !small.contains(word) && (word.count > 2 || word.contains(where: \.isNumber)) {
            words.insert(Self.stem(word))
        }

        var lines: [String] = []
        var heads: Set<Int> = []
        if let message = message(id) {
            lines = [clean(message.message.text)]
        } else if let index = thing(id) {
            lines = [things[index].name]
            if let page = things[index].page, page.isBeside {
                lines += listLines(page, about: [])
            } else if let page = things[index].page {
                lines += pageForClaude(page, about: [], limit: .max).split(separator: "\n").map(String.init)
            }
            heads = Set(lines.indices.filter { lines[$0].hasPrefix("## ") })
            for index in heads { lines[index].removeFirst(3) }
        }
        let had: [Set<String>] = lines.map { line in
            let low = line.lowercased()
            return words.filter { find($0, in: low) != nil }
        }

        var often: [String: Double] = [:]
        for some in had { for word in some { often[word, default: 0] += 1 } }
        // "The form is still missing" does not prove that the form is finished. A message is what it is, and is shown
        // whole.
        let isDenied = saysNo(sentence)
        let isPage = message(id) == nil
        let scores: [Double] = zip(lines, had).map { line, some in
            isPage && saysNo(line) != isDenied ? 0 : some.reduce(0.0) { $0 + 1 / often[$1]! }
        }
        guard let top = scores.max(), top > 0, let best = scores.firstIndex(of: top) else { return nil }
        // A heading says nothing without what stands under it.
        guard heads.contains(best) else { return (String(lines[best].prefix(200)), had[best].count) }
        return (
            "\(lines[best]): \(lines[(best + 1)...].prefix(4).prefix { !isHeading(Substring($0)) }.joined(separator: ", "))",
            had[best].count
        )
    }

    /// What is shown while you wait, such as "Reading “Mill Lane 8”". The answer itself is not shown before its names
    /// and numbers are checked.
    func doing(_ tool: String, _ arguments: [String: Any]) -> String? {
        func text(_ key: String) -> String { String((arguments[key] as? String ?? "").prefix(60)) }
        switch tool {
        case "search": return "Searching for “\(text("words"))”"
        case "chat": return "Reading the chat with \(text("name"))"
        case "open":
            return message(text("id")).map { "Reading the chat with \($0.message.chat ?? $0.name)" }
                ?? thing(text("id")).map { "Reading “\(things[$0].name.prefix(60))”" }
        case "activity":
            return
                "Looking at \(readTime(text("from")).map { $0.formatted(english.weekday(.wide).day().month(.wide)) } ?? "the days")"
        case "add_time": return "Adding up the time"
        case "look_in_pictures": return "Reading the words in saved pictures"
        case "list": return "Listing all \(text("what"))"
        default: return nil
        }
    }

    /// One saved line about the question, in its own words, to look at while the answer is written. It is no answer.
    /// Nil if no line has at least half of the words.
    func foundSoFar(_ question: Question) -> String? {
        let words = question.topic.map(Self.stem).filter { $0.count > 2 }
        guard !words.isEmpty else { return nil }
        let days = question.period.map { ($0.from, $0.to) } ?? (.distantPast, .distantFuture)
        func count(_ line: Substring) -> Int { words.count { find($0, in: line.lowercased()) != nil } }
        let lines = search((question.people.map(\.name) + question.topic).joined(separator: " "), days.0, days.1)
            .split(separator: "\n").filter { $0.contains(#/^\[[mp]\d+\] /#) }
        guard let most = lines.map(count).max(), most * 2 >= words.count, let best = lines.first(where: { count($0) == most })
        else { return nil }
        let id = String(best.dropFirst().prefix { $0 != "]" })
        if let asked = message(id) {
            let text = hideSecrets(clean(asked.message.text))
            guard !speaksToAI(text, inChat: true) else { return nil }
            let words = text.count > 120 ? text.prefix(120) + "…" : text[...]
            return "Found so far, \(messageEvidence(asked).title): “\(words)”"
        }
        guard let thing = thing(id).map({ things[$0] }), !speaksToAI(thing.name) else { return nil }
        return "Found so far: “\(hideSecrets(thing.name).prefix(120))” on \(thing.place)"
    }

    /// What stood under an older answer, for Claude: "the second one" and "show me in a list" are about that. Only what
    /// may still go out.
    func shown(_ answer: Answer) -> String {
        guard isSending else { return "" }
        let table = answer.table.map { $0.rows + $0.unclear + $0.unlikely } ?? []
        let items =
            table.isEmpty
            ? answer.isList ? answer.groups.flatMap(\.items) : answer.picked : table.compactMap(\.evidence)
        var seen: Set<String> = []
        let lines = items.prefix(200).compactMap { item -> String? in  // not lazy, or each is seen twice
            guard let id = self.name(item)?.split(separator: " ").first.map(String.init), self.evidence(id) != nil,
                seen.insert(id).inserted
            else { return nil }
            return self.message(id).map(self.line) ?? self.thing(id).map { self.line($0, .distantPast, .distantFuture) }
        }.prefix(40)
        return lines.isEmpty ? "" : "\nUnder it the user saw:\n" + lines.joined(separator: "\n")
    }

    /// Which pages these numbers stand for.
    func pages(_ ids: Set<String>) -> [Int: String] {
        Dictionary(uniqueKeysWithValues: ids.compactMap(thing).map { ($0, things[$0].id) })
    }

    func evidence(_ id: String) -> Evidence? {
        if let one = message(id) { return messageEvidence(one) }
        guard let thing = thing(id).map({ things[$0] }) else { return nil }
        return Evidence(
            id: thing.id, title: thing.name, text: thing.place, date: thing.last,
            seconds: thing.seconds(shownFrom, shownTo), picture: thing.picture,
            source: thing.page.map { .page($0) } ?? .place(thing.key))
    }
}
