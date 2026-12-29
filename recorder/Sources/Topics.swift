// Topics.swift: sorts what you had open into your own topics.
//
// A topic is a name and a line that says what belongs to it. If you allow it, Claude sorts new items in groups and
// names new topics, see ClaudeTopics.swift. What Claude may not have, or while it is not there, the small AI on this
// Mac sorts, see SmallSorter.swift.
// The same page is asked about once. Your own choice always wins. Blocked apps and hidden windows are never read, and
// likely secrets are hidden first. TopicCare.swift makes, merges and removes topics. The wordings are in
// TopicPrompts.swift.

import AppKit
import IOKit.ps

struct Topic: Codable, Identifiable, Hashable, Sendable {
    var id: Int
    var name: String
    var about: String
    var madeOn: Date?  // when Mycelium made it. Nil for yours and the first ones.
    var isKept: Bool?  // you renamed, kept or corrected it, so it counts as yours
    var fromChats: Bool?, fromMail: Bool?  // made with the help of chats, or of mail or AI talks

    /// Its name can say what those were about, so Claude gets it only while they are included.
    var isPrivate: Bool { fromChats == true || fromMail == true }

    /// Mycelium may merge or remove only these by itself.
    var isMade: Bool { madeOn != nil && isKept != true }

    /// "chess" is shown as "Chess".
    var shownName: String { name.prefix(1).uppercased() + name.dropFirst() }
}

let mostTopics = 20
let mostMade = 20  // yours, and those that Mycelium made
let firstTopics = [
    ("chess", "Chess: games, openings, tactics, endgames, players and tournaments"),
    ("cooking", "Cooking and recipes: preparing food, ingredients, baking and kitchen technique"),
    ("travel", "Planning a trip: flights, hotels, visas, trains, sights and packing"),
    ("football", "Football (soccer): matches, teams, players, transfers and scores"),
    ("flat", "Finding a flat to rent: listings, viewings, rent, deposit, landlord and lease"),
    ("coding", "Programming: writing software, code, bugs, libraries and developer tools"),
    ("maths", "Learning maths: algebra, calculus, geometry, statistics, exercises and exams"),
    ("fitness", "Exercise and fitness: gym workouts, running, strength, stretching and recovery"),
].enumerated().map { Topic(id: $0 + 1, name: $1.0, about: $1.1) }

/// One topic of an item, and who said so.
struct TopicLink: Codable, Equatable, Sendable {
    static let you = "you", small = "the small AI", guess = "a guess from its website or app",
        parents = ["channel", "website", "app", "chat"]
    var topic: Int
    var by: String?  // "you", "Claude", the small AI, where it was taken from, or nil for Qwen, which sorted before
    var isFromParent: Bool { by.map(Self.parents.contains) ?? false }
}

/// The topics of one item. Without one it still has to be sorted, unless you chose that.
/// An older version of the app reads only the first three fields. With one topic, nothing else is written.
struct TopicLabel: Codable, Equatable, Sendable {
    var topic: Int?
    var isChosen: Bool  // by you
    var by: String?  // "Claude", where it was taken from, or nil for Qwen
    var links: [TopicLink]?  // if there is more than that one. Also those of removed topics, for Restore.
    var not: [Int]?  // you said that it does not belong there

    /// What it is about, if it fits no topic. "" if that is nothing in particular. See TopicCare.swift.
    var subject: String?
    var read: Int?  // how many messages a piece of a chat had when it was sorted

    /// Every link that is saved.
    var all: [TopicLink] { links ?? topic.map { [TopicLink(topic: $0, by: isChosen ? TopicLink.you : by)] } ?? [] }
    var topics: [Int] { all.map(\.topic) }

    /// Only a first answer: Claude may look at it. A guess is also looked at by the small AI.
    var isSmall: Bool {
        [by].contains(TopicLink.small) || all.contains { $0.by == TopicLink.small || $0.by == TopicLink.guess }
    }

