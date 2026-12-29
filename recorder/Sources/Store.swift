// Store.swift: keeps everything that was captured, encrypted, in one file on this Mac.
//
// Each capture is turned into scrambled bytes (AES-GCM, from Apple's CryptoKit) before SQLite sees it.
// So the file, its temporary files and its free space never contain readable text or pictures.
// Someone who copies the file learns only how many captures, websites and apps, visits, chat accounts and messages
// there are, how big each one is, and which of them belong together.

import CryptoKit
import Foundation
import SQLite3
import Synchronization

struct Capture: Codable, Equatable {
    var date: Date
    var app: String
    var bundleID: String
    var title: String
    var url: String?
    var text: String
    var fromPicture: Bool?  // some of the text was read from the picture. Nil in captures from before this was noted.
    var onlyNew: Bool?  // lines that were already in the capture before it are left out

    /// On chat pages: the list of chats and notes beside the open one. Never filed as messages of it.
    var aside: String?
    var pictureLeftOut: Bool?  // there was a picture, and a likely password, key or card number in the window
    // Read from its picture later. Kept in a table of their own and never saved here, see PictureWords.swift.
    var pictureWords: String?, pictureBeside: String?

    /// If its text may have words from the picture, which can show a chat behind the window. Nobody knows that of older
    /// captures.
    var mayHavePictureWords: Bool { fromPicture != false }
}

struct Found: Identifiable {
    let id: Int64
    let capture: Capture
}

/// One stop on the timeline: a capture without its text.
struct Moment: Identifiable, Equatable, Sendable {
    let id: Int64
    var date: Date
    var app: String
    var bundleID: String
    var title: String
    var pictureLeftOut = false  // because of a likely secret in the window
    var place: String?  // the key of its website or app
}

/// Kept in the database and not in the app's preferences, which any program can read and change.
struct AppSettings: Codable, Equatable {
    var blocked: Set<String>
    var limitGB: Int
    var sorting: SortingSettings?  // nil in settings from before there were topics
    var savesChats: Bool?  // nil in settings from before it could be turned off, when chats were saved
    var needsCheck: Bool?  // damaged, and nobody looked at them since
    var claude: ClaudeChoice?  // nil if Claude does not answer in Ask
    var others: OtherChoices?  // GPT, and what you allowed the AI that does not answer now
    var older: OlderRun?  // nil if no sorting of older items was left halfway
    var sortedToday: SpentToday?
    var sortsSince: Date?  // your last yes to sending something for topics. Older chats wait for the button.
    var recordFrom: Date?  // see Recorder
}

struct StoreError: LocalizedError {
    let errorDescription: String?
    var isBusy = false  // another program has the file for now
    var mayPass = false  // busy, closed or full: worth another try
    var isLocked = false  // macOS did not give out the key
    init(_ message: String) { errorDescription = message }
}

// MARK: - The database

/// The lock lets a search in the background and a save on the main thread share one database safely.
final class Store: @unchecked Sendable {
    private var db: OpaquePointer?
    var key: SymmetricKey
    let markKey: SymmetricKey
    let lock = NSLock()
    var filedOldVisits = false  // once is enough: new visits are filed when they are saved

    /// When the rows of a table are from, as far as they were read. In memory only. See `start(_:before:_:)`.
    // Away from where it began
    struct Dates { var newer: [(id: Int64, date: Date)] = [], older: [(id: Int64, date: Date)] = [] }
    var dates: [String: Dates] = [:]
    let datesLock = NSLock()

    /// The moments and visits that were left out because they can't be read
    let damaged = Mutex<Set<String>>([])
    let file: URL

