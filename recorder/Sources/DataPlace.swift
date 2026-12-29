// DataPlace.swift: the folder that the database is in. At first Application Support, or one that you choose.
//
// Moving copies the closed database, compares the copy with the first one, and only then uses it. The old copy stays
// until you delete it.
// If a chosen disk is not connected, that is an error. A second, empty database is never started without a word.
// The key stays in the Keychain, and the socket for AI apps in Application Support.

import AppKit
import CryptoKit
import SwiftUI

/// One database file and the disk it is on. Another disk can have the same name.
struct DataFile: Codable, Equatable {
    var path: String, disk: String?
    init(_ file: URL) {
        path = file.path
        disk = try? file.deletingLastPathComponent().resourceValues(forKeys: [.volumeUUIDStringKey]).volumeUUIDString
    }

    var url: URL { URL(filePath: path) }

    /// It is there with something in it, on the disk where it was.
    var isThere: Bool { !DataPlace.isEmptyFile(url) && (disk == nil || disk == DataFile(url).disk) }
}

/// Two copies of Mycelium at once would both save into the same data, whatever they are called. The first one holds a
/// lock on a file in its folder until it ends. macOS takes the lock away then, also after a crash, so the file that
/// stays there means nothing.
/// After an update or a new permission the old one may still be ending, so this waits a little. If the file can't be
/// made, it does not stop anybody.
func isOnlyOne(in folder: URL, waits seconds: Double = 5) -> Bool {
    try? FileManager.default.createDirectory(
        at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])

    /// Not handed on to Qwen's program, which may end later
    let file = open(folder.appending(path: "open.lock").path, O_RDWR | O_CREAT | O_CLOEXEC, 0o600)
    guard file >= 0 else { return true }
    let end = Date().addingTimeInterval(seconds)
    while flock(file, LOCK_EX | LOCK_NB) != 0 {
        guard errno == EWOULDBLOCK || errno == EINTR else { break }  // a disk that knows no locks
        guard Date() < end else {
            close(file)
            return false
        }
        usleep(100_000)
    }
    return true  // stays open as long as the app
}

struct DataPlace {
    /// Where it is at first. The note about another place is here as well, so it goes and comes with this folder, also
    /// in a backup.
    var home = URL.applicationSupportDirectory.appending(path: "Recorder")

    /// A second note: only that there is a place, to see when the first one is gone.
    var second = UserDefaults.standard

    /// `old` are the copies from before each move. `left` is what was used before you chose other data, which may be
    /// newer.
    private struct Note: Codable { var now: DataFile, old: [DataFile] = [], left: DataFile? }
    private var noteFile: URL { home.appending(path: "place.json") }

    /// Nil if you never chose one. If that can't be known it is an error, or the app would start an empty or old
    /// database at home.
    private func note() throws -> Note? {
        let isThere = FileManager.default.fileExists(atPath: noteFile.path)
        guard isThere || second.string(forKey: "dataPlace") != nil else { return nil }
        do { return try JSONDecoder().decode(Note.self, from: Data(contentsOf: noteFile)) } catch {
            throw StoreError(
                "Mycelium can't read its note about where your data is"
                    + (second.string(forKey: "dataPlace").map { ". It was in \($0)" } ?? "")
                    + ". Nothing is recorded, and nothing is lost. Choose the folder in Settings, Storage.")
        }
    }

    func file() throws -> URL { try note()?.now.url ?? home.appending(path: "captures.db") }
    func folder() throws -> URL { try file().deletingLastPathComponent() }
    func isHome() -> Bool { (try? folder().path == home.path) ?? false }

    /// A chosen place whose database is not there now.
    func isMissing() -> Bool { !isHome() && (try? note()?.now.isThere) != true }

    /// `isNew` only after all data was deleted, or if you chose to start empty.
    func fileToOpen(isNew: Bool = false) throws -> URL {
        let file = try file()
        guard isNew || !isMissing() else {
            let parts = file.pathComponents
            if parts.count > 3, parts[1] == "Volumes",
                !FileManager.default.fileExists(atPath: "/Volumes/" + parts[2]) || !Self.isEmptyFile(file)
            {  // not empty: another disk with that name
                throw StoreError(
                    "Your data is on the disk “\(parts[2])”, which is not connected. Nothing is recorded until you connect it. Nothing is lost."
                )
            }
            throw StoreError(
                "Your data is not in \(file.deletingLastPathComponent().path) any more. Nothing is recorded until it is back. If you moved it, choose its folder in Settings, Storage."
            )
        }
        return file
    }

    static func isEmptyFile(_ file: URL) -> Bool {
        ((try? FileManager.default.attributesOfItem(atPath: file.resolvingSymlinksInPath().path)[.size] as? Int) ?? 0)
            == 0
    }

