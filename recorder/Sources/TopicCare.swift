// TopicCare.swift: makes new topics, merges those that are the same, removes those that are over, and hands topics
// down.
//
// Claude only suggests. Whether something happens is decided by the rules here:
// - Every item that fits no topic can have a subject. When 5 different items have the same one, Claude is asked for a
//   name and a
//   description, and it becomes a topic, if the name is not taken and it is not another name for a topic that is there.
// - Only topics that Mycelium made itself, and that you never touched, are merged or removed without asking you. If two
//   of them share 5
//   items, and 60% of the smaller one, Claude is asked once if they are the same. Without Claude it is only a suggestion to you.
// - A topic goes when nothing new came for 60 days and it has fewer than 10 items. What is in it always stays.
// - What was removed or merged can be restored for 30 days.

import Foundation

struct RemovedTopic: Codable, Equatable, Identifiable, Sendable {
    var topic: Topic
    var date: Date
    var byYou: Bool
    var into: Int?  // merged into this one
    var id: Int { topic.id }
}

/// Two topics that look the same. The first would go into the second.
struct TopicPair: Codable, Equatable, Hashable, Sendable { var from: Int, into: Int }

/// What Mycelium must remember about topics, next to the topics themselves.
struct TopicNotes: Codable, Equatable, Sendable {
    var removed: [RemovedTopic] = []
    var never: [String] = []  // names of topics that you removed: they are not made again
    var pairs: [TopicPair] = []  // waiting for your answer
    var apart: [[Int]] = []  // two topics that are not the same, as you or Claude said
    var same: [String: Int] = [:]  // subjects that are another name for a topic

    /// Never the number of a removed topic, because its items still have that.
    func nextID(_ topics: [Topic]) -> Int {
        ((topics.map(\.id) + removed.map(\.id)).filter { $0 < firstBroad }.max() ?? 0) + 1
    }

    /// Every name that a topic had, so that it does not come back under another one.
    func names(of topic: Topic) -> [String] {
        [topic.name] + (topic.isBroad ? [broadTopics[topic.id - firstBroad].name] : [])
            + same.filter { $0.value == topic.id }.keys
    }

    mutating func remove(_ topic: Topic, byYou: Bool, into: Int? = nil, now: Date = Date()) {
        removed.append(RemovedTopic(topic: topic, date: now, byYou: byYou, into: into))
        pairs.removeAll { [$0.from, $0.into].contains(topic.id) }
        if byYou { for name in names(of: topic) where !never.contains(name) { never.append(name) } }
        if let into { same = same.mapValues { $0 == topic.id ? into : $0 } }
    }
}

let fewestItems = 5
let mostUsed = 15
let mostTitles = 5
let quietDays = 60.0
let fewItems = 10
let restoreDays = 30.0

struct TopicSize: Sendable { var items: Set<Data> = [], last = Date.distantPast }

// MARK: - Rules

private let fillers: Set<String> = [
    "tool", "app", "stuff", "thing", "topic", "video", "site", "website", "page", "general", "my", "the", "a", "an",
    "and", "of", "for", "about", "in", "on", "to",
]

/// "AI", "AI tools" and "AI apps" are one name.
func nameCore(_ name: String) -> [String] {
    let words = name.lowercased().split { !$0.isLetter && !$0.isNumber }.map {
        $0.count > 3 && $0.hasSuffix("s") && !$0.hasSuffix("ss") ? String($0.dropLast()) : String($0)
    }
    let left = words.filter { !fillers.contains($0) }
    return (left.isEmpty ? words : left).sorted()
}

func isNearlySame(_ one: String, _ other: String) -> Bool {
    one.lowercased() == other.lowercased() || !nameCore(one).isEmpty && nameCore(one) == nameCore(other)
}

private let noSubjects: Set<String> = [
    "new", "news", "setting", "chat", "mail", "email", "television", "tv", "code", "message", "hobby", "skill",
    "language", "job", "pet", "plan", "tip", "life", "none", "other", "misc", "miscellaneou",
    "entertainment", "social media", "delivery", "errand", "small talk", "work", "school", "search", "internet", "web",
    "computer", "phone", "system",
]

/// If a topic cannot have this name. `others` are the names of websites, apps and people.
func isTaken(_ name: String, _ topics: [Topic], _ notes: TopicNotes, others: Set<String>) -> Bool {
    let core = nameCore(name)
    return (topics.map(\.name) + broadTopics.map(\.name) + notes.removed.map(\.topic.name) + notes.never).contains {
        isNearlySame($0, name)
    } || others.contains(name.lowercased())
        || core.allSatisfy { noSubjects.contains($0) || fillers.contains($0) } || noSubjects.contains(name.lowercased())
}

