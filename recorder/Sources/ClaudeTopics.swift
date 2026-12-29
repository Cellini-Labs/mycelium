// ClaudeTopics.swift: lets Claude sort new items into topics and name new topics, only if you choose it in Settings.
// Claude runs online.
//
// Anthropic gets the names and descriptions of your topics, and up to 40 items in one request: the title and website or
// app of a page, with up to 200 letters of the page if the title says little, or up to 300 letters of a piece of a
// chat. Chats, mail and AI talks go only while you include them, blocked apps, private windows and pictures never. Each
// request is in the list in Settings before it is sent.
// There is a limit for each day. What was there before is sent only from a button, with a limit of its own.
//
// There were two questions for this. Who said yes only to the first one gets what that was about: titles without chats,
// and no new topics.

import Foundation
import SwiftUI

/// Sorting of older items, from the button on. It goes on by itself, also after a restart, until it is done, paused or
/// at its limit.
struct OlderRun: Codable, Equatable {
    var top: Date  // what came after it began is not part of it
    var next: Date  // what is not older than this is done
    var spent = 0.0, limit: Double  // dollars
    var isPaused = false
}

let groupSize = 40

/// A group goes when so many wait. After 2 minutes three are enough, and after 10 minutes one.
let enoughForClaude = 10
let fewForClaude = 3
let shortWait = 120.0
let longWait = 600.0

/// After a problem: 1, 5 and then 30 minutes.
let waitsAfterProblem = [60.0, 300, 1800]

/// What sorting cost and how much was sorted. A day begins again only on a later day.
struct SpentToday: Codable, Equatable {
    var day = "", dollars = 0.0
    var items: Int?, month: String?, monthDollars: Double?, monthItems: Int?  // the month is with older items

    mutating func turn(to today: String) {
        // A day to come is from a clock that was wrong. Its amount counts for today, or the limit would last until that
        // day.
        if today > day { (dollars, items) = (0, 0) }
        let now = String(today.prefix(7))
        if now > month ?? "" { (monthDollars, monthItems) = (0, 0) }
        (day, month) = (today, now)
    }
}

// Dollars: for one start of older items, and for new items in a day if you chose nothing else.
let mostForRedo = 2.0
let mostForNews = 0.05
let dailyLimits = [0.02, 0.05, 0.1, 0.25]

func claudeTopicsBody(_ rules: String, _ text: String, count: Int) -> Data? {
    let body: [String: Any] = [
        "model": claudeModel, "max_tokens": mostWritten(count), "thinking": ["type": "adaptive"],
        "output_config": [
            "effort": "low", "format": ["type": "json_schema", "schema": claudeSortingForm] as [String: Any],
        ] as [String: Any],
        "system": rules, "messages": [["role": "user", "content": [["type": "text", "text": text]]]],
    ]
    return try? JSONSerialization.data(withJSONObject: body, options: .sortedKeys)
}

/// With room for its thinking, which counts too.
private func mostWritten(_ count: Int) -> Int { 1000 + 80 * count }

/// The most that a request can cost. Two bytes for a token is more than any language needs.
func highestCost(_ rules: String, _ text: String, count: Int) -> Double {
    ClaudeTalk.dollars([
        "input_tokens": Double(rules.utf8.count + text.utf8.count) / 2 + 500,
        "output_tokens": Double(mostWritten(count)),
    ])
}

/// About what it costs to sort so many items.
func likelyCost(_ items: [SortItem], _ rules: String) -> Double {
    let groups = (items.count + groupSize - 1) / groupSize
    let read = Double(groups * (rules.count + 1500) + items.reduce(0) { $0 + min($1.text.count, 320) + 6 }) / 3
    return ClaudeTalk.dollars(["input_tokens": read, "output_tokens": 0])
        + ClaudeTalk.dollars(["output_tokens": Double(items.count * 30 + groups * 400)])
}

extension Sorter {
    /// Nil if Claude does not sort now, such as while recording is paused. After damaged settings nothing goes out
    /// before you have looked at them.
    var claudeChoice: ClaudeChoice? {
        guard settings.isOn, recorder.isRecording, !recorder.needsCheck, var choice = claude?.choice,
            choice.sortsTopics == true, Date() >= claudeRest
        else { return nil }
        choice.way = ClaudeWay()  // only for Ask
        return choice
    }