    var isGuess: Bool { !all.isEmpty && all.allSatisfy { $0.by == TopicLink.guess } }

    /// The label with only this topic.
    func only(_ topic: Int) -> TopicLabel? { all.first { $0.topic == topic }.map { TopicLabel([$0]) } }
}

extension TopicLabel {
    /// `gone` are links to topics that are removed. `isNone` is your own "no topic".
    init(_ links: [TopicLink], gone: [TopicLink] = [], not: [Int] = [], isNone: Bool = false, by: String? = nil) {
        let links = links.filter { $0.by == TopicLink.you } + links.filter { $0.by != TopicLink.you }
        let first = links.first
        self.init(
            topic: first?.topic, isChosen: first?.by == TopicLink.you || isNone && links.isEmpty,
            by: first == nil ? by : first!.by == TopicLink.you ? nil : first!.by,
            links: links.count + gone.count > (gone.isEmpty ? 1 : 0) ? links + gone : nil, not: not.isEmpty ? nil : not)
    }
}

/// Which topic a saved number stands for now: itself, the one it was merged into, or none if it was removed.
struct TopicMap: Sendable {
    private var ids: [Int: Int]

    init(_ topics: [Topic], _ removed: [RemovedTopic]) {
        ids = Dictionary(topics.map { ($0.id, $0.id) }) { $1 }
        let into = Dictionary(removed.compactMap { one in one.into.map { (one.topic.id, $0) } }) { $1 }
        for start in into.keys where ids[start] == nil {
            var id = start
            var steps = 0
            while ids[id] == nil, let next = into[id], steps < into.count { (id, steps) = (next, steps + 1) }
            if let end = ids[id] { ids[start] = end }
        }
    }

    subscript(_ id: Int) -> Int? { ids[id] }

    /// The links that count now, each topic once. A broad one stays saved behind another one, and counts again if that
    /// goes.
    func links(of label: TopicLabel) -> [TopicLink] {
        var seen: Set<Int> = []
        let all = label.all.compactMap { link in self[link.topic].map { TopicLink(topic: $0, by: link.by) } }.filter {
            seen.insert($0.topic).inserted
        }
        return all.allSatisfy { Topic.isBroad($0.topic) }
            ? all : all.filter { !Topic.isBroad($0.topic) || $0.by == TopicLink.you }
    }

    /// True if no narrow topic fits it.
    func isOnlyBroad(_ label: TopicLabel) -> Bool { links(of: label).allSatisfy { Topic.isBroad($0.topic) } }

    /// It has no topic, and that is not your choice.
    func isHomeless(_ label: TopicLabel) -> Bool { links(of: label).isEmpty && !isChosen(label) }

    /// Only the small AI looked at it, and found only a broad one.
    func isWeak(_ label: TopicLabel) -> Bool {
        label.isSmall && !isHomeless(label) && isOnlyBroad(label) && !isChosen(label)
    }

    /// True if your own choice counts, so that no AI sorts it again.
    func isChosen(_ label: TopicLabel) -> Bool {
        let links = links(of: label)
        return links.isEmpty ? label.isChosen && label.topic == nil : links.contains { $0.by == TopicLink.you }
    }

    /// The label as the screens show it. Nil if all its topics are gone and it was not sorted again yet.
    func shown(_ label: TopicLabel) -> TopicLabel? {
        let links = links(of: label)
        if links.isEmpty, label.topic != nil { return nil }
        return TopicLabel(links, not: (label.not ?? []).compactMap { self[$0] }, isNone: label.isChosen, by: label.by)
    }