    private func write(_ note: Note) throws {
        try FileManager.default.createDirectory(
            at: home, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try Self.write(JSONEncoder().encode(note), to: noteFile)
        second.set(note.now.url.deletingLastPathComponent().path, forKey: "dataPlace")  // after the note, or a crash between them would look like a lost note
    }

    /// After a move from `before`, which stays as an old copy.
    func moved(to file: URL, from before: URL) throws {
        let note = try self.note()
        try write(
            Note(
                now: DataFile(file), old: (note?.old ?? []).filter { $0.path != file.path } + [DataFile(before)],
                left: note?.left))
    }

    /// Other data that you chose, or an empty start.
    func use(_ file: URL) throws {
        let note = try? self.note()
        let before =
            note?.now
            ?? (Self.isEmptyFile(home.appending(path: "captures.db"))
                ? nil : DataFile(home.appending(path: "captures.db")))
        try write(
            Note(
                now: DataFile(file), old: (note?.old ?? []).filter { !Self.isSame($0.url, file, orUnknown: false) },
                left: before.flatMap { $0.path == file.path ? note?.left : $0 }))
    }

    /// As it was, after a move or choice that did not work.
    func saved() -> Data? { try? Data(contentsOf: noteFile) }
    func restore(_ saved: Data?) throws {
        if let saved {
            try Self.write(saved, to: noteFile)
            if let now = try? file() { second.set(now.deletingLastPathComponent().path, forKey: "dataPlace") }
        } else {
            try? FileManager.default.removeItem(at: noteFile)
            second.removeObject(forKey: "dataPlace")
        }
    }

    var left: DataFile? { (try? note())?.left }

    /// The copies from before a move that are still there. None while the data itself is not there, and never a file
    /// that is the data itself by another way.
    var old: [URL] {
        guard let note = try? note(), note.now.isThere else { return [] }
        return note.old.filter { $0.isThere && !Self.isSame($0.url, note.now.url) }.map(\.url)
    }

    func isOld(_ file: URL) -> Bool {
        ((try? note())?.old ?? []).contains { Self.isSame($0.url, file, orUnknown: false) }
    }

    func deleteOld() throws {
        for old in old {
            for path in [old.path, old.path + "-journal"] where FileManager.default.fileExists(atPath: path) {
                try FileManager.default.removeItem(atPath: path)
            }
        }
    }

    /// The same file, also if a link leads there. `orUnknown` is the answer if one is not there. Before deleting, that
    /// must be yes.
    static func isSame(_ one: URL, _ other: URL, orUnknown: Bool = true) -> Bool {
        var (a, b) = (stat(), stat())
        guard stat(one.path, &a) == 0, stat(other.path, &b) == 0 else { return orUnknown }
        return a.st_dev == b.st_dev && a.st_ino == b.st_ino
    }

    /// On the disk, not only on its way there. Also for a folder, which holds the names.
    static func force(_ url: URL) throws {
        let file = open(url.path, O_RDONLY)
        guard file >= 0 else { throw StoreError("Could not open \(url.lastPathComponent).") }
        defer { close(file) }
        guard fcntl(file, F_FULLFSYNC) != -1 || fsync(file) == 0 else {
            throw StoreError("The disk did not confirm the save.")
        }
    }

    /// After a power cut there is the old file or the new one, never half of one.
    static func write(_ data: Data, to file: URL) throws {
        let part = file.appendingPathExtension("part")
        try data.write(to: part)
        try force(part)
        guard rename(part.path, file.path) == 0 else { throw StoreError("Could not save \(file.lastPathComponent).") }
        try force(file.deletingLastPathComponent())
    }

    /// Why the database can't be in this folder, or nil. The folder itself may not be there yet.
    func refusal(_ folder: URL, bytes: Int64) -> String? {
        let files = FileManager.default
        var there = folder.standardizedFileURL
        var missing: [String] = []
        while !files.fileExists(atPath: there.path), there.path != "/" {
            missing.insert(there.lastPathComponent, at: 0)
            there.deleteLastPathComponent()
        }
        there.resolveSymlinksInPath()  // only what is there can be followed
        let folder = missing.reduce(there) { $0.appending(path: $1) }
        guard folder.path != (try? file().deletingLastPathComponent().resolvingSymlinksInPath().path) else {
            return "Your data is already there."
        }
        guard !files.fileExists(atPath: folder.appending(path: "captures.db").path) else {
            return
                "There is already a Mycelium database in that folder. Choose another place, or delete the old copy in it first."
        }
        let parts = folder.pathComponents.map { $0.lowercased() }
        let syncs = [
            "mobile documents", "cloudstorage", "my drive", "box", "box sync", "mega", "nextcloud", "syncthing",
        ]
        let starts = ["dropbox", "onedrive", "google drive", "icloud drive"]
        // Known limit: other sync apps are not known. Add their folder names when somebody uses one.
        if files.isUbiquitousItem(at: there)
            || parts.contains(where: { part in syncs.contains(part) || starts.contains { part.hasPrefix($0) } })
        {
            return
                "That folder syncs with an online service. That would copy your data off this Mac and can damage it. Choose a folder that doesn't sync."
        }
        if parts.contains(".trash") || parts.contains(".trashes") { return "That folder is in the Trash." }
        guard
            let disk = try? there.resourceValues(forKeys: [
                .volumeIsLocalKey, .volumeIsReadOnlyKey, .volumeAvailableCapacityKey,
            ])
        else { return "Mycelium can't look at that disk." }
        if disk.volumeIsLocal == false {
            return
                "That is on another computer. A database can get damaged there. Choose a disk that is connected to this Mac."
        }
        if disk.volumeIsReadOnly == true { return "Nothing can be saved on that disk. It is read-only." }
        var about = statfs()
        let kind =
            statfs(there.path, &about) == 0
            ? withUnsafeBytes(of: about.f_fstypename) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) } : ""
        // Others, such as exFAT, can lose files when they are unplugged during a save.
        if !["apfs", "hfs"].contains(kind) {
            return
                "Mycelium needs a disk in Apple's format, because others can lose data when they are unplugged. Disk Utility can format it as APFS, which deletes what is on it."
        }
        if let free = disk.volumeAvailableCapacity, Int64(free) < bytes + 1_000_000_000 {
            return
                "There is not enough space. \((bytes + 1_000_000_000).formatted(.byteCount(style: .file))) are needed, and \(Int64(free).formatted(.byteCount(style: .file))) are free."
        }
        let trial = there.appending(path: ".mycelium-\(UUID().uuidString)")
        do {
            try Data([1]).write(to: trial)
            try files.removeItem(at: trial)
        } catch { return "Mycelium may not save in that folder." }
        return nil
    }

    /// Copies a closed database and compares both. What is at `new` is complete, or there is nothing.
    static func copy(_ old: URL, to new: URL) throws {
        let files = FileManager.default
        let part = new.appendingPathExtension("part")
        guard !files.fileExists(atPath: old.path + "-journal") else {
            throw StoreError("The last save is not finished. Try again.")
        }
        guard !files.fileExists(atPath: new.path) else {
            throw StoreError("There is already a Mycelium database in that folder.")
        }
        try files.createDirectory(
            at: new.deletingLastPathComponent(), withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700])
        try? files.removeItem(at: part)  // from a move that was cut off
        do {
            try files.copyItem(at: old, to: part)
            try force(part)
            guard try sum(old) == sum(part) else { throw StoreError("The copy was not the same.") }
            try files.moveItem(at: part, to: new)
            try force(new.deletingLastPathComponent())
        } catch {
            try? files.removeItem(at: part)
            throw error
        }
    }

    private static func sum(_ file: URL) throws -> SHA256.Digest {
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        _ = fcntl(handle.fileDescriptor, F_NOCACHE, 1)  // what is on the disk, not what is still in memory
        var sum = SHA256()
        while try autoreleasepool(invoking: {
            guard let data = try handle.read(upToCount: 4 << 20), !data.isEmpty else { return false }
            sum.update(data: data)
            return true
        }) {}
        return sum.finalize()
    }
}

