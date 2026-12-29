// PictureWords.swift: finds words that only a saved picture shows, such as a short note in the column beside a list of
// chats.
//
// PictureQueue.swift reads every picture in advance, with Apple Vision on this Mac. If a question comes before that is
// done, Ask narrows by site or app, person and day, and reads a few that fit at once. What was read is saved,
// encrypted, and goes with its moment, so that each picture is read once and search finds it afterwards. It is kept
// apart from the text of the moment, because it does not say who wrote what: it never becomes a message.

import CoreGraphics
import Foundation
import Synchronization

/// What reading one saved picture gave. Without a record it was not read.
struct PictureWords: Codable {
    enum Result: String, Codable {
        case read
        case secret  // a likely password, key or card number: none of its words are kept
        case damaged  // it could not be opened
    }

    var result: Result
    var beside: String?  // on a chat page, the column with the list of chats and notes, only if that is certain
    var words: String?  // all other words. Nil if there were none.
    var dots: Data?  // see tinyCopy
    var tries: Int?  // how often it could not be read, if there may be one more try
    var rules: Int?  // the version of the rules for secrets that its words were checked by

    /// It is not read again.
    var isDone: Bool { result != .damaged || (tries ?? mostTries) >= mostTries }
}
let mostTries = 2

extension PictureWords {
    /// All of it is checked, also what is not kept. The same check as before a moment is saved.
    init(_ lines: [PictureLine], of capture: Capture, dots: [UInt8]? = nil) {
        let hidden = hidePictureSecrets(lines, title: capture.title)
        let isSecret = hidden.isSecret
        let page = isSecret ? ("", "") : pageWords(hidden.lines, of: capture)
        self.init(
            result: isSecret ? .secret : .read, beside: page.0.isEmpty ? nil : page.0,
            words: page.1.isEmpty ? nil : page.1, dots: isSecret ? nil : dots.map { Data($0) },
            rules: pictureRulesVersion)
    }
}

/// What may be read right now.
struct PictureRules: Sendable, Equatable {
    var blocked: Set<String>, savesChats: Bool
}

struct PictureReader: Sendable {
    let store: Store
    var sending: ClaudeChoice?  // nil if all stays on this Mac

    /// Asked again before each picture, and before its words are saved. Nil stops the reading.
    var rules: @Sendable () async -> PictureRules?
    var isTired: @Sendable () -> Bool = {
        ProcessInfo.processInfo.isLowPowerModeEnabled
            || ProcessInfo.processInfo.thermalState.rawValue >= ProcessInfo.ThermalState.serious.rawValue
    }

    var read: @Sendable (CGImage) throws -> [PictureLine] = { try readLines($0) }

    /// For one question, however often it looks.
    var most: (pictures: Int, seconds: Double) { isTired() ? (3, 4) : (8, 10) }

    var pictures = 0, seconds = 0.0
    var left = 0  // that fit and were not read, after the last look
    var looked = false

    func mayRead(_ capture: Capture, _ rules: PictureRules) -> Bool {
        !isHidden(capture, blocked: rules.blocked) && (rules.savesChats || !mayBeChat(capture))
            // Such a picture also shows the list of other chats, and that has a switch of its own.
            && (sending.map { $0.sendsLists == true } ?? true || !mayBeChat(capture))
            && (sending?.sendsMail ?? true || !isMailOrAITalk(app: capture.bundleID, url: capture.url))
    }

    /// For the end of an answer: "not found" is not "was not there".
    var note: String? {
        guard looked, pictures + left > 0 else { return nil }
        return "I read \(pictures) saved \(pictures == 1 ? "picture" : "pictures") for this."
            + (left > 0 ? " \(left) more that fit \(left == 1 ? "was" : "were") not read. Ask me to look further." : "")
    }
}

extension Recorder {
    /// It stops when the saved data is closed, and while the settings need a check.
    func pictureReader(of store: Store, sending: ClaudeChoice? = nil) -> PictureReader {
        return PictureReader(store: store, sending: sending) { @MainActor [weak self] in
            guard let self, self.store === store, !needsCheck else { return nil }
            return PictureRules(blocked: blocked, savesChats: savesChats)
        }
    }
}