    /// The label after AI sorted the item. Yours stay, and so does what the AI was not asked about: `offered` are the
    /// topics it could choose from.
    func sorted(_ old: TopicLabel?, into topics: [Int], by: String?, offered: Set<Int>) -> TopicLabel {
        let old = old ?? TopicLabel(topic: nil, isChosen: false)
        let no = Set((old.not ?? []).compactMap { self[$0] })
        var links = old.all.filter { link in
            self[link.topic].map { link.by == TopicLink.you || !offered.contains($0) && !link.isFromParent } ?? false
        }
        for topic in topics
        where !no.contains(topic) && !links.contains(where: { self[$0.topic] == topic }) && links.count < mostPerItem {
            // A link that came along with a merged topic keeps its number, so that the merge can be undone.
            links.append(
                TopicLink(topic: old.all.first { self[$0.topic] == topic && $0.topic != topic }?.topic ?? topic, by: by)
            )
        }
        // You took it out of what it says now, so it keeps what it had.
        if links.isEmpty, !topics.isEmpty {
            links = old.all.filter { self[$0.topic].map { !no.contains($0) } ?? false }
        }

        var new = TopicLabel(links, gone: old.all.filter { self[$0.topic] == nil }, not: old.not ?? [], by: by)
        if isOnlyBroad(new) { new.subject = old.subject }
        return new
    }

    /// The label after your own choice. Nil is "no topic". Three of yours are the most: another one changes nothing.
    func chosen(_ old: TopicLabel?, _ topic: Int?, _ isIn: Bool) -> TopicLabel {
        let old = old ?? TopicLabel(topic: nil, isChosen: false)
        let gone = old.all.filter { self[$0.topic] == nil }
        guard let topic else { return TopicLabel([], gone: gone, isNone: true) }
        var links = old.all.filter { self[$0.topic] != nil && self[$0.topic] != topic }
        var not = (old.not ?? []).filter { self[$0] != topic }
        if isIn {
            if links.count >= mostPerItem {
                guard let last = links.lastIndex(where: { $0.by != TopicLink.you }) else { return old }
                links.remove(at: last)
            }
            links.append(TopicLink(topic: topic, by: TopicLink.you))
        } else {
            not.append(topic)
        }
        return TopicLabel(links, gone: gone, not: not)
    }
}

/// A topic as it can be saved: one line each, a name of its own, and not "none", which stands for no topic.
func tidyTopic(_ topic: Topic, among others: [Topic]) throws -> Topic {
    func tidy(_ text: String, _ limit: Int) -> String {
        let line = String(
            String.UnicodeScalarView(
                clean(text).unicodeScalars.map { $0.properties.generalCategory == .control ? " " : $0 }))
        return String(line.prefix(limit)).trimmingCharacters(in: .whitespaces)
    }

    var new = topic
    (new.name, new.about) = (tidy(topic.name, 40), tidy(topic.about, 200))
    guard !new.name.isEmpty else { throw StoreError("A topic needs a name.") }
    guard new.name.lowercased() != "none" else { throw StoreError("“none” cannot be the name of a topic.") }
    guard !others.contains(where: { $0.id != new.id && $0.name.lowercased() == new.name.lowercased() }) else {
        throw StoreError("There already is a topic called “\(new.name)”.")
    }
    return new
}

/// True if the words you searched for are the name of the topic. "Math" is also "maths".
func isName(_ words: [String], of topic: Topic) -> Bool {
    func short(_ words: [String]) -> String {
        words.joined(separator: " ").replacingOccurrences(of: "s$", with: "", options: .regularExpression)
    }
    return !words.isEmpty && short(words) == short(searchWords(topic.name))
}

// MARK: - What an AI gets

/// A page, or a piece of a chat.
struct SortItem: Equatable, Sendable {
    var mark: Data, text: String, app: String, date: Date  // the title and the website or app, or the messages
    var isTalk = false, isChat = false, isMail = false  // mail, or a talk with an AI app
    var place: String?  // the website, or "app " and its ID
    var not: [Int]?  // you said that it does not belong there
    var subject: String?  // see TopicCare.swift
    var count: Int?  // the messages in a piece of a chat
    var begin: Date?  // of a piece of a chat: when the first message was written, or long ago if that is not known
    var end: Date?, words: String?  // of a page: some of its text, only for Claude and only if the title says little
}