private extension ClaudeChoice {
    /// Only what both allow, and nothing if one of them is off.
    static func inBoth(_ a: ClaudeChoice?, _ b: ClaudeChoice?) -> ClaudeChoice? {
        guard let a, let b, a.maker == b.maker else { return nil }
        func both(_ part: KeyPath<ClaudeChoice, Bool?>) -> Bool? {
            a[keyPath: part] == true && b[keyPath: part] == true ? true : nil
        }

        var all = ClaudeChoice(
            sendsChats: a.sendsChats && b.sendsChats, sendsMail: a.sendsMail && b.sendsMail,
            sendsLists: both(\.sendsLists), sortsTopics: both(\.sortsTopics), makesTopics: both(\.makesTopics), ai: a.ai
        )
        if a.way == b.way { all.way = a.way }  // or one could cost more than you chose
        return all
    }
}

extension AppSettings {
    /// For other data that you chose: what was open before, and never less careful than the settings in that data. The
    /// larger limit, or the oldest of it would be deleted. A run over older items does not go on in other data.
    func joined(with other: AppSettings) -> AppSettings {
        var all = self
        all.blocked.formUnion(other.blocked)
        all.limitGB = max(limitGB, other.limitGB)
        all.savesChats = (savesChats ?? true) && (other.savesChats ?? true)
        all.needsCheck = needsCheck == true || other.needsCheck == true ? true : nil
        all.claude = ClaudeChoice.inBoth(claude, other.claude)
        all.others = ClaudeChoice.inBoth(others?.gpt, other.others?.gpt).map { OtherChoices(gpt: $0) }  // what an AI may see when it does not answer now is asked again
        all.older = nil
        all.sortsSince = [sortsSince, other.sortsSince].compactMap { $0 }.max()  // what is older waits for the button
        return all
    }
}