    /// Opens the database, or makes a new one with a new key. `isNew` only after you deleted all data, or chose to
    /// start empty.
    static func open(file: URL, keychain: KeychainKey, isNew: Bool = false) throws -> Store {
        if let key = try keychain.load() {
            // There was data for this key, so an empty database would hide that it is gone.
            guard isNew || !DataPlace.isEmptyFile(file) else {
                throw StoreError(
                    "Your data is not in \(file.deletingLastPathComponent().path). Nothing is recorded, so that nothing gets mixed up. Look in Settings, Storage."
                )
            }
            return try Store(file: file, key: key, creates: isNew)
        }
        // Never make a new key for old data: that would look fine while the old data is unreadable.
        guard !FileManager.default.fileExists(atPath: file.path) else {
            var problem = StoreError(
                "Your data is still here, but it is locked, because macOS did not give out its key. Nothing is lost. "
                    + "Quit and open the app again, and choose Always Allow if macOS asks about the Keychain. If that does not help, restart the Mac."
            )
            problem.isLocked = true
            throw problem
        }
        return try Store(file: file, key: keychain.create())
    }

    /// How the data is saved. Make it higher only if a version before would misread or damage the data, not for a new
    /// table or field.
    static let format: Int64 = 1

    init(file: URL, key: SymmetricKey, creates: Bool = true, onlyLooks: Bool = false, format: Int64 = Store.format)
        throws
    {
        self.file = file
        self.key = key
        markKey = HKDF<SHA256>.deriveKey(inputKeyMaterial: key, info: Data("message marks".utf8), outputByteCount: 32)
        if !onlyLooks {
            try FileManager.default.createDirectory(
                at: file.deletingLastPathComponent(), withIntermediateDirectories: true,
                attributes: [.posixPermissions: 0o700])
        }
        guard
            sqlite3_open_v2(
                file.path, &db,
                onlyLooks
                    ? SQLITE_OPEN_READONLY | SQLITE_OPEN_FULLMUTEX
                    : SQLITE_OPEN_READWRITE | (creates ? SQLITE_OPEN_CREATE : 0) | SQLITE_OPEN_FULLMUTEX,
                nil) == SQLITE_OK
        else { throw problem() }
        // Another program may be reading the file. Without this wait, a save fails at once and recording stops.
        sqlite3_busy_timeout(db, 5000)
        try checkKey(mustBeOurs: !creates || onlyLooks)  // before anything in the file is changed
        let written = try number("PRAGMA user_version")
        let saved = max(1, written)  // 0 before there was a number, which is the same as 1
        guard saved <= format else {
            throw StoreError(
                "Your data was saved by a newer version of Mycelium. Nothing is lost. Install the newest version to open it."
            )
        }
        if onlyLooks { return }
        if saved < format, try number("SELECT count(*) FROM sqlite_master") > 0 {
            let copy = Store.copy(of: file, format: saved)
            // It is there if the app stopped right after it. It has its name only when it is whole.
            if !FileManager.default.fileExists(atPath: copy.path) { try DataPlace.copy(file, to: copy) }
        }
        // A disk that can be unplugged has to write in this order, or a save that is cut off can damage the file.
        if (try? file.resourceValues(forKeys: [.volumeIsInternalKey]).volumeIsInternal) == false {
            try run("PRAGMA fullfsync = ON")
        }
        // auto_vacuum gives space back to the Mac when old pictures are deleted. In a new file it has to be the first
        // thing that is written, or SQLite ignores it without a word.
        try run("PRAGMA auto_vacuum = FULL")
        try run("PRAGMA secure_delete = ON")
        try run("CREATE TABLE IF NOT EXISTS captures (id INTEGER PRIMARY KEY AUTOINCREMENT, data BLOB NOT NULL)")
        try run("CREATE TABLE IF NOT EXISTS images (id INTEGER PRIMARY KEY, data BLOB NOT NULL)")
        try run("CREATE TABLE IF NOT EXISTS requests (id INTEGER PRIMARY KEY AUTOINCREMENT, data BLOB NOT NULL)")
        // What you asked and the answers. See PastQuestions.swift.
        try run("CREATE TABLE IF NOT EXISTS answers (id INTEGER PRIMARY KEY AUTOINCREMENT, data BLOB NOT NULL)")
        try run("CREATE TABLE IF NOT EXISTS screen_days (id INTEGER PRIMARY KEY AUTOINCREMENT, data BLOB NOT NULL)")
        // People memory. The account numbers are readable in the file, but nothing about who they are.
        try run("CREATE TABLE IF NOT EXISTS accounts (id INTEGER PRIMARY KEY AUTOINCREMENT, data BLOB NOT NULL)")
        try run(
            "CREATE TABLE IF NOT EXISTS messages (id INTEGER PRIMARY KEY AUTOINCREMENT, account INTEGER NOT NULL, "
                + "mark BLOB NOT NULL UNIQUE, data BLOB NOT NULL)")
        try run("CREATE INDEX IF NOT EXISTS messages_account ON messages (account)")
        try run("CREATE TABLE IF NOT EXISTS progress (id INTEGER PRIMARY KEY, data BLOB NOT NULL)")
        // The contacts and messages as they were before new rules, see sortAgain. undo-sort.sql puts them back.
        try run("CREATE TABLE IF NOT EXISTS old_accounts (id INTEGER PRIMARY KEY, data BLOB NOT NULL)")
        try run(
            "CREATE TABLE IF NOT EXISTS old_messages (id INTEGER PRIMARY KEY, account INTEGER NOT NULL, mark BLOB NOT NULL, data BLOB NOT NULL)"
        )
        try run("CREATE TABLE IF NOT EXISTS old_progress (id INTEGER PRIMARY KEY, data BLOB NOT NULL)")
        // Website and app memory. See Memory.swift.
        try run(
            "CREATE TABLE IF NOT EXISTS places (id INTEGER PRIMARY KEY AUTOINCREMENT, mark BLOB NOT NULL UNIQUE, data BLOB NOT NULL)"
        )
        try run("CREATE TABLE IF NOT EXISTS visits (id INTEGER PRIMARY KEY AUTOINCREMENT, data BLOB NOT NULL)")
        try run(
            "CREATE TABLE IF NOT EXISTS videos (id INTEGER PRIMARY KEY AUTOINCREMENT, mark BLOB NOT NULL UNIQUE, data BLOB NOT NULL)"
        )
        try run("CREATE TABLE IF NOT EXISTS capture_places (id INTEGER PRIMARY KEY, place INTEGER NOT NULL)")
        try run("CREATE INDEX IF NOT EXISTS capture_places_place ON capture_places (place)")
        try run(
            "CREATE TRIGGER IF NOT EXISTS capture_gone AFTER DELETE ON captures BEGIN DELETE FROM capture_places WHERE id = OLD.id; END"
        )
        // What was read later in saved pictures, see PictureWords.swift. It goes with its moment, and stays when only
        // the picture goes.
        try run("CREATE TABLE IF NOT EXISTS picture_words (id INTEGER PRIMARY KEY, data BLOB NOT NULL)")
        try run(
            "CREATE TRIGGER IF NOT EXISTS picture_words_gone AFTER DELETE ON captures BEGIN DELETE FROM picture_words WHERE id = OLD.id; END"
        )
        try run(
            "CREATE TRIGGER IF NOT EXISTS picture_words_old AFTER INSERT ON images BEGIN DELETE FROM picture_words WHERE id = NEW.id; END"
        )  // another picture
        // Only the numbers, so that counting after each picture does not go through all pictures. An older version
        // keeps them up to date too.
        // On a full disk they cannot be made. Then it is only slower, and the next start tries again.
        try? run("CREATE INDEX IF NOT EXISTS images_ids ON images (id)")
        try? run("CREATE INDEX IF NOT EXISTS picture_words_ids ON picture_words (id)")
        try? run("CREATE INDEX IF NOT EXISTS picture_words_short ON picture_words (id) WHERE length(data) < 100")
        // The topic of each visit, see Topics.swift. The mark is the same for the same page. Waiting is 0 for done, 1
        // for new and 2 for history, which includes what must be sorted again and keeps its old topic until then.
        try run(
            "CREATE TABLE IF NOT EXISTS visit_topics (id INTEGER PRIMARY KEY, mark BLOB NOT NULL, data BLOB, waiting INTEGER NOT NULL)"
        )
        try run("CREATE INDEX IF NOT EXISTS visit_topics_mark ON visit_topics (mark)")
        try run("CREATE INDEX IF NOT EXISTS visit_topics_waiting ON visit_topics (waiting)")
        try run(
            "CREATE TRIGGER IF NOT EXISTS visit_gone AFTER DELETE ON visits BEGIN DELETE FROM visit_topics WHERE id = OLD.id; END"
        )
        // The same for pieces of chats, see Talks.swift. The number is that of the first message. An older version does
        // not read this.
        try run(
            "CREATE TABLE IF NOT EXISTS talk_topics (id INTEGER PRIMARY KEY, mark BLOB NOT NULL, data BLOB, waiting INTEGER NOT NULL)"
        )
        try run("CREATE INDEX IF NOT EXISTS talk_topics_mark ON talk_topics (mark)")
        // The numbers of each item, see SmallSorter.swift. They go with the last visit to the page, or with the piece
        // of the chat.
        try run(
            "CREATE TABLE IF NOT EXISTS item_numbers (id INTEGER PRIMARY KEY, mark BLOB NOT NULL UNIQUE, model TEXT NOT NULL, data BLOB NOT NULL)"
        )
        for table in ["visit_topics", "talk_topics"] {
            for (name, change) in [("gone", "DELETE"), ("changed", "UPDATE OF mark")] {
                try run(
                    "CREATE TRIGGER IF NOT EXISTS \(table)_numbers_\(name) AFTER \(change) ON \(table) WHEN NOT EXISTS (SELECT 1 FROM \(table) WHERE mark = OLD.mark) BEGIN DELETE FROM item_numbers WHERE mark = OLD.mark; END"
                )
            }
        }
        // 1 the app's settings, 2 the topics, 3 what TopicCare.swift remembers about them.
        try run("CREATE TABLE IF NOT EXISTS settings (id INTEGER PRIMARY KEY, data BLOB NOT NULL)")
        // Last, so that what stopped halfway does not count as done. A real change of format belongs into one
        // transaction with its number.
        // The first number changes nothing in the data, so a full disk must not keep it from opening.
        if written != format { do { try run("PRAGMA user_version = \(format)") } catch  where format == 1 {} }
        // From here on a save may hold up the window, and a moment that could not be saved is tried again soon.
        sqlite3_busy_timeout(db, 1000)
    }

