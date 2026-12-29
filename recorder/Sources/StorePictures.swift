// Saved pictures and the words read from them.

import Foundation

extension Store {
    /// Every saved moment with a picture that has this message in the open chat, the first one it was seen in first. It
    /// can still be scrolled out of view in the picture. `account` is whose chat it is.
    func pictures(of message: ChatMessage, account: Account, hiding blocked: Set<String>) throws -> [(
        id: Int64, chat: Conversation
    )] {
        let withPicture = try savedPictures()
        var found: [(id: Int64, chat: Conversation)] = []
        try newestFirst { row in
            if withPicture.contains(row.id), !isHidden(row.capture, blocked: blocked),
                chatService(row.capture) == account.service, let chat = conversation(in: row.capture, all: true),
                chat.isOf(account),
                message.chat.map({ chat.isGroup && chat.name == $0 }) ?? (!chat.isGroup && chat.key == account.key),
                chat.messages.contains(where: message.isSame)
            {
                found.append((row.id, chat))
            }
            // Seen again with its time, a message is saved anew, so it can have been seen before `seen`, but never
            // before it was sent.
            return row.capture.date > min(message.sent ?? message.seen, message.seen) - 60
        }
        return found.reversed()
    }

    /// The picture of this chat that was taken closest to `message`, and if one was left out because of a likely
    /// secret.
    func closestPicture(to message: ChatMessage, account: Account, hiding blocked: Set<String>) throws -> (
        id: Int64?, isLeftOut: Bool
    ) {
        let withPicture = try savedPictures()
        var best: (id: Int64, gap: Double)?
        var isLeftOut = false
        try newestFirst { row in
            guard !isHidden(row.capture, blocked: blocked), chatService(row.capture) == account.service,
                let chat = conversation(in: row.capture, all: true),
                chat.isOf(account),
                message.chat.map({ chat.isGroup && chat.name == $0 }) ?? (!chat.isGroup && chat.key == account.key)
            else { return true }
            let gap = abs(row.capture.date.timeIntervalSince(message.seen))
            if withPicture.contains(row.id) {
                if best.map({ gap < $0.gap }) ?? true { best = (row.id, gap) }
            } else if row.capture.pictureLeftOut == true {
                isLeftOut = true
            }
            return true
        }
        return (best?.id, isLeftOut)
    }

    /// The moments that have a picture.
    func savedPictures() throws -> Set<Int64> {
        Set(try lock.withLock { try rows("SELECT id, x'' FROM images") }.map(\.id))
    }

    func image(id: Int64) throws -> Data? {
        try lock.withLock { try rows("SELECT id, data FROM images WHERE id = \(id)") }.first.map {
            try decrypt($0.data)
        }
    }

    // MARK: Words in pictures

    func readWords(_ data: Data) throws -> PictureWords {
        try JSONDecoder().decode(PictureWords.self, from: decrypt(data))
    }

    /// Every picture that was looked at, with its moment.
    func readPictures() throws -> [(found: Found, picture: PictureWords)] {
        let (moments, words) = try lock.withLock {
            (
                try rows("SELECT id, data FROM captures WHERE id IN (SELECT id FROM picture_words)"),
                try rows("SELECT id, data FROM picture_words")
            )
        }
        let data = Dictionary(uniqueKeysWithValues: words.map { ($0.id, $0.data) })
        return moments.compactMap { row in
            guard var capture = try? JSONDecoder().decode(Capture.self, from: decrypt(row.data)),
                let picture = data[row.id].flatMap({ try? readWords($0).usable })
            else { return nil }
            (capture.pictureWords, capture.pictureBeside) = (picture.words, picture.beside)
            return (Found(id: row.id, capture: capture), picture)
        }
    }

    // With IN instead of EXISTS, SQLite looks through all pictures for it.
    private static let shortWords =
        "SELECT id, data FROM picture_words WHERE length(data) < 100 AND EXISTS (SELECT 1 FROM images WHERE images.id = picture_words.id) ORDER BY id DESC"

