// Files new moments under people in the background.

import Foundation

// MARK: - The background worker

@MainActor
final class Organiser: ObservableObject {
    @Published private(set) var memory = PeopleMemory()
    @Published var questions: [SamePersonQuestion] = []
    @Published private(set) var problem: String?
    @Published private(set) var isSortingAgain = false
    @Published private(set) var changes = 0
    private(set) var peopleChanges = 0  // not for a moment without a chat in it, which is most of them
    private let recorder: Recorder
    private var isBusy = false, runAgain = false, newestMessage: Int64 = 0

    init(recorder: Recorder) { self.recorder = recorder }

    /// Organises everything that waits, a few captures at a time so that saving never has to wait long.
    func run() async {
        guard !isBusy else { return runAgain = true }
        isBusy = true
        repeat {
            runAgain = false
            await organise()
        } while runAgain
        isBusy = false
    }

    private func organise() async {
        guard let store = recorder.store else { return }
        isSortingAgain = await Task.detached { store.usesOldRules }.value
        defer { isSortingAgain = false }
        do {
            let hadWork = try await Task.detached(priority: .utility) {
                var worked = false
                while try store.organise() { worked = true }
                return worked
            }.value
            if hadWork || memory.progress.id == 0 { await refresh() }
            problem = memory.progress.resortProblem
        } catch {
            // Deleting all data closes the store under us, which is not a problem.
            if recorder.store === store { problem = error.localizedDescription }
        }
    }

    func change(_ edit: @escaping @Sendable (inout [Account]) -> Void) {
        do { try recorder.store?.editAccounts(edit) } catch { problem = error.localizedDescription }
        Task { await refresh() }
    }

    func refresh() async {
        guard let store = recorder.store else { return forget() }
        let blocked = recorder.blocked.union(alwaysBlocked)
        guard
            let (found, asks, newest) = try? await Task.detached(operation: {
                var memory = try store.people()
                memory.lastMessages = try store.lastMessages(accounts: memory.accounts, hiding: blocked)
                memory.hide(blocked)
                return (memory, memory.accounts.questions, try store.newestMessage())
            }).value, recorder.store === store
        else { return }
        if found.accounts != memory.accounts || newest != newestMessage { peopleChanges += 1 }
        newestMessage = newest
        (memory, questions) = (found, asks)
        changes += 1
    }

    func forget() { (memory, questions, problem) = (PeopleMemory(), [], nil) }
}
