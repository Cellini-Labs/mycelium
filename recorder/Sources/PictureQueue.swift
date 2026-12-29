// PictureQueue.swift: reads the words of every saved picture in advance, so that search and Ask find them at once.
//
// One picture at a time, the newest first, with Apple Vision on this Mac. What was read stands in the database, so
// after a restart it goes on where it was. Every picture is read by itself, never taken for the same as one that only
// looks like it: a short note would be missed.

import CoreGraphics
import Foundation

@MainActor
final class PictureQueue: ObservableObject {
    @Published private(set) var all = 0
    @Published private(set) var read = 0
    @Published private(set) var damaged = 0
    @Published private(set) var skipped = 0  // from a blocked app or private window, or a chat while Save chats is off
    @Published private(set) var pause: String?

    let recorder: Recorder
    private let mac: () -> MacState, isBusy: () -> Bool, isAsking: () -> Bool, rest: Duration
    private let reading: @Sendable (CGImage) throws -> [PictureLine]
    private var isRunning = false, skip: Set<Int64> = [], skippedBy: PictureRules?, isSkippedIn: ObjectIdentifier?
    private var isCheckedIn: ObjectIdentifier?  // its older words were checked by the rules of now

    init(
        recorder: Recorder, mac: @escaping () -> MacState = { .now }, isBusy: @escaping () -> Bool = isMacBusy,
        rest: Duration = .milliseconds(500),
        reading: @escaping @Sendable (CGImage) throws -> [PictureLine] = { try readLines($0) },
        isAsking: @escaping () -> Bool
    ) {
        (self.recorder, self.mac, self.isBusy, self.rest, self.reading, self.isAsking) = (
            recorder, mac, isBusy, rest, reading, isAsking
        )
    }

    /// Nothing is left to look at.
    var isDone: Bool { all > 0 && read + damaged + skipped >= all }

    var inWords: String {
        "Words read in \(read.formatted()) of \((all - skipped).formatted()) pictures"
            + (damaged > 0 ? ", \(damaged.formatted()) could not be read" : "")
            + (pause.map { ". Paused \($0)." } ?? "")
    }

    /// Why it has to wait, or nil.
    private func reason() -> String? {
        let state = mac()
        if state.isLowPower { return "in Low Power Mode" }
        if !state.isCharging, (state.battery ?? 1) < 0.2 { return "until the battery is above 20% or charging" }
        if state.heat == .serious || state.heat == .critical { return "until this Mac has cooled down" }
        if isAsking() { return "while an answer is written" }
        return isBusy() ? "while this Mac is busy" : nil
    }

    /// Reads until nothing is left or it has to wait. Called after each saved moment and every 30 seconds.
    func run() async {
        guard !isRunning, let store = recorder.store else { return }
        isRunning = true
        defer { isRunning = false }
        let reader = recorder.pictureReader(of: store)
        let reading = reading
        do {
            if isCheckedIn != ObjectIdentifier(store) {
                try await Task.detached(priority: .background) { try store.checkWordsAgain { !Task.isCancelled } }.value
                isCheckedIn = ObjectIdentifier(store)
            }
            try await count(store)
            while let rules = await reader.rules() {
                if skippedBy != rules || isSkippedIn != ObjectIdentifier(store) {
                    (skip, skippedBy, isSkippedIn) = ([], rules, ObjectIdentifier(store))
                }
                let known = skip
                let (next, hidden) = try await Task.detached(priority: .background) {
                    try store.nextPicture(except: known) { reader.mayRead($0, rules) }
                }.value
                skip.formUnion(hidden)
                if skipped != skip.count { try await count(store) }
                guard let next else {
                    set(pause: nil)
                    return
                }
                if let why = reason() {
                    set(pause: why)
                    return
                }
                set(pause: nil)
                guard
                    let data = try await Task.detached(
                        priority: .background, operation: { try store.image(id: next.found.id) }
                    ).value
                else { continue }
                // Written down before it is read, so that a picture that makes the reader crash is not tried at every
                // start.
                let id = next.found.id
                let capture = next.found.capture
                let tried = PictureWords(result: .damaged, tries: next.tries + 1)
                guard try store.save(tried, of: id, read: data) else { continue }
                let lines =
                    await withTimeLimit(60, priority: .background) { openPicture(data).flatMap { try? reading($0) } }
                    ?? nil
                // The app may have been blocked while it was read, or everything locked. Then nothing is kept, and it
                // is not a failed try.
                guard let now = await reader.rules(), reader.mayRead(capture, now) else {
                    try store.forgetWords(of: id)
                    continue
                }
                if let lines {
                    let words = await Task.detached(priority: .background) {
                        PictureWords(lines, of: capture, dots: openPicture(data).map(tinyCopy))
                    }.value
                    _ = try store.save(words, of: id, read: data)
                }
                try await count(store)
                try await Task.sleep(for: rest)
            }
        } catch {
            if recorder.store === store { set(pause: "because the saved data could not be read. Trying again soon") }
        }  // deleting all data closes the store
    }

    private func set(pause why: String?) { if pause != why { pause = why } }

    private func count(_ store: Store) async throws {
        let now = try await Task.detached(priority: .background) { try store.pictureCounts() }.value
        // Setting them, even to the same number, draws Settings again.
        if all != now.all { all = now.all }
        if read != now.read { read = now.read }
        if damaged != now.damaged { damaged = now.damaged }
        if skipped != skip.count { skipped = skip.count }
    }
}

/// More work is waiting than there are processors for, in the last minute.
func isMacBusy() -> Bool {
    var load = 0.0
    return getloadavg(&load, 1) == 1 && load > Double(ProcessInfo.processInfo.activeProcessorCount)
}
