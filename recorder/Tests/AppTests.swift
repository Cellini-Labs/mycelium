// One app at a time, updates, and the data folder.

import CryptoKit
import Foundation
import SQLite3

// MARK: - One app at a time

/// Two open files hold the lock against each other like two apps do.
func testOnlyOne() throws {
    let box = folder.appending(path: "one")
    defer { try? FileManager.default.removeItem(at: box) }
    try FileManager.default.createDirectory(at: box, withIntermediateDirectories: true)
    let other = Process()
    let input = Pipe()
    let output = Pipe()  // the other app
    other.executableURL = URL(filePath: "/usr/bin/perl")
    other.arguments = [
        "-e", "use Fcntl ':flock'; open(F, '>', $ARGV[0]) or die; flock(F, LOCK_EX) or die; $| = 1; print 'x'; <STDIN>",
        box.appending(path: "open.lock").path,
    ]
    (other.standardInput, other.standardOutput) = (input, output)
    try other.run()
    _ = try output.fileHandleForReading.read(upToCount: 1)
    check(!isOnlyOne(in: box, waits: 0.2), "a second one does not start")
    DispatchQueue.global().asyncAfter(deadline: .now() + 0.5) { kill(other.processIdentifier, SIGKILL) }
    check(isOnlyOne(in: box, waits: 5), "it waits for one that is ending, and a crash leaves no lock behind")
    check(!isOnlyOne(in: box, waits: 0), "and then holds the lock itself")
}

// MARK: - Updates

/// It comes back whole, a second update replaces it, and a failure leaves the one from before.
func testOldVersion() throws {
    let files = FileManager.default
    let box = folder.appending(path: "updates")
    let app = box.appending(path: "Made Up.app")
    let inside = app.appending(path: "Contents/words")
    let old = OldVersion(file: box.appending(path: "old.zip"))
    let back = box.appending(path: "back")
    defer { try? files.removeItem(at: box) }
    try files.createDirectory(at: inside.deletingLastPathComponent(), withIntermediateDirectories: true)
    check(!old.isThere, "nothing is kept at first")
    for words in ["one", "two"] {
        try words.write(to: inside, atomically: true, encoding: .utf8)
        try old.keep(app)
    }
    check(
        (try? old.keep(box.appending(path: "gone.app"))) == nil && old.isThere,
        "an app that is not there can't be kept, and the old one stays")
    check((try? old.keep(app, room: .max)) == nil && old.isThere, "a full disk keeps the copy from before")
    check(!files.fileExists(atPath: old.file.path + ".new"), "and no half copy is left")
    let ditto = try Process.run(URL(filePath: "/usr/bin/ditto"), arguments: ["-x", "-k", old.file.path, back.path])
    ditto.waitUntilExit()
    check(
        try String(contentsOf: back.appending(path: "Made Up.app/Contents/words"), encoding: .utf8) == "two",
        "the version before the update comes back")
    old.delete()
    check(!old.isThere, "and it goes when the new one works")
}

/// An older version never touches newer data, and a new format starts with a copy.
func testFormat() throws {
    let box = folder.appending(path: "format")
    let file = box.appending(path: "captures.db")
    let key = SymmetricKey(size: .bits256)
    let before = Store.copy(of: file, format: 1)
    defer { try? FileManager.default.removeItem(at: box) }
    try Store(file: file, key: key).close()
    try Store(file: file, key: key, creates: false).close()
    check(!FileManager.default.fileExists(atPath: before.path), "no copy while the format stays")
    try Store(file: file, key: key, creates: false, format: 2).close()
    check(FileManager.default.fileExists(atPath: before.path), "a copy before the format changes")
    check(
        (try? Store(file: file, key: key, creates: false)) == nil
            && (try? Store(file: file, key: key, onlyLooks: true)) == nil, "an older version does not open it")
    try Store(file: before, key: key, creates: false).close()
    try Store.deleteEverything(file: file) {}
    check(!FileManager.default.fileExists(atPath: before.path), "Delete All Data takes the copy too")
}

