// SmallSorter.swift: sorts new items with a small AI on this Mac, if its file is here: those that Claude may not have,
// and all of them while Claude is off, out of reach or at its limit. It only knows the topics that are there.
//
// The small AI, EmbeddingGemma 2, turns each title into 768 numbers, and titles about the same thing get numbers that
// are close.
// From the numbers of what you or another AI sorted, `TopicLessons` learns what belongs to each topic. That is only
// kept in memory.
// The numbers are saved encrypted, and are deleted with their item. The app never downloads the file.

import Accelerate
import CryptoKit
import Foundation

// MARK: - The small AI

actor SmallModel {
    static let shared = SmallModel()
    static let file = URL.applicationSupportDirectory.appending(path: "Mycelium/embeddinggemma-2-Q8_0.gguf")
    static let bytes: Int64 = 309_855_520, sha256 = "6f1bd4ac6c5df7444f9cca7ca36cafe6cfa34cd6f49fefb1e0b4be8143aed8bc"

    /// Saved with the numbers. Those of another model, or for another wording, say nothing about these.
    static let mark = "embeddinggemma-2 031f0d4b classification 768"
    static let restAfter = 60.0

    static var isHere: Bool {
        (try? FileManager.default.attributesOfItem(atPath: file.path)[.size] as? Int64) == bytes
            && FileManager.default.isExecutableFile(atPath: Qwen.program.path)
    }

    private let model: URL, program: URL, socket: URL
    private var process: Process?, starting: Task<Bool, Never>?, closing: Task<Void, Never>?
    private var isRight: Bool?  // checked once, because it reads the whole file

    init(
        model: URL = SmallModel.file, program: URL = Qwen.program,
        socket: URL = socketFile.deletingLastPathComponent().appending(path: "small.sock")
    ) {
        (self.model, self.program, self.socket) = (model, program, socket)
    }

    private func start() async -> Bool {
        if process?.isRunning == true, starting == nil { return true }
        if let starting { return await starting.value }
        let task = Task { await launch() }
        starting = task
        let isReady = await task.value
        starting = nil
        if !isReady { stop() }
        return isReady
    }

    private func launch() async -> Bool {
        if isRight == nil { isRight = await Task.detached(priority: .utility) { [model] in Self.isRight(model) }.value }
        guard isRight == true else { return false }
        unlink(socket.path)  // left behind if the app was force quit
        let process = Process()
        let input = Pipe()
        process.executableURL = URL(filePath: "/bin/sh")
        // Only two threads of the processor, and after everything else.
        process.arguments = [
            "-c", Qwen.keeper, program.path, "--model", model.path, "--host", socket.path, "--offline", "--no-ui",
            "--log-disable", "--parallel", "1",
            "--embeddings", "--pooling", "mean", "--ctx-size", "2048", "--batch-size", "2048", "--ubatch-size", "2048",
            "--device", "none", "--gpu-layers", "0", "--threads", "2", "--threads-batch", "2", "--prio", "-1",
        ]
        process.qualityOfService = .utility
        (process.standardInput, process.standardOutput, process.standardError) = (
            input, FileHandle.nullDevice, FileHandle.nullDevice
        )
        guard (try? process.run()) != nil else { return false }
        self.process = process
        for _ in 0..<120 where process.isRunning {
            if await send("GET /health", nil, seconds: 5) != nil { return true }
            try? await Task.sleep(for: .milliseconds(250))
        }
        return false
    }

    func stop() {
        closing?.cancel()
        (process?.standardInput as? Pipe)?.fileHandleForWriting.closeFile()
        process = nil
    }

    /// The numbers of each text, in the same order. Nil if it cannot start or gave no answer.
    func numbers(_ texts: [String]) async -> [Data]? {
        closing?.cancel()
        guard await start() else { return nil }
        defer {
            closing = Task {
                try? await Task.sleep(for: .seconds(Self.restAfter))
                if !Task.isCancelled { stop() }
            }
        }
        // Known limit: 1,200 letters of a chat, so that no language needs more than 2,048 tokens. Cut by tokens if long
        // chats are sorted badly.
        guard let body = try? JSONSerialization.data(withJSONObject: ["input": texts.map(Self.question)]),
            let reply = await send("POST /v1/embeddings", body, seconds: 60)
        else { return nil }
        return Self.read(reply, count: texts.count)
    }

    static func question(_ text: String) -> String {
        "task: classification | query: " + text.split(whereSeparator: \.isNewline).joined(separator: " | ").prefix(1200)
    }

    static func read(_ reply: Data, count: Int) -> [Data]? {
        guard let object = try? JSONSerialization.jsonObject(with: reply) as? [String: Any],
            let all = object["data"] as? [[String: Any]], all.count == count
        else { return nil }
        var found: [Int: Data] = [:]
        for one in all {
            guard let index = one["index"] as? Int, let numbers = (one["embedding"] as? [NSNumber])?.map(\.floatValue),
                let small = pack(numbers)
            else { return nil }
            found[index] = small
        }
        let sorted = (0..<count).compactMap { found[$0] }
        return sorted.count == count ? sorted : nil
    }

    private static func isRight(_ file: URL) -> Bool {
        guard let handle = try? FileHandle(forReadingFrom: file) else { return false }
        defer { try? handle.close() }
        var hash = SHA256()
        do {
            while let part = try autoreleasepool(invoking: { try handle.read(upToCount: 4_000_000) }), !part.isEmpty {
                hash.update(data: part)
            }
        } catch { return false }
        return hash.finalize().map { String(format: "%02x", $0) }.joined() == sha256
    }

    /// Off the actor, because it waits for the answer.
    private nonisolated func send(_ request: String, _ body: Data?, seconds: Int) async -> Data? {
        let file = socket
        return await withCheckedContinuation { done in
            DispatchQueue.global(qos: .utility).async {
                done.resume(returning: askServer(request, body, file: file, seconds: seconds))
            }
        }
    }
}