    /// The first question said that it costs at most this much.
    var mostToday: Double { claude?.choice?.makesTopics == true ? settings.mostPerDay ?? mostForNews : mostForNews }

    /// If a piece of a chat may go by itself: all of it was written after your last yes. If the clock was set back,
    /// that cannot be told.
    func isNews(_ item: SortItem) -> Bool {
        guard item.date > Date() - newsSeconds else { return false }
        guard item.isTalk else { return true }  // what was open before is marked in the database
        guard let since, since <= Date(), let begin = item.begin else { return false }
        return begin > since
    }

    /// Also what waits is history now: it was opened before you chose this.
    func choiceChanged() throws {
        choices += 1
        since = Date()
        (older, olderItems, halves, claudeRest, newRest, claudeNote, leftByClaude, askedOnce, failures, waitsSince) = (
            nil, nil, [], .distantPast, .distantPast, nil, [], [], 0, nil
        )
        if claude?.choice?.sortsTopics == true {
            guard let store = recorder.store else { throw StoreError("The saved data is not open.") }
            try store.markWaitingAsOld()
        }
        load()
        Task { await run() }
    }

    // MARK: Older items

    /// What the button would send. Sends nothing.
    func planOlder() async -> (items: [SortItem], dollars: Double)? {
        guard let store = recorder.store, let choice = claude?.choice, choice.sortsTopics == true else { return nil }
        let hidden = recorder.blocked.union(alwaysBlocked)
        let chats = recorder.savesChats
        let older = older
        let (narrow, broad) = topicsForClaude(choice)
        let rules = claudeSortingRules(narrow, broad: broad, canMake: choice.makesTopics == true)
        do {
            return try await Task.detached {
                let items = try store.olderItems(
                    choice, from: older?.top ?? Date(), before: older?.next ?? .distantFuture, hiding: hidden,
                    withChats: chats)
                return (items, likelyCost(items, rules))
            }.value
        } catch {
            claudeNote = error.localizedDescription
            return nil
        }
    }

    /// The most that this start may cost.
    static func limit(for dollars: Double) -> Double { min(mostForRedo, max(0.05, dollars * 2)) }

    /// Only from the button, after you saw the plan.
    func startOlder(_ plan: (items: [SortItem], dollars: Double)) async {
        guard let first = plan.items.first, older?.isPaused != false, claude?.choice?.sortsTopics == true else {
            return
        }
        let old = older ?? OlderRun(top: first.date, next: .distantFuture, limit: 0)
        older = OlderRun(
            top: old.top, next: old.next, spent: old.spent, limit: old.spent + Self.limit(for: plan.dollars))
        (olderItems, claudeNote, claudeRest) = (plan.items.filter { $0.date < old.next }, nil, .distantPast)
        do { try saveSpent() } catch { claudeNote = error.localizedDescription }
        await run()
    }

    func pauseOlder(_ why: String? = nil) {
        guard older != nil else { return }
        (older!.isPaused, olderItems, claudeNote) = (true, nil, why)
        halves.removeAll(where: \.isOlder)
        do { try saveSpent() } catch { claudeNote = error.localizedDescription }
    }

    // MARK: One request

    /// The topics that Claude may know: yours and those that Mycelium made, and the broad ones, except where yours took
    /// their place.
    private func topicsForClaude(_ choice: ClaudeChoice) -> (narrow: [Topic], broad: [Topic]) {
        (
            topics.filter { !$0.isBroad && choice.mayKnow($0) },
            broadOnes(topics, notes).compactMap { $0 }.filter(\.isBroad)
        )
    }

