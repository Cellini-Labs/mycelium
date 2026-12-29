// Saved websites, apps and topics.

import Foundation

extension Store {
    // MARK: Website and app memory

    /// Finds a place, or adds it.
    func placeID(_ key: String, name: String) throws -> Int64 {
        let mark = mark(["place", key])
        if let known = try rows("SELECT id, data FROM places WHERE mark = ?", blob: mark).first { return known.id }
        try run(
            "INSERT INTO places (mark, data) VALUES (?, ?)", blob: mark,
            encrypt(JSONEncoder().encode(Place(key: key, name: name))))
        return try number("SELECT last_insert_rowid()")
    }

    func places() throws -> [Place] {
        try lock.withLock { try rows("SELECT id, data FROM places") }.map { row in
            var place = try JSONDecoder().decode(Place.self, from: decrypt(row.data))
            place.id = row.id
            return place
        }
    }

    /// Nil goes back to the category that the app works out.
    func choose(_ category: Category?, for place: Place) throws {
        var place = place
        place.chosen = category
        try lock.withLock {
            try run("UPDATE places SET data = ? WHERE id = \(place.id)", blob: encrypt(JSONEncoder().encode(place)))
        }
    }

    /// Nil if everything that was read so far is fine.
    var damagedNote: String? {
        let count = damaged.withLock(\.count)
        return count == 0 ? nil : "\(count) saved \(count == 1 ? "item is" : "items are") damaged and left out."
    }

    /// Newest first.
    func visits(from: Date, to: Date) throws -> [Visit] {
        var found: [Visit] = []
        var before = try start("visits", before: to) { try JSONDecoder().decode(Visit.self, from: $0).start }
        var older = OlderRows()
        var wasRead = false
        var problem: Error?
        while !Task.isCancelled {
            let batch = try lock.withLock {
                try rows("SELECT id, data FROM visits WHERE id < \(before) ORDER BY id DESC LIMIT 500")
            }
            guard let last = batch.last else { break }
            before = last.id
            for row in batch {
                var visit: Visit
                do { visit = try JSONDecoder().decode(Visit.self, from: decrypt(row.data)) } catch {
                    damaged.withLock { _ = $0.insert("visit \(row.id)") }
                    problem = error
                    continue
                }
                wasRead = true
                visit.id = row.id
                // Visits are in the order they started, and one can last for hours. A day is more than enough.
                if older.isOver(visit.start < from - 86_400) { return found.sorted { $0.start > $1.start } }
                if visit.end > from, visit.start < to { found.append(visit) }
            }
        }
        if !wasRead, let problem { throw problem }  // not one of them: then it is not a damaged visit
        return found.sorted { $0.start > $1.start }
    }

    // MARK: Topics

    func topics() throws -> [Topic] { try lock.withLock { try readTopics() } }

    private func readTopics() throws -> [Topic] {
        try rows("SELECT id, data FROM settings WHERE id = 2").first.map {
            try JSONDecoder().decode([Topic].self, from: decrypt($0.data))
        } ?? firstTopics
    }

    func topicNotes() throws -> TopicNotes { try lock.withLock { try readTopicNotes() } }

    private func readTopicNotes() throws -> TopicNotes {
        try rows("SELECT id, data FROM settings WHERE id = 3").first.map {
            try JSONDecoder().decode(TopicNotes.self, from: decrypt($0.data))
        } ?? TopicNotes()
    }

    private func topicMap() throws -> TopicMap { try TopicMap(readTopics(), readTopicNotes().removed) }
    private func readLabel(_ data: Data) throws -> TopicLabel {
        try JSONDecoder().decode(TopicLabel.self, from: decrypt(data))
    }

    func write(_ label: TopicLabel) throws -> Data { try encrypt(JSONEncoder().encode(label)) }

    /// Nothing is asked again because of a new topic. What was only in a topic that is gone waits, until you sort older
    /// items.
    /// No link is deleted here, see `forget`.
    func save(_ topics: [Topic], notes new: TopicNotes? = nil) throws {
        try lock.withLock {
            let old = try readTopics()
            let notes = try readTopicNotes()
            let before = TopicMap(old, notes.removed)
            let after = TopicMap(topics, (new ?? notes).removed)
            let back = Set(topics.map(\.id)).intersection(notes.removed.map(\.id))
            try together {
                try run(
                    "INSERT OR REPLACE INTO settings (id, data) VALUES (2, ?)",
                    blob: encrypt(JSONEncoder().encode(topics)))
                if let new {
                    try run(
                        "INSERT OR REPLACE INTO settings (id, data) VALUES (3, ?)",
                        blob: encrypt(JSONEncoder().encode(new)))
                }
                guard Set(old.map(\.id)) != Set(topics.map(\.id)) else { return }
                for table in ["visit_topics", "talk_topics"] {
                    for row in try rows("SELECT id, data FROM \(table) WHERE data IS NOT NULL") {
                        let label = try readLabel(row.data)
                        let now = after.links(of: label)
                        if label.topics.contains(where: back.contains) {
                            try run("UPDATE \(table) SET waiting = 0 WHERE id = \(row.id)")
                            continue
                        }
                        if after.isChosen(label) { continue }
                        if now.isEmpty && !before.links(of: label).isEmpty {
                            try run("UPDATE \(table) SET waiting = 2 WHERE id = \(row.id)")
                        }
                    }
                }
            }
        }
    }