/// Websites and apps where everything can be. What is there says nothing about the rest.
func isBroad(_ place: Place) -> Bool {
    let known = ["github.com", "gitlab.com", "stackoverflow.com", "overleaf.com", "figma.com"]
    if known.contains(place.key) { return false }
    return [.social, .video, .web, .news, .shopping, .productivity].contains(place.category)
        || place.key.hasSuffix("wikipedia.org") || showsWebsites(String(place.key.dropFirst(4)))
        || ["app com.apple.finder", "app com.apple.Preview", "app com.apple.TextEdit", "app com.apple.Notes"].contains(
            place.key)
}

/// The topics that most items of a channel, website or chat have. `items` is what each of them has, and empty for none.
func sharedTopics(_ items: [[Int]]) -> [Int] {
    guard items.count >= fewestItems else { return [] }
    var counts: [Int: Int] = [:]
    for topics in items { for topic in Set(topics) { counts[topic, default: 0] += 1 } }
    return counts.filter { $0.value * 2 > items.count }.sorted { ($0.value, $1.key) > ($1.value, $0.key) }.map(\.key)
        .prefix(mostPerItem).map { $0 }
}

/// Why something has no topic yet.
enum WhyNot: String, CaseIterable, Sendable {
    case waiting = "Waits for its turn"
    case unsorted = "Sorting is off"
}

// MARK: - The work

extension Sorter {
    /// When nothing is left to sort. True if there is news, and maybe more to sort. This needs no AI.
    func care(_ store: Store) async throws -> Bool {
        let hidden = recorder.blocked.union(alwaysBlocked)
        if try await grow(store) { return true }
        if hasSorted, Date() >= nextParents {
            (hasSorted, nextParents) = (false, Date() + 900)
            if try await Task.detached(priority: .utility, operation: { try store.handDownTopics(hiding: hidden) })
                .value
            {
                homeless = nil
                return true
            }
        }
        guard Date() >= nextCare else { return false }
        nextCare = Date() + 3600
        var isNews = try await cleanUp(store)
        if !isNews { isNews = try await merge(store) }
        if isNews { nextCare = .distantPast }  // there may be more to do
        return isNews
    }

    /// Saves what was worked out for these topics. False if they changed in the meantime.
    private func save(_ store: Store, _ notes: TopicNotes, _ topics: [Topic], instead old: [Topic]) throws -> Bool {
        guard recorder.store === store, self.topics == old else { return false }
        try store.save(topics, notes: notes)
        load()
        return true
    }

    func cleanUp(_ store: Store, now: Date = Date()) async throws -> Bool {
        let topics = topics
        let old = notes
        let sizes = try await Task.detached(priority: .utility) { try store.topicSizes() }.value
        guard recorder.store === store, self.topics == topics, old == notes else { return false }
        var notes = notes
        var left = topics
        for topic in topics where topic.isMade {
            let size = sizes[topic.id] ?? TopicSize()
            // Nothing in it is left, so not even its name should be.
            if size.items.isEmpty {
                left.removeAll { $0.id == topic.id }
                continue
            }
            guard size.items.count < fewItems, max(size.last, topic.madeOn!) < now - quietDays * 86_400 else {
                continue
            }
            left.removeAll { $0.id == topic.id }
            notes.remove(topic, byYou: false, now: now)
        }
        let over = notes.removed.filter {
            $0.date < now - restoreDays * 86_400 || !$0.byYou && $0.into == nil && sizes[$0.id] == nil
        }
        notes.same = notes.same.filter { one in
            left.contains { $0.id == one.value } || notes.removed.contains { $0.id == one.value }
        }
        notes.pairs.removeAll { pair in !left.contains { $0.id == pair.from } || !left.contains { $0.id == pair.into } }
        guard left != topics || notes != old || !over.isEmpty else { return false }
        guard try save(store, notes, left, instead: topics) else { return false }
        if !over.isEmpty {
            try store.forget(over)
            load()
        }
        return true
    }

