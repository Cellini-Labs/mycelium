// Searching the saved moments, by words and by time.

import Foundation
import Synchronization

extension Store {
    /// The saved moment that a message or detail was first seen in. Nil if it is gone, or hidden now.
    func moment(seen: Date, app: String, hiding blocked: Set<String>) throws -> Found? {
        var found: Found?
        try newestFirst { row in
            if row.capture.bundleID == app, abs(row.capture.date.timeIntervalSince(seen)) < 0.001 { found = row }
            return found == nil && row.capture.date > seen - 60
        }
        return found.flatMap { isHidden($0.capture, blocked: blocked) ? nil : $0 }
    }

    /// Newest first. An empty search returns the newest captures.
    // Known limit: every capture is decrypted and checked one by one. An encrypted search index is worth it
    // once searches feel slow. The measured speed is in the README.
    /// `hiding` leaves out blocked apps and windows that may have been private. Without it, everything is searched.
    func search(
        _ search: String, limit: Int = 200, from: Date = .distantPast, to: Date = .distantFuture,
        hiding blocked: Set<String>? = nil
    ) throws -> [Found] {
        let words = searchWords(search)
        var found: [Found] = []
        guard limit > 0 else { return found }
        try newestFirst(
            from: from, to: to, atOnce: 4,
            only: { capture in
                capture.date >= from && capture.date < to && blocked.map({ !isHidden(capture, blocked: $0) }) ?? true
                    && matches(words, in: searchable(capture))
            }
        ) { row, fits in
            if fits { found.append(row) }
            return found.count < limit
        }
        return found
    }

    /// The first row, counted from the newest, that is from before `date`: everything after it is later. The dates that
    /// were read once are remembered, so only the first look at an old day after the app starts has to open all that is
    /// newer. Nothing counts on the dates being in order, because the Mac's clock can have been wrong for a while. A
    /// damaged row counts as old, so that whoever needs it can tell.
    func start(_ table: String, before date: Date, _ read: (Data) throws -> Date) throws -> Int64 {
        guard date < Date() else { return .max }
        return try datesLock.withLock {
            var known = dates[table] ?? Dates()
            defer { dates[table] = known }
            func learn(_ rule: String) throws -> [(id: Int64, date: Date)] {
                try lock.withLock { try rows("SELECT id, data FROM \(table) WHERE \(rule) LIMIT 200") }.map {
                    ($0.id, (try? read(decrypt($0.data))) ?? .distantPast)
                }
            }
            while let last = known.newer.last?.id ?? known.older.first?.id, !Task.isCancelled {
                let more = try learn("id > \(last) ORDER BY id")
                if more.isEmpty { break }
                known.newer += more
            }
            if let found = known.newer.last(where: { $0.date < date }) ?? known.older.first(where: { $0.date < date }) {
                return found.id + 1
            }
            while !Task.isCancelled {
                let more = try learn("id < \(known.older.last?.id ?? .max) ORDER BY id DESC")
                if more.isEmpty { break }
                known.older += more
                if let found = more.first(where: { $0.date < date }) { return found.id + 1 }
            }
            return 0
        }
    }

    /// Hands over every capture, newest first, until `visit` returns false. A damaged one is left out, see
    /// `damagedNote`.
    func newestFirst(from: Date = .distantPast, to: Date = .distantFuture, _ visit: (Found) -> Bool) throws {
        try newestFirst(from: from, to: to, atOnce: 1, only: { _ in true }) { row, _ in visit(row) }
    }

