// ScreenTime.swift: counts how long each app was in front, and what was open inside it: websites, videos,
// documents and chats. It saves only names, seconds and how many messages you sent, never the messages.
// Every five seconds it looks at the front app, while recording is on.

import Foundation

struct ScreenDay: Codable, Equatable {
    struct App: Codable, Equatable {
        var name: String
        var seconds = 0.0
        var sites: [String: Site] = [:]  // browsers
        var items: [String: Double] = [:]  // other apps: windows, or chats
        var sent: [String: Int] = [:]  // messages sent in each chat
    }

    struct Site: Codable, Equatable {
        var seconds = 0.0
        var items: [String: Double] = [:]
    }

    var day: String  // such as 2026-12-25
    var apps: [String: App] = [:]  // by bundle ID; "" is all blocked apps together, without names
}

extension ScreenDay {
    /// The same time, without the names of blocked apps, and without what was open in browsers that cannot be checked
    /// for private windows.
    func withoutNames(of blocked: Set<String>) -> ScreenDay {
        var day = self
        for (id, app) in apps where !id.isEmpty {
            if blocked.contains(id) || alwaysBlocked.contains(id) {
                day.apps[id] = nil
                day.apps["", default: .init(name: "Blocked apps")].seconds += app.seconds
            } else if isUncheckedBrowser(id) {
                (day.apps[id]!.sites, day.apps[id]!.items) = ([:], [:])
            }
        }
        return day
    }
}

func dayName(_ date: Date) -> String { String(writeTime(date).prefix(10)) }

/// "https://www.youtube.com/watch?v=1" becomes "youtube.com". Browser pages such as new tabs have no site.
func siteName(_ url: String?) -> String? {
    guard let url = url.flatMap({ URL(string: $0) }), ["http", "https"].contains(url.scheme),
        let host = url.host()?.lowercased(), !host.isEmpty
    else { return nil }
    return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
}

@MainActor
final class ScreenTime: ObservableObject {
    @Published private(set) var today: ScreenDay?
    private let recorder: Recorder
    private let eyes: Eyes
    private var lastTick: Date?
    private var lastSave = Date.distantPast
    private var unsaved = false
    private var isLooking = false
    private var lastChat: OpenChat?
    private var lastPage: String?  // kept in memory only
    private var visits = VisitLog()  // see Memory.swift
    private var settling: (page: String, since: Date, isDone: Bool)?

    /// For sorting into topics. A new page is in front, and should be looked at again after three seconds.
    var onNewPage: (() -> Void)?

    /// It is still there with the same title, and is saved.
    var onSettled: (() -> Void)?

    init(recorder: Recorder, eyes: Eyes) {
        self.recorder = recorder
        self.eyes = eyes
    }

    /// Called every five seconds.
    func tick(now: Date = Date()) async {
        guard !isLooking else { return }
        // At most ten seconds, so that a sleeping Mac does not count.
        let seconds = min(max(now.timeIntervalSince(lastTick ?? now), 0), 10)
        lastTick = now
        guard recorder.isRecording else { return save() }
        guard seconds > 0, let app = eyes.frontApp(), !eyes.isAway(app) else { return }
        // This app is in front, so somebody may be looking for what they just did.
        guard !alwaysBlocked.contains(app.bundleID) else { return save(now: now) }

        isLooking = true
        defer { isLooking = false }
        let isBlocked = recorder.isBlocked(app)
        let savesChats = recorder.savesChats
        var isPrivate = false
        var site: String?
        var item: String?
        var chat: OpenChat?
        var url: String?
        if !isBlocked {
            let window = await eyes.window(app)
            isPrivate = isPrivateWindow(bundleID: app.bundleID, title: window.title)
            // A private window counts for the browser, but its website is not even read.
            if isPrivate {
            } else if showsWebsites(app.bundleID) {
                let page = await eyes.page(window)
                url = page?.url
                site = siteName(url)
                item =
                    activityName(title: page?.title, url: page?.url)
                    ?? (savesChats ? activityName(title: window.title, url: page?.url) : nil)  // the window was read earlier, and can have been a chat then
                // The time, but not with whom
                if !savesChats, url == nil || isChatPage(url) { (item, url) = (nil, site.map { "https://\($0)/" }) }
            } else if !savesChats, chatApps.contains(app.bundleID) {
            } else if app.bundleID == "net.whatsapp.WhatsApp" {
                chat = await eyes.chat(window)
                item = chat?.name
            } else {
                item = activityName(title: window.title)
            }
        }
        // New messages come without a click, so look again while a chat is open and somebody uses the Mac.
        if !isBlocked, !isPrivate, isWatchedChat(app.bundleID, url) {
            Task { await recorder.capture(onlyNewMessages: true) }
        }
        // Another page or document can open without a click, for example with the keyboard.
        if !isBlocked, !isPrivate, let page = url ?? item, page != lastPage {
            lastPage = page
            recorder.somethingHappened(isAppSwitch: url != nil)
        }
        item = item.map { hideSecrets($0, codes: false) }
        // Something changed while looking? Then this moment is not counted.
        guard recorder.isRecording, eyes.frontApp() == app, recorder.isBlocked(app) == isBlocked,
            recorder.savesChats == savesChats
        else { return }
        guard load(dayName(now)) else { return }
        let id = isBlocked ? "" : app.bundleID
        var entry = today!.apps[id] ?? .init(name: isBlocked ? "Blocked apps" : clean(app.name))
        entry.seconds += seconds
        if showsWebsites(id) {
            if let site {
                entry.sites[site, default: .init()].seconds += seconds
                add(seconds, to: &entry.sites[site]!.items, item)
            }
        } else if !isBlocked {
            add(seconds, to: &entry.items, item)
        }
        let sent = newMessages(chat, now: now)
        if let chat, sent > 0 { entry.sent[chat.name, default: 0] += sent }
        today!.apps[id] = entry
        if !isBlocked, !isPrivate,
            let look = Visit(
                app: app, title: item, url: url, seconds: seconds,
                playing: site != nil && eyes.isPlaying(app), now: now)
        {
            visits.add(look)
            unsaved = true
            settle(look, now: now)
        } else {
            settling = nil
        }
        unsaved = true
        if now.timeIntervalSince(lastSave) >= 10 { save(now: now) }
    }