    /// Takes out the links of topics that were removed long ago. Those of a merged one now belong to the other for
    /// good.
    func forget(_ topics: [RemovedTopic]) throws {
        try lock.withLock {
            var notes = try readTopicNotes()
            let map = try topicMap()
            let gone = Set(topics.map(\.id))
            // One that was merged into a topic that goes now loses its way there.
            let into = notes.removed.map { one in
                var one = one
                if let next = one.into, gone.contains(next) { one.into = map[next] }
                return one
            }
            notes.removed = into.filter { !gone.contains($0.id) }
            notes.apart.removeAll { !gone.isDisjoint(with: $0) }
            try together {
                for table in ["visit_topics", "talk_topics"] {
                    for row in try rows("SELECT id, data FROM \(table) WHERE data IS NOT NULL") {
                        let label = try readLabel(row.data)
                        guard !gone.isDisjoint(with: label.topics + (label.not ?? [])) else { continue }
                        let left = label.all.compactMap { link in
                            gone.contains(link.topic) ? map[link.topic].map { TopicLink(topic: $0, by: link.by) } : link
                        }

                        var seen: Set<Int> = []
                        let once = left.filter { seen.insert($0.topic).inserted }
                        let new = TopicLabel(
                            once.filter { map[$0.topic] != nil }, gone: once.filter { map[$0.topic] == nil },
                            not: (label.not ?? []).compactMap { gone.contains($0) ? map[$0] : $0 },
                            isNone: label.isChosen && label.topic == nil, by: label.by)
                        try run("UPDATE \(table) SET data = ? WHERE id = \(row.id)", blob: write(new))
                    }
                }
                try run(
                    "INSERT OR REPLACE INTO settings (id, data) VALUES (3, ?)",
                    blob: encrypt(JSONEncoder().encode(notes)))
            }
        }
    }

    func topicMark(_ visit: Visit) -> Data { mark(["topic", visit.topicKey]) }

    /// Notes which page a visit is. If that page was sorted before, the visit gets the same topic and nobody is asked.
    func file(_ visit: Visit, waiting: Int) throws {
        let mark = topicMark(visit)
        let id = visit.id
        guard try rows("SELECT id, x'' FROM visit_topics WHERE id = \(id) AND mark = ?", blob: mark).isEmpty else {
            return
        }
        // Its title changed. What you chose stays.
        if let old = try rows("SELECT id, data FROM visit_topics WHERE id = \(id) AND data IS NOT NULL").first,
            try topicMap().isChosen(readLabel(old.data))
        {
            return try run("UPDATE visit_topics SET mark = ? WHERE id = \(id)", blob: mark)
        }
        let same = "FROM visit_topics WHERE mark = ?1 AND id != \(id) AND waiting = 0"
        try run(
            "INSERT OR REPLACE INTO visit_topics (id, mark, data, waiting) VALUES (\(id), ?1, (SELECT data \(same) LIMIT 1), "
                + "CASE WHEN EXISTS (SELECT 1 \(same)) THEN 0 ELSE \(visit.sortingText == nil ? 0 : waiting) END)",
            blob: mark)
    }

    /// Visits from before there were topics. In small steps, so that saving never has to wait long.
    func fileOldVisits() throws {
        while !filedOldVisits {
            try Task.checkCancellation()
            try lock.withLock {
                let batch = try rows(
                    "SELECT id, data FROM visits WHERE id NOT IN (SELECT id FROM visit_topics) LIMIT 200")
                try together { for row in batch { try file(readVisit(row), waiting: 2) } }
                filedOldVisits = batch.isEmpty
            }
        }
    }

    private func readVisit(_ row: (id: Int64, data: Data)) throws -> Visit {
        var visit = try JSONDecoder().decode(Visit.self, from: decrypt(row.data))
        visit.id = row.id
        return visit
    }

    func item(_ visit: Visit, _ text: String, subject: String? = nil) -> SortItem {
        SortItem(
            mark: topicMark(visit), text: text, app: visit.app, date: visit.start, isChat: isChat(visit),
            isMail: isMailOrAITalk(app: visit.app, url: visit.address), place: visit.place, subject: subject,
            end: visit.end)
    }

    func item(_ talk: Talk, _ text: String, subject: String? = nil) -> SortItem {
        SortItem(
            mark: talkMark(talk), text: text, app: talk.app, date: talk.end, isTalk: true, isChat: true,
            subject: subject, count: talk.messages.count, begin: talk.begin)
    }

    /// The newest pages that wait, each once. `isLeft` also hears if it was there before.
    func waiting(
        _ kinds: [Int], onlyWithoutAnswer: Bool = false, hiding blocked: Set<String>, except known: Set<Data>,
        limit: Int, leaving isLeft: (SortItem, Bool) -> Bool = { _, _ in false }
    ) throws -> [SortItem] {
        var found: [SortItem] = []
        var seen = known
        for waiting in kinds {
            var before = Int64.max
            while !Task.isCancelled {
                let batch = try lock.withLock {
                    try rows(
                        "SELECT v.id, v.data FROM visit_topics t JOIN visits v ON v.id = t.id WHERE t.waiting = \(waiting) \(onlyWithoutAnswer ? "AND t.data IS NULL" : "") AND t.id < \(before) ORDER BY t.id DESC LIMIT 50"
                    )
                }
                guard let last = batch.last else { break }
                before = last.id
                for row in batch {
                    let visit = try readVisit(row)
                    guard let text = visit.sortingText, !blocked.contains(visit.app), !isUncheckedBrowser(visit.app)
                    else { continue }
                    let item = item(visit, text)
                    guard !seen.contains(item.mark), !isLeft(item, waiting == 2) else { continue }
                    seen.insert(item.mark)
                    found.append(item)
                    if found.count == limit { return found }
                }
            }
        }
        return found
    }

