// QwenDownload.swift: the button that puts Qwen on this Mac. It is 6 GB, so it is not in the app that you download.
//
// This goes online only after you press the button, and asks Hugging Face, a website for AI models, for one fixed file.
// Nothing that was saved is sent. What arrived stays if you stop, quit or lose the connection, and the next press goes
// on from there. The file is used only if it is exactly the one that Mycelium was tested with.

import CryptoKit
import Foundation
import SwiftUI
import Synchronization

/// One file of an AI: where it is online, and how to know that it is the right one.
struct ModelFile: Sendable {
    let file: URL, source: URL, bytes: Int64, sha256: String

    /// Qwen3.5 9B, made smaller by Unsloth. The address names one version, so that the file cannot change later.
    static let qwen = ModelFile(
        file: Qwen.model,
        source: URL(
            string:
                "https://huggingface.co/unsloth/Qwen3.5-9B-GGUF/resolve/3885219b6810b007914f3a7950a8d1b469d598a5/Qwen3.5-9B-UD-Q4_K_XL.gguf"
        )!, bytes: 5_966_095_584, sha256: "6f5d30666c2d8ae16a306e616d95341dcf3cc46810df84d7e6f5a7d1e4c1b293")

    var isHere: Bool { FileManager.default.fileExists(atPath: file.path) }
    var part: URL { file.appendingPathExtension("part") }  // what arrived until now
    var arrived: Int64 {
        (try? FileManager.default.attributesOfItem(atPath: part.path)[.size] as? NSNumber)?.int64Value ?? 0
    }

    /// Gets what is still missing. After a lost connection it tries again by itself, `tries` times without any progress.
    func fetch(tries: Int = 5, pause: Double = 2, tell: @escaping @Sendable (Int64) -> Void) async throws {
        try FileManager.default.createDirectory(
            at: part.deletingLastPathComponent(), withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700])
        if arrived > bytes { try FileManager.default.removeItem(at: part) }
        var failed = 0
        while arrived < bytes {
            let before = arrived
            do {
                try await Rest(of: self, tell: tell).load()
                failed = arrived > before ? 0 : failed + 1
                if failed >= tries { throw URLError(.networkConnectionLost) }
            } catch let error as URLError {
                failed = arrived > before ? 1 : failed + 1
                if failed >= tries { throw error }
            }
            try Task.checkCancellation()
            if failed > 0 { try await Task.sleep(for: .seconds(pause * Double(failed))) }
        }
    }

    /// Reads all of it, because half a file or another one would answer nonsense, or worse. Then Qwen can use it.
    func finish() throws {
        guard try Self.checksum(part) == sha256 else {
            try? FileManager.default.removeItem(at: part)
            throw StoreError("What arrived was not the right file, so it was deleted. Try again.")
        }
        var done = part
        var values = URLResourceValues()
        values.isExcludedFromBackup = true  // Time Machine would copy 6 GB that can be downloaded again
        try? done.setResourceValues(values)
        try? FileManager.default.removeItem(at: file)
        try FileManager.default.moveItem(at: part, to: file)
    }

    func delete() throws {
        for one in [file, part] where FileManager.default.fileExists(atPath: one.path) {
            try FileManager.default.removeItem(at: one)
        }
    }

    static func checksum(_ file: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        var hash = SHA256()
        var isMore = true
        while isMore {
            try autoreleasepool {
                let piece = try handle.read(upToCount: 8 << 20) ?? Data()
                hash.update(data: piece)
                isMore = !piece.isEmpty
            }
        }
        return hash.finalize().map { String(format: "%02x", $0) }.joined()
    }
}