    /// One pair at a time. Here only those with nearly the same name, if Mycelium made both. See `settle` for others.
    func merge(_ store: Store) async throws -> Bool {
        let topics = topics
        guard topics.contains(where: \.isMade) else { return false }
        let sizes = try await Task.detached(priority: .utility) { try store.topicSizes() }.value
        func items(_ topic: Topic) -> Set<Data> { sizes[topic.id]?.items ?? [] }
        var notes = notes
        for (index, one) in topics.enumerated() {
            for other in topics[(index + 1)...] where (one.isMade || other.isMade) && !one.isBroad && !other.isBroad {
                let known =
                    notes.apart.contains { Set($0) == [one.id, other.id] }
                    || notes.pairs.contains { Set([$0.from, $0.into]) == [one.id, other.id] }
                if known { continue }
                let isSame = isNearlySame(one.name, other.name)
                if !isSame {
                    guard shareMany(items(one), items(other)), !canAsk(one, other) else { continue }
                }
                // The smaller one goes. One of yours never does.
                let from =
                    !one.isMade ? other : !other.isMade ? one : items(one).count < items(other).count ? one : other
                let into = from.id == one.id ? other : one
                if isSame, one.isMade, other.isMade {
                    notes.remove(from, byYou: false, into: into.id)
                    return try save(store, notes, topics.filter { $0.id != from.id }, instead: topics)
                }
                notes.pairs.append(TopicPair(from: from.id, into: into.id))
                return try save(store, notes, topics, instead: topics)
            }
        }
        return false
    }

    private func shareMany(_ one: Set<Data>, _ other: Set<Data>) -> Bool {
        let both = one.intersection(other).count
        return both >= fewestItems && both * 10 >= min(one.count, other.count) * 6
    }

    /// If Claude may be asked about these two, now or later.
    private func canAsk(_ one: Topic, _ other: Topic) -> Bool {
        guard one.isMade, other.isMade, settings.isOn, let choice = claude?.choice, choice.sortsTopics == true,
            choice.makesTopics == true
        else { return false }
        return choice.mayKnow(one) && choice.mayKnow(other)
    }

    /// Two at most for one request. A pair that has an answer, or is a suggestion to you, is not asked about again.
    func pairsToAsk(_ store: Store, _ choice: ClaudeChoice) async throws -> [TopicQuestion] {
        let made = topics.filter(\.isMade).sorted { ($0.madeOn!, $0.id) < ($1.madeOn!, $1.id) }
        let hidden = recorder.blocked.union(alwaysBlocked)
        guard made.count > 1 else { return [] }
        let known = Set((notes.apart + notes.pairs.map { [$0.from, $0.into] }).map(Set.init))
        let sizes = try await Task.detached(priority: .utility) { try store.topicSizes() }.value
        var found: [TopicQuestion] = []
        for (index, one) in made.enumerated() {
            for other in made[(index + 1)...]
            where found.count < 2 && !known.contains([one.id, other.id]) && canAsk(one, other)
                && !isNearlySame(one.name, other.name)
            {
                guard let mine = sizes[one.id]?.items, let its = sizes[other.id]?.items, shareMany(mine, its) else {
                    continue
                }
                // What only one of them has tells more.
                let marks = [mine, its].map { all in
                    Array((Array(all.subtracting(mine.intersection(its))) + Array(mine.intersection(its))).prefix(50))
                }
                let titles = try await Task.detached(priority: .utility) {
                    try marks.map { marks in
                        try store.items(marks, hiding: hidden, withChats: false).filter {
                            !$0.isChat && !$0.isMail && choice.maySort($0)
                        }.prefix(mostTitles).map(lineForClaude)
                    }
                }.value
                found.append(TopicQuestion(one: one, other: other, titles: titles))
            }
        }
        return found
    }

    /// Only "same" merges, and the older name stays. Without an answer it is a suggestion to you.
    func settle(_ pair: TopicQuestion, _ answer: String?, _ store: Store) throws {
        let topics = topics
        // You may have changed one in the meantime.
        guard topics.contains(pair.one), topics.contains(pair.other) else { return }
        var notes = notes
        switch answer {
        case "same":
            notes.remove(pair.other, byYou: false, into: pair.one.id)
            notes.same[nameCore(pair.other.name).joined(separator: " ")] = pair.one.id
            _ = try save(store, notes, topics.filter { $0.id != pair.other.id }, instead: topics)
        case nil:
            notes.pairs.append(TopicPair(from: pair.other.id, into: pair.one.id))
            _ = try save(store, notes, topics, instead: topics)
        default:
            notes.apart.append([pair.one.id, pair.other.id])
            _ = try save(store, notes, topics, instead: topics)
        }
    }

    // MARK: New topics