    /// The newest pages that have no answer at all, for the small AI.
    func unsorted(hiding blocked: Set<String>, except known: Set<Data>, limit: Int) throws -> [SortItem] {
        try waiting([1, 2], onlyWithoutAnswer: true, hiding: blocked, except: known, limit: limit)
    }

    /// See Homeless. Opens every label once.
    func homeless() throws -> Homeless {
        try lock.withLock {
            let map = try topicMap()
            let empty = try pairs("SELECT id, 1 FROM visit_topics WHERE data IS NULL AND waiting = 0").keys
            var found = Homeless(none: Array(empty), top: try number("SELECT ifnull(max(id), 0) FROM visit_topics"))
            for row in try rows("SELECT id, data FROM visit_topics WHERE data IS NOT NULL ORDER BY id DESC") {
                let label = try readLabel(row.data)
                if map.isHomeless(label) {
                    found.none.append(row.id)
                } else if label.isGuess {
                    found.guessed.append(row.id)
                } else if map.isWeak(label), found.weak.count < mostToLookAgain {
                    found.weak.append(row.id)
                }
            }
            found.none.sort(by: >)
            return found
        }
    }

    /// Those without a title that came after the last look, the newest first.
    func untitled(after top: Int64) throws -> [Int64] {
        try lock.withLock {
            try pairs("SELECT id, 1 FROM visit_topics WHERE id > \(top) AND data IS NULL AND waiting = 0").keys.sorted(
                by: >)
        }
    }

    /// These visits, each page once, if their label is still like that. Those without a title have an empty text.
    func items(visits ids: [Int64], hiding blocked: Set<String>, where isStill: (TopicLabel?, TopicMap) -> Bool) throws
        -> [SortItem]
    {
        var found: [SortItem] = []
        var seen: Set<Data> = []
        let map = try lock.withLock { try topicMap() }
        for id in ids {
            let (row, saved) = try lock.withLock {
                (
                    try rows("SELECT id, data FROM visits WHERE id = \(id)").first,
                    try rows("SELECT id, data FROM visit_topics WHERE id = \(id) AND data IS NOT NULL").first
                )
            }
            guard let row else { continue }
            let visit = try readVisit(row)
            let label = try saved.map { try readLabel($0.data) }
            guard visit.kind != .chat, !blocked.contains(visit.app), !isUncheckedBrowser(visit.app), isStill(label, map)
            else { continue }
            var item = item(visit, visit.sortingText ?? "")
            guard seen.insert(item.mark).inserted else { continue }
            item.not = label?.not?.map { map[$0] ?? $0 }
            found.append(item)
        }
        return found
    }

    func seedNumbers() throws -> SeedNumbers? {
        try lock.withLock {
            try rows("SELECT id, data FROM settings WHERE id = 4").first.flatMap {
                try? JSONDecoder().decode(SeedNumbers.self, from: decrypt($0.data))
            }
        }
    }

    func save(_ seeds: SeedNumbers) throws {
        try lock.withLock {
            try run(
                "INSERT OR REPLACE INTO settings (id, data) VALUES (4, ?)", blob: encrypt(JSONEncoder().encode(seeds)))
        }
    }

    /// What was there before and Claude may have, each once and the newest first: not what Claude or you sorted
    /// already.
    func olderItems(_ choice: ClaudeChoice, from top: Date, before: Date, hiding blocked: Set<String>, withChats: Bool)
        throws -> [SortItem]
    {
        let (visits, saved, map) = try lock.withLock {
            (
                try rows("SELECT id, data FROM visits ORDER BY id DESC"),
                Dictionary(
                    uniqueKeysWithValues: try rows("SELECT id, data FROM visit_topics WHERE data IS NOT NULL").map {
                        ($0.id, $0.data)
                    }), try topicMap()
            )
        }

        func isDone(_ label: TopicLabel) -> Bool {
            map.isChosen(label) || label.all.contains { $0.by == "Claude" && map[$0.topic] != nil }
        }

        var found: [SortItem] = []
        var seen: Set<Data> = []
        for row in visits {
            try Task.checkCancellation()
            let visit = try readVisit(row)
            guard visit.start <= top, visit.start < before, let text = visit.sortingText, !blocked.contains(visit.app),
                !isUncheckedBrowser(visit.app)
            else { continue }
            let item = item(visit, text)
            guard choice.maySort(item), seen.insert(item.mark).inserted,
                try saved[row.id].map({ try !isDone(readLabel($0)) }) ?? true
            else { continue }
            found.append(item)
        }
        if withChats, choice.makesTopics == true, choice.sendsChats {
            for (talk, label, _) in try talks(from: .distantPast, to: .distantFuture, hiding: blocked)
            where talk.end <= top && talk.end < before {
                if let text = talk.sortingText, label.map(isDone) != true { found.append(item(talk, text)) }
            }
        }
        return found.sorted { $0.date > $1.date }
    }