/// A database that you chose, before it is used.
struct FoundData { var file: URL, newest: Date?, isOld: Bool }

/// Where the data is, and the buttons to move it. In Settings and in the welcome.
struct StoragePlace: View {
    @ObservedObject var model: Model
    @ObservedObject var recorder: Recorder
    @State private var askingToDeleteOld = false
    @State private var askingToStartEmpty = false

    init(model: Model) { (self.model, recorder) = (model, model.recorder) }

    var body: some View {
        let folder = try? model.place.folder()
        let isHome = model.place.isHome()
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(isHome ? "In Mycelium's folder on this Mac" : folder?.path ?? "Not known").lineLimit(2)
                    .truncationMode(.middle).textSelection(.enabled)
                Spacer()
                if let free = folder.flatMap(Self.free) {
                    Text("\(free.formatted(.byteCount(style: .file))) free").foregroundStyle(Color.quiet)
                }
            }
            if model.isMoving {
                HStack {
                    ProgressView().controlSize(.small)
                    Text("Copying and checking your data. Recording goes on after that.")
                }
            } else if recorder.store == nil {
                HStack {
                    Button("Try Again") { model.reopen() }
                    find
                    Button("Start Empty…") { askingToStartEmpty = true }
                }
            } else {
                HStack {
                    Button("Choose Another Place…") {
                        if let parent = pick("Store Here", "Mycelium makes a folder “Mycelium Data” there.") {
                            Task { await model.move(to: parent.appending(path: "Mycelium Data")) }
                        }
                    }
                    if !isHome {
                        Button("Move Back to Mycelium's Folder") { Task { await model.move(to: model.place.home) } }
                    }
                }
            }
            if let problem = model.placeProblem { Warning(problem) }
            if !model.isMoving, recorder.store != nil {
                let old = model.place.old
                if !old.isEmpty {
                    Text(
                        "From before a move there is still a copy in \(old.map { $0.deletingLastPathComponent().path }.formatted())."
                    ).type(12).foregroundStyle(Color.quiet)
                    Button(old.count == 1 ? "Delete Old Copy…" : "Delete Old Copies…", role: .destructive) {
                        askingToDeleteOld = true
                    }
                }
                if let left = model.place.left {
                    Text(
                        "The data you used before is in \(left.url.deletingLastPathComponent().path). The two are not joined."
                    ).type(12).foregroundStyle(Color.quiet)
                    find
                }
            }
        }
        .confirmationDialog(
            "Use this data?",
            isPresented: Binding {
                model.found != nil
            } set: {
                if !$0 { model.found = nil }
            }, presenting: model.found
        ) { found in
            Button("Use This Data") { model.use(found) }
        } message: { found in
            Text(
                (found.newest.map { "Its newest moment is from \($0.formatted(date: .long, time: .shortened))." }
                    ?? "It has no saved moments.")
                    + (found.isOld
                        ? " This is the copy from before a move. What was recorded after that is not in it." : "")
                    + " New moments are saved in this data from now on, and it is not joined with what you used before. You may have to check your settings first."
            )
        }
        .confirmationDialog("Start with an empty Mycelium?", isPresented: $askingToStartEmpty) {
            Button("Start Empty") { model.startEmpty() }
        } message: {
            Text(
                "Only if your data can't come back, for example because its disk is broken. Nothing is deleted. If you find it later, you can use it again, but the two are not joined."
            )
        }
        .confirmationDialog("Delete the old copy?", isPresented: $askingToDeleteOld) {
            Button("Delete Old Copy", role: .destructive) { model.deleteOldCopy() }
        } message: {
            Text("Your data in the new place stays. The old copy can't be brought back.")
        }
    }

    private var find: some View {
        Button("Find Your Data…") {
            if let folder = pick("Look Here", "Choose the folder that has the file captures.db.") {
                model.look(in: folder)
            }
        }
    }

    private static func free(_ folder: URL) -> Int64? {
        (try? folder.resourceValues(forKeys: [.volumeAvailableCapacityKey]).volumeAvailableCapacity).map(Int64.init)
    }

    private func pick(_ prompt: String, _ message: String) -> URL? {
        let panel = NSOpenPanel()
        (panel.canChooseFiles, panel.canChooseDirectories, panel.canCreateDirectories) = (false, true, true)
        (panel.prompt, panel.message) = (prompt, message)
        return panel.runModal() == .OK ? panel.url : nil
    }
}