    /// The items that have a subject and no narrow topic, the newest first.
    // Known limit: opens every label of the last 60 days again after each group. Keep subjects in a table once there
    // are 100,000.
    func looseItems(_ store: Store) async throws -> [SortItem] {
        if loose == nil || recorder.savesChats != looseWithChats {
            let hidden = recorder.blocked.union(alwaysBlocked)
            let chats = recorder.savesChats
            let topics = topics
            let (items, taken, people) = try await Task.detached(priority: .utility) {
                (
                    try store.looseItems(hiding: hidden, withChats: chats, since: Date() - quietDays * 86_400),
                    try store.takenNames(), try store.peopleNames()
                )
            }.value
            guard recorder.store === store, self.topics == topics else { return [] }
            (loose, takenNames, peopleNames, looseWithChats) = (items, taken, people, chats)
        }
        return loose!.filter { !recorder.blocked.contains($0.app) && (!$0.isTalk || recorder.savesChats) }
    }

    func bySubject(_ items: [SortItem]) -> [(key: String, name: String, items: [SortItem])] {
        Dictionary(grouping: items.filter { $0.subject?.isEmpty == false }) {
            nameCore($0.subject!).joined(separator: " ")
        }.map { key, items in
            let names = Dictionary(grouping: items) { $0.subject! }
            return (key, names.max { ($0.value.count, $1.key) < ($1.value.count, $0.key) }!.key, items)
        }.sorted { ($0.items.count, $1.key) > ($1.items.count, $0.key) }
    }

    /// Items whose subject is the name of a topic, or another name for one, go there.
    private func grow(_ store: Store) async throws -> Bool {
        let topics = topics
        let narrow = topics.filter { !$0.isBroad }
        for (key, name, items) in bySubject(try await looseItems(store)) {
            guard
                let topic = narrow.first(where: { isNearlySame($0.name, name) })
                    ?? narrow.first(where: { $0.id == notes.same[key] })
            else { continue }
            for item in items {
                guard
                    try store.label(
                        item.mark, [topic.id], by: "Claude", offered: narrow, sortedBy: topics, isTalk: item.isTalk,
                        isLoose: true)
                else { return false }
            }
            let done = Set(items.map(\.mark))
            loose?.removeAll { done.contains($0.mark) }  // also one that you took out of this topic
            hasSorted = true
            return true
        }
        return false
    }

    /// The subjects that have enough items for a topic, counted only with items that Claude may have.
    func readyFolders(_ store: Store, _ choice: ClaudeChoice) async throws -> [NewFolder] {
        let groups = bySubject(try await looseItems(store).filter(choice.maySort))
        let left = mostMade - topics.filter(\.isMade).count
        return groups.filter { group in
            group.items.count >= fewestItems && notes.same[group.key] == nil
                && !isTaken(group.name, topics, notes, others: takenNames)
        }.prefix(max(0, min(3, left))).map { group in
            NewFolder(
                key: group.key, name: group.name,
                titles: group.items.filter { !$0.isTalk && !$0.isChat && !$0.isMail }.prefix(mostTitles).map(
                    lineForClaude))
        }
    }

    /// Makes a topic of a subject, or notes that it is another name for one that is there. `said` is nil if Claude gave
    /// no answer.
    func make(
        _ folder: NewFolder, _ said: (sameAs: Int?, name: String, about: String)?, _ choice: ClaudeChoice,
        _ store: Store
    ) async throws {
        var notes = notes
        let topics = topics
        if let same = said?.sameAs {
            notes.same[folder.key] = same
            _ = try save(store, notes, topics, instead: topics)  // `grow` moves the items
            return
        }
        // Once more, and then with its subject as the name.
        if said == nil, unnamedOnce.insert(folder.key).inserted { return }
        // Some may have been deleted, blocked or sorted by you in the meantime.
        loose = nil
        let items = try await looseItems(store).filter {
            nameCore($0.subject ?? "").joined(separator: " ") == folder.key
        }
        let known = items.filter(choice.maySort)
        guard known.count >= fewestItems, self.topics == topics else { return }
        let given = said?.name ?? ""
        let isGood =
            (3...30).contains(given.count) && !given.contains(where: \.isNumber)
            && !isTaken(given, topics, notes, others: takenNames)
            && Set(given.split { !$0.isLetter }.map(String.init)).isDisjoint(with: peopleNames)
        let name = isGood ? given : folder.name
        guard !isTaken(name, topics, notes, others: takenNames) else { return }
        var topic = try tidyTopic(
            Topic(id: notes.nextID(topics), name: name, about: safeAbout(said?.about ?? "", name, people: peopleNames)),
            among: topics)
        topic.madeOn = Date()
        if known.contains(where: \.isChat) { topic.fromChats = true }
        if known.contains(where: \.isMail) { topic.fromMail = true }
        notes.same[folder.key] = topic.id  // it can have got another name
        _ = try save(store, notes, topics + [topic], instead: topics)
    }
}