    deinit { sqlite3_close(db) }

    /// Checks that this key opens the newest capture before adding more.
    private func checkKey(mustBeOurs: Bool) throws {
        func has(_ table: String) throws -> Bool {
            try number("SELECT count(*) FROM sqlite_master WHERE type = 'table' AND name = '\(table)'") > 0
        }
        guard try has("captures") else {
            if mustBeOurs { throw StoreError("\(file.path) is not a Mycelium database.") }
            return
        }
        if let newest = try rows("SELECT id, data FROM captures ORDER BY id DESC LIMIT 1").first {
            _ = try decrypt(newest.data)
        } else if try has("settings"), let settings = try rows("SELECT id, data FROM settings").first {
            _ = try decrypt(settings.data)  // or your settings would be replaced without a word
        }
    }

    /// The data from before a change of format, beside it. Known limit: nothing deletes it but Delete All Data. The
    /// version that makes the format higher has to say when it goes.
    static func copy(of file: URL, format: Int64) -> URL { file.appendingPathExtension("format\(format)") }

    /// Nothing was ever saved in it but settings.
    func isUnused() throws -> Bool {
        try lock.withLock {
            try [
                "captures", "images", "messages", "accounts", "places", "visits", "videos", "answers", "screen_days",
                "requests",
            ].allSatisfy { try number("SELECT count(*) FROM \($0)") == 0 }
        }
    }