    /// New items first, then new topics, then older items. False if there is nothing to send now.
    func sortWithClaude(_ store: Store) async throws -> Bool {
        guard let choice = claudeChoice, let claude else { return false }
        let every = topics
        let (topics, broad) = topicsForClaude(choice)
        let hidden = recorder.blocked.union(alwaysBlocked)
        let choices = choices
        let canMake = choice.makesTopics == true
        let chats = recorder.savesChats
        guard canMake || !topics.isEmpty || !broad.isEmpty else { return false }
        spentToday.turn(to: dayName(Date()))
        var group: [SortItem] = []
        var folders: [NewFolder] = []
        var pairs: [TopicQuestion] = []
        var isOlder = false
        var isHalf = false
        if let half = halves.first {
            halves.removeFirst()
            (group, isOlder, isHalf) = (half.items, half.isOlder, true)
        } else {
            if Date() >= newRest {
                let left = leftByClaude
                var new = try await Task.detached(priority: .utility) {
                    try store.waiting([1], hiding: hidden, except: left, limit: groupSize) { item, _ in
                        item.date < Date() - newsSeconds || !choice.maySort(item)
                    }
                }.value
                try await readTalks(store)
                new += talks.filter {
                    !$0.isOld && !left.contains($0.item.mark) && isNews($0.item) && choice.maySort($0.item)
                }.map(\.item)
                if canMake { folders = try await readyFolders(store, choice) }
                if new.isEmpty { waitsSince = nil } else if waitsSince == nil { waitsSince = Date() }
                let waited = waitsSince.map { Date().timeIntervalSince($0) } ?? 0
                if !folders.isEmpty || new.count >= enoughForClaude || waited >= shortWait && new.count >= fewForClaude
                    || waited >= longWait
                {
                    group = Array(new.prefix(groupSize))
                }
            }
            if group.isEmpty, folders.isEmpty {
                guard let older, !older.isPaused else { return false }
                if olderItems == nil {
                    olderItems = try await Task.detached(priority: .utility) {
                        try store.olderItems(
                            choice, from: older.top, before: older.next, hiding: hidden, withChats: chats)
                    }.value
                    guard self.older == older else { return true }
                }
                guard let items = olderItems, !items.isEmpty else {
                    (self.older, olderItems) = (nil, nil)
                    try saveSpent()
                    return true
                }
                (group, isOlder) = (Array(items.prefix(groupSize)), true)
            }
        }
        let whole = group
        var again: [SortItem] = []
        if canMake {
            let items = group
            group = try await Task.detached(priority: .utility) {
                try items.map { item in
                    var item = item
                    item.words = try store.words(of: item)
                    return item
                }
            }.value
        }
        // Only along with other work.
        if canMake, !isHalf { pairs = try await pairsToAsk(store, choice) }
        // macOS may ask for the password here, and waits for the answer.
        let keychain = claude.keychain
        guard let key = await Task.detached(operation: { keychain.read("key") }).value else {
            rest("The Anthropic key could not be read from the Keychain.", until: .distantFuture)
            return false
        }
        let subjects = canMake && !(group.isEmpty && folders.isEmpty) ? try await looseItems(store) : []
        // Something may have changed in the meantime. After this it waits for nothing until it sends, so that what is
        // turned off stays here.
        guard recorder.store === store, claudeChoice == choice, self.choices == choices, self.topics == every,
            !isOlder || older?.isPaused == false,
            recorder.blocked.union(alwaysBlocked) == hidden, recorder.savesChats == chats
        else {  // new topics and pairs can be from an app that you blocked just now
            // A half is in no list any more, so it waits for the next try. Not for other data, or after a change of
            // what may be sent.
            if isHalf, recorder.store === store, self.choices == choices, claudeChoice == choice,
                recorder.savesChats == chats, !isOlder || older?.isPaused == false
            {
                halves.insert((whole, isOlder), at: 0)
            }
            return true
        }
        group = group.filter { !recorder.blocked.contains($0.app) && (!$0.isTalk || recorder.savesChats) }

        var said = SortedByClaude("", items: 0, folders: 0, pairs: 0, [])
        if !group.isEmpty || !folders.isEmpty {
            let used = bySubject(subjects.filter(choice.maySort)).prefix(mostUsed).map(\.name)
            let rules = claudeSortingRules(topics, broad: broad, canMake: canMake, used: used)
            let text = claudeSortingText(group, folders, pairs)
            let count = group.count + 2 * folders.count + pairs.count
            let cost = highestCost(rules, text, count: count)
            if isOlder, let older, older.spent + cost > older.limit {
                pauseOlder("Sorting older items stopped at its limit. You can continue it.")
                return true
            }
            if !isOlder, spentToday.dollars + cost > mostToday {
                (newRest, halves) = (Calendar.current.startOfDay(for: Date()) + 86_400, [])
                claudeNote =
                    "Claude reached the limit for today. Until tomorrow this Mac sorts by itself, without new topics."
                return true
            }
            guard let body = claudeTopicsBody(rules, text, count: count) else {
                rest("The request could not be made.")
                return false
            }
            try store.log(
                AIRequest(
                    client: "Topics, with Claude", tool: "sort",
                    details: "\(group.count) items" + (folders.isEmpty ? "" : ", \(folders.count) new topics"),
                    charactersSent: body.count,
                    sent: (["Your topics:"] + (topics + broad).map { "\($0.name): \($0.about)" }
                        + (used.isEmpty ? [] : ["", "Subjects so far: " + used.joined(separator: ", ")]) + ["", text])
                        .joined(separator: "\n")))
            // The highest cost counts before anything is sent, also if Mycelium ends now or the request is refused.
            func spend(_ dollars: Double) {
                if isOlder { older?.spent += dollars } else { spentToday.dollars += dollars }
                spentToday.monthDollars = (spentToday.monthDollars ?? 0) + dollars
            }
            spend(cost)
            try saveSpent()
            let (reply, dollars, problem, isCut) = await ask(body, key)
            guard recorder.store === store else { return false }
            if let dollars {
                spend(dollars - cost)
                try saveSpent()
            }
            // Turned off, or changed, while Claude was thinking: its answer is not used.
            guard self.choices == choices, settings.isOn else { return true }
            if let problem {
                rest(problem)
                return false
            }
            if isCut {
                // Refused, or too long. In two halves once, so that one item does not keep the others from being
                // sorted.
                if !isHalf, group.count > 1 {
                    halves = [
                        (Array(group.prefix(group.count / 2)), isOlder),
                        (Array(group.dropFirst(group.count / 2)), isOlder),
                    ]
                } else {
                    leftByClaude.formUnion(group.map(\.mark))
                }
            } else {
                said = SortedByClaude(
                    reply ?? "", items: group.count, folders: folders.count, pairs: pairs.count, topics, broad: broad)
                unread = said.items.isEmpty && said.folders.isEmpty && said.pairs.isEmpty ? unread + 1 : 0
                // Three in a row are more than bad luck.
                if unread >= 3 {
                    unread = 0
                    rest("Claude's answers could not be read.")
                    return false
                }
                (failures, claudeNote) = (0, nil)
            }
            guard self.topics == every else { return true }
            let given = Set(said.items.values.flatMap(\.topics))
            try add(broad.filter { given.contains($0.id) }, store)
            for (index, item) in group.enumerated()
            where !recorder.blocked.contains(item.app) && (!item.isTalk || recorder.savesChats) {
                if let one = said.items[index] {
                    guard
                        try store.label(
                            item.mark, one.topics, by: "Claude", offered: topics + broad, sortedBy: self.topics,
                            subject: canMake ? one.subject : nil, isTalk: item.isTalk, count: item.count)
                    else { return true }
                    talks.removeAll { $0.item.mark == item.mark }
                } else if !isCut {
                    // It is asked about once more.
                    if !askedOnce.insert(item.mark).inserted {
                        leftByClaude.insert(item.mark)
                    } else if isOlder {
                        again.append(item)
                    }
                }
            }
            (spentToday.items, spentToday.monthItems) = (
                (spentToday.items ?? 0) + said.items.count, (spentToday.monthItems ?? 0) + said.items.count
            )
            // What you did not want where Claude puts it gets the next best
            (hasSorted, needsLesson, loose, homeless) = (true, true, nil, nil)
            for (index, folder) in folders.enumerated() where !isCut || !isHalf {
                try await make(folder, said.folders[index], choice, store)
            }
            for (index, pair) in pairs.enumerated() { try settle(pair, said.pairs[index], store) }
        }
        if isOlder {
            // Also if it was paused while Claude was thinking: these are done.
            if !isHalf, let items = olderItems { olderItems = Array(items.dropFirst(whole.count)) }
            olderItems?.append(contentsOf: again)
            if let old = older { older!.next = min(old.next, whole.last!.date) }
        } else if !isHalf {
            waitsSince = nil
        }
        try saveSpent()
        return true
    }