/// "Look through my Instagram screenshots for …" asks for words, and not to see a picture.
func asksInPictures(_ text: String) -> Bool {
    text.range(
        of:
            "\\b(through|search|scan|read|check)\\b.*\\bscreen ?shots?\\b|\\b(in|on|from) ([\\p{L}'’]+ ){0,4}screen ?shots?\\b",
        options: [.regularExpression, .caseInsensitive]) != nil
}

/// The words of one picture as pages of their own: the column beside the open chat, and all the rest.
func pictureHits(_ found: Found) -> [PageHit] {
    let key = placeKey(bundleID: found.capture.bundleID, url: found.capture.url) ?? "app " + found.capture.bundleID
    return [(found.capture.pictureBeside, true), (found.capture.pictureWords, false)].compactMap { words, isBeside in
        guard let words else { return nil }
        var capture = found.capture
        (capture.text, capture.aside, capture.pictureWords, capture.pictureBeside, capture.onlyNew) = (
            words, isBeside ? words : nil, nil, nil, nil
        )  // see PageHit.isBeside
        let name =
            isBeside
            ? "List beside the chat on \(siteName(capture.url) ?? capture.app)"
            : activityName(title: capture.title, url: capture.url) ?? capture.app
        return PageHit(
            id: "picture \(found.id) \(isBeside)", key: key, name: name + " (read from the picture)",
            moments: [Found(id: found.id, capture: capture)])
    }
}

/// The words of the page without what is above it. A browser also shows the names of other tabs, and those are never
/// saved.
/// Known limit: tabs that stand in a column at the side are not noticed. That needs to know where the page begins in
/// the picture.
func pageWords(_ lines: [PictureLine], of capture: Capture) -> (beside: String, words: String) {
    let page = pageLines(lines, of: capture)
    return (joined(page.beside), joined(page.words))
}

private func joined(_ some: [PictureLine]) -> String {
    some.map { clean($0.text) }.filter { !$0.isEmpty }.joined(separator: "\n")
}

func pageLines(_ lines: [PictureLine], of capture: Capture) -> (beside: [PictureLine], words: [PictureLine]) {
    var top = 1.0
    if browsers.contains(capture.bundleID) {
        let site = siteName(capture.url) ?? "\n"
        top =
            lines.filter { $0.box.midY > 0.7 && $0.text.lowercased().contains(site) }.map { Double($0.box.minY) }.min()
            ?? 0.8
    }
    let page = lines.filter { $0.box.midY < top }
    guard isChatPage(capture.url) else { return ([], page) }
    // The column is what lies left of a gap that no line crosses. The open chat right of it must have the words that
    // the app itself gave, and the column must not. In a narrow window the gap can be between the two sides of the
    // chat.
    for gap in stride(from: 0.5, through: 0.15, by: -0.01)
    where !page.contains(where: { $0.box.minX < gap && $0.box.maxX > gap }) {
        let left = page.filter { $0.box.maxX <= gap }
        let right = page.filter { $0.box.minX >= gap }
        guard left.count > 1, !right.isEmpty else { continue }
        if coverage(ofImageText: joined(right), byAppText: capture.text) >= 0.5,
            coverage(ofImageText: joined(left), byAppText: capture.text) < 0.34
        {
            return (left, right)
        }
    }
    return ([], page)
}

/// The lines with the most of the words, and those right above, under and beside each, as they stand on the page.
func linesNear(_ words: [String], _ lines: [PictureLine], most: Int = 16) -> [PictureLine] {
    let counts = lines.map { line in
        let low = clean(line.text).lowercased()
        return words.filter { find($0, in: low) != nil }.count
    }
    guard let best = counts.max(), best > 0 else { return [] }
    let hits = lines.indices.filter { counts[$0] == best }
    func isNear(_ a: CGRect, _ b: CGRect) -> Bool {
        let tall = max(a.height, b.height)
        let apart = max(a.minX, b.minX) - min(a.maxX, b.maxX)
        return abs(a.midY - b.midY) < tall * 3 && apart < 0.03
    }
    return lines.indices.filter { index in hits.contains { $0 == index || isNear(lines[$0].box, lines[index].box) } }
        .prefix(most).map { lines[$0] }
        .sorted {
            abs($0.box.midY - $1.box.midY) > min($0.box.height, $1.box.height) / 2
                ? $0.box.midY > $1.box.midY : $0.box.minX < $1.box.minX
        }
}

