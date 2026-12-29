// The encrypted database, its limit, and what can be hidden.

import CryptoKit
import Foundation
import SQLite3

func testStore() throws {
    let key = SymmetricKey(size: .bits256)
    let secret = "purple walrus parade"
    var store: Store? = newStore("secret", key: key)
    try store!.save(example(secret + " งบประมาณ AI", title: "Quiet harbour"), image: Data(secret.utf8))
    check(try store!.search("walrus").count == 1 && store!.search("งบ").count == 1, "saved text is found")
    check(try store!.search("AI").count == 1 && store!.search("harbour").count == 1, "short words and titles")
    check(try store!.search("giraffe").isEmpty && store!.search("").count == 1, "no wrong results")
    check(try store!.image(id: 1) == Data(secret.utf8), "the picture comes back")
    store = nil

    for file in try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil) {
        let bytes = try Data(contentsOf: file)
        for word in ["walrus", "harbour", "Example", "งบ"] {
            check(bytes.range(of: Data(word.utf8)) == nil, "\(word) must not be readable in \(file.lastPathComponent)")
        }
    }
    check(
        (try? Store(file: folder.appending(path: "secret.db"), key: SymmetricKey(size: .bits256))) == nil, "wrong key")
    check(try Store(file: folder.appending(path: "secret.db"), key: key).search("walrus").count == 1, "right key")

    do {
        _ = try Store.open(
            file: folder.appending(path: "secret.db"), keychain: KeychainKey(service: "local.startup1.recorder.none"))
        check(false, "no key")
    } catch {
        check(!error.localizedDescription.lowercased().contains("delete"), "a missing key never suggests deleting")
    }

    // Another program has the file for a moment
    let shared = try Store(file: folder.appending(path: "shared.db"), key: key)
    var other: OpaquePointer?
    check(
        sqlite3_open(shared.file.path, &other) == SQLITE_OK
            && sqlite3_exec(other, "BEGIN IMMEDIATE", nil, nil, nil) == SQLITE_OK, "another program has the file")
    let holder = UInt(bitPattern: other)
    DispatchQueue.global().asyncAfter(deadline: .now() + 0.3) {
        sqlite3_exec(OpaquePointer(bitPattern: holder), "COMMIT", nil, nil, nil)
    }
    try shared.save(
        Capture(
            date: Date(), app: "Notes", bundleID: "test.notes", title: "", url: nil, text: "waited", fromPicture: false),
        image: nil)
    check(try shared.search("waited").count == 1, "a save waits for the other program")
    sqlite3_exec(other, "BEGIN IMMEDIATE", nil, nil, nil)
    var busy = false
    do {
        try shared.save(
            Capture(
                date: Date(), app: "Notes", bundleID: "test.notes", title: "", url: nil, text: "too long",
                fromPicture: false), image: nil)
    } catch { busy = (error as? StoreError)?.isBusy == true }
    check(busy, "and says so if that takes too long")
    sqlite3_exec(other, "COMMIT", nil, nil, nil)
    try shared.save(whatsApp("Sam Lee", ["message, hello, 13:00, Received from Sam Lee"]), image: nil)
    while try shared.organise() {}
    sqlite3_exec(other, "BEGIN EXCLUSIVE", nil, nil, nil)
    DispatchQueue.global().asyncAfter(deadline: .now() + 1.3) {
        sqlite3_exec(OpaquePointer(bitPattern: holder), "COMMIT", nil, nil, nil)
    }
    check((try? shared.everyMessage()) == nil, "reading the messages gives an error then, and no crash")
    Thread.sleep(forTimeInterval: 0.6)
    check(try shared.everyMessage().count == 1, "and works again after it")
    sqlite3_exec(other, "COMMIT", nil, nil, nil)
    for minutes in 0..<6 {  // the clock was wrong for one of them
        try shared.save(
            Capture(
                date: minutes == 3 ? Date(timeIntervalSince1970: 0) : Date() + Double(minutes) * 60, app: "Notes",
                bundleID: "test.clock", title: "", url: nil, text: "tick", fromPicture: false), image: nil)
    }
    check(
        try shared.moments(from: Date() - 3600, to: .distantFuture, hiding: []).filter { $0.bundleID == "test.clock" }
            .count == 5, "one wrong clock hides nothing else")
    sqlite3_close(other)

    // The limit removes the oldest pictures first, and keeps their text.
    let small = newStore()
    for number in 1...10 { try small.save(example("note \(number)"), image: Data(count: 100_000)) }
    try small.keepUnder(bytes: 500_000)
    check(try small.bytesUsed() <= 500_000, "the file really shrinks")
    check(try small.image(id: 1) == nil && small.image(id: 10) != nil, "oldest pictures go first")
    check(try small.search("note").count == 10, "their text stays")
    try small.keepUnder(bytes: 1)
    check(try small.search("").isEmpty, "then the oldest text goes")
}