/// At a small limit only the oldest goes. If the file can't get smaller, nothing goes: otherwise it would delete until
/// nothing is left.
func testSmallLimit() throws {
    let box = folder.appending(path: "limit")
    let key = SymmetricKey(size: .bits256)
    defer { try? FileManager.default.removeItem(at: box) }
    let new = try Store(file: box.appending(path: "new.db"), key: key)
    for number in 0..<200 { try new.save(example("note \(number)"), image: Data(count: 20_000)) }
    let limit = try new.bytesUsed() * 95 / 100
    try new.keepUnder(bytes: limit)
    let left = try new.savedPictures()
    check(
        try new.bytesUsed() <= limit && left.count > 150 && left.contains(200) && new.search("note").count == 200,
        "a new database keeps the newest at the limit: \(left.count)")
    new.close()

    let file = box.appending(path: "stiff.db")
    var db: OpaquePointer?
    check(
        sqlite3_open(file.path, &db) == SQLITE_OK
            && sqlite3_exec(db, "PRAGMA user_version = 1", nil, nil, nil) == SQLITE_OK, "a file that can't shrink")
    sqlite3_close(db)
    let stiff = try Store(file: file, key: key)
    for number in 0..<20 { try stiff.save(example("note \(number)"), image: Data(count: 20_000)) }
    check(
        try (try? stiff.keepUnder(bytes: 100_000)) == nil && stiff.savedPictures().count == 20
            && stiff.search("note").count == 20, "nothing is deleted if that frees nothing")
    stiff.close()
}