extension Capture {
    /// Most words of a picture are in the text that the app gave. Only a picture with other lines is worth a place in
    /// the results.
    var hasMoreInPicture: Bool {
        let known = clean([title, url ?? "", text].joined(separator: "\n")).lowercased()
        return [pictureBeside, pictureWords].compactMap { $0 }.contains {
            $0.split(separator: "\n").contains { $0.filter(\.isLetter).count > 2 && !known.contains($0.lowercased()) }
        }
    }
}

/// Nil if it takes longer. Vision can't be stopped, so it then finishes on its own and nobody uses the result.
func withTimeLimit<Value: Sendable>(
    _ seconds: Double, priority: TaskPriority? = nil, _ work: @escaping @Sendable () -> Value
) async -> Value? {
    let (stream, out) = AsyncStream<Value>.makeStream()
    Task.detached(priority: priority) {
        out.yield(work())
        out.finish()
    }
    let clock = Task {
        try? await Task.sleep(for: .seconds(seconds))
        out.finish()
    }
    defer { clock.cancel() }
    for await value in stream { return value }
    return nil
}

/// What one look found.
struct PictureLook {
    var fits: [Found] = []  // that were read, now or before, and have words
    var read: Set<Int64> = []  // those of them that were read now
    var now = 0, left = 0, alike = 0, secret = 0, failed = 0, isStopped = false

    /// For Search, where only two numbers matter.
    var shortly: String {
        (now == 0 ? "No more pictures could be read" : "Read \(now) more \(now == 1 ? "picture" : "pictures")")
            + (left > 0 ? ", \(left) still to go" : "") + "."
            + (secret == 0
                ? "" : " Words from \(secret) are left out, because of a likely password, key or card number.")
    }

    /// Every number is counted here, or a model would guess it.
    var inWords: String {
        let before = fits.count - read.count
        return "\(now) \(now == 1 ? "picture was" : "pictures were") read now"
            + (before == 0 ? "" : ", and \(before) before")
            + ". \(left) more that fit \(left == 1 ? "was" : "were") not read."
            + (alike == 0 ? "" : " Of these, \(alike) \(alike == 1 ? "looks" : "look") nearly like one that was read.")
            + (secret == 0
                ? ""
                : " \(secret) seemed to show a password, key or card number, so \(secret == 1 ? "its" : "their") words are left out.")
            + (failed == 0 ? "" : " \(failed) could not be read.") + (isStopped ? " The reading stopped early." : "")
    }
}