    /// The first words of a page, if its title says little. Never from a chat, mail, a private window or a picture, and
    /// nothing if a likely password is anywhere on the page.
    func words(of item: SortItem) throws -> String? {
        guard !item.isTalk, !item.isChat, !item.isMail, let end = item.end,
            let title = item.text.split(whereSeparator: \.isNewline).first,
            title.filter(\.isLetter).count < 12 || !title.contains(" ")
        else { return nil }
        var found: String?
        try newestFirst(from: item.date - 5, to: end + 30) { one in
            let capture = one.capture
            guard capture.bundleID == item.app, capture.title.contains(title), !mayBeChat(capture),
                !isMailOrAITalk(app: capture.bundleID, url: capture.url),
                !isPrivateWindow(bundleID: capture.bundleID, title: capture.title),
                !capture.mayHavePictureWords, capture.pictureLeftOut != true,
                !hideSecretsStrictly(capture.text).isSecret
            else { return true }
            let line = capture.text.split(whereSeparator: \.isNewline).joined(separator: " ").prefix(200)
            if !hasAddress(String(line)) { found = String(line) }
            return false
        }
        return found
    }

    /// What waits now counts as history, which Claude gets only in a redo.
    func markWaitingAsOld() throws {
        try lock.withLock { try run("UPDATE visit_topics SET waiting = 2 WHERE waiting = 1") }
    }

    /// Saves an answer of Claude or the small AI for every visit to the page, or for a piece of a chat. Returns false
    /// if the topics changed while it was thinking. `offered` are the topics it knows, out of `topics`. What you chose,
    /// also just now, stays.
    /// - With `isLoose` only what has no narrow topic yet.
    /// - The small AI answers only where nobody else did, and Claude may still look at that.
    func label(
        _ mark: Data, _ found: [Int], by: String?, offered: [Topic]? = nil, sortedBy topics: [Topic],
        subject: String? = nil, isTalk: Bool = false, isLoose: Bool = false, count: Int? = nil
    ) throws -> Bool {
        let table = isTalk ? "talk_topics" : "visit_topics"
        let isSmall = by == TopicLink.small || by == TopicLink.guess || by.map(TopicLink.parents.contains) == true
        return try lock.withLock {
            guard try readTopics() == topics else { return false }
            let map = try topicMap()
            let known = Set((offered ?? topics).map(\.id))
            try together {
                for row in try rows("SELECT id, ifnull(data, x'') FROM \(table) WHERE mark = ?", blob: mark) {
                    let old = row.data.isEmpty ? nil : try readLabel(row.data)
                    if let old,
                        map.isChosen(old) || isLoose && !map.isOnlyBroad(old)
                            || isSmall && !old.isSmall && !map.links(of: old).isEmpty
                    {
                        continue
                    }

                    var new = map.sorted(old, into: found, by: by, offered: known)
                    if let subject, map.isOnlyBroad(new) { new.subject = subject }
                    new.read = count ?? old?.read
                    try run(
                        "UPDATE \(table) SET data = ?, waiting = \(isSmall ? "waiting" : "0") WHERE id = \(row.id)",
                        blob: write(new))
                }
            }
            return true
        }
    }

    /// Your own choice, for every visit to the same page, also later ones. Nil is "no topic".
    func choose(_ topic: Int?, _ isIn: Bool = true, for visit: Visit) throws {
        try lock.withLock {
            try together {
                try file(visit, waiting: 2)
                try choose(topic, isIn, "visit_topics", topicMark(visit))
            }
        }
    }

    func choose(_ topic: Int?, _ isIn: Bool = true, for talk: Talk) throws {
        try lock.withLock {
            try together {
                // It can have grown since it was filed.
                try run("UPDATE talk_topics SET mark = ? WHERE id = \(talk.id)", blob: talkMark(talk))
                try choose(topic, isIn, "talk_topics", talkMark(talk))
            }
        }
    }

    private func choose(_ topic: Int?, _ isIn: Bool, _ table: String, _ mark: Data) throws {
        let map = try topicMap()
        for row in try rows("SELECT id, ifnull(data, x'') FROM \(table) WHERE mark = ?", blob: mark) {
            try run(
                "UPDATE \(table) SET data = ?, waiting = 0 WHERE id = \(row.id)",
                blob: write(map.chosen(row.data.isEmpty ? nil : readLabel(row.data), topic, isIn)))
        }
    }

    /// The topics of these visits. One that was not sorted yet is missing.
    func topicLabels(of visits: [Visit]) throws -> [Int64: TopicLabel] {
        guard let first = visits.map(\.id).min(), let last = visits.map(\.id).max() else { return [:] }
        let (saved, map) = try lock.withLock {
            (
                try rows(
                    "SELECT id, data FROM visit_topics WHERE data IS NOT NULL AND id BETWEEN \(first) AND \(last)"),
                try topicMap()
            )
        }
        return try shown(saved, map)
    }

    private func shown(_ saved: [(id: Int64, data: Data)], _ map: TopicMap) throws -> [Int64: TopicLabel] {
        Dictionary(
            uniqueKeysWithValues: try saved.compactMap { row in try map.shown(readLabel(row.data)).map { (row.id, $0) }
            })
    }

    // MARK: Numbers, see SmallSorter.swift