/// What makes long histories quick must not change what is found.
@MainActor
func testLongHistory() async throws {
    let now = Date()
    let day = 86_400.0
    func at(_ days: Double) -> Date { now - days * day }

    /// 40 days with 30 moments and 30 visits each, and what the clock showed instead of the right time.
    func history(_ wrong: (Int) -> Double, count: Int = 1200) throws -> Store {
        let store = newStore()
        for number in 0..<count {
            let date = at(40 - 40 * Double(number) / Double(count)) + wrong(number) * day
            var capture = example("moment \(number) \(number % 7 == 0 ? "lantern" : "")")
            capture.date = date
            try store.save(capture, image: nil)
            let visit = Visit(
                app: FakeMac.chrome, title: "Page \(number)", url: "https://site.example/\(number)", seconds: 10,
                playing: false, now: date)!
            try store.save(ScreenDay(day: "2026-01-01"), visits: [visit])
        }
        return store
    }

    /// Opens everything, as before there was a quick way.
    func compare(_ store: Store, _ periods: [(Double, Double)], _ name: String) throws {
        var moments: [Found] = []
        var visits: [Visit] = []
        try store.newestFirst {
            moments.append($0)
            return true
        }
        visits = try store.visits(from: .distantPast, to: .distantFuture).sorted { $0.id > $1.id }
        check(
            moments.map(\.id) == (1...moments.count).reversed().map(Int64.init) && visits.count == moments.count,
            "\(name): every one once, the newest first")
        for (from, to) in periods.map({ (at($0.0), at($0.1)) }) {
            // A few older ones in between don't end the look back.
            var older = OlderRows()
            var olderVisits = OlderRows()
            let shown = moments.prefix { !older.isOver($0.capture.date < from) }.filter {
                $0.capture.date >= from && $0.capture.date < to
            }.map(\.id)
            check(
                try store.moments(from: from, to: to, hiding: []).map(\.id) == shown.reversed(),
                "\(name): moments of \(from) to \(to)")
            check(
                try store.search("moment", limit: 5000, from: from, to: to).map(\.id) == shown,
                "\(name): a search in \(from) to \(to)")
            let been = visits.prefix { !olderVisits.isOver($0.start < from - day) }.filter {
                $0.end > from && $0.start < to
            }
            check(
                try Set(store.visits(from: from, to: to).map(\.id)) == Set(been.map(\.id)),
                "\(name): visits of \(from) to \(to)")
        }
    }
    let periods = [(39.0, 38.0), (30, 27), (17, 16), (3, 2), (1.5, 0.5), (1, 0), (90, 60), (0, -6), (22, 21)]
    let store = try history { _ in 0 }
    try compare(store, periods, "a right clock")
    check(try store.moments(from: at(30.01), to: at(29.01), hiding: []).count == 30, "a whole day")
    try compare(try history { (600..<640).contains($0) ? 1825 : 0 }, periods, "5 years ahead for a while")
    // The Mac was 3 days ahead, and was put right in the middle of a day.
    let ahead = try history { (570..<615).contains($0) ? 3 : 0 }
    try compare(ahead, periods + [(21, 20), (20, 19), (19, 18), (18, 17)], "3 days ahead")
    check(try ahead.moments(from: at(19.01), to: at(18.01), hiding: []).count == 30, "nothing of that day is missing")
    try compare(
        try history { (570..<615).contains($0) ? -3 : 0 }, periods + [(24, 23), (21, 20), (20, 19)], "3 days behind")
    let five = try history { (400..<640).contains($0) ? 5 : 0 }
    try compare(five, periods + [(21, 20), (19, 18), (18, 17), (14, 13)], "5 days ahead")
    // In the first day also the 30 that the wrong clock put there: only 20 older ones are in between, so the look back
    // goes on.
    let first = try five.moments(from: at(18.01), to: at(17.01), hiding: [])
    check(
        first.count == 60 && Set(661...690).isSubset(of: first.map { Int($0.id) })
            && first.allSatisfy { $0.date >= at(18.01) && $0.date < at(17.01) }, "that day: \(first.count)")
    check(
        try five.moments(from: at(16.01), to: at(15.01), hiding: []).count == 30,
        "a clock 5 days ahead, then put right: nothing of the days after it is missing")
    let old = try history { $0 == 600 ? -20_000 : 0 }
    try compare(old, periods, "one moment from 1970")
    check(
        try old.moments(from: at(30.01), to: at(29.01), hiding: []).count == 30,
        "one moment from 1970 does not hide the days before it")
    var random = SystemRandomNumberGenerator()
    for round in 0..<12 {
        var jumps: [(Range<Int>, Double)] = []
        for _ in 0..<3 {
            let start = Int.random(in: 0..<300, using: &random)
            jumps.append(
                (start..<start + Int.random(in: 1...60, using: &random), Double.random(in: -10...10, using: &random)))
        }
        let some = (0..<12).map { _ in
            let from = Double.random(in: 0...45, using: &random)
            return (from, from - Double.random(in: 0.1...4, using: &random))
        }
        try compare(
            try history({ number in jumps.first { $0.0.contains(number) }?.1 ?? 0 }, count: 300), some,
            "round \(round), \(jumps)")
    }

    var all: [Found] = []
    try store.newestFirst {
        all.append($0)
        return true
    }
    // A damaged row does not hide what is newer.
    for bad in [299, 250, 201, 101, 100] {  // 200 rows are read together, by four at a time
        let damaged = try history({ _ in 0 }, count: 300)
        var db: OpaquePointer?
        check(
            sqlite3_open(damaged.file.path, &db) == SQLITE_OK
                && sqlite3_exec(db, "UPDATE captures SET data = x'0011' WHERE id = \(bad)", nil, nil, nil) == SQLITE_OK,
            "damage one row")
        sqlite3_close(db)
        check(
            try damaged.search("", limit: 300 - bad).map(\.id) == (bad + 1...300).reversed().map(Int64.init),
            "all that is newer than \(bad)")
        check(damaged.damagedNote == nil, "nothing to say about it yet")
        check(
            try damaged.search("", limit: 301 - bad).map(\.id)
                == ((bad + 1...300).reversed() + [bad - 1]).map(Int64.init), "and what is older than \(bad)")
        check(
            damaged.damagedNote == "1 saved item is damaged and left out.", "it says so: \(damaged.damagedNote ?? "")")
        let date = at(40 - 40 * (Double(bad) + 0.5) / 300)
        check(try damaged.moments(from: date, to: .distantFuture, hiding: []).count == 299 - bad, "newer days")
        check(try damaged.search("", from: date).count == 299 - bad, "a search in newer days")
        check(try damaged.moments(from: at(41), to: date, hiding: []).count == bad, "older days without it")
        check(
            sqlite3_open(damaged.file.path, &db) == SQLITE_OK
                && sqlite3_exec(db, "UPDATE visits SET data = x'0011' WHERE id = \(bad)", nil, nil, nil) == SQLITE_OK,
            "damage one visit")
        check(
            try damaged.visits(from: .distantPast, to: .distantFuture).count == 299
                && damaged.damagedNote == "2 saved items are damaged and left out.", "visits as well")
        check(
            sqlite3_exec(db, "UPDATE captures SET data = x'0011'; UPDATE visits SET data = x'0011'", nil, nil, nil)
                == SQLITE_OK, "damage all")
        sqlite3_close(db)
        check(
            (try? damaged.search("")) == nil && (try? damaged.visits(from: .distantPast, to: .distantFuture)) == nil,
            "nothing can be read: that is an error")
    }
    // What is saved after a look back is found too.
    var late = example(#"moment saved late, {"date":5,"date":6}"#)
    late.date = at(25)
    try store.save(late, image: nil)
    check(try store.search("late", from: at(26), to: at(24)).count == 1, "a new row with an old date")
    let lantern = all.filter { $0.capture.text.contains("lantern") }.map(\.id)
    check(
        try store.search("lantern", limit: 5000).map(\.id) == lantern
            && store.search("lantern", limit: 3).map(\.id) == Array(lantern.prefix(3)),
        "found by four at a time, in the same order")
    let cancelled = Task.detached {
        while !Task.isCancelled {}
        return try store.search("moment", limit: 5000).count
    }
    cancelled.cancel()
    check(try await cancelled.value == 0, "a search that is not needed any more stops")

    // Screen Time: the newest day is looked at first, but an older day is still found.
    for (name, seconds) in [
        ("2026-01-02", 1.0), ("2026-01-01", 2), ("2026-01-02", 3), ("2025-12-31", 4), ("2026-01-02", 5),
    ] {
        try store.save(ScreenDay(day: name, apps: ["a": .init(name: "A", seconds: seconds)]))
    }
    check(
        try store.screenDays().map { "\($0.day) \($0.apps["a"]?.seconds ?? 0)" } == [
            "2025-12-31 4.0", "2026-01-02 5.0", "2026-01-01 2.0",
        ], "one row for each day, also after the clock went back")

    // Another program has the file. Recording goes on, and there is room once it is free.
    let shared = FakeMac()
    for number in 0..<100 { try shared.store.save(example("note \(number)"), image: Data(count: 20_000)) }
    shared.recorder.storageLimit = try shared.store.bytesUsed() - 1_000_000
    shared.recorder.start()
    var other: OpaquePointer?
    check(
        sqlite3_open(shared.store.file.path, &other) == SQLITE_OK
            && sqlite3_exec(other, "BEGIN IMMEDIATE", nil, nil, nil) == SQLITE_OK, "another program has the file")
    shared.recorder.keepUnderLimit()
    try await Task.sleep(for: .seconds(1.5))
    check(shared.recorder.isRecording && shared.recorder.problem == nil, "recording goes on")
    check(
        try shared.store.savedPictures().count == 100 && shared.store.search("note", limit: 200).count == 100,
        "nothing is lost")
    sqlite3_exec(other, "COMMIT", nil, nil, nil)
    await shared.recorder.capture()
    for _ in 0..<200 where try shared.store.bytesUsed() > shared.recorder.storageLimit {
        try await Task.sleep(for: .milliseconds(10))
    }
    check(
        try shared.store.bytesUsed() <= shared.recorder.storageLimit && shared.store.search("", limit: 200).count == 101
            && shared.recorder.isRecording, "then there is room, and the next moment is saved")
    shared.recorder.storageLimit -= 500_000
    shared.recorder.busyLimit = .zero
    sqlite3_exec(other, "BEGIN IMMEDIATE", nil, nil, nil)
    for _ in 0..<100 where shared.recorder.problem == nil {
        shared.recorder.keepUnderLimit()
        try await Task.sleep(for: .milliseconds(200))
    }
    check(
        shared.recorder.isRecording && shared.recorder.problem?.contains("limit") == true,
        "after a while it says so, and goes on")
    sqlite3_exec(other, "COMMIT", nil, nil, nil)
    shared.recorder.keepUnderLimit()
    for _ in 0..<200 where shared.recorder.problem != nil { try await Task.sleep(for: .milliseconds(10)) }
    check(shared.recorder.problem == nil, "the message goes away")
    check(
        try shared.recorder.problem == nil && shared.recorder.isRecording
            && shared.store.bytesUsed() <= shared.recorder.storageLimit, "until there is room again")
    sqlite3_close(other)

    // Saving itself fails. That is said in the same place, and first.
    let stuck = FakeMac()
    for number in 0..<100 { try stuck.store.save(example("note \(number)"), image: Data(count: 20_000)) }
    stuck.recorder.busyLimit = .zero
    stuck.recorder.start()
    // The look right after starting
    for _ in 0..<500 where stuck.saved.count == 100 { try await Task.sleep(for: .milliseconds(10)) }
    stuck.recorder.storageLimit = try stuck.store.bytesUsed() - 1_000_000
    stuck.text += "\nThree boats"
    check(
        sqlite3_open(stuck.store.file.path, &other) == SQLITE_OK
            && sqlite3_exec(other, "BEGIN IMMEDIATE", nil, nil, nil) == SQLITE_OK, "another program has the file")
    for _ in 0..<100 where stuck.recorder.problem == nil {
        stuck.recorder.keepUnderLimit()
        try await Task.sleep(for: .milliseconds(200))
    }
    check(stuck.recorder.problem?.contains("limit") == true, "only the limit so far")
    for _ in 0..<5 { await stuck.recorder.capture() }
    check(
        stuck.recorder.problem?.contains("Nothing is being saved") == true && stuck.recorder.isRecording,
        "nothing is saved: \(stuck.recorder.problem ?? "no message")")
    stuck.recorder.busyLimit = .seconds(600)
    stuck.recorder.pause()
    stuck.recorder.start()
    for _ in 0..<5 { await stuck.recorder.capture() }
    check(stuck.recorder.problem == nil && stuck.saved.count == 101, "the time starts again after a pause")
    stuck.recorder.busyLimit = .zero
    await stuck.recorder.capture()
    check(stuck.recorder.problem?.contains("Nothing is being saved") == true, "and it is said again")
    sqlite3_exec(other, "COMMIT", nil, nil, nil)
    await stuck.recorder.capture()
    check(
        stuck.recorder.problem == nil && stuck.saved.count == 102,
        "until the next moment is saved: \(stuck.recorder.problem ?? "no message")")
    stuck.recorder.busyLimit = .seconds(600)
    stuck.text += "\nFour boats"
    sqlite3_exec(other, "BEGIN IMMEDIATE", nil, nil, nil)
    for _ in 0..<4 { await stuck.recorder.capture() }
    check(stuck.recorder.problem == nil && stuck.saved.count == 102, "after a success it counts from the beginning")
    sqlite3_exec(other, "COMMIT", nil, nil, nil)
    sqlite3_close(other)

    /// Minutes that the Mac was awake. The Mac's own clock is not asked, so changing it changes nothing.
    func isLong(_ minutes: [Double]) -> Bool {
        var failing = Failing()
        let start = SuspendingClock.now
        for minute in minutes { failing.failed(limit: .seconds(600), now: start + .seconds(minute * 60)) }
        return failing.isLong
    }
    check(isLong([0, 3, 6, 9, 10]) && !isLong([0, 3, 6, 9, 9.9]) && !isLong([0, 3, 6, 10]), "5 tries in 10 minutes")
    check(isLong([0, 60]) && !isLong([0, 59.9]) && !isLong([0]), "or 2 in an hour")
    check(!isLong([0, 0.5]) && isLong([0, 3, 6, 6.5, 10]), "a night of sleep in between takes no time on this clock")

    // Making room in the background, while the recorder goes on.
    let mac = FakeMac()
    for number in 0..<200 { try mac.store.save(example("note \(number)"), image: Data(count: 20_000)) }
    let size = try mac.store.bytesUsed()
    check(
        try mac.store.makeRoom(bytes: size) == false && mac.store.savedPictures().count == 200,
        "nothing goes while there is room")
    check(
        try mac.store.makeRoom(bytes: size - 1_000_000) && mac.store.savedPictures().count == 150,
        "at most 50 pictures in one step")
    mac.recorder.storageLimit = size - 3_500_000
    mac.recorder.keepUnderLimit()
    mac.recorder.keepUnderLimit()  // one at a time
    while try mac.store.savedPictures().count == 200 { try await Task.sleep(for: .milliseconds(1)) }
    check(try mac.store.bytesUsed() > size - 3_500_000, "it is not done yet")
    try mac.store.save(example("saved meanwhile"), image: Data(count: 20_000))
    for _ in 0..<200 where try mac.store.bytesUsed() > size - 3_500_000 { try await Task.sleep(for: .milliseconds(10)) }
    let left = try mac.store.savedPictures()
    check(
        try mac.store.bytesUsed() <= size - 3_500_000 && left.contains(201) && left.min() == Int64(202 - left.count)
            && mac.store.search("note").count == 200, "the oldest pictures went, and saving went on: \(left.count)")
}

func testKeychain() throws {
    let keychain = KeychainKey(service: "local.startup1.recorder.tests-\(UUID().uuidString)")
    defer { try? keychain.delete() }
    let file = folder.appending(path: "keychain.db")
    var store = try Store.open(file: file, keychain: keychain)
    try store.save(example("first"), image: nil)
    store.close()
    store = try Store.open(file: file, keychain: keychain)
    check(try store.search("first").count == 1, "the key is found again after a restart")
    store.close()

    let oldCopy = folder.appending(path: "stolen.db")
    try FileManager.default.copyItem(at: file, to: oldCopy)
    try Store.deleteEverything(file: file, deleteKey: keychain.delete)
    check(!FileManager.default.fileExists(atPath: file.path), "delete all removes the file")
    check((try? Store.open(file: oldCopy, keychain: keychain)) == nil, "data without its key is refused")
    check(try keychain.load() == nil, "and no new key is made for it")
    check(try Store.open(file: file, keychain: keychain).search("").isEmpty, "a fresh start works")

    func message(_ file: URL, keyFails: Bool) -> String {
        do {
            try Store.deleteEverything(file: file) { if keyFails { throw StoreError("No.") } }
            return ""
        } catch { return error.localizedDescription }
    }
    check(
        message(file, keyFails: true).contains("but not their key")
            && !FileManager.default.fileExists(atPath: file.path),
        "if the key stays, the file still goes, and it says so")
    let locked = folder.appending(path: "locked")
    let stuck = locked.appending(path: "stuck.db")
    try FileManager.default.createDirectory(at: locked, withIntermediateDirectories: true)
    try Data("x".utf8).write(to: stuck)
    try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: locked.path)
    defer { try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: locked.path) }
    check(message(stuck, keyFails: false).contains("The file is still there"), "a file that stays is named")
    check(message(stuck, keyFails: true).contains("still on this Mac"), "if nothing was deleted, it says so")
}