extension Visit {
    private var words: String? { kind == .search || kind == .channel ? detail ?? title : title }

    /// Nil if there is nothing to sort by, and for chats.
    var sortingText: String? {
        guard kind != .chat, let words, !words.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return nil
        }
        return hideSecrets(words).split(whereSeparator: \.isNewline).joined(separator: " ").prefix(300) + "\n"
            + placeName
    }

    /// The same for the same page. Counters and clocks in a title do not make it another one.
    var topicKey: String {
        let words = words ?? ""
        let letters = words.filter(\.isLetter)
        return place + "\n" + (letters.isEmpty ? words : letters)
    }
}

// MARK: - When

struct SortingSettings: Codable, Equatable {
    var isOn = true
    var onlyCharging = false  // for the small AI
    var mostPerDay: Double?  // dollars for Claude. Nil is `mostForNews`.
}

/// What decides whether this is a good moment for the small AI to work in the background.
struct MacState {
    var isCharging = true, battery: Double? = 1, isLidOpen = true, isLowPower = false
    var heat = ProcessInfo.ThermalState.nominal

    /// `isMuch` is for reading many older items at once.
    func maySort(isMuch: Bool = false, _ settings: SortingSettings) -> Bool {
        settings.isOn && isLidOpen && !isLowPower && (heat == .nominal || heat == .fair)
            && (isCharging || !settings.onlyCharging && (battery ?? 1) >= (isMuch ? 0.5 : 0.2))
    }

    static var now: MacState {
        var state = MacState(
            isLowPower: ProcessInfo.processInfo.isLowPowerModeEnabled, heat: ProcessInfo.processInfo.thermalState)
        if let power = IOPSCopyPowerSourcesInfo()?.takeRetainedValue() {
            state.isCharging =
                IOPSGetProvidingPowerSourceType(power)?.takeUnretainedValue() as String? == kIOPSACPowerValue
            for source in (IOPSCopyPowerSourcesList(power)?.takeRetainedValue() as? [CFTypeRef]) ?? [] {
                guard let about = IOPSGetPowerSourceDescription(power, source)?.takeUnretainedValue() as? [String: Any],
                    about[kIOPSTypeKey] as? String == kIOPSInternalBatteryType,
                    let left = about[kIOPSCurrentCapacityKey] as? Double,
                    let full = about[kIOPSMaxCapacityKey] as? Double, full > 0
                else { continue }
                state.battery = left / full
            }
        }
        let root = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPMrootDomain"))
        defer { IOObjectRelease(root) }
        // A Mac without a lid does not have this.
        state.isLidOpen =
            IORegistryEntryCreateCFProperty(root, "AppleClamshellState" as CFString, kCFAllocatorDefault, 0)?
            .takeRetainedValue() as? Bool != true
        return state
    }
}

// MARK: - The worker

/// It keeps nothing itself: what waits is marked in the database.
@MainActor
final class Sorter: ObservableObject {
    @Published private(set) var topics: [Topic] = []
    @Published private(set) var changes = 0
    @Published private(set) var problem: String?
    var settings = SortingSettings() {
        didSet {
            // What was opened while sorting was off is not new.
            guard settings.isOn, !oldValue.isOn, claude?.choice?.sortsTopics == true else { return }
            since = Date()
            do { try recorder.store?.markWaitingAsOld() } catch {
                (claudeRest, claudeNote) = (.distantFuture, error.localizedDescription)
            }
        }
    }
    let recorder: Recorder
    let small: SmallAI
    let mac: () -> MacState
    private let isAsking: () -> Bool
    // For ClaudeTopics.swift.
    let claude: ClaudeSettings?, send: ClaudeSend
    @Published var older: OlderRun?
    @Published var claudeNote: String?
    var since: Date?  // your last yes, saved with the settings