    func numbers(of marks: [Data]) throws -> [Data: Data] {
        try lock.withLock {
            var found: [Data: Data] = [:]
            for mark in marks {
                if let row = try rows(
                    "SELECT id, data FROM item_numbers WHERE mark = ? AND model = '\(SmallModel.mark)'", blob: mark
                ).first {
                    found[mark] = try decrypt(row.data)
                }
            }
            return found
        }
    }

    /// Not if the item was deleted while it was read.
    func save(numbers: Data, of mark: Data) throws {
        let data = try encrypt(numbers)
        try lock.withLock {
            try run(
                "INSERT OR REPLACE INTO item_numbers (mark, model, data) SELECT ?1, '\(SmallModel.mark)', ?2 WHERE EXISTS (SELECT 1 FROM visit_topics WHERE mark = ?1) OR EXISTS (SELECT 1 FROM talk_topics WHERE mark = ?1)",
                blob: mark, data)
        }
    }

    /// What the small AI learns from: what you, Qwen or Claude sorted, the newest first. Never its own answers, and not
    /// what was only handed down from a channel or website, because its answers count there too.
    func examples(withChats: Bool) throws -> [SortedExample] {
        // Numbers of pages that got another title are left over.
        try lock.withLock {
            try run(
                "DELETE FROM item_numbers WHERE mark NOT IN (SELECT mark FROM visit_topics) AND mark NOT IN (SELECT mark FROM talk_topics)"
            )
        }

        var found: [SortedExample] = []
        var seen: Set<Data> = []
        var counts: [Int: Int] = [:]
        var unrelated = 0
        for table in withChats ? ["visit_topics", "talk_topics"] : ["visit_topics"] {
            let (saved, map, marks) = try lock.withLock {
                (
                    try rows("SELECT id, data FROM \(table) WHERE data IS NOT NULL ORDER BY id DESC"), try topicMap(),
                    Dictionary(uniqueKeysWithValues: try rows("SELECT id, mark FROM \(table)").map { ($0.id, $0.data) })
                )
            }
            for row in saved {
                guard let mark = marks[row.id], !seen.contains(mark) else { continue }
                let label = try readLabel(row.data)
                let links = map.links(of: label)
                let isYours = map.isChosen(label)
                let unsure = Set(
                    links.filter { $0.isFromParent || $0.by == TopicLink.small || $0.by == TopicLink.guess }.map(
                        \.topic))
                let topics = Set(links.map(\.topic)).subtracting(unsure)
                // All that is known is a guess, or its topic is gone.
                if topics.isEmpty, !isYours, !unsure.isEmpty || label.isSmall || label.topic != nil { continue }
                if !isYours {
                    guard
                        topics.isEmpty
                            ? unrelated < mostUnrelated
                            : topics.contains(where: { counts[$0, default: 0] < mostExamples })
                    else { continue }
                }
                seen.insert(mark)
                if topics.isEmpty { unrelated += 1 } else { for topic in topics { counts[topic, default: 0] += 1 } }
                let byYou = Set(
                    links.filter { $0.by == TopicLink.you }.map(\.topic) + (label.not ?? []).compactMap { map[$0] })
                found.append(
                    SortedExample(
                        mark: mark, isTalk: table == "talk_topics", topics: topics, byYou: byYou, unsure: unsure,
                        isYours: isYours, numbers: nil))
            }
        }
        let numbers = try numbers(of: found.map(\.mark))
        return found.map { one in
            var one = one
            one.numbers = numbers[one.mark]
            return one
        }
    }

    // MARK: Topics of chats

    private func talkMark(_ talk: Talk) -> Data {
        mark(
            ["talk", talk.app, talk.chat ?? "\(talk.account)", "\(talk.messages.count)"]
                + [talk.messages.first!, talk.messages.last!].map {
                    "\($0.isMine) \($0.date.timeIntervalSince1970) \($0.text)"
                })
    }

    /// While chats are not saved: only what is left of deleted ones goes.
    func forgetGoneTalks() throws {
        try lock.withLock { try run("DELETE FROM talk_topics WHERE id NOT IN (SELECT id FROM messages)") }
    }

