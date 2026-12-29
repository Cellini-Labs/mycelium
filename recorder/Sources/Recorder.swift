// Recorder.swift: decides when to capture, and makes sure nothing is saved that should not be.

import AppKit
import ApplicationServices

struct FrontApp: Equatable {
    var pid: pid_t
    var bundleID: String
    var name: String
}

struct WindowInfo {
    var title: String?
    var frame: CGRect?
    var element: AXUIElement?  // nil if the app does not answer Accessibility
    var inBrowser = false
}

struct WebPage {
    var url: String?
    var title: String?
}

/// Everything the recorder can see. The tests swap in a made-up version of this.
struct Eyes {
    var hasPermission: () -> Bool
    var frontApp: () -> FrontApp?
    var window: (FrontApp) async -> WindowInfo
    var text: (WindowInfo) async -> WindowText
    var lists: ([ListEnd]) async -> [ListEnd]  // the same lists as they are now
    var picture: (FrontApp, WindowInfo) async -> CGImage?
    var wordsInPicture: (CGImage) async -> [String]
    var page: (WindowInfo) async -> WebPage?
    var chat: (WindowInfo) async -> OpenChat?  // only for WhatsApp
    var isAway: (FrontApp) -> Bool  // nobody is using the Mac
    var isPlaying: (FrontApp) -> Bool  // a video in this app keeps the screen on
}

/// Something fails again and again: 5 times in 10 minutes or more, or twice in an hour or more. Only a success starts
/// the time again: while a page that is saved already is in front there is nothing to try, and new pages in between are
/// still lost.
/// The clock is one that nobody can change, and it stops while the Mac sleeps.
struct Failing {
    private(set) var isLong = false
    private var since: SuspendingClock.Instant?, count = 0

    mutating func failed(limit: Duration, now: SuspendingClock.Instant = .now) {
        count += 1
        since = since ?? now
        let time = since!.duration(to: now)
        isLong = count >= 5 && time >= limit || count >= 2 && time >= limit * 6
    }
}

/// @MainActor means all of this runs on the main thread, one piece at a time. That matters for privacy:
/// "Pause" can never happen halfway through the final check and save.
@MainActor
final class Recorder: ObservableObject {
    @Published private(set) var isRecording = false
    @Published private(set) var lastEvent = "Paused"
    @Published private(set) var problem: String?
    @Published private(set) var pausedUntil: Date?
    @Published private(set) var blocked: Set<String>

    private let eyes: Eyes
    var store: Store?
    var storageLimit: Int64
    var busyLimit = Duration.seconds(600)
    private var saving = Failing(), makingRoom = Failing()  // while another program has the file
    private static let notSaving =
        "Nothing is being saved right now, because another program keeps using the saved data. Trying again."
    private static let overLimit =
        "Your size limit can't be kept right now, because another program keeps using the saved data. Recording goes on."
    var onSave: () -> Void = {}

    // A capture notes the ticket number when it starts. Pausing, switching app, changing the blocked list
    // and deleting all data each change the number, so a capture already under way is thrown away.
    private var ticket = 0

    private var timer: Task<Void, Never>?, resume: Task<Void, Never>?
    private(set) var due: Date?, quickLooks = 0  // in a row, because another page came in between
    private var isCapturing = false, isPeeking = false, isMakingRoom = false, nextPeek = Date.distantPast
    private var lists: (app: FrontApp, ends: [ListEnd], isChat: Bool)?  // in the window that was read last
    private var lastCapture = Date.distantPast
    private var quick: Task<Void, Never>?, quickDue: Date?, lastQuick = Date.distantPast, gap = quickGap(lastTook: 0),
        settled = Date.distantPast, clicked = Date.distantPast
    private var arriving: (place: String, since: Date)?  // a new address, while the page may still show the old one

    /// Per app, on the page in front: see hiddenLines
    private var hidden: [String: (place: String, lines: [String: String])] = [:]

    /// Off means that nothing of a chat is saved: no text, no picture, no name.
    var savesChats = true { didSet { ticket += 1 } }

    /// The settings were damaged, so apps that you blocked may be missing in the list. Nothing is recorded or shared
    /// until you looked.
    @Published var needsCheck = false
    static let checkFirst = "Your settings were damaged. Check them in Settings, under Recording, first."

