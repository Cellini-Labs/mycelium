// Can two accounts be the same person? Only a question, never decided here alone.

import Foundation

// MARK: - Same person?

/// Phone numbers as digits, with "+" if they have a country code, and emails in small letters.
func contactDetails(in text: String) -> Set<String> {
    func all(_ pattern: String) -> [String] {
        var found: [String] = []
        var from = text.startIndex
        while let range = text.range(of: pattern, options: .regularExpression, range: from..<text.endIndex) {
            found.append(String(text[range]))
            from = range.upperBound
        }
        return found
    }
    let emails = all("[A-Za-z0-9._%+-]+@[A-Za-z0-9-]+(\\.[A-Za-z0-9-]+)+").map { $0.lowercased() }
    let phones = all("(?<![\\p{L}\\d+])(\\+|0)\\d[\\d ()-]{6,18}\\d(?!\\d)").map {
        $0.filter { $0.isASCII && ($0.isNumber || $0 == "+") }
    }
    .filter { (9...16).contains($0.count) }
    return Set(emails + phones)
}

func nameParts(_ name: String) -> [String] {
    let parts = clean(name).lowercased().split { !$0.isLetter }.map(String.init)
    // "Sam insta" is how people save a contact, not a family name.
    let real = parts.filter { !["insta", "instagram", "ig", "whatsapp", "wa"].contains($0) }
    return real.isEmpty ? parts : real
}

/// "José" as "Jose". Not in Thai and others, where the marks are vowels and tones.
func plainLetters(_ name: String) -> String {
    String(
        name.map { letter in
            letter.unicodeScalars.allSatisfy { $0.value < 0x370 }
                ? Character(
                    String(letter).folding(options: .diacriticInsensitive, locale: nil).first.map(String.init)
                        ?? String(letter)) : letter
        })
}

func isSameName(_ a: String, _ b: String) -> Bool { a.caseInsensitiveCompare(b) == .orderedSame }

/// False if both have a name, beside a number or email, and the names do not fit.
func mayBeSameName(_ a: String, _ b: String) -> Bool {
    let (a, b) = (
        nameParts(a.split(separator: " ").filter { !$0.contains("@") }.joined(separator: " ")),
        nameParts(b.split(separator: " ").filter { !$0.contains("@") }.joined(separator: " "))
    )
    return a.isEmpty || b.isEmpty || a == b || similar(a, b)
}

let sameFirstName = "same first name"

/// Why two accounts might be one person. This only leads to a question, never to a link.
func clue(_ a: Account, _ b: Account) -> String? { clue(Traits(a), Traits(b)) }

/// What `clue` compares, worked out once for each account and not again for every pair.
private struct Traits {
    let account: Account, proofs: Set<String>, proofEnds: Set<String>, saidEnds: Set<String>
    let shown: [[String]], other: [(name: String, parts: [String])]
    let numbers: Set<Int>  // short ones in the name. A long one can be a year or part of a user name.
    var all: [[String]] { shown + other.map(\.parts) }

    init(_ account: Account) {
        /// Without the country code, 081 234 5678 and +66 81 234 5678 end the same.
        func ending(_ detail: String) -> String { detail.contains("@") ? detail : String(detail.suffix(9)) }
        self.account = account
        proofs = account.proofs
        (proofEnds, saidEnds) = (Set(proofs.map(ending)), Set(account.said.map(ending)))
        shown = account.shownNames.map(nameParts)
        other = (account.otherNames ?? []).map { ($0, nameParts($0)) }
        numbers = Set(
            clean(account.name).split(separator: " ").filter { $0.count < 4 && $0.allSatisfy(\.isNumber) }.map {
                wholeNumber($0)
            })
    }
}

private func clue(_ a: Traits, _ b: Traits) -> String? {
    if !a.proofs.isDisjoint(with: b.proofs) { return "same phone number or email" }
    for (one, other) in [(a, b), (b, a)] where !one.saidEnds.isDisjoint(with: other.proofEnds) {
        return "\(one.account.name) on \(one.account.service) sent a message with the other's phone number or email"
    }
    // "Shop 1" and "Shop 2"
    if !a.numbers.isEmpty, !b.numbers.isEmpty, a.numbers.isDisjoint(with: b.numbers) { return nil }
    let names = b.all
    for one in a.all where names.contains(where: { similar(one, $0) }) { return "similar names" }
    let isOneApp = a.account.service == b.account.service
    for (one, other) in [(a, b), (b, a)] {
        for (name, parts) in one.other {
            guard parts.count == 1, parts[0].count >= 2 else { continue }
            let fits = isOneApp ? other.shown.contains(parts) : other.all.contains { $0.first == parts[0] }
            if fits { return "you also call \(one.account.name) “\(name)”" }
        }
    }
    // In one app, two people called Sam are two people. In two apps it is worth asking.
    let isSame =
        !isOneApp
        && a.shown.contains { one in
            one.first.map { first in first.count >= 2 && b.shown.contains { $0.first == first } } == true
        }
    return isSame ? sameFirstName : nil
}