func testDataPlace() throws {
    let files = FileManager.default
    let root = folder.appending(path: "place").resolvingSymlinksInPath()
    let key = SymmetricKey(size: .bits256)
    let name = "mycelium-tests-\(UUID().uuidString)"
    let second = UserDefaults(suiteName: name)!
    defer { second.removePersistentDomain(forName: name) }
    let place = DataPlace(home: root.appending(path: "home"), second: second)
    let away = root.appending(path: "Disk/Mycelium Data")
    func why(_ work: () throws -> Void) -> String {
        do {
            try work()
            return ""
        } catch { return error.localizedDescription }
    }
    check(
        try place.isHome() && !place.isMissing() && place.fileToOpen() == place.home.appending(path: "captures.db")
            && place.old.isEmpty, "at first it is at home, also without a database")
    let old = try place.file()
    let store = try Store(file: old, key: key)
    check(try store.isUnused(), "nothing in it")
    try store.save(AppSettings(blocked: ["test.bank"], limitGB: 5))
    check(try store.isUnused(), "settings are nothing that was recorded")
    let id = try store.save(example("seven lanterns"), image: Data([1, 2, 3]))!
    check(try !store.isUnused(), "a moment")
    check(place.refusal(place.home, bytes: 0)?.contains("already there") == true, "not to the same place")
    store.close()

    // Moving.
    check(place.refusal(away, bytes: 0) == nil, "a folder that is not made yet: \(place.refusal(away, bytes: 0) ?? "")")
    let new = away.appending(path: "captures.db")
    let before = place.saved()
    try files.createDirectory(at: away, withIntermediateDirectories: true)
    try Data("cut off".utf8).write(to: new.appendingPathExtension("part"))
    try DataPlace.copy(old, to: new)
    check(
        try Data(contentsOf: old) == Data(contentsOf: new) && !files.fileExists(atPath: new.path + ".part")
            && place.isHome(), "the same data, and the old one is used until it is chosen")
    check(why { try DataPlace.copy(old, to: new) }.contains("already"), "nothing is written over")
    try place.moved(to: new, from: old)
    try place.restore(before)
    check(try place.isHome() && place.fileToOpen() == old, "a move that did not work leaves no note")
    try place.moved(to: new, from: old)
    let again = DataPlace(home: place.home, second: second)  // the app was opened again
    check(
        try again.fileToOpen().path == new.path && !again.isHome() && again.old.map(\.path) == [old.path],
        "it is remembered")
    let moved = try Store(file: again.fileToOpen(), key: key, creates: false)
    check(try moved.search("lanterns").count == 1 && moved.image(id: id) == Data([1, 2, 3]), "all of it is there")
    moved.close()
    check(place.refusal(place.home, bytes: 0)?.contains("old copy") == true, "the old copy is not written over")

    // A second move keeps the first old copy in mind.
    let third = root.appending(path: "Third/captures.db")
    try DataPlace.copy(new, to: third)
    try place.moved(to: third, from: new)
    check(Set(place.old.map(\.path)) == [old.path, new.path], "both old copies: \(place.old)")
    // The data itself by a link is never an old copy.
    try files.createSymbolicLink(at: root.appending(path: "Same"), withDestinationURL: old.deletingLastPathComponent())
    try place.use(root.appending(path: "Same/captures.db"))
    check(
        place.old.map(\.path) == [new.path] && place.left?.path == third.path,
        "through a link, and what was used before is named")
    try place.deleteOld()
    check(
        files.fileExists(atPath: old.path) && !files.fileExists(atPath: new.path)
            && files.fileExists(atPath: third.path), "only the real old copy goes")
    try files.createDirectory(at: away, withIntermediateDirectories: true)
    try DataPlace.copy(old, to: new)
    try place.moved(to: new, from: root.appending(path: "Same/captures.db"))
    check(
        place.isOld(old) && !place.isOld(third) && !place.isOld(root.appending(path: "nothing.db")),
        "known when you choose it later")
    let look = try Store(file: old, key: key, onlyLooks: true)
    let bytes = try Data(contentsOf: old)
    check(
        try look.search("", limit: 1).count == 1 && (try? look.save(example("not here"), image: nil)) == nil,
        "only looked at")
    look.close()
    check(try Data(contentsOf: old) == bytes, "and not changed")

    // The disk is gone.
    try files.moveItem(at: root.appending(path: "Disk"), to: root.appending(path: "Unplugged"))
    check(
        place.isMissing() && why { _ = try place.fileToOpen() }.contains("not in")
            && !files.fileExists(atPath: away.path) && place.old.isEmpty,
        "it says so, starts nothing, and offers no old copy to delete")
    try place.deleteOld()
    check(files.fileExists(atPath: old.path), "and deletes none")
    check(try place.fileToOpen(isNew: true).path == new.path, "after all data was deleted it starts there again")
    try files.createDirectory(at: away, withIntermediateDirectories: true)
    try Data().write(to: new)
    check(place.isMissing(), "an empty file is no data")
    try files.removeItem(at: root.appending(path: "Disk"))
    try files.moveItem(at: root.appending(path: "Unplugged"), to: root.appending(path: "Disk"))
    check(!place.isMissing(), "connected again")

    // Another disk with the same name, no disk, and no note.
    let note = place.home.appending(path: "place.json")
    let good = try Data(contentsOf: note)
    var other = try JSONSerialization.jsonObject(with: good) as! [String: Any]
    var now = other["now"] as! [String: Any]
    check(now["disk"] is String, "the disk is noted")
    now["disk"] = "another"
    other["now"] = now
    try JSONSerialization.data(withJSONObject: other).write(to: note)
    check(place.isMissing(), "another disk")
    now["path"] = "/Volumes/No such disk 7/Mycelium Data/captures.db"
    other["now"] = now
    try JSONSerialization.data(withJSONObject: other).write(to: note)
    check(
        why { _ = try place.fileToOpen() }.contains("“No such disk 7”, which is not connected"), "the name of the disk")
    try Data("{".utf8).write(to: note)
    check(
        place.isMissing() && why { _ = try place.fileToOpen() }.contains("can't read its note"),
        "a damaged note is not taken for none")
    try files.removeItem(at: note)
    check(
        !place.isHome() && place.isMissing() && why { _ = try place.fileToOpen() }.contains(away.path),
        "a lost note too, and it says where it was")
    try good.write(to: note)

    // A copy that fails leaves nothing behind.
    let bad = root.appending(path: "bad/captures.db")
    try Data([1]).write(to: URL(filePath: new.path + "-journal"))
    check(
        why { try DataPlace.copy(new, to: bad) }.contains("not finished") && !files.fileExists(atPath: bad.path),
        "not with an open save")
    check(
        !why { try DataPlace.copy(root.appending(path: "none.db"), to: bad) }.isEmpty
            && !files.fileExists(atPath: bad.path) && !files.fileExists(atPath: bad.path + ".part"), "nothing to copy")

    // A key without its data never gets an empty database by itself.
    let keychain = KeychainKey(service: "local.startup1.recorder.tests-\(UUID().uuidString)")
    let kept = root.appending(path: "kept/captures.db")
    defer { try? keychain.delete() }
    try Store.open(file: kept, keychain: keychain).close()
    try files.removeItem(at: kept)
    check(
        why { _ = try Store.open(file: kept, keychain: keychain) }.contains("Your data is not in")
            && !files.fileExists(atPath: kept.path), "gone")
    try Data().write(to: kept)
    check(
        !why { _ = try Store.open(file: kept, keychain: keychain) }.isEmpty && DataPlace.isEmptyFile(kept),
        "a file of 0 bytes")
    try Store.open(file: kept, keychain: keychain, isNew: true).close()
    check(why { try Store.open(file: kept, keychain: keychain).close() }.isEmpty, "only when you say so")
    // Somebody else's file is not changed.
    let foreign = root.appending(path: "foreign.db")
    let theirs = Data(repeating: 65, count: 5000)
    try theirs.write(to: foreign)
    check(!why { _ = try Store(file: foreign, key: key, creates: false) }.isEmpty, "not a database")
    check(try Data(contentsOf: foreign) == theirs, "and it stays as it is")

    // Other data with its own settings.
    let topics = ClaudeChoice(sendsChats: true, sendsMail: true, sortsTopics: true)
    var mine = AppSettings(
        blocked: ["test.bank"], limitGB: 5, savesChats: true, claude: topics, recordFrom: .distantPast)
    var theirs2 = AppSettings(
        blocked: ["test.diary"], limitGB: 20, savesChats: false, needsCheck: true,
        claude: ClaudeChoice(sendsMail: true, sortsTopics: true))
    (mine.sortsSince, theirs2.sortsSince) = (Date(timeIntervalSince1970: 1), Date(timeIntervalSince1970: 2))
    let two = try [("one", mine), ("two", theirs2)].map { name, settings in
        let store = try Store(file: root.appending(path: name + ".db"), key: key)
        try store.save(settings)
        return try store.settings(old: second).settings
    }
    for all in [two[0].joined(with: two[1]), two[1].joined(with: two[0])] {
        check(
            all.blocked == ["test.bank", "test.diary"] && all.limitGB == 20 && all.savesChats == false
                && all.needsCheck == true && all.sortsSince == Date(timeIntervalSince1970: 2),
            "the more careful of both, and the larger limit: \(all)")
        check(
            all.claude == ClaudeChoice(sendsMail: true, sortsTopics: true) && all.older == nil,
            "Claude gets only what both allow")
    }

    var off = two[1]
    off.claude = nil
    check(two[0].joined(with: off).claude == nil && off.joined(with: two[0]).claude == nil, "Claude stays off")
    // The same for GPT. What was allowed to the AI that does not answer is asked again.
    var (free, strict) = (off, off)
    free.others = OtherChoices(gpt: ClaudeChoice(sendsChats: true, sendsMail: true, ai: .gpt), claudeKept: topics)
    strict.others = OtherChoices(gpt: ClaudeChoice(sendsMail: true, ai: .gpt))
    for all in [free.joined(with: strict), strict.joined(with: free)] {
        check(
            all.others == OtherChoices(gpt: ClaudeChoice(sendsMail: true, ai: .gpt)) && all.claude == nil,
            "GPT gets only what both allow")
    }
    check(
        free.joined(with: off).others == nil && off.joined(with: free).others == nil
            && free.joined(with: two[0]).others == nil, "GPT stays off")

    // Refused places.
    for name in [
        "Dropbox/a", "Dropbox (Work)", "OneDrive - Garden", "Library/CloudStorage/x", "Library/Mobile Documents/x",
        "Google Drive",
    ] {
        check(
            place.refusal(root.appending(path: name), bytes: 0)?.contains("syncs") == true,
            "a folder that syncs: \(name)")
    }
    check(place.refusal(root.appending(path: "Boxes"), bytes: 0) == nil, "only a name like one")
    try files.createSymbolicLink(
        at: root.appending(path: "link"),
        withDestinationURL: {
            try! files.createDirectory(at: $0, withIntermediateDirectories: true)
            return $0
        }(root.appending(path: "Dropbox/b")))
    check(
        place.refusal(root.appending(path: "link/Mycelium Data"), bytes: 0)?.contains("syncs") == true, "a link to one")
    check(place.refusal(root.appending(path: ".Trash/x"), bytes: 0)?.contains("Trash") == true, "the Trash")
    check(place.refusal(root.appending(path: "big"), bytes: 1 << 60)?.contains("space") == true, "too little space")
    let locked = root.appending(path: "locked")
    try files.createDirectory(at: locked, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o500])
    check(place.refusal(locked.appending(path: "x"), bytes: 0)?.contains("may not save") == true, "a locked folder")
}