    /// The newest capture of each app. `text` is what the app gave, and `whole` is that with the words from the
    /// picture.
    private struct Seen {
        var text: String, dots: [UInt8]?, page: String, title: String, whole: String, savedWhole: Date
        var raw: String  // the same as `whole`, before anything was hidden in it
        // Its picture was dropped, and the next looks try to add one
        var lacking: (id: Int64, capture: Capture, tries: Int)?
        var isGrowing = false  // `lacking` comes from quick looks, and the next ones add to it
    }

    private var lastSeen: [String: Seen] = [:]
    private var timesRead: [String: Int] = [:]  // per app, or per website
    private var hidesText: Set<String> = []  // these need the picture as well
    private var usage = UsageLog()  // of Activity Monitor

    init(eyes: Eyes, store: Store?, blocked: Set<String>, storageLimit: Int64) {
        self.eyes = eyes
        self.store = store
        self.blocked = blocked
        self.storageLimit = storageLimit
    }

    // MARK: Start, pause and block

    /// What to do when the app is opened again: go on (`.distantPast`), go on when a pause ends, or stay paused (nil).
    /// Only what you chose counts, so quitting, or a problem that stops the recording, does not change it. It is saved
    /// with the settings.
    @Published var recordFrom: Date? {
        didSet { if recordFrom != oldValue { onChoice() } }
    }

    var onChoice: () -> Void = {}

    /// The app was opened again.
    func goOn() {
        guard let recordFrom, store != nil else { return }
        if recordFrom <= Date() { start() } else { wait(until: recordFrom) }
    }

    /// Paused by you, until you start it.
    func stayPaused() {
        pause()
        recordFrom = nil
    }

    func start() {
        stopWaiting()
        guard store != nil else { return }
        guard !needsCheck else {
            problem = Self.checkFirst
            return
        }
        guard eyes.hasPermission() else {
            problem = "Allow Accessibility and Screen Recording first."
            return
        }
        problem = nil
        (saving, makingRoom) = (Failing(), Failing())
        isRecording = true
        recordFrom = .distantPast
        lastEvent = "Recording started"
        somethingHappened(isAppSwitch: true)
    }

    /// Starts again by itself, unless anything else starts or stops the recording first.
    func pause(for seconds: Double) {
        guard isRecording else { return }
        pause()
        let end = Date() + seconds
        recordFrom = end
        wait(until: end)
    }

    private func wait(until end: Date) {
        pausedUntil = end
        resume = Task {
            try? await Task.sleep(for: .seconds(end.timeIntervalSinceNow))
            if !Task.isCancelled { start() }
        }
    }

    private func stopWaiting() {
        resume?.cancel()
        (resume, pausedUntil) = (nil, nil)
    }

    func pause(because reason: String? = nil) {
        stopWaiting()
        isRecording = false
        ticket += 1
        timer?.cancel()
        timer = nil
        due = nil
        quick?.cancel()
        (quick, quickDue) = (nil, nil)
        problem = reason
        lastEvent = "Paused"
    }

    func setBlocked(_ apps: Set<String>) {
        blocked = apps
        ticket += 1
    }

    func forget() {
        ticket += 1
        lastSeen = [:]
        timesRead = [:]
        hidden = [:]
        lists = nil
        hidesText = []
        usage = UsageLog()
    }

    func isBlocked(_ app: FrontApp) -> Bool {
        alwaysBlocked.contains(app.bundleID) || blocked.contains(app.bundleID)
    }

    // MARK: When

    func appSwitched() {
        ticket += 1
        somethingHappened(isAppSwitch: true)
    }

    /// Called for a click, a scroll, an app switch and the regular check. It is never told about keys.
    func somethingHappened(isAppSwitch: Bool = false) {
        guard isRecording else { return }
        let time = nextCapture(
            after: Date(), last: lastCapture, isAppSwitch: isAppSwitch,
            isChat: lists?.isChat == true && lists?.app == eyes.frontApp())
        if let due, due <= time { return }  // one is already planned
        due = time
        timer?.cancel()
        timer = Task {
            try? await Task.sleep(for: .seconds(max(0, time.timeIntervalSinceNow)))
            guard !Task.isCancelled else { return }
            due = nil
            timer = nil
            if isCapturing { somethingHappened(isAppSwitch: isAppSwitch) } else { await capture() }
        }
    }