private func similar(_ a: [String], _ b: [String]) -> Bool {
    let parts = [a, b].sorted { $0.count < $1.count }
    guard parts[1].count >= 2, !parts[0].isEmpty else { return false }
    if parts[0].count == 1 { return parts[0][0] == parts[1].joined() }  // "samlee" and "Sam Lee"
    // Every part must fit: "Sam L" and "Lee Sam" fit "Sam Lee", but "Sam Lim" does not.
    var left = parts[1]
    var whole = 0
    for part in parts[0].sorted(by: { $0.count > $1.count }) {
        if let index = left.firstIndex(of: part) {
            left.remove(at: index)
            if part.count > 1 { whole += 1 }
        } else if part.count == 1, let index = left.firstIndex(where: { $0.hasPrefix(part) }) {
            left.remove(at: index)
        } else {
            return false
        }
    }
    return whole > 0
}

struct SamePersonQuestion: Identifiable {
    var a: Account, b: Account, clue: String
    var id: String { "\(a.id) \(b.id)" }
}

extension [Account] {
    private func members(_ id: Int64) -> [Account] {
        guard let person = first(where: { $0.id == id })?.person else { return [] }
        return filter { $0.person == person }
    }

    /// False if they are one person already, or if you said that any two of their accounts are different people.
    private func mayJoin(_ a: Int64, _ b: Int64) -> Bool {
        Self.mayJoin(members(a), members(b))
    }

    private static func mayJoin(_ one: [Account], _ other: [Account]) -> Bool {
        guard let first = one.first, let second = other.first, first.person != second.person else { return false }
        return !(one + other).contains(where: \.isGroup)
            && !one.contains { x in
                other.contains { x.separate.contains($0.id) || $0.separate.contains(x.id) }
            }
    }

    mutating func join(_ a: Int64, _ b: Int64, because reason: String) {
        guard mayJoin(a, b) else { return }
        let stays = members(a)[0].person
        let moves = members(b)[0].person
        for index in indices where self[index].person == moves {
            self[index].person = stays
            if self[index].link == nil { self[index].link = .init(reason: reason, date: Date()) }
        }
    }

    /// Combines two contacts because you chose to. This also overrules an earlier "No" between them.
    mutating func combine(_ a: Int64, _ b: Int64) {
        let one = Set(members(a).map(\.id))
        let other = Set(members(b).map(\.id))
        for index in indices {
            if one.contains(self[index].id) { self[index].separate.subtract(other) }
            if other.contains(self[index].id) { self[index].separate.subtract(one) }
        }
        join(a, b, because: "you combined them")
    }

    /// Adds a nickname to a person. Names without a letter are left out, because nothing could be found with them.
    mutating func addName(_ name: String, to ids: [Int64]) {
        let name = String(clean(name).replacingOccurrences(of: "\n", with: " ").prefix(60))
        guard name.contains(where: \.isLetter) else { return }
        for index in indices
        where ids.contains(self[index].id) && !(self[index].otherNames ?? []).contains(where: { isSameName($0, name) })
        {
            self[index].otherNames = (self[index].otherNames ?? []) + [name]
        }
    }

    mutating func removeName(_ name: String, from ids: [Int64]) {
        for index in indices where ids.contains(self[index].id) {
            self[index].otherNames?.removeAll { isSameName($0, name) }
        }
    }

    /// True or false is your answer. Nil takes it back.
    mutating func decide(_ mention: String, about ids: [Int64], _ isAboutThem: Bool?) {
        for index in indices where ids.contains(self[index].id) {
            self[index].mentions = (self[index].mentions ?? [:]).merging(
                [mention: isAboutThem]
                    .compactMapValues { $0 }
            ) { $1 }.filter { isAboutThem != nil || $0.key != mention }
        }
    }

    /// Links a new account when there is strong proof. Families share a number, and numbers get a new owner. So if two
    /// clearly different names come with it, this only leads to a question.
    mutating func joinIfProven(_ id: Int64) {
        guard let new = first(where: { $0.id == id }), !new.isGroup else { return }
        for other in self where other.id != id && !other.proofs.isDisjoint(with: new.proofs) {
            guard members(id).allSatisfy({ one in members(other.id).allSatisfy { mayBeSameName(one.name, $0.name) } })
            else { continue }
            join(other.id, id, because: "same phone number or email")
        }
    }

    mutating func keepApart(_ a: Int64, _ b: Int64) {
        guard let index = firstIndex(where: { $0.id == a }) else { return }
        self[index].separate.insert(b)
    }

    /// Undoes a link: this account becomes its own person again, and is not linked back by itself.
    mutating func separate(_ id: Int64) {
        guard let index = firstIndex(where: { $0.id == id }) else { return }
        let others = members(id).map(\.id).filter { $0 != id }
        guard !others.isEmpty else { return }
        self[index].person = UUID()
        self[index].link = nil
        self[index].separate.formUnion(others)
    }