    /// The newest picture without a record, and after those one that failed once. Also what `mayRead` does not allow,
    /// so that the next look can leave it out.
    func nextPicture(except skip: Set<Int64>, mayRead: (Capture) -> Bool) throws -> (
        next: (found: Found, tries: Int)?, hidden: Set<Int64>
    ) {
        let (new, failed) = try lock.withLock {
            (
                try rows(
                    "SELECT id, x'' FROM (SELECT id FROM images EXCEPT SELECT id FROM picture_words) ORDER BY id DESC"
                ).map { (id: $0.id, tries: 0) },
                // Only a failed one is this short, so the words of the others are not opened each time.
                try rows(Self.shortWords)
            )
        }

        var hidden: Set<Int64> = []
        for one in new
            + failed.compactMap({ row in
                (try? readWords(row.data)).flatMap { $0.isDone ? nil : (id: row.id, tries: $0.tries ?? 1) }
            }) where !skip.contains(one.id)
        {
            guard let row = try lock.withLock({ try rows("SELECT id, data FROM captures WHERE id = \(one.id)") }).first
            else { continue }
            guard let capture = try? JSONDecoder().decode(Capture.self, from: decrypt(row.data)), mayRead(capture)
            else {
                hidden.insert(one.id)
                continue
            }
            return ((Found(id: one.id, capture: capture), one.tries), hidden)
        }
        return (nil, hidden)
    }

    /// Those with a likely password count as read.
    func pictureCounts() throws -> (all: Int, read: Int, damaged: Int) {
        let (all, looked, short) = try lock.withLock {
            (
                Int(try number("SELECT count(*) FROM images")),
                Int(try number("SELECT count(*) FROM (SELECT id FROM images INTERSECT SELECT id FROM picture_words)")),
                try rows(Self.shortWords)
            )
        }
        let failed = short.compactMap { try? readWords($0.data) }.filter { $0.result == .damaged }
        return (all, looked - failed.count, failed.filter(\.isDone).count)
    }

    /// Words that older rules checked are checked by those of now, without reading the pictures again. `goesOn` is
    /// asked before each.
    func checkWordsAgain(while goesOn: () -> Bool) throws {
        for id in try lock.withLock({ try rows("SELECT id, x'' FROM picture_words") }).map(\.id) {
            guard goesOn() else { throw CancellationError() }
            guard
                let row = try lock.withLock({ try rows("SELECT id, data FROM picture_words WHERE id = \(id)") }).first,
                let old = try? readWords(row.data), old.result == .read, old.rules != pictureRulesVersion
            else { continue }
            let data = try encrypt(JSONEncoder().encode(old.checkedAgain))
            // It may have been read again, or deleted, in the meantime.
            try lock.withLock {
                if try rows("SELECT id, data FROM picture_words WHERE id = \(id)").first?.data == row.data {
                    try run("UPDATE picture_words SET data = ? WHERE id = \(id)", blob: data)
                }
            }
        }
    }

    func forgetWords(of id: Int64) throws {
        try lock.withLock { try run("DELETE FROM picture_words WHERE id = \(id)") }
    }

    /// False if its moment was deleted in the meantime, or if it has another picture now than `read`. Then nothing is
    /// saved.
    func save(_ picture: PictureWords, of id: Int64, read: Data? = nil) throws -> Bool {
        let data = try encrypt(JSONEncoder().encode(picture))
        return try lock.withLock {
            if let read, let now = try rows("SELECT id, data FROM images WHERE id = \(id)").first,
                (try? decrypt(now.data)).map({ $0 != read }) ?? false
            {
                return false
            }
            try run(
                "INSERT OR REPLACE INTO picture_words (id, data) SELECT id, ? FROM captures WHERE id = \(id)",
                blob: data)
            return try number("SELECT changes()") > 0
        }
    }
}
