// Past questions and their answers.

import Foundation

extension Store {
    // MARK: Past questions

    /// With what you said of it.
    func update(_ answer: SavedAnswer) throws {
        let data = try encrypt(JSONEncoder().encode(answer))
        try lock.withLock { try run("UPDATE answers SET data = ? WHERE id = \(answer.id)", blob: data) }
    }

    /// All of them, or one.
    func deleteAnswers(_ id: Int64? = nil) throws {
        try lock.withLock {
            // “What was asked” still tells when something was sent and how much, but not the question any more.
            let question = try id.map { id in
                try rows("SELECT id, data FROM answers WHERE id = \(id)").first.flatMap {
                    try? JSONDecoder().decode(SavedAnswer.self, from: decrypt($0.data)).question
                }
            }
            for row in try rows("SELECT id, data FROM requests") {
                guard var request = try? JSONDecoder().decode(AIRequest.self, from: decrypt(row.data)),
                    OnlineAI.allCases.contains(where: { $0.client == request.client }),
                    id == nil || request.details == question?.map({ String($0.prefix(500)) })
                else { continue }
                request.details = "A question that you deleted"
                try run(
                    "UPDATE requests SET data = ? WHERE id = \(row.id)", blob: encrypt(JSONEncoder().encode(request)))
            }
            // "Bo also got in" was said about it, and keeps it in its own row.
            if let question = question ?? nil {
                for row in try rows("SELECT id, data FROM answers") {
                    guard var one = try? JSONDecoder().decode(SavedAnswer.self, from: decrypt(row.data)),
                        one.told == question
                    else { continue }
                    one.told = deletedQuestion
                    try run(
                        "UPDATE answers SET data = ? WHERE id = \(row.id)", blob: encrypt(JSONEncoder().encode(one)))
                }
            }
            try run("DELETE FROM answers" + (id.map { " WHERE id = \($0)" } ?? ""))
        }
    }

    /// Newest first.
    func savedAnswers(hiding blocked: Set<String>) throws -> [SavedAnswer] {
        try lock.withLock { try rows("SELECT id, data FROM answers ORDER BY id DESC") }.map { row in
            // One that is damaged must not hide the others, and can be deleted.
            guard var one = try? JSONDecoder().decode(SavedAnswer.self, from: decrypt(row.data)) else {
                return SavedAnswer(damaged: row.id)
            }
            one.id = row.id
            return one
        }.filter { !$0.isHidden(blocked) }
    }

    /// The answers that rest on this row, which has to make room. Only these go: they can hold the user's own
    /// corrections.
    func answers(on table: String, _ id: Int64, _ data: Data) throws -> [Int64] {
        if answerSources == nil {
            answerSources = Dictionary(
                uniqueKeysWithValues: try rows("SELECT id, data FROM answers").map { row in
                    (
                        row.id,
                        ((try? JSONDecoder().decode(SavedAnswer.self, from: decrypt(row.data)))?.sources ?? []).filter {
                            !$0.isOnlySeen
                        }
                    )
                })
        }

        func resting(_ isIt: (SavedAnswer.Source) -> Bool) -> [Int64] {
            answerSources!.filter { $0.value.contains(where: isIt) }.map(\.key)
        }
        switch table {
        case "captures": return resting { $0.kind == .moment && $0.id == "\(id)" }
        case "visits":
            let visit = try JSONDecoder().decode(Visit.self, from: data)
            return resting { $0.kind == .visit && $0.id == visit.place && visit.start >= $0.date }
        case "messages":
            let words = wordsMark(try JSONDecoder().decode(ChatMessage.self, from: data))
            let found = resting { $0.kind == .message && $0.id == words }
            // The same message can be there again, under another number.
            // One that is damaged is no copy, and must not stop making room.
            guard !found.isEmpty,
                try !rows("SELECT id, data FROM messages WHERE id != \(id)").contains(where: {
                    (try? JSONDecoder().decode(ChatMessage.self, from: decrypt($0.data))).map(wordsMark) == words
                })
            else { return [] }
            return found
        default: return []
        }
    }

    /// Stays the same when the message is saved again, with its time or in another chat, and gets another number.
    func wordsMark(_ message: ChatMessage) -> String {
        mark(["answer", "\(message.isMine)", message.text]).base64EncodedString()
    }
}