    /// Forgets every "not the same person" about this account, so it can be asked again.
    mutating func askAgain(_ id: Int64) {
        for index in indices {
            if self[index].id == id { self[index].separate = [] } else { self[index].separate.remove(id) }
        }
    }

    /// A message got another key. What you said about it goes with it.
    mutating func moveAnswers(_ moved: [String: String]) {
        guard !moved.isEmpty else { return }
        func move(_ id: String) -> String {
            moved[messageKey(id)].map { $0 + id.dropFirst(messageKey(id).count) } ?? id
        }
        for index in indices {
            self[index].mentions = self[index].mentions.map { Dictionary($0.map { (move($0.key), $0.value) }) { $1 } }
            self[index].removedDetails = self[index].removedDetails.map { Set($0.map(move)) }
            self[index].details = self[index].details.map {
                $0.map {
                    var detail = $0
                    detail.id = move(detail.id)
                    return detail
                }
            }
        }
    }

    func isCombined(_ one: Account) -> Bool {
        one.link != nil || contains { $0.id != one.id && $0.person == one.person }
    }

    /// Did you change anything about this contact, or combine it?
    func isEdited(_ one: Account) -> Bool {
        isCombined(one) || !(one.otherNames ?? []).isEmpty || !one.separate.isEmpty || one.mentions != nil
            || one.details != nil || one.removedDetails != nil
            || contains { $0.separate.contains(one.id) }
    }

    /// For new rules about phone numbers: the same number, saved in two ways, becomes one account. A chat named by one
    /// number was wrongly taken for a group. If it is one after all, reading the messages again shows that. "Sam." came
    /// from the full stop after a reply by Sam, and is Sam if there is one.
    /// Gives back which account went into which.
    mutating func mergeNumbers() -> [Int64: Int64] {
        var merged: [Int64: Int64] = [:]
        var kept: [Account] = []
        for old in self {
            var account = old
            if account.service == "WhatsApp", account.name.hasSuffix("."),
                case let name = tidyName(String(account.name.dropLast())),
                let real = kept.firstIndex(where: { $0.service == "WhatsApp" && $0.key == contactKey(name) })
            {
                (account.name, account.key) = (kept[real].name, kept[real].key)
            } else if account.service == "WhatsApp",
                contactKey(account.name) != account.name || contactKey(account.key) != account.key
            {
                (account.name, account.key, account.isGroup) = (tidyName(account.name), contactKey(account.name), false)
            } else {
                kept.append(account)
                continue
            }
            guard let index = kept.firstIndex(where: { $0.service == account.service && $0.key == account.key }) else {
                kept.append(account)
                continue
            }
            guard !kept[index].separate.contains(account.id), !account.separate.contains(kept[index].id) else {
                kept.append(old)  // you said that they are different people
                continue
            }
            merged[account.id] = kept[index].id
            // Keep a link that either of them had.
            if !contains(where: { $0.id != kept[index].id && $0.person == kept[index].person }) {
                (kept[index].person, kept[index].link) = (account.person, account.link)
            }
            for name in account.otherNames ?? [] { kept.addName(name, to: [kept[index].id]) }
            kept[index].apps.formUnion(account.apps)
            kept[index].said.formUnion(account.said)
            kept[index].separate.formUnion(account.separate)
            if let answers = account.mentions {
                kept[index].mentions = answers.merging(kept[index].mentions ?? [:]) { $1 }
            }
            for detail in account.details ?? [] { kept[index].details = (kept[index].details ?? []) + [detail] }
            if let removed = account.removedDetails {
                kept[index].removedDetails = removed.union(kept[index].removedDetails ?? [])
            }
            kept[index].first = Swift.min(kept[index].first, account.first)
            kept[index].last = Swift.max(kept[index].last, account.last)
        }
        for index in kept.indices {
            kept[index].separate = Set(kept[index].separate.map { merged[$0] ?? $0 }).subtracting([kept[index].id])
        }
        self = kept
        // One person is not kept apart from itself
        if !merged.isEmpty { for index in indices { self[index].separate.subtract(members(self[index].id).map(\.id)) } }
        return merged
    }

    /// One question for each pair of people.
    // Known limit: compares every pair. Fine for a thousand accounts; group them by name first if this gets slow.
    var questions: [SamePersonQuestion] {
        var found: [SamePersonQuestion] = []
        var asked: Set<Set<UUID>> = []
        let people = Dictionary(grouping: self, by: \.person)
        let all = filter { !$0.isGroup }.map(Traits.init)
        for (index, a) in all.enumerated() {
            for b in all[(index + 1)...] where a.account.person != b.account.person {
                guard let clue = clue(a, b), Self.mayJoin(people[a.account.person]!, people[b.account.person]!),
                    asked.insert([a.account.person, b.account.person]).inserted
                else { continue }
                found.append(.init(a: a.account, b: b.account, clue: clue))
            }
        }
        // A first name alone is the weakest reason, so those come last.
        return found.filter { $0.clue != sameFirstName } + found.filter { $0.clue == sameFirstName }
    }
}