extension PictureReader {
    /// Reads a few pictures more: of this site or app, with this person, and from these days. At least one of them is
    /// needed, or `terms`, what you typed in Search. Its moments already have some of the words, such as the site, or
    /// it is the newest week.
    mutating func look(
        place: String = "", person: [String] = [], from: Date? = nil, to: Date? = nil, terms: [[String]] = []
    ) async throws -> PictureLook {
        guard let first = await rules() else { throw StoreError("Saved pictures can't be read now.") }
        looked = true
        let start = Date()
        let place = place.lowercased().filter { !$0.isWhitespace }
        var look = PictureLook()

        // 1. What fits, with what is known already.
        struct Candidate { var found: Found, page: String, matched: Int, gap: Double, isLate = false }
        let known = Dictionary(
            uniqueKeysWithValues: try store.readPictures().filter(\.picture.isDone).map { ($0.found.id, $0.picture) })
        let saved = try store.savedPictures()
        let week = 7 * 86_400.0
        var fits: [Candidate] = []
        // Known limit: without a day it opens every saved moment, about a second for 20,000. Use the word index once it
        // is here.
        try store.newestFirst(from: from.map { $0 - week } ?? .distantPast, to: to.map { $0 + week } ?? .distantFuture)
        { row in
            let capture = row.capture
            guard known[row.id] != nil || saved.contains(row.id), mayRead(capture, first) else { return true }
            let key = placeKey(bundleID: capture.bundleID, url: capture.url) ?? ""
            guard
                place.isEmpty || key.contains(place)
                    || capture.app.lowercased().filter({ !$0.isWhitespace }).contains(place)
            else { return true }
            var matched = !person.isEmpty && matches(person, in: searchable(capture)) ? 1 : 0
            if !terms.isEmpty {
                let text = searchable(capture)
                let counts = terms.map { term in term.filter { matches([$0], in: text) }.count }
                if zip(counts, terms).contains(where: { $0 == $1.count }) { return true }  // Search has it already
                matched = counts.max() ?? 0
                guard matched > 0 || capture.date > start - week else { return true }
            }
            guard matched > 0 || !terms.isEmpty || !place.isEmpty || from != nil || to != nil else { return true }
            let gap = max(
                0, from.map { $0.timeIntervalSince(capture.date) } ?? 0,
                to.map { capture.date.timeIntervalSince($0) } ?? 0)
            fits.append(
                Candidate(
                    found: row, page: key + "\n" + (capture.url ?? "") + "\n" + capture.title, matched: matched,
                    gap: gap))
            return true
        }
        if !terms.isEmpty, fits.contains(where: { $0.matched > 0 }) { fits.removeAll { $0.matched == 0 } }

        // 2. The best first: the person or the most words, then the days asked about, then one of each page before a
        // second one.
        fits.sort { (-$0.matched, $0.gap, $1.found.capture.date) < (-$1.matched, $1.gap, $0.found.capture.date) }
        look.fits = fits.map(\.found).filter { $0.capture.pictureWords != nil || $0.capture.pictureBeside != nil }
        var turns: [String: Int] = [:]
        var waiting = fits.filter { known[$0.found.id] == nil }.map { one in
            defer { turns[one.page, default: 0] += 1 }
            return (one: one, order: (-one.matched, one.gap > 0 ? 1 : 0, turns[one.page, default: 0], one.gap))
        }.sorted { $0.order < $1.order }.map(\.one)
        look.left = waiting.count

        // 3. Read a few.
        let limit = most
        var seen = known.values.filter { $0.result == .read }.compactMap { $0.dots.map(Array.init) }
        var next = 0
        func spent() -> Double { seconds + Date().timeIntervalSince(start) }
        while next < waiting.count, pictures < limit.pictures, spent() < limit.seconds, !Task.isCancelled {
            var one = waiting[next]
            next += 1
            guard let rules = await rules() else {
                look.isStopped = true
                break
            }
            guard mayRead(one.found.capture, rules) else { continue }
            let id = one.found.id
            var result = PictureWords(result: .damaged)
            do {
                let data: Data?
                do { data = try store.image(id: id) } catch let error as StoreError where error.mayPass {
                    throw error
                } catch { data = Data() }
                guard let data else {
                    look.left -= 1
                    continue
                }  // it made room for newer ones in the meantime
                if let image = openPicture(data) {
                    let dots = tinyCopy(image)
                    // A short note can change without a trace in the small copy. So this one is only read later, and
                    // not counted as read.
                    if !one.isLate, seen.contains(where: { looksTheSame($0, dots) }) {
                        one.isLate = true
                        waiting.append(one)
                        look.alike += 1
                        continue
                    }
                    let read = read
                    guard let done = await withTimeLimit(limit.seconds - spent(), { try? read(image) }) else {
                        look.isStopped = true
                        break
                    }
                    pictures += 1
                    guard let lines = done else {
                        look.failed += 1
                        continue
                    }
                    look.now += 1
                    seen.append(dots)
                    result = PictureWords(lines, of: one.found.capture, dots: dots)
                }
                // You may have blocked the app, or deleted the moment, while it was read.
                guard let rules = await self.rules() else {
                    look.isStopped = true
                    break
                }
                guard mayRead(one.found.capture, rules) else { continue }
                look.left -= 1
                if one.isLate { look.alike -= 1 }
                guard try store.save(result, of: id, read: data) else { continue }
            } catch {
                look.isStopped = true
                break
            }
            switch result.result {
            case .secret: look.secret += 1
            case .damaged: look.failed += 1
            case .read:
                guard result.words != nil || result.beside != nil else { continue }
                var capture = one.found.capture
                (capture.pictureWords, capture.pictureBeside) = (result.words, result.beside)
                look.fits.append(Found(id: id, capture: capture))
                look.read.insert(id)
            }
        }
        (seconds, left) = (spent(), look.left)
        return look
    }
}