    /// Notes the pieces of all chats and returns those that wait, the newest first. One that grew keeps its topics
    /// until it was read again.
    // Known limit: opens every message, about 0.1 s for 10,000. Only the newest chats once there are many more.
    func fileTalks(hiding blocked: Set<String>, now: Date = Date()) throws -> [WaitingTalk] {
        let talks = cutTalks(try everyMessage(hiding: blocked))
        let all = Set(try lock.withLock { try rows("SELECT id, x'' FROM messages") }.map(\.id))
        var waiting: [WaitingTalk] = []
        try lock.withLock {
            let map = try topicMap()
            var known = Dictionary(
                uniqueKeysWithValues: try rows("SELECT id, mark FROM talk_topics").map { ($0.id, $0.data) })
            var waits = try pairs("SELECT id, waiting FROM talk_topics")
            var hasAnswer: Set<Int64> = []
            let labels = Dictionary(
                uniqueKeysWithValues: try rows("SELECT id, data FROM talk_topics WHERE data IS NOT NULL").map {
                    ($0.id, try readLabel($0.data))
                })
            hasAnswer = Set(labels.filter { !map.isHomeless($0.value) }.keys)
            var byMark = Dictionary(known.map { ($1, $0) }) { min($0, $1) }
            try together {
                for talk in talks where talk.end < now - shortBreak {
                    let mark = talkMark(talk)
                    let text = talk.sortingText
                    let isNew = known[talk.id] != mark
                    // The same piece can have another number after People was sorted again.
                    let old = byMark[mark] ?? (known[talk.id] == nil ? nil : talk.id)
                    let isSame = byMark[mark] != nil
                    let isOver = talk.end < now - talkBreak || talk.messages.count >= mostInTalk
                    if isNew || isOver && waits[talk.id] == 0 {
                        var data =
                            try old.flatMap {
                                try rows("SELECT id, ifnull(data, x'') FROM talk_topics WHERE id = \($0)").first
                            }?.data ?? Data()
                        var label = data.isEmpty ? nil : try readLabel(data)
                        var wait = old.flatMap { waits[$0] } ?? 0
                        let isYours = label.map(map.isChosen) ?? false
                        let next: Int64 = talk.end > now - 86_400 ? 1 : 2
                        if isYours || text == nil {
                            wait = 0
                        } else if label == nil {
                            if !isSame { wait = next }
                        } else if wait == 0, isOver, hasGrown(talk.messages.count, since: label!.read),
                            !isSame || label!.read != nil
                        {
                            wait = next
                            label!.subject = nil
                            data = try write(label!)
                        }
                        if isNew || wait > 0 {
                            try run(
                                "INSERT OR REPLACE INTO talk_topics (id, mark, data, waiting) VALUES (\(talk.id), ?1, nullif(?2, x''), \(wait))",
                                blob: mark, data)
                        }
                        (known[talk.id], byMark[mark], waits[talk.id]) = (mark, talk.id, wait)
                        if data.isEmpty { hasAnswer.remove(talk.id) } else { hasAnswer.insert(talk.id) }
                    }
                    if let wait = waits[talk.id], wait > 0 || !hasAnswer.contains(talk.id) {
                        var item = item(talk, text ?? "")
                        let label = labels[talk.id]
                        item.not = label?.not?.map { map[$0] ?? $0 }
                        waiting.append(
                            WaitingTalk(
                                item: item, isOld: wait != 1, isUnsorted: !hasAnswer.contains(talk.id),
                                isGuess: label?.isGuess == true, isWeak: label.map(map.isWeak) == true))
                    }
                }
                // Those of blocked apps stay as they are. Without its first message, a piece is another one.
                let starts = Set(talks.map(\.id))
                let shown = Set(talks.flatMap { $0.messages.map(\.id) })
                for id in known.keys where !all.contains(id) || shown.contains(id) && !starts.contains(id) {
                    try run("DELETE FROM talk_topics WHERE id = \(id)")
                }
            }
        }
        return waiting
    }

    /// The pieces of chats in a period with their topics, for the screen. Those that were not filed yet are left out.
    func talks(from: Date, to: Date, hiding blocked: Set<String>) throws -> [(
        talk: Talk, label: TopicLabel?, waiting: Int64
    )] {
        let (saved, map, waits) = try lock.withLock {
            (
                try rows("SELECT id, data FROM talk_topics WHERE data IS NOT NULL"), try topicMap(),
                try pairs("SELECT id, waiting FROM talk_topics")
            )
        }
        guard !waits.isEmpty else { return [] }
        let labels = try shown(saved, map)
        return cutTalks(try everyMessage(hiding: blocked)).filter { $0.end >= from && $0.start < to }.compactMap {
            talk in waits[talk.id].map { (talk, labels[talk.id], $0) }
        }
    }

    // MARK: Care of topics, see TopicCare.swift

    /// The different items of each topic, and when the last one was open. Of removed topics too.
    func topicSizes() throws -> [Int: TopicSize] {
        try lock.withLock {
            let map = try topicMap()
            var sizes: [Int: TopicSize] = [:]
            var newest: [String: [Int: Int64]] = [:]
            for table in ["visit_topics", "talk_topics"] {
                let marks = Dictionary(
                    uniqueKeysWithValues: try rows("SELECT id, mark FROM \(table)").map { ($0.id, $0.data) })
                for row in try rows("SELECT id, data FROM \(table) WHERE data IS NOT NULL") {
                    for topic in Set(try readLabel(row.data).topics.map { map[$0] ?? $0 }) {
                        sizes[topic, default: TopicSize()].items.insert(marks[row.id]!)
                        newest[table, default: [:]][topic] = max(newest[table]?[topic] ?? 0, row.id)
                    }
                }
            }
            for (topic, id) in newest["visit_topics"] ?? [:] {
                if let row = try rows("SELECT id, data FROM visits WHERE id = \(id)").first {
                    sizes[topic]!.last = try readVisit(row).start
                }
            }
            for (topic, id) in newest["talk_topics"] ?? [:] {
                if let row = try rows("SELECT id, data FROM messages WHERE id = \(id)").first {
                    sizes[topic]!.last = max(sizes[topic]!.last, try message(row).date)
                }
            }
            return sizes
        }
    }