    /// Saves `older` and `spentToday` with the other settings.
    var saveSpent: () throws -> Void = {}
    @Published var spentToday = SpentToday()
    var olderItems: [SortItem]?, halves: [(items: [SortItem], isOlder: Bool)] = [], askedOnce: Set<Data> = [],
        leftByClaude: Set<Data> = [], unnamedOnce: Set<String> = []
    var waitsSince: Date?, claudeRest = Date.distantPast, newRest = Date.distantPast, failures = 0, unread = 0,
        choices = 0
    // For TopicCare.swift.
    @Published var notes = TopicNotes()
    var nextCare = Date.distantPast, nextParents = Date.distantPast, hasSorted = true

    /// The items with only a subject, nil if they have to be read again
    var loose: [SortItem]?, takenNames: Set<String> = [], peopleNames: Set<String> = [], looseWithChats = false
    var talks: [WaitingTalk] = []
    private var nextTalks = Date.distantPast
    // For SmallSorter.swift.
    var lessons = TopicLessons([], topics: []), needsLesson = true, nextLesson = Date.distantPast,
        smallRetry = Date.distantPast
    var toRead: [Data] = [], unreadable: Set<Data> = [], leftBySmall: Set<Data> = []
    var seeds: [Data]?, broadLessons: BroadLessons?, isAwake = false, looksAgain = false, hasGuessed = false
    var homeless: Homeless?  // nil if they have to be looked for
    private var isBusy = false, hasNews = false, lastNews = Date.distantPast, runProblem: String?

    init(
        recorder: Recorder, small: SmallAI = .none, claude: ClaudeSettings? = nil,
        send: @escaping ClaudeSend = sendToClaude, mac: @escaping () -> MacState = { .now },
        isAsking: @escaping () -> Bool
    ) {
        (self.recorder, self.small, self.claude, self.send, self.mac, self.isAsking) = (
            recorder, small, claude, send, mac, isAsking
        )
    }

    func load() {
        do {
            (topics, notes, problem) = (
                try recorder.store?.topics() ?? [], try recorder.store?.topicNotes() ?? TopicNotes(), nil
            )
        } catch { problem = error.localizedDescription }
        nextTalks = .distantPast
        (loose, lessons, needsLesson, nextLesson) = (nil, TopicLessons([], topics: []), true, .distantPast)
        (toRead, unreadable, leftBySmall, homeless, seeds, broadLessons) = ([], [], [], nil, nil, nil)
        changes += 1
    }

    /// Sorts what waits, until nothing is left or it has to pause. New items go to Claude first, if you allow that.
    func run() async {
        guard !isBusy, let store = recorder.store else { return }
        isBusy = true
        defer { isBusy = false }
        do {
            try await Task.detached(priority: .utility) { try store.fileOldVisits() }.value
            while recorder.store === store {
                if isAsking() {
                    try await Task.sleep(for: .milliseconds(500))
                    continue
                }  // a question goes first
                if try await sortWithClaude(store) {
                    news()
                    continue
                }
                if try await sortLightly(store) {
                    news()
                    continue
                }
                if try await care(store) {
                    news()
                    continue
                }
                break
            }
            if problem != nil, problem == runProblem { problem = nil }  // this time it worked
        } catch {
            // Deleting all data closes the store under us, which is not a problem.
            if recorder.store === store {
                problem = error.localizedDescription
                runProblem = problem
            }
        }
        tell()
    }

    func readTalks(_ store: Store) async throws {
        if !recorder.savesChats { talks = [] }
        guard Date() >= nextTalks else { return }
        guard recorder.savesChats else {
            nextTalks = Date() + 120
            try store.forgetGoneTalks()
            return
        }
        let hidden = recorder.blocked.union(alwaysBlocked)
        nextTalks = Date() + 120
        talks = try await Task.detached(priority: .utility) { try store.fileTalks(hiding: hidden) }.value
    }

    /// Broad topics that are needed now, and were not there yet.
    func add(_ needed: [Topic], _ store: Store) throws {
        let new = needed.filter { one in one.isBroad && !topics.contains { $0.id == one.id } }
        guard !new.isEmpty else { return }
        try store.save(topics + new)
        topics += new
    }