/// The saved messages that ask for a password. The answer can be read in the picture of a chat window, without the
/// question in view.
struct PasswordQuestions {
    private var chats: [String: [[ChatMessage]]] = [:]  // each by the time, and as they were saved
    private var places: [String: [String: [ChatMessage]]] = [:]  // of each chat, by the words and by the minute
    private var asks: [String: [[Int]]] = [:]  // where the questions are in those
    private var near: [String: [Shown]] = [:]  // what was in an app, by half hours
    private let since: Date  // older windows are not here
    private let filed = Filed()

    /// The saved messages for one in a window. The next look at a chat has mostly the same ones, and to compare them
    /// takes the longest.
    private final class Filed {
        struct Key: Hashable { var chats: [String], text: String, sent: Date?, isMine: Bool }
        let known = Mutex<[Key: [ChatMessage]]>([:])
    }

    /// What was in an app at one time. Many pictures ask for the same ones, so the lines that ask for a password are
    /// looked for once.
    private final class Shown {
        let date: Date
        // `messages` of its chat that ask
        private(set) var isRead = false, asks: [String] = [], chat: String?, messages: [Conversation.Message] = []
        private var texts: [String], window: Capture?
        init(_ date: Date, _ texts: [String], _ window: Capture?) {
            (self.date, self.texts, self.window) = (date, texts, window)
        }

        func read() {
            defer { (isRead, texts, window) = (true, [], nil) }
            guard texts.contains(where: mayAskForPassword) else { return }
            // Its messages can be too new to be filed, and as a line of the window one also has its time and who wrote
            // it.
            if let open = window.flatMap({ conversation(in: $0, all: true) }) {
                (chat, messages) = (place(open), open.messages.filter { asksForPassword($0.text) })
            }
            asks = texts.flatMap { $0.components(separatedBy: "\n") }.filter(asksForPassword) + messages.map(\.text)
        }
    }

    init(_ messages: [Asked], _ windows: [Capture], since: Date) {
        self.since = since
        func add(_ app: String, _ date: Date, _ texts: [String], _ window: Capture? = nil) {
            near[app + " \(Self.slot(date))", default: []].append(Shown(date, texts, window))
        }
        for (key, chat) in Dictionary(grouping: messages, by: { $0.message.chat ?? "\n\($0.account)" }) {
            chats[key] = [
                chat.map(\.message).sorted { ($0.date, $0.id) < ($1.date, $1.id) },
                chat.map(\.message).sorted { $0.id < $1.id },
            ]
            let questions = Set(chat.filter { asksForPassword($0.message.text) }.map(\.message.id))
            asks[key] = chats[key]!.map { order in order.indices.filter { questions.contains(order[$0].id) } }
            for one in chat.map(\.message) {
                for place in [one.text] + (one.sent.map { [Self.minute($0)] } ?? []) {
                    places[key, default: [:]][place, default: []].append(one)
                }
            }
            for one in chat {
                for date in Set([one.message.date, one.message.seen]) { add(one.message.app, date, [one.message.text]) }
            }
        }
        for one in windows { add(one.bundleID, one.date, [one.text, one.aside ?? ""], one) }
    }

    private static func minute(_ date: Date, _ more: Double = 0) -> String {
        "\n\(((date.timeIntervalSince1970 / 60).rounded(.down) + more))"
    }

    private static func place(_ chat: Conversation) -> String { chat.isGroup ? "in " + chat.name : "with " + chat.key }
    private static func slot(_ date: Date) -> Int { Int((date.timeIntervalSince1970 / 1800).rounded(.down)) }

    /// Reads all of them now, because many pictures are checked at once, and those must not read. If it gets late
    /// before all are read, it is late for the pictures too, and then `mayBeAnswered` reads none either.
    func readAhead(isLate: () -> Bool) {
        _ = fourAtOnce(near.values.flatMap { $0 }) { if !$0.isRead, !isLate() { $0.read() } }
    }

