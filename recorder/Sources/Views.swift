// "What does Mina think about Leo": what one person wrote about another, in every chat, also to somebody else.

import Foundation

private let asksView =
    "\\b(think|thinks|thought|feels?|felt|opinion)\\b.*\\b(of|about|abt|for|towards?)\\b"
    + "|\\b(does|do|did|is|are)\\b.*\\b(likes?|hates?|trusts?|respects?|(mad|upset|angry|annoyed) (at|with)|get(ting)? along|friends)\\b"

/// The one who is asked about first, and then the one they have a view of. Nil for any other question.
func askedView(_ question: Question) -> (of: Person, about: Person)? {
    guard question.people.count == 2, question.choices.isEmpty, !question.people.contains(where: \.isGroup),
        question.text.range(of: asksView, options: [.regularExpression, .caseInsensitive]) != nil
    else { return nil }
    let text = question.text.lowercased()
    func place(_ person: Person) -> String.Index {
        ([person.name] + person.otherNames).compactMap(firstName).compactMap { text.range(of: $0)?.lowerBound }.min()
            ?? text.endIndex
    }
    let two = question.people.sorted { place($0) < place($1) }
    return (two[0], two[1])
}

struct FoundView {
    var own: [Asked] = []  // what they wrote that names the other, in any chat
    var others: [Asked] = []  // what somebody else wrote that names both, or tells them about the other
    var replies: [Asked] = []  // what they answered to the other in a group
    var isEmpty: Bool { own.isEmpty && others.isEmpty && replies.isEmpty }
}

extension Library {
    /// Newest first, like the messages.
    func view(of one: Person, about other: Person) -> FoundView {
        func names(_ person: Person) -> Set<String> {
            Set(([person.name] + nicknames(person)).compactMap(firstName).filter { $0.count > 2 })
        }
        let (theirs, others) = (names(one), names(other))
        let (own, second) = (Set(one.accounts.map(\.id)), Set(other.accounts.map(\.id)))
        var found = FoundView()
        var before: [String: Asked] = [:]  // the last message of each group
        for asked in messages.reversed() {
            let words = Set(clean(asked.message.text).lowercased().split { !$0.isLetter }.map(String.init))
            let isTheirs = own.contains(asked.account) && !asked.message.isMine
            let namesOther = !words.isDisjoint(with: others)
            if isTheirs, namesOther {
                found.own.append(asked)
            } else if namesOther,
                !words.isDisjoint(with: theirs) || own.contains(asked.account) && asked.message.chat == nil
            {
                found.others.append(asked)
            } else if isTheirs, let group = asked.message.chat {
                let answered = answers[asked.message.id].flatMap { id in messages.first { $0.message.id == id } }
                if let last = answered ?? before[group], second.contains(last.account), !last.message.isMine,
                    answered != nil || asked.message.date.timeIntervalSince(last.message.date) < 1800
                {
                    found.replies.append(asked)
                }
            }
            if let group = asked.message.chat { before[group] = asked }
        }
        return FoundView(
            own: found.own.reversed(), others: found.others.reversed(), replies: found.replies.reversed())
    }

    /// Each with the lines around it, because "he is so annoying" has no name.
    func viewText(of one: Person, about other: Person) -> String {
        let found = view(of: one, about: other)
        guard !found.isEmpty else {
            return "\(one.name) wrote nothing that names \(other.name), in any chat, and nobody wrote about both."
        }
        var written: Set<Int64> = []
        func talks(_ all: [Asked], _ most: Int, _ step: Int) -> String {
            all.prefix(most).compactMap { asked -> String? in
                let chat = chat(of: asked).reversed() as [Asked]
                guard !written.contains(asked.message.id),
                    let place = chat.firstIndex(where: { $0.message.id == asked.message.id })
                else { return nil }
                let near = chat[max(0, place - step)...min(chat.count - 1, place + step + 1)].filter {
                    abs($0.message.date.timeIntervalSince(asked.message.date)) < 3 * 3600
                        && written.insert($0.message.id).inserted
                }
                return "From the chat \(asked.message.chat.map { "of the group \($0)" } ?? "with \(asked.name)"):\n"
                    + near.map(line).joined(separator: "\n")
            }.joined(separator: "\n")
        }
        let parts = [
            ("\(one.name) wrote this about \(other.name), the newest talk first", talks(found.own, 10, 2)),
            ("Others wrote this about both", talks(found.others, 6, 2)),
            ("\(one.name) answered \(other.name) in a group", talks(found.replies, 8, 1)),
        ]
        return parts.filter { !$0.1.isEmpty }.map { "\($0.0):\n\($0.1)" }.joined(separator: "\n\n")
    }

    /// Without a model: that nothing is there, and what was looked through, or the messages themselves. Never what they
    /// mean, which no fixed rule can tell.
    func plainView(_ question: Question, of one: Person, about other: Person) -> Answer {
        let found = view(of: one, about: other)
        var answer = Answer(question: question.text, isByRules: true, people: question.people, read: question)
        let shown = Array((found.own.prefix(6) + found.others.prefix(3) + found.replies.prefix(3)).prefix(6))
        answer.headline =
            found.isEmpty
            ? "I found nothing that shows what \(one.name) thinks of \(other.name). I looked through every saved chat for what \(one.name) wrote about \(other.name) or answered to them, and for what others wrote about both."
            : !found.own.isEmpty
                ? "I can't say for sure. This is what \(one.name) wrote about \(other.name)."
                : !found.others.isEmpty
                    ? "I can't say for sure. \(one.name) wrote nothing about \(other.name), but others wrote about both."
                    : "I can't say for sure. \(one.name) only answered \(other.name) in a group, and wrote nothing about them."
        answer.picked = shown.map(messageEvidence)
        answer.written = [Written(text: answer.headline, messages: shown.map(\.message.id), evidence: answer.picked.map(\.id))]
        return answer
    }
}