/// The small AI, or its stand-in in the tests.
struct SmallAI: Sendable {
    var isHere: @Sendable () -> Bool = { SmallModel.isHere }
    var numbers: @Sendable (_ texts: [String]) async -> [Data]? = { await SmallModel.shared.numbers($0) }
    static let none = SmallAI(isHere: { false }, numbers: { _ in nil })
}

// MARK: - Numbers

let numbersPerItem = 768

/// One byte for each number. Only the direction counts.
func pack(_ numbers: [Float]) -> Data? {
    guard numbers.count == numbersPerItem, let most = numbers.map(abs).max(), most.isFinite, most > 0 else {
        return nil
    }
    return numbers.map { Int8(($0 / most * 127).rounded()) }.withUnsafeBytes { Data($0) }
}

/// With length 1. Nil for anything else than such numbers.
func unpack(_ data: Data) -> [Float]? {
    guard data.count == numbersPerItem else { return nil }
    let numbers = data.map { Float(Int8(bitPattern: $0)) }
    let length = vDSP.sumOfSquares(numbers).squareRoot()
    return length > 0 ? vDSP.divide(numbers, length) : nil
}

// MARK: - Learning

/// Something that was sorted by you, Claude or, before, Qwen. Topics in `unsure` say nothing, because only the small AI
/// put it there.
struct SortedExample: Sendable {
    var mark: Data, isTalk: Bool, topics: Set<Int>, byYou: Set<Int>, unsure: Set<Int> = [], isYours: Bool,
        numbers: Data?
}

/// What the small AI needs before it may decide, how sure it has to be, and how much more your own choice counts.
let fewestExamples = 8
let fewestUnrelated = 20
let sureEnough: Float = 0.7
let yoursCount: Float = 5
let mostExamples = 100
let mostUnrelated = 400  // for each topic, and of those that fit none. The newest.

/// One yes or no for each topic: a logistic regression on the numbers. Its settings were tried out on made-up items, so
/// change none alone.
struct TopicLessons: Sendable {
    private var mean: [Float] = [], weights: [Int: [Float]] = [:]  // the last number of each is added to the sum
    private static let scale: Float = 8, shrink: Float = 0.001, longestStep: Float = 2, rounds = 1500

    var topics: Set<Int> { Set(weights.keys) }