    /// The small AI sorts until then.
    private func rest(_ problem: String, until: Date? = nil) {
        claudeRest = until ?? Date() + waitsAfterProblem[min(failures, waitsAfterProblem.count - 1)]
        (failures, claudeNote, halves) = (failures + 1, problem, [])
    }

    private nonisolated func ask(_ body: Data, _ key: String) async -> (
        reply: String?, dollars: Double?, problem: String?, isCut: Bool
    ) {
        do {
            let (data, status) = try await send(claudeRequest("messages", key: key, body: body))
            guard status == 200 else { return (nil, nil, claudeProblem(status, data), false) }
            guard let reply = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                let blocks = reply["content"] as? [[String: Any]]
            else { return (nil, nil, nil, false) }
            let dollars = (reply["usage"] as? [String: Any]).map(ClaudeTalk.dollars)
            if ["refusal", "max_tokens"].contains(reply["stop_reason"] as? String) { return (nil, dollars, nil, true) }
            return (
                blocks.filter { $0["type"] as? String == "text" }.compactMap { $0["text"] as? String }.joined(),
                dollars, nil, false
            )
        } catch {
            // Without a connection nothing was sent, so it cost nothing.
            return (nil, (error as? URLError)?.isWithoutConnection == true ? 0 : nil, claudeProblem(error), false)
        }
    }
}

