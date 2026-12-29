// Names of people in what others wrote.

import Foundation

// MARK: - Mentions

/// A message in somebody else's chat that is about this person, or may be. It is worked out each time from the names,
/// and never copied into the person's own messages. So combining and separating contacts always gives the right ones.
struct Mention: Identifiable {
    /// A name alone never proves who is meant, not even a full one. Only you can confirm it.
    enum Certainty: String {
        case yours = "the user confirmed it"
        case possible = "possible"
    }

    var message: ChatMessage
    var chat: Account  // whose chat it was in
    var speaker: String?  // nil if it was you
    var certainty: Certainty
    var id: Int64 { message.id }
    var key: String { message.key ?? "" }  // the same words in the same chat share your answer
}

/// Names that say little on their own.
private let titles: Set<String> = [
    "the", "my", "dr", "mr", "mrs", "ms", "miss", "uncle", "aunt", "auntie", "khun", "phi", "nong",
    "bro", "mom", "bestie", "wifey", "neighbour", "bestfriend",
]  // not in the Mac's list below

/// "will" and "rose" are names and ordinary words. The Mac has a list of English words, one on each line.
private let ordinaryWords = try? Data(contentsOf: URL(filePath: "/usr/share/dict/words"), options: .mappedIfSafe)
private func isOrdinaryWord(_ word: String) -> Bool { ordinaryWords?.range(of: Data("\n\(word)\n".utf8)) != nil }

private func wordsOfName(_ name: String) -> [String] {
    clean(name).lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init)
}

struct NameSearch {
    var full: [NSRegularExpression] = [], other: [NSRegularExpression] = [], first: [NSRegularExpression] = []

    /// What `accounts` are called, to notice a nickname that somebody else has too.
    static func taken(by accounts: [Account]) -> Set<String> {
        Set(
            accounts.flatMap { account in
                (account.shownNames + (account.otherNames ?? [])).map(wordsOfName).flatMap {
                    [$0.joined(separator: " "), $0.first ?? ""]
                }
            })
    }

    init(_ accounts: [Account], taken: Set<String> = []) {
        func pattern(_ words: [String], capital: Bool = false) -> NSRegularExpression? {
            var text = words.map(NSRegularExpression.escapedPattern).joined(separator: "[\\s._'’-]+")
            // Thai has no spaces between words, so there a name can be inside a longer run of letters.
            if words.joined().utf8.allSatisfy({ $0 < 128 }) {
                text = "(?<![\\p{L}\\p{N}])" + text + "(?![\\p{L}\\p{N}])"
            }
            if capital { text = text.replacingOccurrences(of: words[0], with: words[0].capitalized) }
            return try? NSRegularExpression(pattern: text, options: capital ? [] : .caseInsensitive)
        }

        var known: Set<[String]> = []
        for name in Set(accounts.flatMap(\.shownNames)) where contactDetails(in: name).isEmpty {
            let words = wordsOfName(name).filter { $0.contains(where: \.isLetter) }
            if words.count > 1 { pattern(words).map { full.append($0) } }
            guard let word = words.first, word.unicodeScalars.count >= 3, !titles.contains(word),
                words.count == 1 || !word.contains(where: \.isNumber)
            else { continue }
            let isOrdinary = isOrdinaryWord(word)
            pattern([word], capital: isOrdinary).map { first.append($0) }
            if isOrdinary { known.insert([word]) }  // adding "Will" to Will Rose must not find every "will"
        }
        for words in Set(accounts.flatMap { $0.otherNames ?? [] }.map(wordsOfName)).subtracting(known) {
            guard words.joined().unicodeScalars.count >= 2, let pattern = pattern(words) else { continue }
            // "mum", "my brother" and a name that two people have can be about anybody. So can a short Thai name inside
            // a longer word.
            let saysLittle =
                words.allSatisfy { titles.contains($0) || isOrdinaryWord($0) || $0.unicodeScalars.count < 3 }
                || words.count == 1 && !words[0].utf8.allSatisfy { $0 < 128 }
            if saysLittle || taken.contains(words.joined(separator: " ")) {
                first.append(pattern)
            } else {
                other.append(pattern)
            }
        }
    }

    func hasFullName(_ text: String) -> Bool { matches(full, text) }
    func hasOtherName(_ text: String) -> Bool { matches(other, text) }
    func hasFirstName(_ text: String) -> Bool { matches(first, text) }
    func matches(_ patterns: [NSRegularExpression], _ text: String) -> Bool {
        patterns.contains { $0.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil }
    }
}

/// `messages` holds everything, with the account each one is saved under.
func findMentions(of person: Person, accounts: [Account], messages: [(account: Int64, message: ChatMessage)])
    -> [Mention]
{
    let own = Set(person.accounts.map(\.id))
    let byID = Dictionary(uniqueKeysWithValues: accounts.map { ($0.id, $0) })
    let others = accounts.filter { !own.contains($0.id) && !$0.isGroup }
    let name = NameSearch(person.accounts, taken: NameSearch.taken(by: others))
    let people = Dictionary(grouping: accounts, by: \.person)
    return messages.compactMap { account, message in
        guard !own.contains(account), let source = byID[account] else { return nil }
        let answers = person.accounts.compactMap { $0.mentions?[message.key ?? ""] }
        if answers.contains(false) { return nil }
        let chat =
            message.chat.flatMap { group in
                accounts.first { $0.isGroup && $0.service == source.service && $0.name == group }
            } ?? source
        func mention(_ certainty: Mention.Certainty) -> Mention {
            Mention(
                message: message, chat: chat, speaker: message.isMine ? nil : message.sender ?? source.name,
                certainty: certainty)
        }
        let isWholeName = name.hasFullName(message.text) || name.hasOtherName(message.text)
        guard isWholeName || name.hasFirstName(message.text) else { return nil }
        if answers.contains(true) { return mention(.yours) }
        if isWholeName { return mention(.possible) }
        // "Hey Sam" in the chat with another Sam is about that one.
        let theirs = NameSearch(people[source.person] ?? [])
        if theirs.hasFirstName(message.text) || theirs.hasOtherName(message.text) { return nil }
        return mention(.possible)
    }
}