    init(_ all: [SortedExample], topics: [Int]) {
        let known = all.compactMap { one in one.numbers.flatMap(unpack).map { (one, $0) } }
        let wanted = Set(topics)
        guard known.count(where: { $0.0.topics.isDisjoint(with: wanted) && $0.0.unsure.isEmpty }) >= fewestUnrelated
        else { return }
        let size = numbersPerItem + 1
        let count = known.count
        mean = vDSP.divide(
            known.reduce(into: [Float](repeating: 0, count: numbersPerItem)) { vDSP.add($0, $1.1, result: &$0) },
            Float(count))
        let table = known.flatMap { prepared($0.1) }
        for topic in topics {
            guard !Task.isCancelled, known.count(where: { $0.0.topics.contains(topic) }) >= fewestExamples else {
                continue
            }
            let isIn = known.map { Float($0.0.topics.contains(topic) ? 1 : 0) }
            var share = known.map { one, _ -> Float in
                one.unsure.contains(topic)
                    ? 0 : one.byYou.contains(topic) || one.isYours && one.topics.isEmpty ? yoursCount : 1
            }
            // Both sides count the same, however many there are of each.
            let yes = vDSP.sum(vDSP.multiply(share, isIn))
            let no = vDSP.sum(share) - yes
            guard yes > 0, no > 0 else { continue }
            for row in 0..<count { share[row] *= (isIn[row] == 1 ? no / yes : 1) / (yes + no) }
            var now = [Float](repeating: 0, count: size)
            var sums = [Float](repeating: 0, count: count)
            var slope = now
            func slopes(_ wrong: [Float]) {
                vDSP_mmul(wrong, 1, table, 1, &slope, 1, 1, vDSP_Length(size), vDSP_Length(count))
            }

            func add(_ numbers: [Float]) {
                vDSP_mmul(table, 1, numbers, 1, &sums, 1, vDSP_Length(count), 1, vDSP_Length(size))
            }
            // How steep it can get. With a step that is too long for that, it would never settle.
            var steepest: Float = 0
            var way = [Float](repeating: 1 / Float(size).squareRoot(), count: size)
            for _ in 0..<20 {
                add(way)
                slopes(vDSP.multiply(share, sums))
                steepest = vDSP.sumOfSquares(slope).squareRoot()
                guard steepest > 0 else { break }
                way = vDSP.divide(slope, steepest)
            }
            let step = min(Self.longestStep, 1.8 / (steepest / 4 + Self.shrink))
            now[numbersPerItem] = -1
            for _ in 0..<Self.rounds {
                add(now)
                slopes(vDSP.multiply(share, vDSP.subtract(sums.map(chance), isIn)))
                var pull = vDSP.multiply(Self.shrink, now)
                pull[numbersPerItem] = 0
                now = vDSP.subtract(now, vDSP.multiply(step, vDSP.add(slope, pull)))
            }
            weights[topic] = now
        }
    }

    private func prepared(_ numbers: [Float]) -> [Float] {
        vDSP.multiply(Self.scale, vDSP.subtract(numbers, mean)) + [1]
    }

    /// How likely the item belongs to each topic that was learned.
    func chances(_ data: Data) -> [Int: Float] {
        guard !weights.isEmpty, let numbers = unpack(data) else { return [:] }
        let row = prepared(numbers)
        return weights.mapValues { chance(vDSP.dot($0, row)) }
    }

    /// The topics it is sure about, the most likely first.
    func topics(of data: Data) -> [Int] {
        chances(data).filter { $0.value >= sureEnough }.sorted { ($0.value, $1.key) > ($1.value, $0.key) }.prefix(
            mostPerItem
        ).map(\.key)
    }
}

private func chance(_ sum: Float) -> Float { 1 / (1 + exp(-sum)) }

// MARK: - The work

let smallBatch = 32

/// So many of the newest are looked at again after it learned a new topic.
let mostToLookAgain = 2000

/// Visits that need the small AI, the newest first: those without a topic or title, those with only a guess, and those
/// that it put into a broad topic. `top` is the last visit that was there.
struct Homeless: Sendable { var none: [Int64] = [], guessed: [Int64] = [], weak: [Int64] = [], top: Int64 = 0 }

/// Only what is newer goes to Claude by itself.
let newsSeconds = 86_400.0

extension Sorter {
    var isSmallHere: Bool { small.isHere() && Date() >= smallRetry }

