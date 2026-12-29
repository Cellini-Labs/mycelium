// Model.swift: what the buttons do.

import AppKit
import SwiftUI
import UniformTypeIdentifiers

enum Screen: String, CaseIterable {
    case home, ask, people, places, time, settings
    var name: String {
        switch self {
        case .home: "Day"
        case .ask: "Ask"
        case .people: "People"
        case .places: "Websites and Apps"
        case .time: "Screen Time"
        case .settings: "Settings"
        }
    }

    var canHide: Bool { self != .home && self != .settings }
}

@MainActor
final class Model: ObservableObject {
    static let shared = Model()

    let recorder: Recorder
    let ai: AIAccess
    let screenTime: ScreenTime
    let organiser: Organiser
    let asker: Asker
    let sorter: Sorter
    let pictures: PictureQueue
    private let switches = TextSwitches()
    private let keychain = KeychainKey()

    /// The folder keeps the name the app had at first, so that everything saved before is still found.
    let place = DataPlace()
    @Published private(set) var isMoving = false
    @Published private(set) var placeProblem: String?
    @Published var found: FoundData?
    private var waitsForDisk = false
    private var hasLoaded = false  // or the settings here are only those that the app starts with

    /// Chosen while the data was not open. Kept outside of it, also if the app is quit.
    @Published private(set) var staysPaused = UserDefaults.standard.bool(forKey: "staysPaused") {
        didSet { UserDefaults.standard.set(staysPaused, forKey: "staysPaused") }
    }

    @Published var screen: Screen? =
        hasAccessibility() && hasScreenRecording()
        ? (UserDefaults.standard.string(forKey: "theme").flatMap(Theme.init)?.first ?? .home) : .settings

    /// An online AI that you chose in Ask, and that needs a key or your yes first. Settings opens its sheet.
    @Published var settingUp: OnlineAI?
    @Published private(set) var storeProblem: String?
    private(set) var isLocked = false  // the data is fine, but macOS did not give out its key
    @Published var deleteProblem: String?
    @Published private(set) var bytesUsed: Int64 = 0
    @Published private(set) var listNotice: String?
    @Published private(set) var isDeleting = false
    @Published var limitGB = 5 {
        didSet {
            saveSettings()
            recorder.storageLimit = Int64(limitGB) * 1_000_000_000
        }
    }

    @Published var savesChats = true {
        didSet {
            recorder.savesChats = savesChats
            UserDefaults.standard.set(!savesChats, forKey: "chatsOff")  // a version from before the choice drops it from the settings
            saveSettings()
        }
    }

    /// The step of the welcome, -1 for the film before it, which goes on after macOS reopened the app. Nil for everyone
    /// who already has data.
    @Published var welcome: Int? = UserDefaults.standard.object(forKey: "welcome") as? Int {
        didSet { UserDefaults.standard.set(welcome, forKey: "welcome") }
    }

    @Published var sorting = SortingSettings() {
        didSet {
            sorter.settings = sorting  // notes when it was turned on again
            saveSettings()
            Task { await sorter.run() }
        }
    }

    private init() {
        let eyes = realEyes(switches: switches)
        recorder = Recorder(eyes: eyes, store: nil, blocked: Set(blockedAtFirst), storageLimit: 5_000_000_000)
        ai = AIAccess(recorder: recorder)
        screenTime = ScreenTime(recorder: recorder, eyes: eyes)
        organiser = Organiser(recorder: recorder)
        asker = Asker(recorder: recorder, organiser: organiser)
        sorter = Sorter(recorder: recorder, small: SmallAI(), claude: asker.claude) { [asker] in asker.working != nil }
        pictures = PictureQueue(recorder: recorder) { [asker] in asker.working != nil }
        recorder.onSave = { [organiser, pictures] in
            Task { await organiser.run() }
            Task { await pictures.run() }
        }
        screenTime.onNewPage = { [screenTime] in
            Task {
                try? await Task.sleep(for: .seconds(3))
                await screenTime.tick()
            }
        }
        screenTime.onSettled = { [sorter] in Task { await sorter.run() } }
        for one in asker.online {
            one.changed = { [unowned self] in
                asker.forget()
                try sorter.choiceChanged()
                guard let store = recorder.store else { throw StoreError("The saved data is not open.") }
                try store.save(settings)
            }
            one.save = { [unowned self] in
                guard let store = recorder.store else { throw StoreError("The saved data is not open.") }
                try store.save(settings)
            }
        }
        sorter.saveSpent = { [unowned self] in
            guard let store = recorder.store else { throw StoreError("The saved data is not open.") }
            try store.save(settings)
        }
        openStore(isFirst: true)
        recorder.onChoice = { [unowned self] in saveSettings() }
        recorder.goOn()
    }

