// Deleting: hidden apps and sites, the storage limit, and everything at once.

import Foundation

extension Store {
    // MARK: Hidden

    /// Counts what is saved but not shown any more, and deletes it if asked: moments, messages, contacts, visits and
    /// names in Screen Time from blocked apps, and from windows that may have been private.
    /// It goes in small steps, so that saving never has to wait long.
    @discardableResult
    func hiddenItems(blocked: Set<String>, delete: Bool = false) throws -> Int {
        let blocked = blocked.union(alwaysBlocked)
        var count = 0
        var videos: Set<Data> = []
        var keys: Set<String> = []
        func each(_ table: String, _ isHidden: (Data) throws -> Bool) throws {
            var after: Int64 = 0
            var isDone = false
            while !isDone {
                try Task.checkCancellation()
                try lock.withLock {
                    let batch = try rows("SELECT id, data FROM \(table) WHERE id > \(after) ORDER BY id LIMIT 200")
                    let found = try batch.filter { try isHidden(decrypt($0.data)) }.map { String($0.id) }
                    count += found.count
                    if delete, !found.isEmpty {
                        let ids = found.joined(separator: ",")
                        try together {
                            if table == "captures" { try run("DELETE FROM images WHERE id IN (\(ids))") }
                            try run("DELETE FROM \(table) WHERE id IN (\(ids))")
                        }
                    }
                    (after, isDone) = (batch.last?.id ?? after, batch.isEmpty)
                }
            }
        }
        try each("captures") { data in
            let capture = try JSONDecoder().decode(Capture.self, from: data)
            guard !isHidden(capture, blocked: blocked) else { return true }
            if let key = placeKey(bundleID: capture.bundleID, url: capture.url) {
                keys.insert(key)
                let page = describePage(place: key, url: capture.url)
                if page.kind == .video, let id = page.detail { videos.insert(mark(["video", id])) }
            }
            return false
        }
        for table in ["messages", "old_messages"] {
            try each(table) { blocked.contains(try JSONDecoder().decode(ChatMessage.self, from: $0).app) }
        }
        // A damaged answer must not keep the rest from being deleted.
        try lock.withLock {
            for row in try rows("SELECT id, data FROM answers")
            where (try? JSONDecoder().decode(SavedAnswer.self, from: decrypt(row.data)))?.isHidden(
                blocked.subtracting(alwaysBlocked)) == true
            {
                count += 1
                if delete { try run("DELETE FROM answers WHERE id = \(row.id)") }
            }
        }
        for table in ["accounts", "old_accounts"] {
            try each(table) { try JSONDecoder().decode(Account.self, from: $0).apps.isSubset(of: blocked) }
        }
        try each("visits") { data in
            let visit = try JSONDecoder().decode(Visit.self, from: data)
            guard !blocked.contains(visit.app), !isUncheckedBrowser(visit.app) else { return true }
            keys.insert(visit.place)
            if visit.kind == .video, let id = visit.detail { videos.insert(mark(["video", id])) }
            return false
        }
        for (id, day) in try screenRows() {
            let safe = day.withoutNames(of: blocked)
            guard safe != day else { continue }
            count += 1
            if delete {
                try lock.withLock {
                    try run(
                        "UPDATE screen_days SET data = ? WHERE id = \(id)", blob: encrypt(JSONEncoder().encode(safe)))
                }
            }
        }
        // Details you confirmed that came from a blocked app, for somebody who is also in another one.
        let tables = ["accounts", "old_accounts"]
        let hasDetails = try lock.withLock { try tables.flatMap { try readAccounts(from: $0) } }.filter {
            !$0.apps.isSubset(of: blocked)
        }.reduce(0) { $0 + ($1.details ?? []).filter { blocked.contains($0.app ?? "") }.count }
        count += hasDetails
        if delete, hasDetails > 0 {
            for table in tables {
                try editAccounts(in: table) {
                    for index in $0.indices { $0[index].details?.removeAll { blocked.contains($0.app ?? "") } }
                }
            }
        }
        guard delete else { return count }
        // Names of places and videos that nothing is left of. A category you chose is kept, unless its app is blocked.
        let places = try places().filter { place in
            !keys.contains(place.key)
                && (place.chosen == nil || place.isApp && blocked.contains(String(place.key.dropFirst(4))))
        }
        try lock.withLock {
            for place in places { try run("DELETE FROM places WHERE id = \(place.id)") }
            for video in try rows("SELECT id, mark FROM videos") where !videos.contains(video.data) {
                try run("DELETE FROM videos WHERE id = \(video.id)")
            }
        }
        return count
    }

    /// Everything in `body` is saved, or nothing.
    func together(_ body: () throws -> Void) throws {
        try run("BEGIN IMMEDIATE")
        do {
            try body()
            try run("COMMIT")
        } catch {
            try? run("ROLLBACK")
            throw error
        }
    }

