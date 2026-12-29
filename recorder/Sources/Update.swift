// Update.swift: where Mycelium lives online, and newer versions. The app that people download has Sparkle in it (see
// dmg.sh), which also gets and installs them. An app you build yourself only looks for the number of the newest one,
// when you choose it in the menu.

import AppKit
import SwiftUI

/// Everything online about the app, in one place.
let homePage = URL(string: "https://github.com/Cellini-Labs/mycelium")!
private let newestVersion = URL(string: "https://api.github.com/repos/Cellini-Labs/mycelium/releases/latest")!

/// "v0.10" is newer than "0.9".
func isNewer(_ tag: String, than version: String) -> Bool {
    tag.trimmingPrefix("v").compare(version, options: .numeric) == .orderedDescending
}

/// The app from before an update. It stays until the new one has worked for a week. As a zip, or macOS would see two
/// Myceliums.
struct OldVersion {
    let file: URL
    var isThere: Bool { FileManager.default.fileExists(atPath: file.path) }

    /// `room` stays free, or the copy could fill the disk and stop the recording.
    func keep(_ app: URL, room: Int = 500_000_000) throws {
        let new = file.appendingPathExtension("new")
        try FileManager.default.createDirectory(
            at: file.deletingLastPathComponent(), withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700])
        try? FileManager.default.removeItem(at: new)
        if let free = try? file.deletingLastPathComponent().resourceValues(forKeys: [.volumeAvailableCapacityKey])
            .volumeAvailableCapacity, free < room
        {
            throw StoreError("Less than \(Int64(room).formatted(.byteCount(style: .file))) is free on this disk.")
        }
        let ditto = Process()
        ditto.executableURL = URL(filePath: "/usr/bin/ditto")
        ditto.arguments = ["-c", "-k", "--keepParent", app.path, new.path]
        try ditto.run()
        ditto.waitUntilExit()
        guard ditto.terminationStatus == 0 else {
            try? FileManager.default.removeItem(at: new)  // half a copy
            throw StoreError("The version before the update was not kept (\(ditto.terminationStatus)).")
        }
        try? FileManager.default.removeItem(at: file)
        try FileManager.default.moveItem(at: new, to: file)
    }

    func delete() { try? FileManager.default.removeItem(at: file) }
}