    /// Called for every click and every step of a scroll. Besides the look with a picture there are quick looks at the
    /// text: 0.3 seconds after a click, or at once when a scroll starts and again and again while it goes on. The last
    /// one comes a second after it all stopped, because the first one after a click often still shows the old page.
    func touched(isClick: Bool) {
        guard isRecording else { return }
        somethingHappened()
        settled = Date() + 1
        if isClick { clicked = Date() }
        planQuickLook(at: Date() + (isClick ? 0.3 : 0))
    }

    private func planQuickLook(at wanted: Date) {
        let time = max(wanted, lastQuick + gap)
        if let quickDue, quickDue <= time { return }
        quickDue = time
        quick?.cancel()
        quick = Task {
            try? await Task.sleep(for: .seconds(max(0, time.timeIntervalSinceNow)))
            while isCapturing, !Task.isCancelled { try? await Task.sleep(for: .milliseconds(50)) }
            guard !Task.isCancelled else { return }
            (quick, quickDue, lastQuick) = (nil, nil, Date())  // from here on a new plan does not cancel this look
            let start = lastQuick
            await capture(isQuick: true)
            if isRecording, settled > start { planQuickLook(at: settled) }
        }
    }

    /// Called twice a second. Did a list in the window get longer? Then look at once in a chat, and soon in other apps.
    /// An app that answers slowly is asked less often, so that this never takes more than about 3% of the time.
    func peek() async {
        guard isRecording, !isCapturing, !isPeeking, let seen = lists, !seen.ends.isEmpty, eyes.frontApp() == seen.app,
            !isBlocked(seen.app), !eyes.isAway(seen.app), Date() >= nextPeek
        else { return }
        isPeeking = true
        defer { isPeeking = false }
        let start = Date()
        let ends = await eyes.lists(seen.ends)
        nextPeek = Date() + 30 * Date().timeIntervalSince(start)
        guard ends != seen.ends, isRecording, !isCapturing else { return }
        lists?.ends = ends
        if seen.isChat { await capture(onlyNewMessages: true) } else { somethingHappened() }
    }

    // MARK: Capture