/// What each look at a chat leaves behind: nothing lost, doubled, misdated or given to the wrong person.
func testSavedOnce() throws {
    func saved(_ looks: [Capture]) throws -> [ChatMessage] {
        let store = newStore()
        for look in looks { try store.save(look, image: nil) }
        while try store.organise() {}
        return try store.everyMessage(hiding: []).map(\.message).sorted { ($0.date, $0.id) < ($1.date, $1.id) }
    }

    func web(_ lines: [String], _ minute: Double, group: Bool = false) -> Capture {
        whatsAppWeb(group ? "Group" : "Contact", group ? "Kite club" : "Sam Lee", lines, minute: minute)
    }

    func times(_ all: [ChatMessage]) -> [String] {
        all.map { "\($0.text) \($0.sent.map { String(writeTime($0).prefix(16)) } ?? "?")" }
    }

    // Short words, with the day scrolled out of view.
    var all = try saved([
        web(["Sam Lee:", "ok", "13:01", "ok", "13:20", "ok", "13:20"], 0),
        web(["Sam Lee:", "ok", "13:20", "ok", "13:20"], 1), web(["Sam Lee:", "ok", "13:01"], 2),
    ])
    check(all.map(\.time) == ["13:01", "13:20", "13:20"], "each short message once: \(all.map(\.time))")
    // The day is known from a message that was seen with it.
    all = try saved([
        web(["Today", "Sam Lee:", "shall we fly kites", "13:01", "You:", "yes", "13:02 Read"], 0),
        web(
            ["Sam Lee:", "shall we fly kites", "13:01", "You:", "yes", "13:02 Read", "Sam Lee:", "at five", "13:40"], 60
        ),
    ])
    check(
        times(all) == ["shall we fly kites 2026-03-02T13:01", "yes 2026-03-02T13:02", "at five 2026-03-02T13:40"],
        "its day comes from the ones around it: \(times(all))")
    all = try saved([
        web(["Today", "Sam Lee:", "ok", "13:01"], 0),
        web(["Sam Lee:", "ok", "13:01", "at five", "13:40"], 60 * 24 * 3),
    ])
    check(times(all).contains("at five ?"), "one short word proves no day: \(times(all))")
    all = try saved([
        web(["Today", "Sam Lee:", "shall we fly kites", "13:01"], 0),
        web(["Sam Lee:", "shall we fly kites", "13:01", "Yesterday", "Sam Lee:", "at five", "13:40"], 60 * 24 * 3),
    ])
    check(times(all).contains("at five 2026-03-04T13:40"), "and not over the start of another day: \(times(all))")
    all = try saved([
        web(["Today", "Sam Lee:", "shall we fly kites", "13:01"], 0),
        web(["Sam Lee:", "shall we fly kites", "13:01", "at five", "09:10"], 60),
    ])
    check(times(all).contains("at five ?"), "nor if the clock goes back: \(times(all))")
    all = try saved([
        web(["Today", "Sam Lee:", "shall we fly kites", "13:01"], 0),
        web(["Sam Lee:", "shall we fly kites", "13:01", "Yesterday", "at five", "13:40"], 60 * 24 * 3),
    ])
    check(times(all).contains("Yesterday\nat five ?"), "also if that is maybe part of the message: \(times(all))")
    // The same words at the same minute of another day prove nothing alone, and a day that is seen takes the place of a
    // guess.
    let kites = ["Sam Lee:", "shall we fly kites", "13:01"]
    all = try saved([web(["Today"] + kites, 0), web(kites + ["at five", "13:40"], 60 * 24 * 3)])
    check(times(all).contains("at five ?"), "one message proves no day: \(times(all))")
    let both = kites + ["ok", "13:02"]
    all = try saved([web(["Today"] + both, 0), web(both + ["at five", "13:40"], 60 * 24 * 3)])
    check(
        all.last { $0.text == "at five" }!.isDayGuessed == true && times(all).contains("at five 2026-03-02T13:40"),
        "two do, as a guess: \(times(all))")
    all = try saved([
        web(["Today"] + both, 0), web(both + ["at five", "13:40"], 60 * 24 * 3),
        web(["Today"] + both + ["at five", "13:40"], 60 * 24 * 3 + 1),
    ])
    check(
        times(all).contains("at five 2026-03-05T13:40") && all.count == 5 && all.allSatisfy { $0.isDayGuessed == nil },
        "and the day that is seen counts: \(times(all))")
    // A message that was already there can't have been sent later.
    all = try saved([web(["Sam Lee:", "yes", "13:01"], 0), web(["Today", "Sam Lee:", "yes", "13:01"], 60 * 24 * 5)])
    check(
        all.count == 2 && times(all).contains("yes 2026-03-07T13:01"),
        "the same words and clock on a later day: \(times(all))")
    all = try saved([web(["Sam Lee:", "yes", "13:01"], 0), web(["Today", "Sam Lee:", "yes", "13:01"], 1)])
    check(times(all) == ["yes 2026-03-02T13:01"], "but the same one gets its day: \(times(all))")
    // Two answers to different messages.
    func answer(_ quote: String, _ time: String) -> [String] { ["Quoted message", "You", quote, "yes", time] }
    all = try saved([
        web(["Sam Lee:"] + answer("kites?", "13:01") + answer("boats?", "13:01"), 0),
        web(["Today", "Sam Lee:"] + answer("boats?", "13:01"), 1),
    ])
    check(
        all.count == 2 && Set(all.compactMap(\.reply?.text)) == ["kites?", "boats?"],
        "each yes stays with its question: \(all.map(\.reply))")
    // A line of the page between two messages, and a date that can only be read one way.
    all = try saved([web(["Today", "Sam Lee:", "hey", "13:01", "2 unread messages", "are you there", "13:02"], 0)])
    check(all.map(\.text) == ["hey", "are you there"], "\(all.map(\.text))")
    all = try saved([
        web(["12/3/2026", "Sam Lee:", "hey", "13:01", "3/4/2026", "Sam Lee:", "ok", "13:02"], 60 * 24 * 40)
    ])
    check(
        times(all) == ["hey 2026-03-12T13:01", "ok 2026-04-03T13:02"],
        "a date in the future is read the other way: \(times(all))")
    // The name on top has changed, and below it are still the messages of the chat before.
    check(
        try saved([web(["Ana:", "secret plan", "13:01", "You:", "ok", "13:02 Read"], 0)]).allSatisfy {
            !$0.text.contains("secret plan")
        }, "not Sam's words in WhatsApp")

    check(
        try saved([web(["Today", "Ana:", "secret plan", "13:01", "bye", "13:02", "You:", "ok", "13:03 Read"], 0)])
            .isEmpty, "nor below a day, and nothing else of that chat")
    check(
        try saved([web(["You:", "ok", "13:01 Read", "2 unread messages", "Ana:", "secret plan", "13:02"], 0)]).isEmpty,
        "nor below your own")
    all = try saved([
        web(["shopping list:", "milk", "13:01", "You:", "ok", "13:02 Read", "Sam Lee:", "thanks", "13:03"], 0)
    ])
    check(
        all.map(\.text) == ["shopping list:\nmilk", "ok", "thanks"], "a line that ends like a name: \(all.map(\.text))")

    let link = "sam.lee"
    all = try saved([instagram("Sam Lee", link, [("Sam Lee", ["my plan"]), ("me.99", ["ok"])])])
    check(all.map(\.isMine) == [false, true], "the name in place of the user name: \(all.map(\.text))")
    all = try saved([instagram("Sam Lee", link, [("ana.b", ["my plan"]), ("me.99", ["ok"])])])
    check(all.isEmpty, "not yours on Instagram: \(all.map(\.text))")
    all = try saved([instagram("Sam Lee", link, [("ana.b", ["my plan"])])])
    check(all.isEmpty, "also without your own: \(all.map(\.text))")
    all = try saved([
        instagram(
            "Sam Lee", link,
            [
                ("sam.lee", ["Sat 10:00 AM", "ok"]), ("me.99", ["12/25/2025, 9:16 PM", "merry"]), ("sam.lee", ["ok"]),
                ("sam.lee", ["ok"]),
            ])
    ])
    check(
        times(all).sorted() == [
            "merry 2025-12-25T21:16", "ok 2025-12-25T21:16", "ok 2025-12-25T21:16", "ok 2026-02-28T10:00",
        ], "dates in numbers, and the same words twice: \(times(all))")
}