    /// Opening captures and looking through their text is most of the work. A search does that with four at once: it
    /// costs more in all, but you wait half as long. `visit` gets them in order, with the answer of `only`.
    func newestFirst(
        from: Date = .distantPast, to: Date = .distantFuture, atOnce: Int, only: @Sendable (Capture) -> Bool,
        _ visit: (Found, Bool) -> Bool
    ) throws {
        var before = try start("captures", before: to) { try JSONDecoder().decode(Capture.self, from: $0).date }
        var older = OlderRows()
        var wasRead = false
        var problem: Error?
        while !Task.isCancelled {
            let (batch, read) = try lock.withLock {
                let batch = try rows("SELECT id, data FROM captures WHERE id < \(before) ORDER BY id DESC LIMIT 200")
                return (
                    batch,
                    try batch.last.map {
                        try rows("SELECT id, data FROM picture_words WHERE id >= \($0.id) AND id < \(before)")
                    } ?? []
                )
            }
            guard let last = batch.last else { break }
            before = last.id
            let words = Dictionary(uniqueKeysWithValues: read.map { ($0.id, try? readWords($0.data)) })
            let parts = Mutex<[Int: [Result<(Found, Bool), Error>]]>([:])
            DispatchQueue.concurrentPerform(iterations: atOnce) { part in
                let decoder = JSONDecoder()
                let found = batch[batch.count * part / atOnce..<batch.count * (part + 1) / atOnce].map { row in
                    Result<(Found, Bool), Error> {
                        var capture = try decoder.decode(Capture.self, from: decrypt(row.data))
                        if let read = (words[row.id] ?? nil)?.usable {
                            (capture.pictureWords, capture.pictureBeside) = (read.words, read.beside)
                        }
                        return (Found(id: row.id, capture: capture), only(capture))
                    }
                }
                parts.withLock { $0[part] = found }
            }
            for part in 0..<atOnce {
                let start = batch.count * part / atOnce
                for (offset, one) in parts.withLock({ $0[part]! }).enumerated() {
                    let row: Found
                    let fits: Bool
                    do { (row, fits) = try one.get() } catch {
                        damaged.withLock { _ = $0.insert("moment \(batch[start + offset].id)") }
                        problem = error
                        continue
                    }
                    wasRead = true
                    let isOlder = row.capture.date < from
                    if older.isOver(isOlder) { return }
                    guard isOlder || visit(row, fits) else { return }
                }
            }
        }
        if !wasRead, let problem { throw problem }  // not one of them: then it is not a damaged moment
    }

    /// Remembers what an AI app asked for. Encrypted too, because a question can be private.
    func log(_ request: AIRequest) throws {
        let data = try encrypt(JSONEncoder().encode(request))
        try lock.withLock {
            try run("INSERT INTO requests (data) VALUES (?)", blob: data)
            try run("DELETE FROM requests WHERE id <= (SELECT max(id) FROM requests) - 1000")
        }
    }

    /// The last 1,000 requests, newest first.
    func requests() throws -> [AIRequest] {
        try lock.withLock { try rows("SELECT id, data FROM requests ORDER BY id DESC") }
            .map { try JSONDecoder().decode(AIRequest.self, from: decrypt($0.data)) }
    }

    /// Oldest first.
    func moments(from: Date, to: Date, hiding blocked: Set<String>) throws -> [Moment] {
        var found: [Moment] = []
        try newestFirst(from: from, to: to) { row in
            let capture = row.capture
            if capture.date < to, !isHidden(capture, blocked: blocked) {
                found.append(
                    Moment(
                        id: row.id, date: capture.date, app: capture.app, bundleID: capture.bundleID,
                        title: capture.title, pictureLeftOut: capture.pictureLeftOut ?? false,
                        place: placeKey(bundleID: capture.bundleID, url: capture.url)))
            }
            return true
        }
        return found.reversed()
    }

    /// When the newest moment or visit before `date` was. Nil if there is none.
    func lastThing(before date: Date, hiding blocked: Set<String>) throws -> Date? {
        var found: Date?
        try newestFirst(to: date) { row in
            if row.capture.date < date, !isHidden(row.capture, blocked: blocked) { found = row.capture.date }
            return found == nil
        }
        // A day can have only visits, because its moments were deleted or no picture could be taken.
        let hidden = blocked.union(alwaysBlocked)
        var before = Int64.max
        while !Task.isCancelled {
            let batch = try lock.withLock {
                try rows("SELECT id, data FROM visits WHERE id < \(before) ORDER BY id DESC LIMIT 200")
            }
            guard let last = batch.last else { break }
            before = last.id
            for row in batch {
                guard let visit = try? JSONDecoder().decode(Visit.self, from: decrypt(row.data)), visit.start < date
                else { continue }
                if let found, visit.start <= found { return found }
                if !hidden.contains(visit.app), !isUncheckedBrowser(visit.app) { return visit.start }
            }
        }
        return found
    }

    /// Screen time, one row for each day. The newest day comes first.
    func screenDays() throws -> [ScreenDay] { try screenRows().map(\.day) }

    func screenRows(limit: Int = -1) throws -> [(id: Int64, day: ScreenDay)] {  // -1 is all of them
        try lock.withLock { try rows("SELECT id, data FROM screen_days ORDER BY id DESC LIMIT \(limit)") }
            .map { ($0.id, try JSONDecoder().decode(ScreenDay.self, from: decrypt($0.data))) }
    }
}