    /// Items that have only a subject, each once and the newest first.
    func looseItems(hiding blocked: Set<String>, withChats: Bool, since: Date) throws -> [SortItem] {
        let (visits, talkRows, map) = try lock.withLock {
            (
                try rows("SELECT id, data FROM visit_topics WHERE data IS NOT NULL ORDER BY id DESC"),
                withChats ? try rows("SELECT id, data FROM talk_topics WHERE data IS NOT NULL") : [], try topicMap()
            )
        }

        func subject(_ data: Data) throws -> String? {
            let label = try readLabel(data)
            return label.subject?.isEmpty == false && map.isOnlyBroad(label) && !map.isChosen(label)
                ? label.subject : nil
        }

        var found: [SortItem] = []
        var seen: Set<Data> = []
        for row in visits {
            guard let subject = try subject(row.data),
                let data = try lock.withLock({ try rows("SELECT id, data FROM visits WHERE id = \(row.id)") }).first?
                    .data
            else { continue }
            let visit = try readVisit((row.id, data))
            if visit.start < since { break }
            guard let text = visit.sortingText, !blocked.contains(visit.app), !isUncheckedBrowser(visit.app),
                seen.insert(topicMark(visit)).inserted
            else { continue }
            found.append(item(visit, text, subject: subject))
        }
        guard !talkRows.isEmpty else { return found }
        let subjects = Dictionary(
            uniqueKeysWithValues: try talkRows.compactMap { row in try subject(row.data).map { (row.id, $0) } })
        guard !subjects.isEmpty else { return found }
        for talk in cutTalks(try everyMessage(hiding: blocked)) where talk.end >= since {
            if let subject = subjects[talk.id], let text = talk.sortingText {
                found.append(item(talk, text, subject: subject))
            }
        }
        return found.sorted { $0.date > $1.date }
    }

    /// The items with these marks, those that may be read now.
    func items(_ marks: [Data], hiding blocked: Set<String>, withChats: Bool) throws -> [SortItem] {
        var found: [SortItem] = []
        for mark in marks {
            guard
                let row = try lock.withLock({
                    try rows(
                        "SELECT v.id, v.data FROM visit_topics t JOIN visits v ON v.id = t.id WHERE t.mark = ? LIMIT 1",
                        blob: mark)
                }).first
            else { continue }
            let visit = try readVisit(row)
            if let text = visit.sortingText, !blocked.contains(visit.app), !isUncheckedBrowser(visit.app) {
                found.append(item(visit, text))
            }
        }
        guard withChats, found.count < marks.count else { return found }
        let wanted = Set(marks)
        for talk in cutTalks(try everyMessage(hiding: blocked)) where wanted.contains(talkMark(talk)) {
            if let text = talk.sortingText { found.append(item(talk, text)) }
        }
        return found
    }