    /// `onlyNewMessages` is a cheap look at a chat: without new messages it takes no picture, and a click does not have
    /// to wait for it.
    /// `isQuick` is a look at the text after a click or during a scroll. It takes no picture, unless another page is in
    /// front. What it finds goes into one moment, which gets its picture at the next look with one.
    func capture(onlyNewMessages: Bool = false, isQuick: Bool = false) async {
        guard isRecording, !isCapturing else { return }
        guard eyes.hasPermission() else {
            pause(because: "macOS permission was turned off, so recording stopped.")
            return
        }
        guard let app = eyes.frontApp() else { return }
        guard !isBlocked(app) else {
            lastEvent = "Not saved: blocked app"
            return
        }
        isCapturing = true
        defer { isCapturing = false }
        let capturedBefore = lastCapture
        let sinceClick = isQuick ? -clicked.timeIntervalSinceNow : .infinity
        if !onlyNewMessages, !isQuick { lastCapture = Date() }
        let myTicket = ticket

        let inBrowser = showsWebsites(app.bundleID)
        var window = await eyes.window(app)
        var page: String?
        guard mayContinue(myTicket, app) else { return discard() }
        guard !isPrivateWindow(bundleID: app.bundleID, title: window.title) else {
            lastEvent = "Not saved: private window or unsupported browser"
            return
        }

        // Everything read from a browser comes between two looks at the address, or a chat that you switch to could be
        // saved under the name of the page before it. That goes for the title too, so it is read again.
        // Known limit: going to a chat and back while the picture is taken is not noticed.
        if inBrowser {
            page = await eyes.page(window)?.url
            window = await eyes.window(app)
            guard mayContinue(myTicket, app), !isPrivateWindow(bundleID: app.bundleID, title: window.title) else {
                return discard()
            }
        }

        // 1. Text from the app, and a picture of the same window.
        let asked = SuspendingClock.now
        let reading = await eyes.text(window)
        if isQuick { gap = quickGap(lastTook: asked.duration(to: .now) / .seconds(1)) }
        guard mayContinue(myTicket, app) else { return discard() }
        let empty = Capture(
            date: lastCapture, app: app.name, bundleID: app.bundleID, title: "", url: reading.url, text: "")
        lists = (app, reading.lists, isWatched(empty))
        guard savesChats || !isChat(empty) else { return skipChat() }
        guard savesChats || reading.url != nil || !inBrowser else {
            lists = nil
            lastEvent = "Not saved: the page's address could not be read, and it could be a chat"
            return
        }
        if let use = reading.usage, isQuick || !usage.isNew(use) { return lastEvent = "Nothing new in \(app.name)" }
        func moment(_ text: String) -> Capture {
            Capture(
                date: lastCapture, app: app.name, bundleID: app.bundleID, title: reading.title ?? window.title ?? "",
                url: reading.url, text: text)
        }

        /// A message that you are still typing, or "online", is not a new one. Unknown chats are compared by all their
        /// text.
        func messages(_ text: String) -> String { conversation(in: moment(text)).map { "\($0)" } ?? text }
        let known = reading.everything ?? reading.text
        let title = clean(reading.title ?? window.title ?? "")
        let place = reading.url ?? title
        // Websites differ, so Google Docs in Chrome is judged apart from other pages.
        let reader = app.bundleID + " " + (reading.url.flatMap { URL(string: $0)?.host() } ?? "")
        // Back again, so a new address has to wait once more
        if lastSeen[app.bundleID]?.page == place { arriving = nil }
        // Many sites, and the app of Discord, change the address first, and the title and text later. Until those are
        // new, too, this is the page before it.
        // Known limit: after 0.6 seconds it counts as new if any of the text changed, because some sites have one title
        // for all pages.
        if inBrowser || reading.url != nil, isQuick || Date() < settled, let old = lastSeen[app.bundleID],
            old.page != place, old.title == title || sharesLines(old.text, reading.text)
        {
            if arriving?.place != place { arriving = (place, Date()) }
            if let arriving, -arriving.since.timeIntervalSinceNow < (old.text == reading.text ? 5 : 0.6) {
                lastCapture = capturedBefore
                return planQuickLook(at: Date() + 0.7)
            }
        }
        // After a click another chat can open, and for a moment its name stands over the messages of the one before.
        // For three seconds it is looked at again until two readings are equal, and then the normal looks go on.
        if isQuick, isWatched(moment(reading.text)) {
            func words(_ text: String) -> (key: String, all: [String])? {
                conversation(in: moment(text)).map { ($0.key, $0.messages.map { $0.time + $0.text }) }
            }
            if let old = lastSeen[app.bundleID].flatMap({ words($0.text) }), let new = words(reading.text),
                old.key != new.key, !old.all.isEmpty, old.all == new.all
            {
                return sinceClick < 3 ? planQuickLook(at: Date() + 0.7) : ()
            }
            if sinceClick < 3 {
                try? await Task.sleep(for: .milliseconds(200))
                let again = await eyes.text(window)
                guard mayContinue(myTicket, app) else { return discard() }
                guard again.url == reading.url, messages(again.text) == messages(reading.text) else {
                    return planQuickLook(at: Date() + 0.7)
                }
            }
        }

        var takesPicture = true
        var isOther = false  // an app with one title for all: another note was clicked
        if onlyNewMessages {
            if let old = lastSeen[app.bundleID], messages(old.text) == messages(reading.text) { return }
            lastCapture = Date()
        } else if isQuick {
            let old = lastSeen[app.bundleID].flatMap {
                $0.page == place && -$0.savedWhole.timeIntervalSinceNow < 600 ? $0 : nil
            }
            if let old, messages(old.text) == messages(reading.text) { return }
            isOther = sinceClick < 1.5 && old.map { !sharesLines($0.text, reading.text) } ?? false
            if old == nil || isOther, -lastCapture.timeIntervalSinceNow >= 2 {
                lastCapture = Date()
            } else {
                if old == nil || isOther { somethingHappened(isAppSwitch: true) }
                // The words of some pages are only in the picture. The look with a picture is planned already.
                guard old != nil, known.count >= 20, !reading.incomplete, !hidesText.contains(reader) else { return }
                takesPicture = false
            }
        }
        let taken = takesPicture ? await eyes.picture(app, window) : nil
        let isSame = inBrowser ? isSamePage(page, await eyes.page(window)?.url) : true
        guard mayContinue(myTicket, app) else { return discard() }
        guard isSame else { return lookAgain() }

        // 2. Nothing changed since last time? Then save nothing.
        // If its picture was dropped and the window still looks the same, up to three looks try to add one to the same
        // moment.
        let dots = taken.map(tinyCopy)
        var lacking: (id: Int64, capture: Capture, tries: Int)?
        if let old = lastSeen[app.bundleID], old.isGrowing, let one = old.lacking {
            // The moment of the quick looks goes on, and a look with a picture ends it. Chats are saved whole, so there
            // each look is one.
            let isSame = old.text == reading.text
            if takesPicture, taken == nil, isSame { return lastEvent = "Nothing new in \(app.name)" }
            if !isOther, old.page == place, old.title == title,
                isSame || !isWatched(one.capture) && !isWatched(moment(reading.text)),
                -one.capture.date.timeIntervalSinceNow < 600, Calendar.current.isDateInToday(one.capture.date)
            {
                lacking = one
            }
        } else if let old = lastSeen[app.bundleID], takesPicture, old.text == reading.text, sameDots(old.dots, dots) {
            guard taken != nil, old.page == place, old.title == title, let one = old.lacking, one.tries < 3,
                -one.capture.date.timeIntervalSinceNow < 600, Calendar.current.isDateInToday(one.capture.date)
            else {
                lastEvent = "Nothing new in \(app.name)"
                return
            }
            lacking = one
            lastSeen[app.bundleID]?.lacking?.tries += 1
        }

        // The picture is later than the text, and can show what came in between: another page of the same site, a small
        // chat, or another chat in WhatsApp, where all have one address. So the window is read again. If a chat opened
        // or changed, or nobody can tell, only the text is saved, and the same goes for a likely secret, see below.
        var after: WindowText?
        var isDoubtful = false
        if takesPicture, inBrowser || taken != nil && (chatService(moment("")) != nil || reading.title != nil) {
            let now = await eyes.text(window)
            guard mayContinue(myTicket, app) else { return discard() }
            guard !inBrowser || isSamePage(reading.url, now.url) else { return lookAgain() }
            let (old, new) = (moment(reading.text), moment(now.text))
            let (chat, chatNow) = (conversation(in: old)?.key, conversation(in: new)?.key)
            // While the address changes, such as from one reel to the next, the picture can be of either.
            isDoubtful =
                inBrowser && page != now.url || reading.url != now.url || reading.title != now.title
                || !isChat(old) && isChat(new) || chat != chatNow || now.incomplete && !reading.incomplete
                || chat == nil && chatService(old) == "WhatsApp" && reading.text != now.text  // such as in another language
            after = now
        }
        quickLooks = 0
        let picture = isDoubtful ? nil : taken

        // 3. Read the picture only if the app gave little text, or is due for a check.
        var text = reading.text
        var fromPicture = false
        var seen = title  // all that was read, to look for passwords
        if let picture {
            let count = timesRead[reader, default: 0]
            timesRead[reader] = count + 1
            // Some apps give only part of their text, which looks like success. So compare it with the
            // picture the first time, and again every 20th time.
            if reading.usage == nil,
                known.count < 20 || reading.incomplete || hidesText.contains(reader) || count % 20 == 0
            {
                let lines = await eyes.wordsInPicture(picture).map(clean)  // a no-break space would hide "Password :"
                seen += "\n" + lines.joined(separator: "\n")
                let shown = await Task.detached { hidePictureSecrets(lines).texts }.value
                guard mayContinue(myTicket, app) else { return discard() }
                if coverage(ofImageText: lines.joined(separator: "\n"), byAppText: known) < enoughCoverage {
                    hidesText.insert(reader)
                    text = combine(appText: text, known: known, imageLines: shown)
                    fromPicture = text != reading.text
                } else {
                    hidesText.remove(reader)
                }
            }
        }
        // How far a video has got is in its player, which is left out with the sidebars.
        if inBrowser, siteName(reading.url) == "youtube.com", let clock = playerClock(in: known), !text.contains(clock)
        {
            text += "\n" + clock
        }
        guard !text.isEmpty || picture != nil else {
            lastEvent = "Could not read \(app.name)"
            return
        }
        // Likely passwords, keys and card numbers are never saved. If there was one in the window, neither is the
        // picture.
        // Known limit: a password that only the picture shows is noticed only when the picture was read, see step 3.
        let read = text
        let others = [known, seen]
        let later = after?.everything ?? after?.text ?? ""
        let small: Data?
        let isPrivate: Bool
        let cameLater: Bool
        let secrets: [String: String]
        let before = hidden[app.bundleID].flatMap { $0.place == place ? $0.lines : nil } ?? [:]
        (text, small, isPrivate, cameLater, secrets) = await Task.detached {
            let shown = hideSecrets(read, codes: false)
            let secrets = before.merging(hiddenLines(read, shown)) { $1 }
            let wasThere =
                hiding(before, in: read) != read || hasSecrets(read) || others.contains(where: hasSecrets)
                || hasSecrets(others[1].components(separatedBy: "\n").map(repairLabels).joined(separator: "\n"))
            let cameLater = !wasThere && hasSecrets(later)
            return (
                hiding(secrets, in: shown), wasThere || cameLater ? nil : picture.flatMap { compress($0) },
                wasThere || cameLater, cameLater, secrets
            )
        }.value
        hidden[app.bundleID] = (place, secrets)

        // 4. Save only what is new since the last capture of the same page. All of it is saved again every 10 minutes,
        // so that what was on screen can be found near any time. Chats are always saved whole, because a message
        // means little without the name of its chat.
        var capture = Capture(
            date: Date(), app: clean(app.name), bundleID: app.bundleID, title: hideSecrets(title, codes: false),
            url: safeAddress(reading.url, chatMark: store?.discordChat), text: text, fromPicture: fromPicture,
            pictureLeftOut: isPrivate && picture != nil ? true : nil)
        // A small chat on another page is seen only in the text
        guard savesChats || !isChat(capture) else { return skipChat() }
        if inBrowser, isChat(capture), !isPrivate, !reading.aside.isEmpty {
            capture.aside = hideSecrets(reading.aside, codes: false)
        }

        var savedWhole = Date()
        if let lacking, let old = lastSeen[app.bundleID], old.isGrowing {
            capture = lacking.capture
            capture.text = hiding(secrets, in: capture.text)
            if old.text != reading.text || fromPicture {
                capture.text = mergeLooks(capture.text, from: (old.raw, old.whole), to: (read, text))
            }
            if fromPicture { capture.fromPicture = true }
            if isPrivate, picture != nil { capture.pictureLeftOut = true }
        } else if let lacking {
            guard small != nil else { return lastEvent = "Nothing new in \(app.name)" }
            // Words that only the picture has
            let added = newLines(in: text, since: lastSeen[app.bundleID]?.whole ?? "")
            capture = lacking.capture
            capture.pictureLeftOut = nil
            if fromPicture, !added.isEmpty { (capture.text, capture.fromPicture) = (capture.text + "\n" + added, true) }
        } else if let old = lastSeen[app.bundleID], old.page == place, -old.savedWhole.timeIntervalSinceNow < 600,
            !isWatched(capture), reading.usage == nil
        {
            capture.text = newLines(in: text, since: old.whole)
            if capture.text != text { capture.onlyNew = true }
            savedWhole = old.savedWhole
        }
        // Lines only went out of view.
        guard takesPicture || !capture.text.isEmpty else { return lastEvent = "Nothing new in \(app.name)" }

        // 5. Last check, right before saving. A private window may have opened while we were reading.
        let windowNow = await eyes.window(app)
        guard mayContinue(myTicket, app),
            !isPrivateWindow(bundleID: app.bundleID, title: windowNow.title)
        else { return discard() }
        guard let store else { return }
        do {
            // The label of a password came into view only now.
            if lacking == nil, let old = lastSeen[app.bundleID], old.isGrowing, old.page == place, var one = old.lacking
            {
                one.capture.text = hiding(secrets, in: one.capture.text)
                if one.capture != old.lacking?.capture { try store.save(one.capture, image: nil, replacing: one.id) }
            }
            guard let id = try store.save(capture, image: small, replacing: lacking?.id) else {
                lastSeen[app.bundleID]?.lacking = nil
                lastEvent = "Nothing new in \(app.name)"
                return
            }
            if lacking != nil { savedWhole = lastSeen[app.bundleID]?.savedWhole ?? savedWhole }
            let wasQuick = lacking != nil && lastSeen[app.bundleID]?.isGrowing == true
            lastSeen[app.bundleID] = Seen(
                text: reading.text, dots: dots, page: place, title: title, whole: text, savedWhole: savedWhole,
                raw: read,
                lacking: !takesPicture || (lacking == nil || wasQuick) && taken != nil && (isDoubtful || cameLater)
                    ? (id, capture, 0) : nil,
                isGrowing: !takesPicture)
            lastEvent = "Saved \(app.name)"
            if let use = reading.usage { usage.saved(use) }
            arriving = nil
            saving = Failing()
            showFailing()
            onSave()
            keepUnderLimit()
        } catch let error as StoreError where error.isBusy {
            lastEvent = "Another program is using the saved data. Trying again soon."
            saving.failed(limit: busyLimit)
            showFailing()
        } catch {
            pause(because: "Recording stopped. \(error.localizedDescription)")
        }
    }