    /// Gives everything a first topic at once, also what Claude gets in a few minutes: a narrow one that the small AI
    /// is sure about, or else the best broad one. While the small AI cannot work, a guess, which it looks at later.
    /// False if there is nothing to do.
    func sortLightly(_ store: Store) async throws -> Bool {
        guard settings.isOn else { return false }
        let hidden = recorder.blocked.union(alwaysBlocked)
        let known = leftBySmall
        let canRead = isSmallHere && mac().maySort(settings)
        let canReadMuch = canRead && mac().maySort(isMuch: true, settings)
        if let top = homeless?.top {
            let new = try store.untitled(after: top)
            if let last = new.first {
                homeless!.none.insert(contentsOf: new, at: 0)
                homeless!.top = last
            }
        } else {
            homeless = Homeless()  // nil again if you choose something in the meantime
            let found = try await Task.detached(priority: .utility) { try store.homeless() }.value
            if homeless != nil { homeless = found }
        }

        // What has no topic yet. New ones first.
        var items = try await Task.detached(priority: .utility) {
            try store.unsorted(hiding: hidden, except: known, limit: smallBatch)
        }.value
        try await readTalks(store)
        items += talks.filter { $0.isUnsorted && !known.contains($0.item.mark) }.map(\.item).prefix(
            smallBatch - min(items.count, smallBatch))
        if !items.isEmpty { return try await sort(items, store, reads: canRead) }
        if homeless?.none.isEmpty == false {
            let items = try await take(\.none, store) { label, map in label.map(map.isHomeless) ?? true }.filter {
                !known.contains($0.mark)
            }
            return try await sort(items, store, reads: canReadMuch)
        }
        guard canRead else { return false }
        if isAwake, try await learn(store) { return true }

        // What has only a guess, and after it learned a new topic also what it put into a broad one.
        if hasGuessed {
            (hasGuessed, homeless) = (false, nil)
            return true
        }
        if homeless?.guessed.isEmpty == false {
            return try await sort(
                try await take(\.guessed, store) { label, _ in label?.isGuess == true }.filter { !$0.text.isEmpty },
                store, reads: true)
        }
        let guesses = talks.filter { $0.isGuess && !$0.item.text.isEmpty && !known.contains($0.item.mark) }.map(\.item)
            .prefix(smallBatch)
        if !guesses.isEmpty { return try await sort(Array(guesses), store, reads: true) }
        guard looksAgain else { return false }
        if homeless?.weak.isEmpty == false {
            return try await sort(
                try await take(\.weak, store) { label, map in label.map(map.isWeak) == true }, store, reads: true,
                onlyNarrow: true)
        }
        looksAgain = false
        return try await sort(
            talks.filter { $0.isWeak && !known.contains($0.item.mark) }.map(\.item), store, reads: true,
            onlyNarrow: true)
    }

    /// The next of these visits.
    private func take(
        _ list: WritableKeyPath<Homeless, [Int64]>, _ store: Store,
        where isStill: @escaping @Sendable (TopicLabel?, TopicMap) -> Bool
    ) async throws -> [SortItem] {
        guard let ids = homeless?[keyPath: list].prefix(smallBatch) else { return [] }
        homeless![keyPath: list].removeFirst(ids.count)
        let hidden = recorder.blocked.union(alwaysBlocked)
        return try await Task.detached(priority: .utility) {
            try store.items(visits: Array(ids), hiding: hidden, where: isStill)
        }.value
    }

    /// Always true, because there may be more. With `onlyNarrow` the broad topic that an item has stays.
    private func sort(_ items: [SortItem], _ store: Store, reads: Bool, onlyNarrow: Bool = false) async throws -> Bool {
        var numbers: [Data: Data] = [:]
        // Without a title there is nothing to read.
        let texts = reads ? items.filter { !$0.text.isEmpty } : []
        if !texts.isEmpty {
            guard try await readSeeds(store), let found = try await readNumbers(store, texts) else {
                homeless = nil
                return true
            }  // then it is not here for ten minutes
            (numbers, isAwake) = (found, true)
        }
        // Your topics changed while it was reading.
        guard recorder.store === store, texts.isEmpty || broadLessons != nil else { return true }
        for item in items {
            // Blocked, or Save chats turned off, while it was reading.
            guard !recorder.blocked.contains(item.app), !item.isTalk || recorder.savesChats else {
                leftBySmall.insert(item.mark)
                continue
            }
            let ones = broadOnes(topics, notes)
            let no = Set(item.not ?? [])
            let found = numbers[item.mark]
            var fitting = found.map(lessons.topics(of:))?.filter { !no.contains($0) } ?? []
            if fitting.isEmpty {
                if onlyNarrow { continue }
                let ranked = found.map { broadLessons!.ranked($0) } ?? guessBroad(item).compactMap { ones[$0]?.id }
                fitting = ranked.first { !no.contains($0) }.map { [$0] } ?? []
            }
            guard !fitting.isEmpty else {
                leftBySmall.insert(item.mark)
                continue
            }  // you removed them
            try add(ones.compactMap { $0 }.filter { fitting.contains($0.id) }, store)
            guard
                try store.label(
                    item.mark, fitting, by: found == nil ? TopicLink.guess : TopicLink.small, sortedBy: topics,
                    isTalk: item.isTalk, count: item.count)
            else { return true }
            if item.isTalk, let index = talks.firstIndex(where: { $0.item.mark == item.mark }) {
                (talks[index].isUnsorted, talks[index].isGuess, talks[index].isWeak) = (
                    false, found == nil, Topic.isBroad(fitting[0])
                )
                // It gave no numbers for it, and would not the next time.
                if reads, found == nil { leftBySmall.insert(item.mark) }
            }
            if !reads { hasGuessed = true }
            hasSorted = true
        }
        return true
    }