    /// Can one of its words be the answer, or can nobody tell, also because it got late? Then none of them may go to a
    /// model.
    func mayBeAnswered(in capture: Capture, _ accounts: [Account], isLate: () -> Bool = { false }) -> Bool {
        guard mayBeChat(capture) else { return false }
        var sides: [[(text: String, apart: Double)]] = []
        let chat = conversation(in: capture)
        let keys =
            chat.map { chat in
                (chat.isGroup
                    ? [chat.name]
                    : accounts.filter { $0.service == chatService(capture) && !$0.isGroup && $0.key == chat.key }.map {
                        "\n\($0.id)"
                    }).filter { chats[$0] != nil }
            } ?? []
        // The saved messages that are in the window. The same one has the same words, or was sent less than a minute
        // apart.
        func filed(_ one: Conversation.Message) -> [ChatMessage] {
            let key = Filed.Key(chats: keys, text: one.text, sent: one.sent, isMine: one.isMine)
            if let known = self.filed.known.withLock({ $0[key] }) { return known }
            let found = keys.flatMap { key in
                ([one.text] + (one.sent.map { sent in [-1, 0, 1].map { Self.minute(sent, $0) } } ?? [])).flatMap {
                    places[key]![$0] ?? []
                }
            }.filter { $0.isSame(one) }
            self.filed.known.withLock { $0[key] = found }
            return found
        }
        let inWindow = Set((chat?.messages ?? []).flatMap(filed).map(\.id))
        // While a chat loads, only its name is there, or messages that are not saved yet.
        let isKnown = !inWindow.isEmpty
        for key in keys where isKnown {
            for (order, questions) in zip(chats[key]!, asks[key]!) {
                for ask in questions {
                    if isLate() { return true }
                    func isShown(_ index: Int) -> Bool { inWindow.contains(order[index].id) }
                    func side(_ some: [ChatMessage], _ shown: Int) -> [(text: String, apart: Double)] {
                        some.map {
                            (
                                $0.text,
                                min(
                                    abs($0.date.timeIntervalSince(order[shown].date)),
                                    abs($0.seen.timeIntervalSince(order[shown].seen)))
                            )
                        }
                    }
                    // From the question to the nearest message in the window, below and above it.
                    if let shown = (ask...min(order.count - 1, ask + 30)).first(where: isShown) {
                        sides.append(side(Array(order[ask..<max(shown, ask + 1)]), shown))
                    }
                    if let shown = (max(0, ask - 30)...ask).last(where: isShown) {
                        sides.append(side(order[min(shown + 1, ask)...ask].reversed(), shown))
                    }
                }
            }
        }
        let slot = Self.slot(capture.date)
        let around = (slot - 1...slot + 1).flatMap { near[capture.bundleID + " \($0)"] ?? [] }.filter {
            abs($0.date.timeIntervalSince(capture.date)) <= 1800
        }
        for one in around where !one.isRead {
            if isLate() { return true }
            one.read()
        }
        if let chat, isKnown {  // a question in it can be too new to be filed, here or in another window of it
            let asked =
                chat.messages.filter { asksForPassword($0.text) }
                + around.filter { $0.chat == Self.place(chat) }.flatMap(\.messages)
            sides += asked.filter { filed($0).isEmpty }.map { [($0.text, 0)] }
        }
        // Not known where it is in a saved chat, or the list of the others beside it: all that was in the app in the
        // half hour before and after.
        if !isKnown || capture.pictureBeside != nil {
            guard isKnown || !around.isEmpty && capture.date.addingTimeInterval(-1800) >= since else { return true }
            sides += Set(around.flatMap(\.asks)).map { [($0, 0)] }  // where it stood is not known
        }
        return !sides.isEmpty
            && isAnnounced(
                [capture.pictureBeside, capture.pictureWords].compactMap { $0 }.flatMap {
                    $0.components(separatedBy: "\n")
                }, around: sides, isLate: isLate)
    }
}