    private func news() {
        hasNews = true
        tell(every: 10)
    }

    /// The screens read everything again after news, so with much to sort they hear it only now and then.
    private func tell(every seconds: Double = 0) {
        guard hasNews, Date().timeIntervalSince(lastNews) >= seconds else { return }
        (hasNews, lastNews) = (false, Date())
        changes += 1
    }

    /// Adds a topic (with the ID 0) or changes one.
    func save(_ topic: Topic) {
        change { topics in
            var topic = topic
            if topic.id == 0 {
                guard topics.filter({ !$0.isMade && !$0.isBroad }).count < mostTopics else {
                    throw StoreError("There can be \(mostTopics) topics at most.")
                }
                topic.id = notes.nextID(topics)
            } else if topic.madeOn != nil {
                topic.isKept = true
            }
            topic = try tidyTopic(topic, among: topics)
            if let index = topics.firstIndex(where: { $0.id == topic.id }) {
                topics[index] = topic
            } else {
                topics.append(topic)
            }
        }
    }

    /// Its items keep their links, unseen, until it is gone for good. So Restore brings back all of them.
    func remove(_ topic: Topic) {
        var notes = notes
        notes.remove(topic, byYou: true)
        change(notes) { $0.removeAll { $0.id == topic.id } }
    }

    /// Also undoes a merge.
    func restore(_ one: RemovedTopic) {
        var notes = notes
        var topic = one.topic
        notes.removed.removeAll { $0.id == one.id }
        let names = notes.names(of: topic)
        notes.never.removeAll(where: names.contains)
        notes.same[nameCore(topic.name).joined(separator: " ")] = topic.id
        // Or it would be merged or removed again tomorrow.
        if topic.madeOn != nil { topic.isKept = true }
        if let into = one.into { notes.apart.append([topic.id, into]) }
        change(notes) { topics in topics.append(try tidyTopic(topic, among: topics)) }
    }

    /// Only for a topic that Mycelium made: from now on it is yours.
    func keep(_ topic: Topic) {
        change { topics in
            if let index = topics.firstIndex(where: { $0.id == topic.id }) { topics[index].isKept = true }
        }
    }

    /// Your answer to "these two look the same".
    func answer(_ pair: TopicPair, merge: Bool) {
        var notes = notes
        notes.pairs.removeAll { $0 == pair }
        if merge, let topic = topics.first(where: { $0.id == pair.from }) {
            notes.remove(topic, byYou: false, into: pair.into)
        } else {
            notes.apart.append([pair.from, pair.into])
        }
        change(notes) { topics in if merge { topics.removeAll { $0.id == pair.from } } }
    }

    private func change(_ notes: TopicNotes? = nil, _ edit: (inout [Topic]) throws -> Void) {
        do {
            var new = topics
            try edit(&new)
            try recorder.store?.save(new, notes: notes)
            load()
        } catch { problem = error.localizedDescription }
        Task { await run() }
    }

    /// Nil is "no topic". Counts for every visit to the page.
    func choose(_ topic: Int?, _ isIn: Bool = true, for visit: Visit) {
        choose(topic) { try $0.choose(topic, isIn, for: visit) }
    }

    func choose(_ topic: Int?, _ isIn: Bool = true, for talk: Talk) {
        choose(topic) { try $0.choose(topic, isIn, for: talk) }
    }

    private func choose(_ topic: Int?, _ save: (Store) throws -> Void) {
        do {
            if let store = recorder.store { try save(store) }
            (problem, loose, needsLesson, nextLesson, homeless) = (nil, nil, true, .distantPast, nil)
        } catch { problem = error.localizedDescription }
        // You put something in it or took it out, so it is yours now.
        if let topic = topics.first(where: { $0.id == topic }), topic.isMade { keep(topic) }
        changes += 1
        Task { await run() }  // what you took out of its only topic gets the next best
    }
}