    func bytesUsed() throws -> Int64 {
        try lock.withLock { try number("PRAGMA page_count") * number("PRAGMA page_size") }
    }

    /// Removes the oldest pictures until the file fits. When no pictures are left, the oldest of everything else goes:
    /// moments, messages, visits and days of Screen Time. Contacts stay, with your links and nicknames.
    func keepUnder(bytes limit: Int64) throws {
        while try makeRoom(bytes: limit) {}
    }

    /// One step of that, at most 50 pictures, so that saving never has to wait long. Returns false when it fits, or
    /// nothing is left.
    func makeRoom(bytes limit: Int64) throws -> Bool {
        let over = try bytesUsed() - limit
        guard over > 0 else { return false }
        return try lock.withLock {
            // Or the file would stay as big as it is, and this would go on until nothing is left.
            guard try number("PRAGMA auto_vacuum") == 1 else {
                throw StoreError(
                    "What is saved is over the limit, but its file can't get smaller. So nothing was deleted. Choose a higher limit in Settings, Storage."
                )
            }

            var freed: Int64 = 0
            var last: Int64?
            for row in try rows("SELECT id, length(data) FROM images ORDER BY id LIMIT 50") where freed < over {
                freed += Int64(String(decoding: row.data, as: UTF8.self)) ?? 0
                last = row.id
            }
            guard let last else { return try deleteOldest() }
            try run("DELETE FROM images WHERE id <= \(last)")
            return true
        }
    }

    /// Returns false if there was nothing. The newest day of Screen Time is still being counted, so it stays.
    private func deleteOldest() throws -> Bool {
        func first(_ table: String, _ date: (Data) throws -> Date) throws -> (table: String, id: Int64, date: Date)? {
            let newest = table == "screen_days" ? "WHERE id < (SELECT max(id) FROM screen_days)" : ""
            return try rows("SELECT id, data FROM \(table) \(newest) ORDER BY id LIMIT 1").first.map { row in
                // One that is damaged goes first: nobody can read it any more, and it must not stop making room. The
                // key itself is checked when the file is opened. One that opens but is not understood, such as from a
                // newer version, still stops it.
                guard let text = try? decrypt(row.data) else { return (table, row.id, .distantPast) }
                return (table, row.id, try date(text))
            }
        }
        let oldest = [
            try first("captures") { try JSONDecoder().decode(Capture.self, from: $0).date },
            try first("old_messages") { try JSONDecoder().decode(ChatMessage.self, from: $0).seen },
            try first("messages") { try JSONDecoder().decode(ChatMessage.self, from: $0).seen },
            try first("visits") { try JSONDecoder().decode(Visit.self, from: $0).end },
            try first("screen_days") {
                readTime(try JSONDecoder().decode(ScreenDay.self, from: $0).day, endOfDay: true) ?? .distantPast
            },
        ].compactMap { $0 }.min { $0.date < $1.date }
        guard let oldest else {
            // Answers are small, and can hold corrections, so they go last.
            guard let answer = try rows("SELECT id, x'' FROM answers ORDER BY id LIMIT 1").first else { return false }
            try run("DELETE FROM answers WHERE id = \(answer.id)")
            return true
        }
        let text = try rows("SELECT id, data FROM \(oldest.table) WHERE id = \(oldest.id)").first.flatMap {
            try? decrypt($0.data)
        }
        // Of a damaged message or visit nobody can tell what rested on it. A moment is found by its number.
        let resting =
            text != nil || oldest.table == "captures" ? try answers(on: oldest.table, oldest.id, text ?? Data()) : []
        try together {
            try run("DELETE FROM \(oldest.table) WHERE id = \(oldest.id)")
            for id in resting { try run("DELETE FROM answers WHERE id = \(id)") }
        }
        return true
    }

    /// Deletes the file and its key. Without the key, any leftover copy can never be read again.
    /// One failing does not stop the other, and the error says what is left.
    static func deleteEverything(file: URL, deleteKey: () throws -> Void) throws {
        let key = Result { try deleteKey() }
        let files = Result {
            for path in [file.path, file.path + "-journal"] + (1...format).map({ copy(of: file, format: $0).path })
            where FileManager.default.fileExists(atPath: path) {
                try FileManager.default.removeItem(atPath: path)
            }
        }
        switch (key, files) {
        case (.success, .success): return
        case (.failure(let why), .success):
            throw StoreError(
                "Your recordings were deleted, but not their key. A copy of the old file, such as one in a backup, "
                    + "can still be opened on this Mac. \(why.localizedDescription)")
        case (.success, .failure(let why)):
            throw StoreError(
                "The key was deleted, so your recordings can no longer be read. The file is still there: "
                    + "\(file.path). \(why.localizedDescription)")
        case (.failure(let why), .failure(let other)):
            throw StoreError(
                "Your recordings are still on this Mac. \(why.localizedDescription) \(other.localizedDescription)")
        }
    }
}