    /// With `replacing`, it changes that moment instead. Nil if that was deleted meanwhile.
    @discardableResult
    func save(_ capture: Capture, image: Data?, replacing old: Int64? = nil) throws -> Int64? {
        let data = try encrypt(JSONEncoder().encode(capture))
        let image = try image.map(encrypt)
        return try lock.withLock {
            var id: Int64 = 0
            try together {
                if let old {
                    id = old
                    try run("UPDATE captures SET data = ? WHERE id = \(id)", blob: data)
                    if sqlite3_changes(db) > 0 {  // it may be filed already, and a video goes on
                        var places: [String: Int64] = [:]
                        var videos: [String: VideoFacts] = [:]
                        try filePlace(capture, id: id, places: &places, videos: &videos)
                        for (id, facts) in videos { try add(facts, to: id) }
                    }
                } else {
                    try run("INSERT INTO captures (data) VALUES (?)", blob: data)
                    id = try number("SELECT last_insert_rowid()")
                }
                if let image {
                    try run(
                        "INSERT OR REPLACE INTO images (id, data) SELECT id, ? FROM captures WHERE id = \(id)",
                        blob: image)
                }
            }
            return old != nil && sqlite3_changes(db) == 0 ? nil : id
        }
    }

    // MARK: Settings

    func save(_ settings: AppSettings) throws {
        let data = try encrypt(JSONEncoder().encode(settings))
        try lock.withLock { try run("INSERT OR REPLACE INTO settings (id, data) VALUES (1, ?)", blob: data) }
    }