func testNumbers() throws {
    let store = newStore("numbers")
    let spelled = "+ 6 6,8 1,2 3 4,5 6 7 8"
    let number = "+66 81 234 5678"
    try store.save(
        whatsApp(
            number,
            [
                "message, green lanterns, 13:00, Received from \(spelled)",
                "Your message, yes, 13:01, Sent to \(spelled), Read",
            ]), image: nil)
    try store.save(whatsApp("Pim", ["message, hello, 13:02, Received from Pim"], minute: 1), image: nil)
    while try store.organise() {}
    var accounts = try store.people().accounts
    check(accounts.map(\.name) == [number, "Pim"] && !accounts[0].isGroup, "one contact, and not a group: \(accounts)")
    check(try store.messages(accounts: [1]).map(\.isMine) == [true, false], "with both sides")

    func old(_ id: Int64, _ name: String, _ minute: Double, isGroup: Bool = false) -> Account {
        let date = readTime("2026-03-02T14:00")! + minute * 60
        return Account(
            id: id, service: "WhatsApp", key: name, name: name, isGroup: isGroup, apps: ["net.whatsapp.WhatsApp"],
            first: date, last: date)
    }
    accounts = [
        old(1, "Kite club", 0, isGroup: true), old(2, number, 1, isGroup: true), old(3, spelled, 2), old(4, "Pim", 3),
        old(5, "Lysa", 4),
    ]
    accounts.keepApart(3, 4)
    accounts.addName("Bear", to: [3])
    accounts.combine(3, 5)
    check(accounts.mergeNumbers() == [3: 2] && accounts.map(\.id) == [1, 2, 4, 5], "merged: \(accounts)")
    check(
        accounts[1].name == number && accounts[1].key == "+66812345678" && !accounts[1].isGroup && accounts[0].isGroup,
        "only the number stops being a group")
    check(
        accounts[1].person == accounts[3].person && accounts[1].otherNames == ["Bear"] && accounts[1].separate == [4]
            && accounts[1].last == accounts[1].first + 60, "links, nicknames and your no are kept")
    check(accounts.mergeNumbers().isEmpty, "once")

    // Before version 6 a reply by Lysa made her chat a group, and gave a second contact "Lysa." that you may have
    // combined.
    accounts = [old(1, "Ana", 0), old(2, "Lysa", 1), old(3, "Lysa.", 2), old(4, "Sam Jr.", 3)]
    accounts.combine(1, 2)
    accounts.separate(2)
    accounts.combine(1, 3)
    check(
        accounts.mergeNumbers() == [3: 2] && accounts.map(\.id) == [1, 2, 4] && accounts[0].person == accounts[1].person
            && accounts.allSatisfy { $0.separate.isEmpty }, "one Lysa, still combined: \(accounts)")
}