@MainActor
func testUsage() async {
    check(
        ["85.3", "1,234.5", "9,104", "1,24 GB", "1.24 GB", "512 KB", "Zero KB", "-"].map(usageNumber) == [
            85.3, 1234.5, 9104, 1.24e9, 1.24e9, 512e3, nil, nil,
        ], "numbers")
    func cpu(_ rows: [(String, String)]) -> Usage { Usage(tab: "CPU", rows: rows.map { (name: $0.0, value: $0.1) }) }
    let calm = cpu([("Kite Helper (Renderer)", "12.0"), ("Kite", "3.5"), ("Boat", "9.0"), ("idle", "0.0")])
    let busy = cpu([("Boat", "180.2"), ("Kite", "3.5")])
    check(calm.text == "Used the most, CPU:\nKite: 15.5% in 2 processes\nBoat: 9.0%", "added up: \(calm.text)")
    check(
        Usage(tab: "Memory", rows: [("Boat", "5.12 GB"), ("Kite", "300.4 MB")]).text
            == "Used the most, Memory:\nBoat: 5.1 GB\nKite: 300 MB", "memory")
    var log = UsageLog()
    let now = Date()
    log.saved(calm, now: now)
    check(
        !log.isNew(calm, now: now + 599) && log.isNew(calm, now: now + 600) && log.isNew(busy, now: now + 5)
            && log.isNew(Usage(tab: "Memory", rows: []), now: now + 5), "when it is new")
    log.saved(busy, now: now + 5)
    check(
        !log.isNew(busy, now: now + 60) && !log.isNew(calm, now: now + 60) && log.isNew(calm, now: now + 600),
        "an app that gets heavy again and again is said once")

    let mac = FakeMac()
    (mac.front, mac.title) = (
        FrontApp(pid: 5, bundleID: "com.apple.ActivityMonitor", name: "Activity Monitor"), "Activity Monitor"
    )
    mac.words = ["kernel_task 3.1", "somebody 99.2"]
    func look(_ use: Usage) async {
        (mac.usage, mac.text) = (use, use.text)
        await mac.recorder.capture()
    }
    mac.recorder.start()
    await look(calm)
    await look(cpu([("Kite", "16.1"), ("Boat", "9.4")]))
    check(
        mac.saved.map(\.text) == [calm.text] && mac.picturesRead == 0,
        "another number is nothing new, and the table is not read from the picture: \(mac.saved.map(\.text))")
    await look(busy)
    check(
        mac.saved.count == 2 && mac.saved.contains { $0.text == busy.text },
        "a heavy app is saved at once and whole: \(mac.saved.map(\.text))")
}