    /// `wasMissing` is true if they were not here, or somebody changed them. Then they come from `old`, where earlier
    /// versions kept them, or start again. That is normal once, but the user should check the blocked apps.
    // Known limit: a program that puts back an older copy of the whole file is not noticed. That needs a counter in the
    // Keychain.
    func settings(old: UserDefaults) throws -> (settings: AppSettings, wasMissing: Bool) {
        let (row, hasData) = try lock.withLock {
            (
                try rows("SELECT id, data FROM settings WHERE id = 1").first,
                try !rows("SELECT id, data FROM captures LIMIT 1").isEmpty
            )
        }
        if let row, let saved = try? JSONDecoder().decode(AppSettings.self, from: decrypt(row.data)) {
            return (saved, false)
        }
        let list = old.stringArray(forKey: "blockedApps")
        let settings = AppSettings(
            blocked: Set(list ?? blockedAtFirst),
            limitGB: max(1, old.object(forKey: "limitGB") as? Int ?? 5), savesChats: false,  // new or damaged: chats only after a yes
            needsCheck: row != nil || list == nil && hasData ? true : nil)
        try save(settings)
        for name in ["blockedApps", "limitGB"] { old.removeObject(forKey: name) }
        return (settings, true)
    }

    func write(_ account: Account, to table: String = "accounts") throws {
        try run("UPDATE \(table) SET data = ? WHERE id = \(account.id)", blob: encrypt(JSONEncoder().encode(account)))
    }

    /// Adds the day, or replaces what was saved for it. Its visits go in the same step, so the disk is used once.
    /// Gives the visits back with their numbers.
    @discardableResult
    func save(_ day: ScreenDay, visits: [Visit] = []) throws -> [Visit] {
        var visits = visits
        let data = try encrypt(JSONEncoder().encode(day))
        // Nearly always the newest day. Opening every day each time would take longer with each day that is saved.
        let newest = try screenRows(limit: 1).first
        let old =
            try newest.flatMap { $0.day.day == day.day ? $0 : nil }?.id
            ?? screenRows().first { $0.day.day == day.day }?.id
        try lock.withLock {
            try together {
                try run(
                    old.map { "UPDATE screen_days SET data = ? WHERE id = \($0)" }
                        ?? "INSERT INTO screen_days (data) VALUES (?)", blob: data)
                for (index, visit) in visits.enumerated() {
                    let data = try encrypt(JSONEncoder().encode(visit))
                    if visit.id == 0 {
                        _ = try placeID(visit.place, name: visit.placeName)
                        try run("INSERT INTO visits (data) VALUES (?)", blob: data)
                        visits[index].id = try number("SELECT last_insert_rowid()")
                    } else {
                        try run("UPDATE visits SET data = ? WHERE id = \(visit.id)", blob: data)
                    }
                    try file(visits[index], waiting: 1)
                }
            }
        }
        return visits
    }

    /// What each answer rests on, so that making room does not read them all for each row. Nil after a new one.
    var answerSources: [Int64: [SavedAnswer.Source]]?