/// One request for what is missing, written to the end of the file as it arrives.
/// `load` only starts it. The rest runs on the session's own queue, one after the other.
private final class Rest: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    private let model: ModelFile
    private let tell: @Sendable (Int64) -> Void
    private var output: FileHandle?
    private var count: Int64 = 0
    private var told: Int64 = 0
    private var problem: Error?
    /// A stop can end it before anybody waits for the end.
    private let end = Mutex<(waiting: CheckedContinuation<Void, Error>?, how: Result<Void, Error>?)>((nil, nil))

    init(of model: ModelFile, tell: @escaping @Sendable (Int64) -> Void) { (self.model, self.tell) = (model, tell) }

    func load() async throws {
        if !FileManager.default.fileExists(atPath: model.part.path) {
            guard FileManager.default.createFile(atPath: model.part.path, contents: nil) else {
                throw StoreError("Mycelium could not write the file.")
            }
        }
        output = try FileHandle(forWritingTo: model.part)
        count = Int64(try output!.seekToEnd())
        tell(count)
        var request = URLRequest(url: model.source)
        // They would say which version of Mycelium and macOS this is, and your language.
        request.setValue("Mycelium", forHTTPHeaderField: "User-Agent")
        request.setValue("en", forHTTPHeaderField: "Accept-Language")
        request.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
        if count > 0 { request.setValue("bytes=\(count)-", forHTTPHeaderField: "Range") }
        let session = URLSession(configuration: .ephemeral, delegate: self, delegateQueue: nil)  // keeps no copy
        let task = session.dataTask(with: request)
        defer { session.finishTasksAndInvalidate() }
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { waiting in
                let how = end.withLock {
                    $0.waiting = waiting
                    return $0.how
                }
                if let how { waiting.resume(with: how) } else { task.resume() }
            }
        } onCancel: {
            task.cancel()
        }
    }

    func urlSession(
        _ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
        completionHandler: @escaping (URLSession.ResponseDisposition) -> Void
    ) {
        let reply = response as? HTTPURLResponse
        let status = reply?.statusCode ?? 0
        do {
            switch status {
            case 206:
                let range = reply?.value(forHTTPHeaderField: "Content-Range") ?? ""
                guard range == "bytes \(count)-\(model.bytes - 1)/\(model.bytes)" else { throw Self.another }
            case 200:
                // The page of a hotel's Wi-Fi also says 200, and must not cost you what already arrived.
                guard response.expectedContentLength == model.bytes else { throw Self.another }
                try output?.truncate(atOffset: 0)
                count = 0
            case 408, 429, 500...599: throw URLError(.badServerResponse)  // busy, so it is worth another try
            default: throw StoreError("Hugging Face did not give out the file (\(status)). Try again later.")
            }
            completionHandler(.allow)
        } catch {
            problem = error
            completionHandler(.cancel)
        }
    }

    private static let another = StoreError(
        "Something else arrived instead of Qwen. If this Wi-Fi asks you to sign in, do that first, then try again.")

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        guard problem == nil else { return }
        do {
            guard count + Int64(data.count) <= model.bytes else { throw Self.another }
            try output?.write(contentsOf: data)
            count += Int64(data.count)
            guard count - told > 4_000_000 || count == model.bytes else { return }
            told = count
            tell(count)
        } catch {
            problem = error
            dataTask.cancel()
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        try? output?.close()
        let isStopped = problem == nil && (error as? URLError)?.code == .cancelled
        let ended = isStopped ? CancellationError() : problem ?? error
        let how: Result<Void, Error> = ended.map { .failure($0) } ?? .success(())
        let waiting = end.withLock {
            $0.how = how
            return $0.waiting
        }
        waiting?.resume(with: how)
    }
}

// MARK: - The button

@MainActor
final class QwenDownload: ObservableObject {
    static let shared = QwenDownload()
    /// With less, macOS would have to move other things out of its memory all the time. Qwen alone takes about 6 GB.
    static let memory: UInt64 = 16 << 30
    static let spare: Int64 = 2_000_000_000  // stays free on the disk

    @Published private(set) var isHere: Bool
    @Published private(set) var arrived: Int64
    @Published private(set) var isLoading = false
    @Published private(set) var isChecking = false
    @Published private(set) var problem: String?
    /// Qwen.swift says it after every start. Until Qwen starts, Apple's AI answers.
    @Published var didNotStart = false
    @Published private(set) var isStarting = false
    let model: ModelFile
    let canRun: Bool, hasMemory: Bool
    private let free: () -> Int64?
    private var work: Task<Void, Never>?

    init(
        model: ModelFile = .qwen,
        canRun: Bool = FileManager.default.isExecutableFile(atPath: Qwen.program.path),
        memory: UInt64 = ProcessInfo.processInfo.physicalMemory, free: (() -> Int64?)? = nil
    ) {
        (self.model, self.canRun, hasMemory) = (model, canRun, memory >= Self.memory)
        self.free =
            free ?? {
                try? URL.homeDirectory.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
                    .volumeAvailableCapacityForImportantUsage
            }
        (isHere, arrived) = (model.isHere, model.arrived)
    }

    /// Also goes on after a stop. Runs on if you close Settings, and stops when Mycelium quits.
    func start() {
        guard work == nil, !model.isHere, canRun, hasMemory else { return }
        let needed = model.bytes - model.arrived + Self.spare
        if let free = free(), free < needed {
            problem =
                "There is not enough space. \(Self.size(needed)) must be free on this Mac, and \(Self.size(free)) are."
            return
        }
        (problem, isLoading) = (nil, true)
        work = Task {
            let awake = ProcessInfo.processInfo.beginActivity(
                options: .userInitiated, reason: "Downloading Qwen")  // or the Mac falls asleep in the middle
            defer { ProcessInfo.processInfo.endActivity(awake) }
            do {
                try await model.fetch { arrived in Task { @MainActor in self.arrived = arrived } }
                isChecking = true
                try await Task.detached(priority: .userInitiated) { [model] in try model.finish() }.value
                didNotStart = false  // that was about the one before
            } catch is CancellationError {
            } catch is URLError {
                problem = "The connection was lost. What arrived is kept, so you can go on from here."
            } catch {
                problem = error.localizedDescription
            }
            (work, isLoading, isChecking) = (nil, false, false)
            (isHere, arrived) = (model.isHere, model.arrived)
        }
    }