    private func settle(_ look: Visit, now: Date) {
        if settling?.page != look.topicKey {
            settling = (look.topicKey, now, false)
            onNewPage?()
        } else if !settling!.isDone, now.timeIntervalSince(settling!.since) >= 3, let onSettled {
            settling!.isDone = true
            save(now: now)
            onSettled()
        }
    }

    private func add(_ seconds: Double, to items: inout [String: Double], _ name: String?) {
        let name = name ?? "Unknown"
        // Some apps put a clock or a counter in their title. After 300 names, new ones go in Other.
        guard items[name] != nil || items.count < 300 else { return }
        items[name, default: 0] += seconds
    }

    /// Counts messages that appeared since the last look at the same chat. No keys are watched for this.
    private func newMessages(_ chat: OpenChat?, now: Date) -> Int {
        guard let chat, chat.name == lastChat?.name else {
            lastChat = chat  // just opened: everything in view was already there
            return 0
        }

        var count = 0
        for (message, times) in chat.sent {
            let before = lastChat!.sent[message, default: 0]
            guard times > before else { continue }
            lastChat!.sent[message] = times
            if isFresh(message, now: now) { count += times - before }
        }
        return count
    }

    /// Continues with what was already saved for this day. If that cannot be read, nothing is counted over it.
    @discardableResult
    func load(_ day: String = dayName(Date())) -> Bool {
        if today?.day == day { return true }
        save()
        guard let days = try? recorder.store?.screenDays() else { return false }
        today = days.first { $0.day == day } ?? ScreenDay(day: day)
        return true
    }

    func save(now: Date = Date()) {
        guard unsaved, let today, let store = recorder.store,
            let saved = try? store.save(today, visits: visits.toSave)
        else { return }
        visits.saved(saved, now: now)
        unsaved = false
        lastSave = now
        recorder.keepUnderLimit()
    }

    /// Used when all data is deleted.
    func forget() {
        today = nil
        lastChat = nil
        lastPage = nil
        settling = nil
        visits = VisitLog()
        unsaved = false
    }
}

// MARK: - What to show

struct TimeRow: Identifiable {
    var id: String
    var name: String
    var seconds: Double
    var note: String?
    var children: [TimeRow]?  // always add up to `seconds`
}

/// The most used first. Apps that were blocked later lose their names here too.
func timeRows(_ day: ScreenDay, blocked: Set<String>, most: Int = 15) -> [TimeRow] {
    /// Keeps the longest ones, and puts the rest in Other: new tabs, private windows, and what is used least.
    func fold(_ rows: [TimeRow], in parent: String, total: Double) -> [TimeRow]? {
        var rows = Array(sorted(rows).prefix(most))
        let other = total - rows.reduce(0) { $0 + $1.seconds }
        if other >= 1 { rows.append(TimeRow(id: parent + "\nOther", name: "Other", seconds: other)) }
        return rows.isEmpty ? nil : rows
    }

    func sorted(_ rows: [TimeRow]) -> [TimeRow] { rows.sorted { ($0.seconds, $1.name) > ($1.seconds, $0.name) } }

    var rows: [TimeRow] = []
    for (id, app) in day.withoutNames(of: blocked).apps {
        let sites = app.sites.map { name, site in
            let place = id + "\n/" + name
            let items = site.items.map { TimeRow(id: place + "\n/" + $0.key, name: $0.key, seconds: $0.value) }
            return TimeRow(
                id: place, name: name, seconds: site.seconds, children: fold(items, in: place, total: site.seconds))
        }
        let items = app.items.map { name, seconds in
            let sent = app.sent[name].map { "\($0) sent" }
            let note = id == "net.whatsapp.WhatsApp" && name != "Unknown" ? sent ?? "chat open" : nil
            return TimeRow(id: id + "\n/" + name, name: name, seconds: seconds, note: note)
        }
        rows.append(
            TimeRow(
                id: id, name: app.name, seconds: app.seconds,
                children: id.isEmpty ? nil : fold(sites + items, in: id, total: app.seconds)))
    }
    return sorted(rows)
}

/// 3725 becomes "1h 2m", and 95 becomes "1m 35s".
func duration(_ seconds: Double) -> String {
    let all = Int(seconds.rounded())
    if all >= 3600 { return "\(all / 3600)h \(all % 3600 / 60)m" }
    return all >= 60 ? "\(all / 60)m \(all % 60)s" : "\(all)s"
}