    /// `kept` are your settings for other data, or for an empty start. With `mustCheck` they may be old, so recording
    /// waits until you looked.
    private func openStore(
        isFirst: Bool = false, isNew: Bool = false, keeping kept: AppSettings? = nil, mustCheck: Bool = false
    ) {
        do {
            let store = try Store.open(file: place.fileToOpen(isNew: isNew), keychain: keychain, isNew: isNew)
            var (settings, wasMissing) = try store.settings(old: .standard)
            if let kept { settings = isNew ? kept : kept.joined(with: settings) }
            if mustCheck { settings.needsCheck = true }
            if staysPaused || mustCheck { settings.recordFrom = nil }
            if kept != nil || mustCheck || staysPaused { try store.save(settings) }
            (hasLoaded, staysPaused) = (true, false)
            settings.apply(recorder, sorter, asker.claude, asker.gpt)  // before the others, because each of them saves all settings
            recorder.store = store
            limitGB = settings.limitGB
            sorting = settings.sorting ?? SortingSettings()
            savesChats = settings.savesChats ?? !UserDefaults.standard.bool(forKey: "chatsOff")  // saved before there was a choice, when chats were always kept
            if isFirst, wasMissing, !recorder.needsCheck, try store.search("", limit: 1).isEmpty { welcome = -1 }
            sorter.load()
            (storeProblem, isLocked) = (nil, false)
            listNotice =
                try wasMissing && !recorder.needsCheck && !store.search("", limit: 1).isEmpty
                ? "This list moved to the encrypted database. Check it before you start recording."
                    + (savesChats ? "" : " Save chats is off now.") : nil
        } catch {
            recorder.store = nil
            (storeProblem, isLocked) = (error.localizedDescription, (error as? StoreError)?.isLocked == true)
            waitsForDisk = place.isMissing()
        }
        updateSize()
    }

    // MARK: Where the data is

    /// Saves what is only in memory, and lets go of the file. The settings still say whether to record, so `reopen`
    /// goes on with that.
    private func closeStore() {
        screenTime.save()
        recorder.pause()
        recorder.store?.close()
        recorder.store = nil
    }

    func reopen() {
        guard !isMoving, recorder.store == nil else { return }
        openStore()
        if recorder.store != nil {
            placeProblem = nil
            recorder.goOn()
        }
    }

    /// The disk was connected, or is gone. Asked every 30 seconds too, because macOS may not say it.
    func checkPlace() {
        guard !isMoving else { return }
        if recorder.store != nil, place.isMissing() {
            closeStore()
            openStore()  // to say what is wrong
        } else if recorder.store == nil, waitsForDisk, !place.isMissing() {
            reopen()
        }  // not after another problem, or macOS would ask for the key again and again
    }

    /// macOS ejects a disk only when nobody uses a file on it.
    private func willEject(_ disk: URL) {
        // While it copies, macOS says that the disk is in use.
        guard !isMoving, recorder.store != nil, let folder = try? place.folder(), folder.path.hasPrefix(disk.path + "/")
        else { return }
        closeStore()
        waitsForDisk = true
        storeProblem = "The disk with your data is being ejected. Nothing is recorded until you connect it again."
        // Another app can stop it from being ejected. Then the 30-second check goes on.
    }