/// The same order as before. Each of the four takes every fourth, so the first ones are done first.
func fourAtOnce<One, Made>(_ all: [One], _ make: (One) -> Made) -> [Made] {
    let parts = Mutex<[Int: [Made]]>([:])
    DispatchQueue.concurrentPerform(iterations: 4) { part in
        let some = stride(from: part, to: all.count, by: 4).map { make(all[$0]) }
        parts.withLock { $0[part] = some }
    }
    let made = parts.withLock { $0 }
    return all.indices.map { made[$0 % 4]![$0 / 4] }
}

extension Library {
    /// Lets it look in pictures, and adds what was read before.
    /// `question` says which pictures are checked for passwords first, for as long as there is time.
    /// `later`: that goes on while Claude reads the question, and none of the words is here until `finishPictures`.
    mutating func use(
        _ reader: PictureReader, about question: String = "", checking limit: Duration = .seconds(1),
        later: Bool = false
    ) async throws {
        // A picture can show chats on any page
        guard reader.sending?.sendsChats ?? true, let rules = await reader.rules() else { return }
        pictures = reader
        checkingLimit = limit
        let saved = try reader.store.readPictures().map(\.found)
        let read = zip(saved, fourAtOnce(saved) { reader.mayRead($0.capture, rules) && $0.capture.hasMoreInPicture })
            .filter(\.1).map(\.0)
        guard later else { return check(read, about: question) }
        waiting = Task.detached { [self] in
            var library = self
            library.check(read, about: question)
            return library
        }
    }

    private mutating func check(_ read: [Found], about question: String) {
        let clock = SuspendingClock()
        let start = clock.now
        let end = start + checkingLimit - checked
        let ordered = Self.bestFirst(read, about: question)
        if questions == nil { questions = PasswordQuestions(messages, chatWindows, since: windowsSince) }
        let questions = questions!
        let accounts = people.flatMap(\.accounts)
        questions.readAhead { clock.now >= end }
        // As in `mayUse`: once it is late nobody knows, and then its words are left out.
        let held = fourAtOnce(ordered) { one in
            (
                is: mayBeChat(one.capture)
                    && (clock.now >= end || questions.mayBeAnswered(in: one.capture, accounts) { clock.now >= end }),
                isLate: clock.now >= end
            )
        }
        checked += start.duration(to: clock.now)
        unchecked += held.count { $0.is && $0.isLate }
        let good = Set(zip(ordered, held).filter { !$1.is }.map(\.0.id))
        addChecked(read.filter { good.contains($0.id) })
    }

    /// Those with a word of the question, and then the newest.
    static func bestFirst(_ read: [Found], about question: String) -> [Found] {
        let words = searchWords(question).filter { $0.count > 2 }.map(stem)
        return read.map { one in
            let text = [one.capture.pictureWords, one.capture.pictureBeside].compactMap { $0 }.joined(separator: "\n")
                .lowercased()
            // Ten times as fast as `contains`
            return (one: one, count: words.count { word in text.withCString { strstr($0, word) != nil } })
        }.sorted { ($0.count, $0.one.capture.date) > ($1.count, $1.one.capture.date) }.map(\.one)
    }

    /// Nothing in the chat says that one of its words is a password. After a second in all it is not known, and then it
    /// may not be used.
    mutating func mayUse(_ capture: Capture) -> Bool {
        guard mayBeChat(capture) else { return true }
        let clock = SuspendingClock()
        let start = clock.now
        let end = start + checkingLimit - checked
        guard start < end else {
            unchecked += 1
            return false
        }
        if questions == nil { questions = PasswordQuestions(messages, chatWindows, since: windowsSince) }
        let isHeld = questions!.mayBeAnswered(in: capture, people.flatMap(\.accounts)) { clock.now >= end }
        checked += start.duration(to: clock.now)
        if isHeld, checked >= checkingLimit { unchecked += 1 }
        return !isHeld
    }

    /// For Claude and Qwen, or they would say that it is not saved.
    var uncheckedInWords: String {
        unchecked == 0
            ? ""
            : " \(unchecked) saved \(unchecked == 1 ? "picture" : "pictures") of chats could not be checked for passwords in time, so the words in them were not looked through. Do not say that it is not saved. Say that not everything was looked through."
    }