    func stop() { work?.cancel() }

    /// After Qwen did not start.
    func tryAgain() {
        guard !isStarting else { return }
        isStarting = true
        Task {
            _ = await Qwen.shared.start()
            isStarting = false
        }
    }

    /// Then Apple's AI answers again.
    func delete() {
        guard work == nil else { return }
        problem = nil
        do { try model.delete() } catch { problem = "Qwen could not be deleted. \(error.localizedDescription)" }
        (isHere, arrived) = (model.isHere, model.arrived)
        Task { await Qwen.shared.stop() }
    }

    static func size(_ bytes: Int64) -> String { bytes.formatted(.byteCount(style: .file)) }
}

/// Below "On this Mac", in Settings and at the first start.
struct QwenRow: View {
    let isBusy: Bool  // an answer is being written
    let isChosen: Bool  // the AI on this Mac answers
    @ObservedObject var qwen = QwenDownload.shared
    @State private var asksToDelete = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if qwen.isHere, qwen.canRun, qwen.didNotStart {
                Warning(
                    "Qwen is on this Mac, but it did not start, so it does not answer. Until it starts, Apple's AI answers here if it is on. If trying again does not help, restart the Mac."
                )
                HStack(spacing: 12) {
                    if qwen.isStarting {
                        ProgressView().controlSize(.small)
                        Text("Starting Qwen…")
                    } else {
                        Button("Try Again") { qwen.tryAgain() }
                    }
                    Spacer(minLength: 8)
                    Button("Delete Qwen…") { asksToDelete = true }.disabled(isBusy || qwen.isStarting)
                }
            } else if qwen.isHere, qwen.canRun {
                HStack(spacing: 12) {
                    Label(
                        isChosen
                            ? "Qwen is on this Mac and answers."
                            : "Qwen is on this Mac. Choose “On this Mac” to use it.",
                        systemImage: "checkmark.circle")
                    Spacer(minLength: 8)
                    Button("Delete Qwen…") { asksToDelete = true }.disabled(isBusy)
                }
            } else if !qwen.canRun {
                quiet(
                    "You built this copy of Mycelium without the program that runs Qwen. The README says how to add it."
                )
            } else if !qwen.hasMemory {
                quiet(
                    "Better private answers need Qwen, and we estimate that Qwen needs a Mac with 16 GB of memory. This one has less."
                )
            } else if qwen.isLoading {
                HStack(spacing: 12) {
                    if qwen.isChecking {
                        ProgressView().controlSize(.small)
                        Text("Almost done. Checking the file…")
                    } else {
                        ProgressView(value: Double(qwen.arrived), total: Double(qwen.model.bytes)).frame(maxWidth: 220)
                            .accessibilityLabel("Download of Qwen")
                        Text("\(QwenDownload.size(qwen.arrived)) of \(all)").monospacedDigit()
                        Button("Stop") { qwen.stop() }
                    }
                }
                quiet("You can go on using Mycelium. If you quit it, the download waits for you here.")
            } else {
                HStack(spacing: 10) {
                    Button(qwen.arrived > 0 ? "Go On with the Download" : "Download Qwen, \(all)") { qwen.start() }
                    if qwen.arrived > 0 {
                        Text("\(QwenDownload.size(qwen.arrived)) of \(all) are here").foregroundStyle(Color.quiet)
                        Button("Delete") { qwen.delete() }.accessibilityLabel("Delete what arrived of Qwen")
                    }
                }
                quiet(
                    "Better answers that stay private. Qwen is a free AI that runs on this Mac, also without internet. Press the button once and wait. After that it answers by itself."
                )
                quiet(
                    "It needs 8 GB of free space and, as we estimate, 16 GB of memory. We tried it only with 24 GB. It comes from huggingface.co and the servers it uses, which see your internet address, as any website does. Nothing you saved is sent."
                )
            }
            if let problem = qwen.problem { Warning(problem) }
        }
        .type(13).buttonStyle(AccentLink()).padding(.leading, 30).padding(.bottom, 4)
        .onChange(of: qwen.isHere) { if qwen.isHere { announce("Qwen is on this Mac") } }
        .confirmationDialog("Delete Qwen from this Mac?", isPresented: $asksToDelete) {
            Button("Delete Qwen", role: .destructive) { qwen.delete() }
        } message: {
            Text(
                "This frees \(all). Apple's AI then answers on this Mac, if it is on. You can download Qwen again.")
        }
    }

    private var all: String { QwenDownload.size(qwen.model.bytes) }
    private func quiet(_ text: String) -> some View {
        Text(text).type(12).foregroundStyle(Color.quiet).fixedSize(horizontal: false, vertical: true)
    }
}