    func move(to folder: URL) async {
        guard !isMoving, !isDeleting, let store = recorder.store else { return }
        placeProblem = place.refusal(folder, bytes: bytesUsed)
        guard placeProblem == nil else { return }
        let old = store.file
        let new = folder.appending(path: "captures.db")
        let before = place.saved()
        let isUnused = (try? store.isUnused()) ?? false
        var isCopied = false
        isMoving = true
        closeStore()
        do {
            try await Task.detached { try DataPlace.copy(old, to: new) }.value
            isCopied = true
            try place.moved(to: new, from: old)
            openStore()
            if recorder.store == nil { throw StoreError(storeProblem ?? "The copy did not open.") }
            if isUnused, place.old.count == 1 { try? place.deleteOld() }  // nothing was recorded yet
        } catch {
            let why = error.localizedDescription
            do {
                try place.restore(before)
                if isCopied, try place.file().path == old.path, !DataPlace.isSame(old, new) {
                    try? FileManager.default.removeItem(at: new)
                }
                placeProblem = "Your data was not moved. It is still where it was. \(why)"
            } catch {
                placeProblem =
                    "Your data is in \(old.deletingLastPathComponent().path), but Mycelium could not note that. Choose that folder with Find Your Data. \(why)"
            }
            openStore()
        }
        isMoving = false
        recorder.goOn()
    }

    /// Looks at data that you chose. Nothing is changed until `use`.
    func look(in folder: URL) {
        let file = folder.appending(path: "captures.db")
        guard !DataPlace.isEmptyFile(file) else {
            return placeProblem = "There is no file captures.db with data in that folder."
        }
        if let now = recorder.store?.file, DataPlace.isSame(now, file) {
            return placeProblem = "Mycelium uses that data already."
        }
        do {
            guard let key = try keychain.load() else { throw StoreError("The key for it is not on this Mac.") }
            // After a save that was cut off, SQLite has to undo it first, and it can't do that when it only looks.
            let isCutOff = FileManager.default.fileExists(atPath: file.path + "-journal")
            let store =
                try isCutOff
                ? Store(file: file, key: key, creates: false) : Store(file: file, key: key, onlyLooks: true)
            defer { store.close() }
            (found, placeProblem) = (
                FoundData(
                    file: file, newest: try store.search("", limit: 1).first?.capture.date, isOld: place.isOld(file)),
                nil
            )
        } catch { placeProblem = "That data can't be used. \(error.localizedDescription)" }
    }

    func use(_ data: FoundData) { switchData { try place.use(data.file) } }

    /// The data is gone for good. The key stays, so if it is found again it can be opened.
    func startEmpty() {
        let file = place.home.appending(path: "captures.db")
        guard DataPlace.isEmptyFile(file) else {
            return placeProblem =
                "There is still data in Mycelium's folder. Use Find Your Data for it: \(place.home.path)"
        }
        switchData(isNew: true) { try place.use(file) }
    }

    /// What is in memory is about the data from before.
    private func switchData(isNew: Bool = false, _ choose: () throws -> Void) {
        guard !isMoving else { return }
        let before = place.saved()
        let isOpen = recorder.store != nil
        var kept = hasLoaded ? settings : nil
        kept?.older = nil  // a paid run over older items was for the other data
        if isOpen { closeStore() }
        do { try choose() } catch {
            reopen()
            placeProblem = error.localizedDescription
            return
        }
        recorder.forget()
        screenTime.forget()
        organiser.forget()
        asker.forget()
        Pictures.forget()
        openStore(isNew: isNew, keeping: kept, mustCheck: kept == nil)
        if recorder.store == nil {
            placeProblem = "That data did not open. \(storeProblem ?? "")"
            try? place.restore(before)
            openStore()
        } else {
            placeProblem = nil
        }
        screenTime.load()
        ai.loadRequests()
        recorder.goOn()
        Task { await organiser.refresh() }
    }

    func deleteOldCopy() {
        do {
            try place.deleteOld()
            placeProblem = nil
        } catch { placeProblem = "The old copy was not deleted. \(error.localizedDescription)" }
        objectWillChange.send()
    }