/// Everything that is saved about a blocked app, or a window that may have been private: hidden everywhere, and deleted
/// when asked.
func testHidden() throws {
    let store = newStore("hidden")
    let start = readTime("2026-03-02T09:00")!
    let chrome = "com.google.Chrome"
    func add(_ minutes: Double, _ id: String, _ title: String, url: String? = nil) throws {
        try store.save(
            Capture(
                date: start + minutes * 60, app: id, bundleID: id, title: title, url: url, text: "lanterns",
                fromPicture: false), image: Data("picture".utf8))
    }
    try add(0, "test.notes", "Plan")
    try add(1, "test.bank", "Balance")
    try add(2, chrome, "News - Google Chrome", url: "https://news.example.com/")
    try add(3, chrome, "Hidden - Google Chrome (Navigation privée)", url: "https://private.example.com/")
    try add(4, "com.apple.Safari", "Hidden too", url: "https://safari.example.com/")
    try store.save(whatsApp("Sam Lee", ["message, hello, 13:00, Received from Sam Lee"]), image: nil)
    try store.save(instagram("Sam", "sam.lee", [("sam.lee", ["blue boats"])], minute: 1), image: nil)
    func visit(_ app: String, _ place: String) -> Visit {
        Visit(app: app, place: place, placeName: place, kind: .page, start: start, end: start + 60, seconds: 60)
    }

    var day = ScreenDay(day: "2026-03-02")
    day.apps = [
        "test.bank": .init(name: "Bank", seconds: 60, items: ["Balance": 60]),
        "test.notes": .init(name: "Notes", seconds: 60, items: ["Plan": 60]),
        "com.apple.Safari": .init(name: "Safari", seconds: 60, sites: ["safari.example.com": .init(seconds: 60)]),
    ]
    try store.save(day, visits: [visit("test.bank", "app test.bank"), visit(chrome, "news.example.com")])
    while try store.organise() {}

    let blocked: Set<String> = ["test.bank", "net.whatsapp.WhatsApp"]
    func shown() throws -> [String] { try store.search("", hiding: blocked).map(\.capture.title) }
    let all = try store.search("").count
    check(
        try shown() == ["Instagram • Messages - Google Chrome", "News - Google Chrome", "Plan"],
        "search: \(try shown())")
    check(
        try store.moments(from: start, to: start + 86_400, hiding: blocked).map(\.title) == shown().reversed(),
        "timeline")
    var memory = try store.people()
    memory.hide(blocked)
    check(memory.people.map(\.name) == ["Sam"], "people")
    check(
        try store.messages(accounts: [1], hiding: blocked).isEmpty && store.messages(accounts: [1]).count == 1,
        "messages")
    let rows = timeRows(day, blocked: blocked)
    check(
        Set(rows.map(\.name)) == ["Blocked apps", "Notes", "Safari"]
            && rows.first { $0.name == "Safari" }!.children?.map(\.name) == ["Other"], "screen time: \(rows)")

    let count = try store.hiddenItems(blocked: blocked)
    check(
        try count == 4 + 1 + 1 + 1 + 1 && store.search("").count == all,
        "4 moments, a message, a contact, a visit and a day: \(count)")
    try store.hiddenItems(blocked: blocked, delete: true)
    check(try store.hiddenItems(blocked: blocked) == 0 && store.search("").map(\.capture.title) == shown(), "deleted")
    check(
        try shown().count == 3 && store.people().accounts.map(\.name) == ["Sam"]
            && store.messages(accounts: [2]).count == 1, "nothing else is")
    check(try store.image(id: 2) == nil && store.image(id: 1) != nil, "with their pictures")
    check(
        Set(try store.places().map(\.key)) == ["app test.notes", "news.example.com", "instagram.com"],
        "and their names: \(try store.places().map(\.key))")
    let saved = String(decoding: try JSONEncoder().encode(store.screenDays()), as: UTF8.self)
    check(
        !saved.contains("test.bank") && !saved.contains("Balance") && !saved.contains("safari.example")
            && saved.contains("Plan"), "screen time too: \(saved)")
}