    @discardableResult func save(_ answer: SavedAnswer) throws -> Int64 {
        var answer = answer
        return try lock.withLock {
            for (index, source) in answer.sources.enumerated() where source.kind == .message {
                guard let id = Int64(source.id),
                    let row = try rows("SELECT id, data FROM messages WHERE id = \(id)").first
                else { continue }
                let message = try JSONDecoder().decode(ChatMessage.self, from: decrypt(row.data))
                (answer.sources[index].id, answer.sources[index].app, answer.sources[index].date) = (
                    wordsMark(message), message.app, message.seen
                )
            }
            try run("INSERT INTO answers (data) VALUES (?)", blob: encrypt(JSONEncoder().encode(answer)))
            answerSources = nil
            return try number("SELECT last_insert_rowid()")
        }
    }

    /// Waits for a running save or search step, then closes the database so its file can be deleted.
    func close() {
        lock.withLock {
            sqlite3_close(db)
            db = nil
        }
    }

    // MARK: Small helpers

    func encrypt(_ data: Data) throws -> Data {
        guard let box = try AES.GCM.seal(data, using: key).combined else { throw StoreError("Could not encrypt.") }
        return box
    }

    func decrypt(_ data: Data) throws -> Data {
        do {
            return try AES.GCM.open(AES.GCM.SealedBox(combined: data), using: key)
        } catch {
            throw StoreError("Saved data could not be decrypted. It is damaged, or the key is wrong.")
        }
    }

    func problem() -> StoreError {
        var error = StoreError(
            "Database problem: " + (db.map { String(cString: sqlite3_errmsg($0)) } ?? "it is closed"))
        let code = db.map { sqlite3_errcode($0) & 0xFF }
        error.isBusy = code == SQLITE_BUSY || code == SQLITE_LOCKED
        error.mayPass = error.isBusy || code == nil || code == SQLITE_FULL
        return error
    }

    private func prepare(_ sql: String, _ blobs: [Data] = []) throws -> OpaquePointer {
        var statement: OpaquePointer?
        guard let db, sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK, let statement else {
            throw problem()
        }
        for (index, blob) in blobs.enumerated() {
            // "Transient" tells SQLite to make its own copy of the bytes.
            let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
            let status = blob.withUnsafeBytes {
                sqlite3_bind_blob(statement, Int32(index + 1), $0.baseAddress, Int32($0.count), transient)
            }
            guard status == SQLITE_OK else {
                sqlite3_finalize(statement)
                throw problem()
            }
        }
        return statement
    }

    func run(_ sql: String, blob blobs: Data...) throws {
        let statement = try prepare(sql, blobs)
        defer { sqlite3_finalize(statement) }
        var status = sqlite3_step(statement)
        while status == SQLITE_ROW { status = sqlite3_step(statement) }
        guard status == SQLITE_DONE else { throw problem() }
    }

    func rows(_ sql: String, blob blobs: Data...) throws -> [(id: Int64, data: Data)] {
        let statement = try prepare(sql, blobs)
        defer { sqlite3_finalize(statement) }
        var result: [(id: Int64, data: Data)] = []
        var status = sqlite3_step(statement)
        while status == SQLITE_ROW {
            let count = Int(sqlite3_column_bytes(statement, 1))
            let data = sqlite3_column_blob(statement, 1).map { Data(bytes: $0, count: count) } ?? Data()
            result.append((sqlite3_column_int64(statement, 0), data))
            status = sqlite3_step(statement)
        }
        guard status == SQLITE_DONE else { throw problem() }
        return result
    }

    func pairs(_ sql: String) throws -> [Int64: Int64] {
        let statement = try prepare(sql)
        defer { sqlite3_finalize(statement) }
        var result: [Int64: Int64] = [:]
        var status = sqlite3_step(statement)
        while status == SQLITE_ROW {
            result[sqlite3_column_int64(statement, 0)] = sqlite3_column_int64(statement, 1)
            status = sqlite3_step(statement)
        }
        guard status == SQLITE_DONE else { throw problem() }
        return result
    }

    func number(_ sql: String) throws -> Int64 {
        let statement = try prepare(sql)
        defer { sqlite3_finalize(statement) }
        guard sqlite3_step(statement) == SQLITE_ROW else { throw problem() }
        return sqlite3_column_int64(statement, 0)
    }
}