    func updateSize() {
        let now = (try? recorder.store?.bytesUsed()) ?? 0
        if now != bytesUsed { bytesUsed = now }  // setting it, even to the same number, draws the whole window again
    }

    /// Listens for clicks, scrolls and app switches. There is no keyboard listener anywhere in this app.
    func watchForChanges() {
        NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseUp, .scrollWheel]) { event in
            let isClick = event.type == .leftMouseUp
            MainActor.assumeIsolated { Model.shared.recorder.touched(isClick: isClick) }
        }
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { _ in
            MainActor.assumeIsolated { Model.shared.recorder.appSwitched() }
        }
        let disks = NSWorkspace.shared.notificationCenter
        disks.addObserver(forName: NSWorkspace.willUnmountNotification, object: nil, queue: .main) { note in
            guard let disk = note.userInfo?[NSWorkspace.volumeURLUserInfoKey] as? URL else { return }
            MainActor.assumeIsolated { Model.shared.willEject(disk) }
        }
        for name in [NSWorkspace.didMountNotification, NSWorkspace.didUnmountNotification] {
            disks.addObserver(forName: name, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated { Model.shared.checkPlace() }
            }
        }
        Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { _ in
            Task { @MainActor in await Model.shared.screenTime.tick() }
        }.tolerance = 0.5  // lets macOS wake up once for several apps, which saves battery
        Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { _ in
            Task { @MainActor in await Model.shared.recorder.peek() }
        }.tolerance = 0.1
        // Pages, typing and video calls change without a click, so look every 30 seconds as well.
        Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { _ in
            MainActor.assumeIsolated {
                Model.shared.checkPlace()
                Model.shared.recorder.somethingHappened()
            }
            Task { @MainActor in await Model.shared.organiser.run() }
            Task { @MainActor in await Model.shared.sorter.run() }  // what had to wait
            Task { @MainActor in await Model.shared.pictures.run() }
        }.tolerance = 3
        Task { await organiser.run() }
        Task { await pictures.run() }
    }

    /// Without a time it stays paused, also after the app is opened again. Quitting changes nothing about that.
    func pause(for minutes: Double? = nil, isQuitting: Bool = false) {
        if let minutes {
            recorder.pause(for: minutes * 60)
        } else if isQuitting {
            recorder.pause()
        } else {
            stayPaused()
        }
        screenTime.save()
        switches.putBack()
    }

    func setBlocked(_ apps: Set<String>) {
        guard recorder.store != nil else { return }  // it could not be saved, and would be gone when the data opens
        recorder.setBlocked(apps)
        asker.forget()
        Pictures.forget()
        listNotice = nil
        saveSettings()
        do { try recorder.store?.forgetWaitingNames() } catch { storeProblem = error.localizedDescription }
        Task { await organiser.refresh() }
    }

    func confirmSettings() {
        recorder.needsCheck = false
        recorder.stayPaused()  // takes the message away
        saveSettings()
    }

    private var settings: AppSettings {
        AppSettings(
            recorder, sorter, asker.claude, asker.gpt, limitGB: limitGB, sorting: sorting, savesChats: savesChats)
    }

    /// Also while the database is closed, or recording would go on when it opens. All other settings wait until it is
    /// open.
    func stayPaused() {
        if recorder.store == nil { staysPaused = true }
        recorder.stayPaused()
    }

    var canStayPaused: Bool { recorder.recordFrom != nil || recorder.store == nil && !staysPaused }

    private func saveSettings() {
        do { try recorder.store?.save(settings) } catch {
            storeProblem = "Your settings were not saved. \(error.localizedDescription)"
        }
    }

    /// Deletes what blocked apps, and windows that may have been private, left behind.
    func deleteHidden() async {
        guard let store = recorder.store, !isDeleting else { return }
        isDeleting = true
        defer { isDeleting = false }
        pause()
        screenTime.forget()  // or today's names would be saved again
        let blocked = recorder.blocked
        Pictures.forget()
        do { _ = try await Task.detached { try store.hiddenItems(blocked: blocked, delete: true) }.value } catch {
            storeProblem = "Not everything was deleted. \(error.localizedDescription)"
        }
        screenTime.load()
        await organiser.refresh()
    }

    func chooseAppToBlock() {
        let panel = NSOpenPanel()
        panel.directoryURL = URL(filePath: "/Applications")
        panel.allowedContentTypes = [.application]
        panel.allowsMultipleSelection = true
        panel.prompt = "Block"
        guard panel.runModal() == .OK else { return }
        let ids = panel.urls.compactMap { Bundle(url: $0)?.bundleIdentifier }
        setBlocked(recorder.blocked.union(ids))
    }

    func deleteEverything() {
        guard !isMoving, !place.isMissing(), let file = try? place.file() else {
            deleteProblem = "Nothing was deleted, because your data is not here now. Connect its disk first."
            return
        }
        pause()
        let olds = place.old  // known only while the data itself is there
        let (blocked, limit, sorting, savesChats, needsCheck) = (
            recorder.blocked, limitGB, sorting, savesChats, recorder.needsCheck
        )
        recorder.forget()
        screenTime.forget()
        organiser.forget()
        for one in asker.online { one.removeKey() }  // or the next question would go out without a new yes
        let left = asker.online.filter(\.hasKey).map {
            "The \($0.ai.company) key is still in the Keychain. " + ($0.problem ?? "")
        }
        let keyProblem = left.isEmpty ? nil : left.joined(separator: " ")
        asker.forget()
        recorder.store?.close()
        recorder.store = nil
        deleteProblem = nil
        do { try Store.deleteEverything(file: file, deleteKey: { try keychain.delete() }) } catch {
            deleteProblem = error.localizedDescription
        }
        do { for old in olds { try Store.deleteEverything(file: old) {} } } catch {
            deleteProblem = [
                deleteProblem, "The old copy from before the move is still there. \(error.localizedDescription)",
            ].compactMap { $0 }.joined(separator: " ")
        }
        if let keyProblem { deleteProblem = [deleteProblem, keyProblem].compactMap { $0 }.joined(separator: " ") }
        openStore(isNew: true)  // also after a problem, to show what is really left
        if recorder.store != nil {
            recorder.needsCheck = needsCheck
            setBlocked(blocked)  // your settings are not something that was recorded
            limitGB = limit
            self.sorting = sorting
            self.savesChats = savesChats
        }
        ai.loadRequests()
    }
}