/// The storage limit counts everything, and the oldest goes first.
func testLimit() throws {
    let store = newStore("limit")
    let start = readTime("2026-03-02T14:00")!
    for number in 0..<30 {
        try store.save(
            whatsApp(
                "Sam Lee",
                ["message, \(number) " + String(repeating: "lantern ", count: 500) + ", 14:05, Received from Sam Lee"],
                minute: Double(number)),
            image: Data(repeating: 1, count: 5000))
        let time = start + Double(number) * 60
        try store.save(
            ScreenDay(day: number < 15 ? "2026-03-01" : "2026-03-02"),
            visits: [
                Visit(
                    app: "test", place: "app test", placeName: "Test", kind: .window, title: "\(number)", start: time,
                    end: time)
            ])
    }
    while try store.organise() {}
    let before = try store.bytesUsed()
    try store.keepUnder(bytes: before)
    check(try store.image(id: 1) != nil, "nothing goes while there is room")
    try store.keepUnder(bytes: before - 200_000)
    let left = try store.search("").count
    let messages = try store.messages(accounts: [1])
    let visits = try store.visits(from: start - 60, to: start + 86_400)
    check(try store.bytesUsed() <= before - 200_000 && store.image(id: 30) == nil, "it fits, and pictures went first")
    check(
        (1..<30).contains(left) && abs(messages.count - left) <= 1 && abs(visits.count - left) <= 1,
        "all kinds go together: \(left), \(messages.count), \(visits.count)")
    check(
        messages.contains { $0.text.hasPrefix("29 ") } && !messages.contains { $0.text.hasPrefix("0 ") },
        "the oldest first")
    try store.keepUnder(bytes: 0)
    check(
        try store.search("").isEmpty && store.messages(accounts: [1]).isEmpty
            && store.screenDays().map(\.day) == ["2026-03-02"]
            && store.people().accounts.count == 1, "it stops at the end, and keeps today and the contacts")
}