    /// After you lower the limit there can be gigabytes to delete. So it goes in small steps in the background, and
    /// saving goes on.
    /// Each step looks at the limit again, in case you change your mind. While another program has the file it waits
    /// for the next save. After `busyLimit` it says so, and recording goes on: a lost moment is worse than a little too
    /// much data.
    func keepUnderLimit() {
        guard !isMakingRoom, let store else { return }
        isMakingRoom = true
        Task {
            defer { isMakingRoom = false }
            do {
                var isMore = true
                while isMore, self.store === store {
                    let limit = storageLimit
                    isMore = try await Task.detached(priority: .utility) { try store.makeRoom(bytes: limit) }.value
                    makingRoom = Failing()
                    showFailing()
                }
            } catch let error as StoreError where error.isBusy {
                guard self.store === store else { return }
                makingRoom.failed(limit: busyLimit)
                showFailing()
            } catch {
                // Deleting all data closes the store under us, which is not a problem.
                if self.store === store { pause(because: "Recording stopped. \(error.localizedDescription)") }
            }
        }
    }

    /// Not being able to save is worse than being over the limit, so that is said first.
    private func showFailing() {
        guard isRecording else { return }
        let new = saving.isLong ? Self.notSaving : makingRoom.isLong ? Self.overLimit : nil
        if new != nil || problem == Self.notSaving || problem == Self.overLimit, problem != new { problem = new }
    }

    /// Asks macOS which app is in front instead of waiting to be told, because the message can be late.
    private func mayContinue(_ myTicket: Int, _ app: FrontApp) -> Bool {
        isRecording && ticket == myTicket && eyes.frontApp() == app && !isBlocked(app)
    }

    /// A chat that is saved message by message. Zoom and others count as chats only for what may be saved and shared.
    private func isWatched(_ capture: Capture) -> Bool {
        isChat(capture)
            && (!chatApps.contains(capture.bundleID) && !isChatPage(capture.url)
                || isWatchedChat(capture.bundleID, capture.url))
    }

    private func skipChat() {
        lists = nil
        lastEvent = "Not saved: a chat"
    }

    /// Another page came in between. Three times it looks again soon, and then at the normal pace.
    private func lookAgain() {
        discard()
        quickLooks += 1
        somethingHappened(isAppSwitch: quickLooks <= 3)
    }

    private func discard() {
        if isRecording { lastEvent = "Not saved: the window changed too quickly" }
    }

    private func sameDots(_ a: [UInt8]?, _ b: [UInt8]?) -> Bool {
        guard let a, let b else { return a == nil && b == nil }
        return looksTheSame(a, b)
    }
}