/// Every setting is in both of these, or it is lost when the app opens again. `testAllSettings` checks that.
@MainActor
extension AppSettings {
    init(
        _ recorder: Recorder, _ sorter: Sorter, _ claude: ClaudeSettings, _ gpt: ClaudeSettings, limitGB: Int,
        sorting: SortingSettings, savesChats: Bool
    ) {
        self.init(
            blocked: recorder.blocked, limitGB: limitGB, sorting: sorting, savesChats: savesChats,
            needsCheck: recorder.needsCheck ? true : nil, claude: claude.choice,
            others: gpt.choice == nil && claude.kept == nil && gpt.kept == nil
                ? nil : OtherChoices(gpt: gpt.choice, claudeKept: claude.kept, gptKept: gpt.kept),
            older: sorter.older, sortedToday: sorter.spentToday, sortsSince: sorter.since,
            recordFrom: recorder.recordFrom)
    }

    /// All but the three that the model keeps itself.
    func apply(_ recorder: Recorder, _ sorter: Sorter, _ claude: ClaudeSettings, _ gpt: ClaudeSettings) {
        recorder.setBlocked(blocked)
        recorder.needsCheck = needsCheck == true
        (sorter.older, sorter.spentToday, sorter.since) = (older, sortedToday ?? SpentToday(), sortsSince)
        recorder.recordFrom = recordFrom  // settings that are new or were damaged have none
        claude.load(self.claude, kept: others?.claudeKept)
        gpt.load(others?.gpt, kept: others?.gptKept)
        if claude.isOn, gpt.isOn {
            claude.pause()
            gpt.pause()
        }  // never both, and never one that you may not have meant
    }
}