#if canImport(Sparkle)
    import Sparkle

    /// Sparkle looks, asks, downloads, checks our signature and swaps the app. This adds what is about Mycelium: see
    /// `Info.plist` for the rest.
    @MainActor
    final class Updates: NSObject, ObservableObject, SPUUpdaterDelegate, @MainActor SPUStandardUserDriverDelegate {
        static let shared = Updates()
        @Published private(set) var newVersion: String?
        private lazy var controller = SPUStandardUpdaterController(
            startingUpdater: false, updaterDelegate: self, userDriverDelegate: self)
        private var old: OldVersion {
            OldVersion(file: Model.shared.place.home.appending(path: "Mycelium before the update.zip"))
        }

        private var build: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "" }

        /// At the second start, Sparkle asks if it may look by itself. Before your yes it doesn't.
        var looksByItself: Bool {
            get { controller.updater.automaticallyChecksForUpdates }
            set {
                objectWillChange.send()
                controller.updater.automaticallyChecksForUpdates = newValue
            }
        }

        func start() {
            controller.startUpdater()
            // The same one: it was not updated
            guard old.isThere, UserDefaults.standard.string(forKey: "keptBuild") != build else { return }
            if Model.shared.recorder.store != nil {
                let since = UserDefaults.standard.object(forKey: "updateWorksSince") as? Date
                if since == nil {
                    UserDefaults.standard.set(Date(), forKey: "updateWorksSince")
                } else if let since, since < Date(timeIntervalSinceNow: -7 * 86400) {
                    old.delete()
                }
                return
            }
            // The old version would need the same key, or the same disk.
            guard !Model.shared.isLocked, !Model.shared.place.isMissing() else { return }
            let alert = NSAlert()
            alert.messageText = "This version could not open your saved data."
            alert.informativeText =
                "\(Model.shared.storeProblem ?? "") Nothing was deleted, and the version you had before is still here. To go back, quit Mycelium, open the file, and drag the app onto Applications."
            alert.addButton(withTitle: "Show the Old Version")
            alert.addButton(withTitle: "Not Now")
            NSApp.activate()
            if alert.runModal() == .alertFirstButtonReturn {
                NSWorkspace.shared.activateFileViewerSelecting([old.file])
            }
        }

        func look() { controller.checkForUpdates(nil) }

        /// A new version is found, and nothing is shown or downloaded yet. It is the last moment to stop: after the
        /// download it is also installed if you just quit.
        func updater(_ updater: SPUUpdater, shouldProceedWithUpdate item: SUAppcastItem, updateCheck: SPUUpdateCheck)
            throws
        {
            if updateCheck == .updateInformation { return }
            UserDefaults.standard.removeObject(forKey: "updateWorksSince")  // the week starts with the new version, also for someone who went back
            if old.isThere, UserDefaults.standard.string(forKey: "keptBuild") == build { return }
            do {
                try old.keep(Bundle.main.bundleURL)
                UserDefaults.standard.set(build, forKey: "keptBuild")
            } catch {
                // With this code Sparkle stops without a message of its own.
                let stop = NSError(domain: SUSparkleErrorDomain, code: Int(SUError.installationCanceledError.rawValue))
                // When it looks by itself, only the menu says so. A question would hold up the recording until somebody
                // comes.
                newVersion = item.displayVersionString
                guard updateCheck == .updates else { throw stop }
                let alert = NSAlert()
                alert.messageText = "Version \(item.displayVersionString) is out, but this version could not be kept."
                alert.informativeText =
                    "\(error.localizedDescription) Without a copy you could not go back if the new version can't open your saved data. Nothing was changed."
                alert.addButton(withTitle: "Stop")
                alert.addButton(withTitle: "Update Without a Copy")
                NSApp.activate()
                guard alert.runModal() == .alertSecondButtonReturn else { throw stop }
            }
        }

        /// Not in the middle of the welcome, where macOS wants a restart for Screen Recording.
        func updaterShouldPromptForPermissionToCheck(forUpdates updater: SPUUpdater) -> Bool {
            Model.shared.welcome == nil
        }

        /// Not while the saved data is being copied to another place.
        func updater(
            _ updater: SPUUpdater, shouldPostponeRelaunchForUpdate item: SUAppcastItem,
            untilInvokingBlock install: @escaping () -> Void
        ) -> Bool {
            guard Model.shared.isMoving else { return false }
            Task {
                while Model.shared.isMoving { try? await Task.sleep(for: .milliseconds(500)) }
                install()
            }
            return true
        }

        func updater(
            _ updater: SPUUpdater, userDidMake choice: SPUUserUpdateChoice, forUpdate item: SUAppcastItem,
            state: SPUUserUpdateState
        ) {
            if choice == .skip { newVersion = nil }
        }

        func updaterDidNotFindUpdate(_ updater: SPUUpdater) { newVersion = nil }

        // Sparkle's window opens behind what you are doing. The menu says it too, until you have it or skip it.
        var supportsGentleScheduledUpdateReminders: Bool { true }
        func standardUserDriverWillHandleShowingUpdate(
            _ isShown: Bool, forUpdate item: SUAppcastItem, state: SPUUserUpdateState
        ) { newVersion = item.displayVersionString }
    }

    struct UpdateButton: View {
        @ObservedObject private var updates = Updates.shared
        var body: some View {
            Button(updates.newVersion.map { "Get Version \($0)…" } ?? "Check for Updates…") { updates.look() }
        }
    }

    struct UpdateChoice: View {
        @ObservedObject private var updates = Updates.shared
        var body: some View {
            Toggle("Look for a new version once a day", isOn: $updates.looksByItself)
            Text(
                "The website cellinilabs.com then sees your internet address, the name and version of the app, and your language, and GitHub sees them if you download the new version. Nothing that is saved is sent, and nothing is downloaded until you say so. If you quit Mycelium after the download, the new version is installed then."
            )
            .type(12).foregroundStyle(Color.quiet)
        }
    }

    @MainActor func startUpdates() { Updates.shared.start() }
#else
    struct UpdateButton: View {
        var body: some View { Button("Check for Updates…") { Task { await checkForUpdates() } } }
    }

    struct UpdateChoice: View { var body: some View { EmptyView() } }
    func startUpdates() {}

    /// Asks GitHub for the number of the newest version. Nothing about you or what is saved is sent, and nothing is
    /// downloaded or installed.
    @MainActor func checkForUpdates() async {
        struct Release: Decodable { let tag_name: String }
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
        let alert = NSAlert()
        var hasPage = true
        // Without cookies and without a copy on the disk.
        let answer = try? await URLSession(configuration: .ephemeral).data(from: newestVersion)
        let status = (answer?.1 as? HTTPURLResponse)?.statusCode
        if status == 200, let data = answer?.0,
            let newest = try? JSONDecoder().decode(Release.self, from: data).tag_name
        {
            hasPage = isNewer(newest, than: version)
            alert.messageText =
                hasPage ? "Version \(newest.trimmingPrefix("v")) is out." : "You have the newest version."
            alert.informativeText =
                "You have version \(version)."
                + (hasPage
                    ? " Download it from its page, and drag it onto Applications as before. What is saved stays." : "")
        } else if status == 404 {  // nothing is released, or the repository is private: its page would not open either
            hasPage = false
            alert.messageText = "There is no version to download yet."
            alert.informativeText = "You have version \(version)."
        } else {
            alert.messageText = "Could not check for a newer version."
            alert.informativeText =
                "You have version \(version). Check your internet connection and try again later, or look at the page yourself."
        }
        if hasPage { alert.addButton(withTitle: "Open the Page") }
        alert.addButton(withTitle: hasPage ? "Not Now" : "OK")
        NSApp.activate()
        if alert.runModal() == .alertFirstButtonReturn, hasPage {
            NSWorkspace.shared.open(homePage.appending(path: "releases"))
        }
    }
#endif