    /// The best pictures that a lookup just found are read once more, now with the places of the lines: only what
    /// stands near the words goes to the model, and not the whole page. At most three for a question, and three
    /// seconds. Then the first words have to do.
    mutating func readCloser(_ results: some Sequence<String>, about question: String) async -> String? {
        guard let reader = pictures else { return nil }
        let words = searchWords(question).filter { $0.count > 2 }.map(Self.stem)
        let start = Date()
        var said: [String] = []
        for id in results.flatMap({ $0.matches(of: #/\[(p\d+)\]/#).map { String($0.1) } })
        where closer.count < 3 && !closer.contains(id) {
            guard let index = thing(id), let picture = things[index].picture,
                let moment = things[index].page?.moments.first
            else { continue }
            closer.insert(id)
            let read = reader.read
            guard let rules = await reader.rules(), reader.mayRead(moment.capture, rules),
                let data = try? reader.store.image(id: picture), let image = openPicture(data),
                let lines = await withTimeLimit(3 - Date().timeIntervalSince(start), { try? read(image) }) ?? nil
            else { continue }
            // The whole page is checked before some of its lines are chosen: the label of a password can be a line that
            // is not.
            let hidden = hidePictureSecrets(lines, title: moment.capture.title)
            guard !hidden.isSecret else { continue }
            // You may have blocked the app while it was read. The list beside a chat is another part than the chat.
            guard let now = await reader.rules(), reader.mayRead(moment.capture, now) else { continue }
            var plain = moment.capture
            if plain.aside != nil {
                (plain.text, plain.aside) = (
                    things.first { $0.picture == picture && $0.id != things[index].id }?.page?.moments[0].capture.text
                        ?? "", nil
                )
            }
            let parts = pageLines(hidden.lines, of: plain)
            let near = linesNear(words, moment.capture.aside == nil ? parts.words : parts.beside)
            let text = shown(near.map { clean($0.text) }, things[index])
            if !text.isEmpty {
                said.append("[\(id)] read again, only the lines near these words: “\(text.joined(separator: " / "))”")
            }
        }
        return said.isEmpty ? nil : said.joined(separator: "\n")
    }

    /// The lookup of Steps.swift.
    mutating func lookInPictures(_ arguments: [String: Any]) async -> String {
        guard var reader = pictures else { return "Saved pictures can't be read now." }
        func text(_ key: String) -> String { clean(arguments[key] as? String ?? "").lowercased() }
        for key in ["from", "to"] where !text(key).isEmpty && readTime(text(key)) == nil {
            return "“\(text(key))” is not a day. Write it like 2026-12-24."
        }

        var days = [nearYear(text("from")), nearYear(text("to"))]
        if !days.contains("") { days.sort() }
        let place = text("place")
        let person = searchWords(text("person"))
        let words = searchWords(text("words"))
        guard !place.isEmpty || !person.isEmpty || days != ["", ""] else {
            return "Give a site or app, a person or a day, because only a few pictures can be read."
        }
        let look: PictureLook
        do {
            look = try await reader.look(
                place: place, person: person, from: readTime(days[0]), to: readTime(days[1], endOfDay: true))
        } catch { return "The saved pictures could not be looked through. \(error.localizedDescription)" }
        pictures = reader
        checked = .zero  // a second of its own, for the few that were read now
        for one in look.fits where look.read.contains(one.id) { add(one) }

        var hits: [String] = []
        var others: [String] = []
        for one in look.fits {
            let lines = pictureLines(one.id, words)
            let good = lines.filter(\.has).map(\.text)
            hits += good
            if good.isEmpty, look.read.contains(one.id) { others += lines.map(\.text) }
        }

        var said = look.inWords + uncheckedInWords
        if hits.isEmpty {
            said +=
                "\nNone of the pictures that were read has these words. That does not mean that it was not there: say how many were read and how many are left, and that the user can ask you to look further."
        } else {
            said += "\nWith these words:\n" + hits.prefix(8).joined(separator: "\n")
        }
        if !others.isEmpty {
            said +=
                (isSending
                    ? "\nThe others. Open one with “about” for the lines near those words:\n"
                    : "\nThe others. Open one to read all of it:\n") + others.joined(separator: "\n")
        }
        return said
            + "\nThe words are read from pictures, so letters can be wrong, and who wrote what is not known. In your answer say that it is from a saved picture."
    }
}