// MARK: - Settings

struct ClaudeTopicsRows: View {
    @ObservedObject var claude: ClaudeSettings
    @ObservedObject var sorter: Sorter
    @Binding var settings: SortingSettings
    @State private var isAsking = false
    @State private var isPlanning = false
    @State private var isShowingPlan = false
    @State private var left: (items: [SortItem], dollars: Double)?  // counted when Settings opens
    @State private var plan: (items: [SortItem], dollars: Double) = ([], 0)
    static let question = "Let Claude sort in the background, and make topics?"
    static let explanation = """
        While you use the Mac, Mycelium sends Anthropic the title and the website or app of each new page, video, search and window. That includes the words you search for and the names of files, and a title can name a person, an illness or a bank. If a title says little, up to 200 letters of the page go along. So do your topics, and what else your items were about.

        With Chats on for Claude, pieces of your new chats go too, also what other people wrote: up to 300 letters of each, without the name of the chat. With Mail and talks with AI apps on for Claude, their titles go too. Both switches are in Settings > AI, and count for this at once. Claude sorts only while it is also the one who answers in Ask.

        New topics come from Claude: when \(fewestItems) items are about the same thing, it gives them a name and a description. When two topics that Mycelium made share many items, Claude also gets up to \(mostTitles) titles of each, and says if they are the same.

        Never sent: pictures and words read from them, blocked apps and private windows. An app or site Mycelium doesn't know is sent like any other, and a page can quote a message. Likely passwords are hidden, but some can be missed.

        Anthropic deletes what it gets within 30 days, but keeps it up to 2 years if its safety checks flag it, and longer if the law requires it. New items cost at most $\(String(format: "%.2f", mostForNews)) a day from your Anthropic account, and you can change that. Items from before are not sent until you start that. You can turn this off at any time.
        """