/// The blocked list is encrypted, and moves over from the app's preferences once.
func testSettings() throws {
    let name = "recorder-test-\(getpid())"
    let old = UserDefaults(suiteName: name)!
    defer { old.removePersistentDomain(forName: name) }
    old.set(["test.bank"], forKey: "blockedApps")
    old.set(10, forKey: "limitGB")
    let key = SymmetricKey(size: .bits256)
    let store = newStore("settings", key: key)
    var found = try store.settings(old: old)
    check(
        found.settings == AppSettings(blocked: ["test.bank"], limitGB: 10, savesChats: false) && found.wasMissing
            && old.object(forKey: "blockedApps") == nil, "moved: \(found)")
    old.set([String](), forKey: "blockedApps")
    found = try store.settings(old: old)
    check(
        found.settings.blocked == ["test.bank"] && !found.wasMissing, "changing the preferences does nothing any more")
    try store.save(AppSettings(blocked: ["test.bank", "test.diary"], limitGB: 1))
    check(
        try Store(file: store.file, key: key).settings(old: old).settings
            == AppSettings(blocked: ["test.bank", "test.diary"], limitGB: 1), "kept")
    check(try Data(contentsOf: store.file).range(of: Data("test.diary".utf8)) == nil, "not readable in the file")
    old.removeObject(forKey: "blockedApps")
    var other: OpaquePointer?
    sqlite3_open(store.file.path, &other)
    sqlite3_exec(other, "UPDATE settings SET data = x'00'", nil, nil, nil)
    sqlite3_close(other)
    found = try store.settings(old: old)
    check(
        found.wasMissing && found.settings.blocked == Set(blockedAtFirst) && found.settings.needsCheck == true,
        "a change from outside is noticed, and it starts again")
    check(found.settings.savesChats == false, "damaged settings do not turn chats on")
    check(try store.settings(old: old).settings.needsCheck == true, "and after a restart they still have to be checked")
    let gone = newStore("settings-gone")
    check(try gone.settings(old: old).settings.needsCheck == nil, "a new user has nothing to check")
    let used = newStore("settings-used")
    try used.save(example("text"), image: nil)
    check(
        try used.settings(old: old).settings.needsCheck == true,
        "settings that are gone while there is data have to be checked")
    try store.save(AppSettings(blocked: [], limitGB: 5))
    check(
        try store.settings(old: old).settings.savesChats == nil,
        "settings from before the choice stay as they were, with chats saved")
}

/// Apps that you blocked could be missing after damage, so nothing is recorded or shared until somebody looked.
@MainActor
func testSettingsNeedCheck() async {
    let mac = FakeMac()
    let ai = AIAccess(recorder: mac.recorder, file: URL.temporaryDirectory.appending(path: "check-\(getpid()).sock"))
    mac.recorder.needsCheck = true
    mac.recorder.start()
    await mac.recorder.capture()
    ai.turnOn()
    check(
        !mac.recorder.isRecording && mac.saved.isEmpty && mac.recorder.problem == Recorder.checkFirst,
        "damaged settings: nothing is recorded")
    check(!ai.isOn && ai.problem == Recorder.checkFirst, "and nothing is shared")
    mac.recorder.needsCheck = false
    mac.recorder.start()
    await mac.recorder.capture()
    check(mac.saved.count == 1, "after the check it records")
}