    /// Every word in the names of people you know, such as "rita" and "vale".
    func peopleNames() throws -> Set<String> {
        var names: Set<String> = []
        for one in try people().accounts where !one.isGroup {
            for name in [one.name] + (one.otherNames ?? []) {
                names.formUnion(
                    name.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init).filter { $0.count > 2 })
            }
        }
        return names.subtracting(["and", "the", "for", "with"])
    }

    /// Names that no topic may have: those of websites, apps and people.
    func takenNames() throws -> Set<String> {
        var names: [String] = []
        for place in try places() {
            names.append(place.name)
            // "lichess" of lichess.org
            if !place.key.contains(" "), let site = place.key.split(separator: ".").dropLast().last {
                names.append(String(site))
            }
        }
        for one in try people().accounts {
            names += [one.name] + (one.otherNames ?? [])
            if !one.isGroup, let first = one.name.split(separator: " ").first { names.append(String(first)) }
        }
        return Set(names.map { $0.lowercased() })
    }

    /// What fits no topic, or has no title, gets those that most items of its channel, website or chat have. True if
    /// anything changed.
    // Known limit: opens every visit again, at most every 15 minutes and only after something was sorted. Keep counts
    // for each place once there are 100,000.
    func handDownTopics(hiding blocked: Set<String>) throws -> Bool {
        let broad = Dictionary(try places().map { ($0.key, isBroad($0)) }) { $1 }
        let saved = try lock.withLock { try rows("SELECT id, data FROM visits") }.map { try readVisit($0) }.filter {
            !blocked.contains($0.app) && !isUncheckedBrowser($0.app) && $0.kind != .chat
        }
        let videos = try videoFacts(
            Set(saved.compactMap { [.video, .short, .live].contains($0.kind) ? $0.detail : nil }))
        var items: [(table: String, id: Int64, mark: Data, parent: String, by: String, hasText: Bool)] =
            saved.compactMap { visit in
                let channel = visit.kind == .channel ? visit.detail : visit.detail.flatMap { videos[$0]?.channel }
                guard let channel else {
                    return broad[visit.place] != false
                        ? nil
                        : (
                            "visit_topics", visit.id, topicMark(visit), visit.place,
                            visit.place.hasPrefix("app ") ? "app" : "website", visit.sortingText != nil
                        )
                }
                return (
                    "visit_topics", visit.id, topicMark(visit), visit.place + "\nchannel " + channel, "channel",
                    visit.sortingText != nil
                )
            }
        for (talk, _, _) in try talks(from: .distantPast, to: .distantFuture, hiding: blocked) {
            items.append(
                (
                    "talk_topics", talk.id, talkMark(talk), "\(talk.app)\n\(talk.chat ?? "\(talk.account)")", "chat",
                    talk.sortingText != nil
                ))
        }
        return try lock.withLock {
            let map = try topicMap()
            var labels: [String: [Int64: TopicLabel]] = [:]
            var changes = 0
            for table in ["visit_topics", "talk_topics"] {
                labels[table] = Dictionary(
                    uniqueKeysWithValues: try rows("SELECT id, data FROM \(table) WHERE data IS NOT NULL").map {
                        ($0.id, try readLabel($0.data))
                    })
            }
            try together {
                for (_, all) in Dictionary(grouping: items, by: \.parent) {
                    var own: [Data: [Int]] = [:]  // each page once, and only what was sorted itself
                    for one in all where one.hasText {
                        if let label = labels[one.table]?[one.id] {
                            own[one.mark] = map.links(of: label).filter { !$0.isFromParent }.map(\.topic)
                        }
                    }
                    let shared = sharedTopics(Array(own.values))
                    for one in all {
                        let label = labels[one.table]?[one.id]
                        if one.hasText, label == nil { continue }  // it is still to be sorted
                        let old = label ?? TopicLabel(topic: nil, isChosen: false)
                        let links = map.links(of: old)
                        // What it has itself: nothing, or only a broad topic, which stays behind the one that is handed
                        // down.
                        if map.isChosen(old) || links.contains(where: { !$0.isFromParent && !Topic.isBroad($0.topic) })
                        {
                            continue
                        }
                        let own = old.all.filter { !$0.isFromParent && map[$0.topic] != nil }
                        let before = old.all.filter { $0.isFromParent && map[$0.topic] != nil }
                        let no = Set((old.not ?? []).compactMap { map[$0] })
                        let isUnsure = !one.hasText && own.allSatisfy { $0.by == TopicLink.guess }
                        let given = shared.filter {
                            !no.contains($0) && (isUnsure || own.isEmpty || !Topic.isBroad($0))
                        }.map { TopicLink(topic: $0, by: one.by) }
                        // Without a title and without a shared topic, its website's broad one stays.
                        if given.isEmpty, own.isEmpty, before.allSatisfy({ Topic.isBroad(map[$0.topic]!) }) { continue }
                        guard before != given else { continue }
                        var new = TopicLabel(
                            given + (isUnsure && !given.isEmpty ? [] : own),
                            gone: old.all.filter { map[$0.topic] == nil }, not: old.not ?? [])
                        (new.subject, new.read) = (label?.subject, label?.read)
                        try run("UPDATE \(one.table) SET data = ? WHERE id = \(one.id)", blob: write(new))
                        changes += 1
                    }
                }
            }
            return changes > 0
        }
    }

    /// How many visits have a topic, how many have none because you said so, and how many still wait for one.
    func sortingCounts(hiding blocked: Set<String>) throws -> (sorted: Int, none: Int, waiting: Int) {
        let (done, map, left) = try lock.withLock {
            let map = try topicMap()
            let done = try rows("SELECT id, data FROM visit_topics WHERE data IS NOT NULL").map {
                ($0.id, try readLabel($0.data))
            }.filter { map.isChosen($0.1) || !map.links(of: $0.1).isEmpty }
            return (done, map, try rows("SELECT id, data FROM visits"))
        }
        let answered = Set(done.map(\.0))
        let waiting = try left.filter { !answered.contains($0.id) }.map(readVisit).filter {
            $0.kind != .chat && !blocked.contains($0.app) && !isUncheckedBrowser($0.app)
        }
        let sorted = done.filter { !map.links(of: $0.1).isEmpty }.count
        return (sorted, done.count - sorted, waiting.count)
    }

    func videoFacts(_ ids: Set<String>) throws -> [String: VideoFacts] {
        try lock.withLock {
            var found: [String: VideoFacts] = [:]
            for id in ids { found[id] = try readVideo(id) }
            return found
        }
    }

    func readVideo(_ id: String) throws -> VideoFacts? {
        try rows("SELECT id, data FROM videos WHERE mark = ?", blob: mark(["video", id])).first
            .map { try JSONDecoder().decode(VideoFacts.self, from: decrypt($0.data)) }
    }

    /// Hands over the captures of some places, newest first, until `visit` returns false. Those that still wait to be
    /// organised are looked through one by one, and the rest are found through their place.
    func captures(in keys: Set<String>, _ visit: (Capture) -> Bool) throws {
        let (organised, waiting) = try lock.withLock {
            let id = try readProgress().id
            return (id, try rows("SELECT id, data FROM captures WHERE id > \(id) ORDER BY id DESC"))
        }
        for row in waiting {
            let capture = try JSONDecoder().decode(Capture.self, from: decrypt(row.data))
            guard let key = placeKey(bundleID: capture.bundleID, url: capture.url), keys.contains(key) else { continue }
            guard visit(capture) else { return }
        }
        let ids = try places().filter { keys.contains($0.key) }.map { String($0.id) }.joined(separator: ",")
        var before = organised + 1
        while !Task.isCancelled {
            let batch = try lock.withLock {
                try rows(
                    "SELECT c.id, c.data FROM capture_places p JOIN captures c ON c.id = p.id "
                        + "WHERE p.place IN (\(ids)) AND p.id < \(before) ORDER BY p.id DESC LIMIT 50")
            }
            guard let last = batch.last else { return }
            before = last.id
            for row in batch where !visit(try JSONDecoder().decode(Capture.self, from: decrypt(row.data))) { return }
        }
    }
}