    /// The numbers of the examples of the broad topics, and what follows from them. False if the small AI gave no
    /// answer.
    private func readSeeds(_ store: Store) async throws -> Bool {
        if seeds == nil, let saved = try store.seedNumbers(), saved.model == SmallModel.mark,
            saved.texts == broadExamples
        {
            seeds = saved.numbers
        }
        if seeds == nil {
            var all: [Data] = []
            while all.count < broadExamples.count {
                let next = Array(broadExamples.dropFirst(all.count).prefix(smallBatch))
                guard let numbers = await small.numbers(next), numbers.count == next.count else {
                    smallRetry = Date() + 600
                    return false
                }
                all += numbers
            }
            guard recorder.store === store else { return false }
            try store.save(SeedNumbers(model: SmallModel.mark, texts: broadExamples, numbers: all))
            seeds = all
        }
        if broadLessons == nil, let seeds {
            let topics = topics
            let ones = broadOnes(topics, notes).map { $0?.id }
            let new = await Task.detached(priority: .utility) { BroadLessons(seeds, [], ones) }.value
            if self.topics == topics { broadLessons = new }
        }
        return true
    }

    /// Only after it sorted something, so it is not woken up for this. False if there is nothing to learn now.
    private func learn(_ store: Store) async throws -> Bool {
        let hidden = recorder.blocked.union(alwaysBlocked)
        let chats = recorder.savesChats
        let topics = topics
        let notes = notes
        // What was sorted before there were numbers.
        if !toRead.isEmpty, mac().maySort(isMuch: true, settings) {
            let marks = Array(toRead.prefix(smallBatch))
            let old = try await Task.detached(priority: .utility) {
                try store.items(marks, hiding: hidden, withChats: chats)
            }.value
            guard try await readNumbers(store, old) != nil else { return true }
            unreadable.formUnion(Set(marks).subtracting(old.map(\.mark)))
            toRead.removeFirst(min(marks.count, toRead.count))
            if toRead.isEmpty { nextLesson = .distantPast }
            return true
        }
        guard needsLesson, Date() >= nextLesson, let seeds else { return false }
        nextLesson = Date() + 900  // your own choice does not wait for that
        let examples = try await Task.detached(priority: .utility) { try store.examples(withChats: chats) }.value
        toRead = examples.filter { $0.numbers == nil && !unreadable.contains($0.mark) }.map(\.mark)
        if !toRead.isEmpty, mac().maySort(isMuch: true, settings) { return true }
        let ones = broadOnes(topics, notes).map { $0?.id }
        let narrow = topics.map(\.id).filter { !Topic.isBroad($0) }
        let (new, broad) = await Task.detached(priority: .utility) {
            // For every narrow topic, the examples of the broad ones are something else. Not those of one whose place
            // yours took.
            let apart = zip(
                broadTopics.indices.flatMap { index in broadTopics[index].examples.map { _ in ones[index] } }, seeds
            ).filter { one, _ in one.map(Topic.isBroad) ?? true }.map(\.1)
            let unrelated = apart.map {
                SortedExample(mark: Data(), isTalk: false, topics: [], byYou: [], isYours: false, numbers: $0)
            }
            return (TopicLessons(examples + unrelated, topics: narrow), BroadLessons(seeds, examples, ones))
        }.value
        guard recorder.store === store, self.topics == topics else { return true }
        if !new.topics.isSubset(of: lessons.topics) { (looksAgain, homeless) = (true, nil) }
        (lessons, broadLessons, needsLesson, leftBySmall, isAwake) = (new, broad, !toRead.isEmpty, [], !toRead.isEmpty)
        return true
    }

    /// Reads and saves the numbers that are missing, and returns all. Nil if the small AI gave no answer.
    private func readNumbers(_ store: Store, _ items: [SortItem]) async throws -> [Data: Data]? {
        var known = try store.numbers(of: items.map(\.mark))
        let new = items.filter { known[$0.mark] == nil }
        guard !new.isEmpty else { return known }
        guard let numbers = await small.numbers(new.map(\.text)) else {
            smallRetry = Date() + 600
            return nil
        }
        guard recorder.store === store else { return nil }
        for (item, one) in zip(new, numbers)
        where !recorder.blocked.contains(item.app) && (!item.isTalk || recorder.savesChats) {
            try store.save(numbers: one, of: item.mark)
            known[item.mark] = one
        }
        return known
    }
}