func testTheme() {
    func light(_ hex: UInt32) -> Double {
        let parts = [16, 8, 0].map { shift -> Double in
            let c = Double(hex >> UInt32(shift) & 255) / 255
            return c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * parts[0] + 0.7152 * parts[1] + 0.0722 * parts[2]
    }

    func contrast(_ a: UInt32, _ b: UInt32) -> Double {
        (max(light(a), light(b)) + 0.05) / (min(light(a), light(b)) + 0.05)
    }

    func mixed(_ text: UInt32, _ part: Double, on back: UInt32) -> UInt32 {
        [16, 8, 0].reduce(0) {
            $0 | UInt32(
                (Double(text >> UInt32($1) & 255) * part + Double(back >> UInt32($1) & 255) * (1 - part)).rounded())
                << UInt32($1)
        }
    }
    for tint in Theme.Tint.allCases {
        let accent = Theme.accent(tint)
        for (name, one, other) in [
            ("light", accent.light, Theme.onAccent.light), ("dark", accent.dark, Theme.onAccent.dark),
        ] {
            check(contrast(one, other) >= 4.5, "text on \(tint.rawValue), \(name): \(contrast(one, other))")
        }
        for background in Theme.Background.allCases {
            for back in [Theme.page(background), Theme.raised(background)] {
                check(
                    contrast(accent.light, back.light) >= 4.5,
                    "\(tint.rawValue) on \(background.rawValue), light: \(contrast(accent.light, back.light))")
                check(
                    contrast(accent.dark, back.dark) >= 4.5,
                    "\(tint.rawValue) on \(background.rawValue), dark: \(contrast(accent.dark, back.dark))")
            }
        }
    }
    // Quiet text is the Mac's own text colour, 85% black or white, at 72%.
    for background in Theme.Background.allCases {
        for back in [Theme.page(background), Theme.raised(background)] {
            check(
                contrast(mixed(0, 0.85 * 0.72, on: back.light), back.light) >= 4.5,
                "quiet text on \(background.rawValue), light")
            check(
                contrast(mixed(0xFFFFFF, 0.85 * 0.72, on: back.dark), back.dark) >= 4.5,
                "quiet text on \(background.rawValue), dark")
        }
    }
    let mine = Theme(
        mode: .dark, background: .slate, tint: .teal, typeface: .serif, size: .huge, first: .ask,
        hidden: [.people, .settings])
    check(Theme(rawValue: mine.rawValue) == mine, "a theme is the same after saving: \(mine.rawValue)")
    check(
        Theme(rawValue: "") == Theme() && Theme(rawValue: "mode=Neon;;size;tint=Teal")?.tint == .teal,
        "anything unknown is the standard look")
    check(
        !mine.screens.contains(.people) && mine.screens.contains(.settings) && mine.screens.contains(.home),
        "Day and Settings can't be hidden: \(mine.screens)")
}