    var body: some View {
        let isOn = claude.choice?.sortsTopics == true
        let canMake = claude.choice?.makesTopics == true
        Toggle(
            "Sort with Claude, online",
            isOn: Binding(get: { isOn }, set: { if $0 { isAsking = true } else { choose(nil) } })
        )
        .disabled(!claude.isOn || !sorter.settings.isOn)
        .confirmationDialog(Self.question, isPresented: $isAsking) {
            Button("Sort with Claude") { choose(true) }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(Self.explanation)
        }
        if !claude.isOn {
            Text(
                claude.kept?.sortsTopics == true
                    ? "Claude sorts only while it also answers in Ask. To go on, choose Claude there or in Settings > AI."
                    : "To use Claude here, first choose it in Settings > AI."
            ).type(12).foregroundStyle(Color.quiet)
        }
        if isOn, !canMake {
            HStack {
                Text("Claude sorts by titles only. It can also make new topics, and sort chats if you include them.")
                Spacer()
                Button("Allow…") { isAsking = true }
            }
        }
        if isOn {
            if canMake {
                Picker(
                    "Most for new items in a day",
                    selection: Binding(
                        get: { settings.mostPerDay ?? mostForNews },
                        set: {
                            settings.mostPerDay = $0
                            sorter.newRest = .distantPast
                        })
                ) {
                    ForEach(dailyLimits, id: \.self) { Text(String(format: "$%.2f", $0)).tag($0) }
                }
                if claude.choice?.sendsChats == true {
                    Text("New chats go to Claude too, because Chats is on for Claude in Settings > AI.").type(12)
                        .foregroundStyle(Color.quiet)
                }
            }
            let spent = sorter.spentToday
            let isToday = spent.day == dayName(Date())
            LabeledContent(
                "Cost",
                value:
                    "\(Self.money(isToday ? spent.dollars : 0)) today for new items, \(Self.money(spent.monthDollars ?? 0)) this month"
            )
            LabeledContent(
                "Sorted by Claude",
                value:
                    "\((isToday ? spent.items ?? 0 : 0).formatted()) today, \((spent.monthItems ?? 0).formatted()) this month"
            )
            HStack {
                Text(
                    sorter.older.map {
                        $0.isPaused
                            ? "Older items are not finished, \(Self.money($0.spent)) so far"
                            : "Sorting older items: \((sorter.olderItems?.count ?? 0).formatted()) left, \(Self.money($0.spent)) so far"
                    }
                        ?? (left.map {
                            $0.items.isEmpty
                                ? "All older items are sorted"
                                : "\($0.items.count.formatted()) older items still need a topic from Claude, \(Self.about($0.dollars))"
                        } ?? "Older items"))
                Spacer()
                if sorter.older?.isPaused == false {
                    Button("Pause") { sorter.pauseOlder() }
                } else {
                    Button(isPlanning ? "Counting…" : sorter.older == nil ? "Sort Older Items…" : "Continue…") {  // only counts, and then asks
                        isPlanning = true
                        Task {
                            if let found = await sorter.planOlder() {
                                (plan, left, isShowingPlan) = (found, found, true)
                            }
                            isPlanning = false
                        }
                    }.disabled(isPlanning)
                }
            }
            .task(id: sorter.older == nil) { if sorter.older == nil { left = await sorter.planOlder() } }
            .confirmationDialog(
                plan.items.isEmpty
                    ? "There is nothing to send" : "Send \(plan.items.count.formatted()) items to Anthropic?",
                isPresented: $isShowingPlan
            ) {
                if !plan.items.isEmpty {
                    Button("Start") {
                        let plan = plan
                        Task { await sorter.startOlder(plan) }
                    }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text(Self.planText(plan, claude.choice))
            }
        }
        if let problem = sorter.claudeNote { Warning(problem) }
    }

    static func about(_ dollars: Double) -> String { (dollars > 0 && dollars < 0.01 ? "" : "about ") + money(dollars) }
    static func money(_ dollars: Double) -> String {
        dollars <= 0 ? "$0" : dollars < 0.01 ? "less than $0.01" : String(format: "$%.2f", dollars)
    }

    static func planText(_ plan: (items: [SortItem], dollars: Double), _ choice: ClaudeChoice?) -> String {
        let talks = plan.items.count(where: \.isTalk)
        let canMake = choice?.makesTopics == true
        return
            "These are \((plan.items.count - talks).formatted()) titles with their website or app\(canMake ? ", with a few words of the page where the title says little" : ""), and \(talks == 0 ? "no chats" : "\(talks.formatted()) pieces of chats, up to 300 letters of each"). "
            + "\(choice?.sendsMail == true ? "Mail and talks with AI apps are among them." : "Mail and talks with AI apps are left out where Mycelium knows them.") "
            + "This costs \(about(plan.dollars)), and at most \(money(Sorter.limit(for: plan.dollars))). What Claude sorted before is not sent again, and topics you chose yourself stay. You can pause it, and it goes on after a restart."
    }

    private func choose(_ isOn: Bool?) {
        guard var choice = claude.choice else { return }
        (choice.sortsTopics, choice.makesTopics) = (isOn, isOn)
        claude.choose(choice)
    }
}
