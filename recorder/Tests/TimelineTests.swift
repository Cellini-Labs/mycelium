// The day, screen time, and which windows are chats.

import ApplicationServices
import Foundation
import IOKit.pwr_mgt

func testTimeline() throws {
    let store = newStore()
    let start = readTime("2026-03-02")!
    for hour in [-1.0, 9, 10, 25] {
        var capture = example("text", title: "Hour \(Int(hour))")
        capture.date = start + hour * 3600
        try store.save(capture, image: nil)
    }
    check(
        try store.moments(from: start, to: start + 86_400, hiding: []).map(\.title) == ["Hour 9", "Hour 10"],
        "one day, oldest first")
}

func testDayBlocks() {
    let day = Calendar.current.startOfDay(for: Date(timeIntervalSince1970: 1_790_000_000))
    func at(_ minutes: Double) -> Date { day + minutes * 60 }
    func visit(_ place: String, _ title: String, _ start: Double, _ minutes: Double, _ kind: Visit.Kind = .page)
        -> Visit
    {
        Visit(
            app: "com.google.Chrome", place: place, placeName: place, kind: kind, title: title, start: at(start),
            end: at(start + minutes), seconds: minutes * 60)
    }

    func moment(_ id: Int64, _ minutes: Double) -> Moment {
        Moment(
            id: id, date: at(minutes), app: "Notes", bundleID: "com.apple.Notes", title: "Plan", pictureLeftOut: false)
    }
    let kinds: [String: Category] = ["docs": .productivity, "chess": .games, "chat": .social]
    func blocks(_ visits: [Visit], _ moments: [Moment] = []) -> [DayBlock] {
        dayBlocks(visits: visits, moments: moments) { kinds[$0.place] ?? .other }
    }

    check(blocks([]).isEmpty, "A day without anything has no blocks")
    let look = blocks([
        visit("docs", "Report", 480, 20), visit("chat", "Sam", 500, 1, .chat), visit("docs", "Report", 501, 20),
    ])
    check(
        look.count == 1 && look[0].title == "Report" && look[0].items.map(\.name) == ["Report", "Sam"],
        "A short look at a chat stays inside the block")
    check(
        look[0].seconds == 41 * 60 && look[0].start == at(480) && look[0].end == at(521),
        "A block has the time of everything in it")
    let two = blocks([
        visit("docs", "Report", 480, 20), visit("chess", "Match", 500, 20), visit("docs", "Report", 540, 5),
    ])
    check(two.map(\.category) == [.productivity, .games, .productivity], "Another kind of thing starts a new block")
    check(
        blocks([visit("docs", "A", 480, 20), visit("docs", "B", 515, 20)]).count == 2,
        "A pause of more than ten minutes starts a new block")
    let first = blocks([visit("chat", "Sam", 480, 1, .chat), visit("docs", "Report", 481, 20)])
    check(
        first.count == 1 && first[0].category == .productivity && first[0].start == at(480),
        "A short look before something belongs to it")
    check(
        blocks([visit("chat", "Sam", 480, 5, .chat), visit("chat", "Ana", 485, 9, .chat)])[0].title.hasPrefix(
            "Chat with Ana"), "A block of chats is named after the people, the longest first")
    let over = blocks([visit("docs", "Report", 480, 30), visit("chess", "Match", 490, 10)])
    check(
        zip(over, over.dropFirst()).allSatisfy { $0.end <= $1.start } && over.allSatisfy { $0.start <= $0.end },
        "Blocks do not overlap")

    let saved = blocks(
        [visit("docs", "Report", 480, 20)], [moment(1, 300), moment(2, 305), moment(3, 490), moment(4, 700)])
    check(saved.flatMap(\.moments).map(\.id) == [1, 2, 3, 4], "No saved moment gets lost, and they stay in order")
    check(
        saved.map { $0.moments.count } == [2, 1, 1] && saved.map(\.start) == saved.map(\.start).sorted(),
        "Moments without a visit get their own block")
    check(saved[0].title == "Plan", "A block without visits is named after its first moment")
    check(
        Set((over + two + saved).map(\.id)).count > 0 && Set(saved.map(\.id)).count == saved.count,
        "Every block has its own number")

    func web(_ id: Int64, _ minutes: Double, _ title: String, _ place: String = "docs") -> Moment {
        Moment(
            id: id, date: at(minutes), app: "Google Chrome", bundleID: "com.google.Chrome",
            title: title + " - Google Chrome", place: place)
    }
    let pages = blocks(
        [visit("docs", "Aurora", 480, 5), visit("docs", "Lofoten", 485, 20), visit("chat", "Sam", 505, 1, .chat)],
        [web(1, 482, "Aurora"), web(2, 490, "Lofoten"), web(4, 495, "Tides"), web(3, 505.5, "Messages", "chat")])
    check(pages.count == 1 && pages[0].title == "Lofoten", "Pages of one site in a row are one block")
    check(
        pages[0].moments.indices.map { pages[0].shown(at: $0).title } == [
            "Aurora", "Lofoten", "Tides", "Chat with Sam",
        ], "The title belongs to the picture that is shown")
    check(
        pages[0].shown(at: 0).seconds == 5 * 60 && pages[0].shown(at: 2).seconds == 0,
        "The time beside a picture is that of its own page, or none")
    check(pages[0].shown(at: 9).title == "Lofoten", "Without a picture it is the title of the block")
    let short = (0..<20).map { visit("tube", "Video \($0)", 480 + Double($0) * 4, 4, .video) }
    let mixed = blocks(
        [visit("claude", "Plan", 476, 6)]
            + short.map {
                var one = $0
                one.start += 120
                one.end += 120
                return one
            }, [web(1, 477, "Plan", "claude"), web(2, 484, "Video 0", "tube"), web(3, 489, "Video 1", "tube")])
    check(
        mixed.count == 1 && mixed[0].title == "tube",
        "A block is named after the place with the most time, not after the longest single thing: \(mixed.map(\.title))"
    )
    check(
        mixed[0].opening == 1 && mixed[0].caption(at: 1).title == "tube" && mixed[0].caption(at: 1).beside == "Video 0"
            && mixed[0].caption(at: 1).seconds == 80 * 60, "It opens at a picture of that place")
    check(
        mixed[0].caption(at: 0).title == "Plan" && mixed[0].caption(at: 0).seconds == 6 * 60,
        "A picture of something else in it says what it shows")
    let reels = blocks(
        [visit("insta", "Sam", 480, 5, .chat)]
            + (0..<30).map { visit("insta", "Reel \($0)", 485 + Double($0), 1, .video) },
        [web(1, 481, "Sam", "insta"), web(2, 486, "Reel 1", "insta")])
    check(
        reels.count == 1 && reels[0].title == "insta" && reels[0].opening == 1,
        "A short chat does not name half an hour of reels in the same place: \(reels.map(\.title))")
    check(
        reels[0].caption(at: 0).title == "insta" && reels[0].caption(at: 0).beside == "Chat with Sam",
        "The picture of that chat still says so")
    let chatty = blocks([
        visit("insta", "Reel", 480, 4, .video), visit("insta", "Sam", 484, 3, .chat),
        visit("insta", "Ana", 487, 3, .chat),
    ])
    check(
        chatty[0].title == "Chat with Ana and Sam" || chatty[0].title == "Chat with Sam and Ana",
        "Chats together took the most: \(chatty[0].title)")
    let noName = blocks([visit("chat", "Messages", 480, 9, .chat), visit("chat", "Sam", 489, 5, .chat)])
    check(noName[0].title == "Chat with Sam", "The name of the page is nobody: \(noName[0].title)")
    let lost = blocks(
        [visit("docs", "Report", 480, 20), visit("chat", "Sam", 485, 5, .chat)],
        [
            Moment(
                id: 1, date: at(486), app: "Google Chrome", bundleID: "com.google.Chrome",
                title: "Tides - Google Chrome")
        ])
    check(
        lost[0].shown(at: 0).title == "Tides",
        "A page without its place does not get the name of a chat that was open: \(lost[0].shown(at: 0).title)")

    let busy = blocks((0..<12).map { visit($0 % 2 == 0 ? "docs" : "chess", "Page \($0)", 480 + Double($0) * 3, 3) })
    let strip = Strip(busy)
    check(
        busy.count == 12 && zip(strip.spots, strip.spots.dropFirst()).allSatisfy { $0.x + $0.width < $1.x }
            && strip.spots.allSatisfy { $0.width >= Strip.least },
        "Short blocks stay wide enough to click and do not cover each other")
    let many = Strip(
        blocks(
            [visit("docs", "Report", 480, 20), visit("chess", "Match", 500, 40)],
            (0..<60).map { moment(Int64($0), 480 + Double($0)) }))
    let all = many.blocks.indices.flatMap { block in
        many.blocks[block].moments.indices.map { (block, $0, many.x(of: $0, in: block)) }
    }
    check(
        all.count == 60
            && all.allSatisfy {
                many.block(at: $0.2) == $0.0 && many.moment(at: $0.2, in: $0.0) == $0.1
                    && abs(many.rest(near: $0.2) - $0.2) < 0.001
            }, "Every saved moment can be reached on the strip")
    check(all.allSatisfy { many.place(at: $0.2) == Double($0.0) }, "A picture stands still at every moment")
    let steps = stride(from: 0, through: many.width, by: 1).map { many.place(at: $0) }
    check(
        zip(steps, steps.dropFirst()).allSatisfy { $0 <= $1 && $1 - $0 < 0.2 } && steps.first == 0 && steps.last == 1,
        "The large pictures slide without a jump")
    check(Strip([]).place(at: 5) == 0 && Strip([]).rest(near: 5) == 0, "An empty day has an empty strip")
}

@MainActor
func testScreenTime() async throws {
    check(
        siteName("https://www.YouTube.com/watch?v=1") == "youtube.com" && siteName("chrome://newtab/") == nil
            && siteName(nil) == nil, "website names")
    check([5, 95, 3725].map(duration) == ["5s", "1m 35s", "1h 2m"], "durations")

    let mac = FakeMac()
    let time = ScreenTime(recorder: mac.recorder, eyes: mac.eyes)
    var now = readTime("2026-03-02T09:00")!
    func pass(_ seconds: Double, ticks: Int = 1) async {
        for _ in 0..<ticks {
            now += seconds
            await time.tick(now: now)
        }
    }

    func lines(_ rows: [TimeRow], _ mark: String = "") -> [String] {
        var all: [String] = []
        for row in rows {
            let children = row.children ?? []
            if !children.isEmpty {
                check(abs(children.reduce(0) { $0 + $1.seconds } - row.seconds) < 1, "\(row.name) adds up")
            }
            all.append("\(mark)\(row.name) \(duration(row.seconds))")
            all += lines(children, mark + "-")
        }
        return all
    }

    func rows() -> [String] { lines(timeRows(time.today ?? ScreenDay(day: ""), blocked: mac.recorder.blocked)) }
    await pass(5, ticks: 3)
    check(time.today == nil, "nothing is counted before recording starts")
    mac.recorder.start()
    await pass(5, ticks: 2)
    mac.away = true
    await pass(5, ticks: 9)
    mac.away = false
    await pass(8 * 3600)
    check(
        rows() == ["Notes 20s", "-Shopping list 20s"],
        "two ticks, no time away, and at most 10 s after a sleep: \(rows())")

    mac.front = FakeMac.chrome
    mac.title = "(2) How bridges work - YouTube - Google Chrome - Sam"
    mac.url = "https://www.youtube.com/watch?v=1"
    await pass(5, ticks: 4)
    mac.pageTitle = "YouTube"
    mac.url = "https://www.youtube.com/"
    await pass(5, ticks: 2)
    mac.pageTitle = "sam/garden: Plans"
    mac.url = "https://github.com/sam/garden"
    await pass(5, ticks: 2)
    mac.url = "chrome://newtab/"
    await pass(5)
    mac.title = "Hidden - Google Chrome (Incognito)"
    mac.url = "https://private.example.com/"
    let read = mac.addressesRead
    await pass(5)
    check(mac.addressesRead == read, "the address of a private window is not read")
    mac.front = FakeMac.bank
    await pass(5)
    mac.front = FrontApp(pid: 9, bundleID: "com.apple.loginwindow", name: "loginwindow")
    await pass(5)
    let expected = [
        "Chrome 50s", "-youtube.com 30s", "--How bridges work 20s", "--Browsing YouTube 10s", "-github.com 10s",
        "--sam/garden: Plans 10s", "-Other 10s", "Notes 20s", "-Shopping list 20s", "Blocked apps 5s",
    ]
    check(rows() == expected, "websites add up to the browser: \(rows())")

    // Something changes while the address is read: that moment is not counted.
    mac.front = FakeMac.chrome
    mac.title = "Video - Google Chrome"
    for change in [
        { mac.front = FakeMac.notes }, { mac.recorder.pause() }, { mac.recorder.setBlocked([FakeMac.chrome.bundleID]) },
    ] {
        mac.during["address"] = change
        await pass(5)
        check(mac.during.isEmpty, "the test did reach the address")
        mac.front = FakeMac.chrome
        mac.recorder.setBlocked([FakeMac.bank.bundleID])
        mac.recorder.start()
        check(rows() == expected, "a change while looking: \(rows())")
    }

    time.save()
    let saved = String(decoding: try JSONEncoder().encode(mac.store.screenDays()), as: UTF8.self)
    check(
        !saved.contains("private.example") && !saved.contains("Bank") && !saved.contains("bank"),
        "names that must not be saved")
    let again = ScreenTime(recorder: mac.recorder, eyes: mac.eyes)
    check(again.load("2026-03-02") && again.today == time.today, "counting goes on after a restart")
    now = readTime("2026-03-03T00:00")!
    await time.tick(now: now)
    await pass(5)
    check(time.today?.day == "2026-03-03" && time.today?.apps.count == 1, "a new day starts at zero")
    time.save()
    check(try mac.store.screenDays().map(\.day) == ["2026-03-03", "2026-03-02"], "one row for each day")

    mac.recorder.setBlocked([FakeMac.chrome.bundleID, FakeMac.bank.bundleID])
    check(
        timeRows(again.today!, blocked: mac.recorder.blocked).map(\.name) == ["Blocked apps", "Notes"], "blocked later")
    let summary = try answer(
        tool: "time_summary", arguments: ["from": "2026-03-02", "to": "2026-03-02"], store: mac.store,
        blocked: [FakeMac.bank.bundleID], now: now + 86_400)
    check(
        summary.contains(#"{"name":"How bridges work","time":"20s"}"#)
            && summary.contains(#""name":"youtube.com","time":"30s""#) && !summary.contains("2026-03-03\""),
        "the AI gets it: \(summary)")
    let hidden = try answer(
        tool: "time_summary", arguments: ["from": "2026-03-02", "to": "2026-03-02"], store: mac.store,
        blocked: mac.recorder.blocked, now: now + 86_400)
    check(!hidden.contains("youtube") && !hidden.contains("Chrome"), "but not for a blocked browser")

    var many = ScreenDay(day: "2026-03-04", apps: [FakeMac.chrome.bundleID: .init(name: "Chrome", seconds: 210)])
    for number in 1...20 { many.apps[FakeMac.chrome.bundleID]!.sites["site\(number)"] = .init(seconds: Double(number)) }
    let sites = timeRows(many, blocked: [])[0].children!
    check(sites.count == 16 && sites.last!.name == "Other" && sites.last!.seconds == 15, "small sites go in Other")

    check(!keepsScreenOn(pid: getpid()) && secondsSinceUse() >= 0, "no video here")
    var video = IOPMAssertionID(0)
    IOPMAssertionCreateWithName(
        "PreventUserIdleDisplaySleep" as CFString, IOPMAssertionLevel(kIOPMAssertionLevelOn),
        "recorder test" as CFString, &video)
    check(keepsScreenOn(pid: getpid()), "a playing video is noticed")
    IOPMAssertionRelease(video)
}

/// Off for new users: nothing of a chat is saved, only that the app was in front.
@MainActor
func testNoChats() async throws {
    check(
        chatApps.contains("us.zoom.xos")
            && [
                "https://meet.google.com/abc-defg-hij", "https://app.zoom.us/wc/123/join",
                "https://us02web.zoom.us/wc/123/join", "https://chat.zalo.me/",
            ].allSatisfy { isChatPage($0) },
        "calls and more chats count as chats")
    let others = [
        "https://notzoom.us/wc/1", "https://example.com/messages", "https://facebook.com/",
        "https://m.facebook.com/messagesfan", "https://notfacebook.com/messages", "https://x.com/chatty",
        "https://www.reddit.com/r/chat",
        "https://mail.google.com/mail/u/0/#inbox", "https://mail.google.com/mail/u/0/", "https://api.slack.com/methods",
        "https://support.discord.com/hc", "https://www.linkedin.com/feed/", "https://www.whatsapp.com/",
        "https://telegram.org/",
    ]
    check(!others.contains { isChatPage($0) }, "other pages do not: \(others.filter { isChatPage($0) })")
    let mac = FakeMac()
    let time = ScreenTime(recorder: mac.recorder, eyes: mac.eyes)
    var now = readTime("2026-03-02T14:05")!
    func look() async {
        for _ in 0..<2 {
            now += 5
            await time.tick(now: now)
        }
        await mac.recorder.capture()
    }
    mac.recorder.savesChats = false
    mac.recorder.start()
    mac.front = FakeMac.whatsapp
    mac.title = "Sam Lee"
    mac.text = "Chats\nMessages in chat Sam Lee\nYour message, hello, 14:05, Sent to Sam Lee, Read"
    await look()
    check(
        mac.saved.isEmpty && mac.picturesRead == 0 && mac.recorder.lastEvent == "Not saved: a chat",
        "a chat app is not saved, and no picture is taken: \(mac.saved)")
    mac.front = FakeMac.chrome
    mac.url = "https://web.whatsapp.com/"
    mac.pageTitle = "Sam Lee"
    mac.title = "Sam Lee - Google Chrome - Sam"
    await look()
    check(
        mac.saved.isEmpty && mac.recorder.lastEvent == "Not saved: a chat",
        "neither is a chat page: \(mac.recorder.lastEvent)")
    time.save()
    let kept = "\(time.today!) \(try mac.store.visits(from: .distantPast, to: .distantFuture))"
    check(kept.contains("whatsapp") && !kept.contains("Sam Lee"), "the time counts, but not with whom: \(kept)")
    mac.url = "https://example.com/kites"
    mac.pageTitle = "Kites"
    mac.title = "Kites - Google Chrome - Sam"
    await look()
    check(mac.saved.count == 1, "other pages are saved: \(mac.recorder.lastEvent)")
    mac.url = nil
    mac.pageTitle = "Sam Lee"
    mac.title = "Sam Lee - Google Chrome - Sam"
    mac.text = "Messages in chat Sam Lee, hello again"
    await look()
    time.save()
    let later = "\(time.today!) \(try mac.store.visits(from: .distantPast, to: .distantFuture))"
    check(
        mac.saved.count == 1 && !later.contains("Sam Lee"),
        "a page without an address could be a chat: \(mac.recorder.lastEvent) \(later)")
    mac.recorder.savesChats = true
    await look()
    check(mac.saved.count == 2, "with chats on it is saved as before: \(mac.recorder.lastEvent)")
    mac.front = FakeMac.whatsapp
    mac.url = nil
    await look()
    check(mac.saved.count == 3, "turned on, chats are saved: \(mac.recorder.lastEvent)")
}

/// On the list for "Save chats" and AI Access, but saved like any other app or page.
let newChatApps = [
    "com.vng.zalo", "com.kakao.KakaoTalkMac", "im.riot.app", "com.tencent.qq", "com.hnc.DiscordPTB",
    "com.hnc.DiscordCanary", "com.automattic.beeper.desktop",
    "chat.rocket", "us.zoom.xos",
]

let newChatPages = [
    "https://meet.google.com/abc-defg-hij", "https://app.zoom.us/wc/1/join", "https://us02web.zoom.us/wc/1/join",
    "https://zoom.us/wc/1/join", "https://chat.zalo.me/",
    "https://app.element.io/", "https://chat.reddit.com/", "https://us02web.zoom.us/j/123",
    "https://zoom.us/meeting/123", "https://zoom.us/", "https://app.zoom.com/wc/1", "https://teams.cloud.microsoft/v2/",
    "https://ptb.discord.com/channels/1", "https://canary.discord.com/channels/1", "https://discordapp.com/channels/1",
    "https://webk.telegram.org/k/", "https://t.me/sam", "https://wa.me/1", "https://api.whatsapp.com/send",
    "https://zalo.me/1", "https://riot.im/app/", "https://hangouts.google.com/", "https://messages.android.com/",
    "https://chat.x.com/",
]

/// Chats on sites that hold other things too. Their titles can be names, so they are called "Messages".
let newChatParts = [
    "https://m.facebook.com/messages/t/1", "https://web.facebook.com/messages/t/1",
    "https://mbasic.facebook.com/messages/read/", "https://business.facebook.com/latest/inbox/all",
    "https://twitter.com/messages/1",
    "https://mobile.twitter.com/messages", "https://mobile.x.com/messages/1", "https://mobile.x.com/i/chat/1",
    "https://x.com/chat", "https://www.reddit.com/chat/room/1", "https://old.reddit.com/message/inbox/",
    "https://kites.slack.com/archives/C1", "https://kites.slack.com/messages/C1",
    "https://kites.enterprise.slack.com/client/1", "https://mail.google.com/chat/u/0/#chat/space/A",
    "https://mail.google.com/mail/u/0/#chat/dm/A", "https://www.linkedin.com/mwlite/messaging/",
]

/// The lists here are what counted as a chat before the list got longer, so that nothing falls out of it.
func testWhatIsAChat() {
    func kind(_ id: String, _ url: String?) -> Visit.Kind? {
        Visit(
            app: FrontApp(pid: 9, bundleID: id, name: "App"), title: "Sam Lee", url: url, seconds: 5, playing: false,
            now: Date())?.kind
    }
    let chrome = FakeMac.chrome.bundleID
    for id in [
        "net.whatsapp.WhatsApp", "com.apple.MobileSMS", "com.apple.FaceTime", "ru.keepcoder.Telegram",
        "com.tdesktop.Telegram", "org.telegram.desktop", "com.hnc.Discord",
        "com.tinyspeck.slackmacgap", "jp.naver.line.mac", "com.facebook.archon", "org.whispersystems.signal-desktop",
        "com.microsoft.teams2", "com.tencent.xinWeChat", "com.viber.osx",
    ] {
        check(chatApps.contains(id) && isWatchedChat(id, nil) && kind(id, nil) == .chat, "\(id) is a chat, as before")
    }
    let named = [
        "web.whatsapp.com", "messenger.com", "web.telegram.org", "discord.com", "app.slack.com", "messages.google.com",
        "teams.microsoft.com", "teams.live.com", "chat.google.com",
    ].map { "https://\($0)/a" }
    let unnamed = [
        "https://www.instagram.com/direct/t/1", "https://www.facebook.com/messages/t/1", "https://x.com/messages/1",
        "https://x.com/i/chat/1", "https://www.linkedin.com/messaging/thread/1",
    ]
    for url in named + unnamed {
        check(
            isChatPage(url) && isWatchedChat(chrome, url) && kind(chrome, url) == .chat, "\(url) is a chat, as before")
        check(
            activityName(title: "Sam Lee", url: url) == (unnamed.contains(url) ? "Messages" : "Sam Lee"),
            "the name of \(url), as before")
        check(activityName(title: "", url: url) == "Messages", "\(url) without a title, as before")
    }
    check(
        newChatApps.allSatisfy { chatApps.contains($0) && !isWatchedChat($0, nil) && kind($0, nil) == .window },
        "new apps have topics")
    check(
        newChatPages.allSatisfy { isChatPage($0) && !isWatchedChat(chrome, $0) && kind(chrome, $0) == .page },
        "new pages too")
    for url in newChatParts {
        check(
            isChatPage(url) && !isWatchedChat(chrome, url) && activityName(title: "Sam Lee", url: url) == "Messages",
            "\(url) is a chat without a name")
    }
    // A number in the address can look like a card's, and is then not saved.
    for url in unnamed + newChatParts {
        let long = url + "/4111111111111111"
        let saved = safeAddress(long)
        check(
            saved?.contains("4111") == false && isChatPage(saved),
            "\(long) is still a chat when saved: \(saved ?? "none")")
    }
}

/// A lesson in Zoom has a name and a topic for you. Without "Include chats", no AI Access answer has any of it.
@MainActor
func testCallsAreNotShared() async throws {
    for (app, url) in newChatApps.map({ (FrontApp(pid: 9, bundleID: $0, name: "Call"), String?.none) })
        + (newChatPages + newChatParts).map({ (FakeMac.chrome, $0) })
    {
        let mac = FakeMac()
        let time = ScreenTime(recorder: mac.recorder, eyes: mac.eyes)
        let place = url ?? app.bundleID
        (mac.front, mac.url, mac.pageTitle) = (app, url, "Quasar lesson")
        mac.title = url == nil ? "Quasar lesson" : "Quasar lesson - Google Chrome - Sam"
        mac.text = "Mina: the quasar is far away"
        mac.recorder.start()
        let start = Date() - 20
        for second in [0.0, 5, 10] { await time.tick(now: start + second) }
        await mac.recorder.capture()
        time.save()
        while try mac.store.organise() {}
        let now = Date() + 1
        let day = writeTime(now - 80_000)
        let end = writeTime(now)
        let store = mac.store
        let isNamed = !newChatParts.contains(place)
        check(
            try store.memories(about: ["quasar"], from: .distantPast, to: now) { _ in true }.visits.count
                == (isNamed ? 1 : 0), "you find it by its topic: \(place)")
        func replies(_ chats: Bool) throws -> [String] {
            var asked: [(String, [String: Any])] = [
                ("time_summary", [:]), ("search_history", ["query": "quasar"]), ("read_history", ["to": end]),
                ("activity_memory", [:]),
                ("activity_memory", ["about": ["quasar"]]),
                ("activity_memory", ["about": ["zoom", "call", "chrome", "meet"]]),
            ]
            asked += Category.allCases.map { ("activity_memory", ["category": $0.rawValue]) }
            return try asked.map {
                try answer(
                    tool: $0.0, arguments: $0.1.merging(["from": day]) { $1 }, store: store, blocked: [],
                    sharesChats: chats, sharesMail: chats, now: now)
            }
        }
        let shared = try replies(true)
        let kept = try replies(false)
        check(
            shared.prefix(5).filter { $0.lowercased().contains("quasar") }.count >= (isNamed ? 4 : 3),
            "shared with chats: \(place) \(shared.prefix(5))")  // the list of places has no titles
        check(
            !kept.contains { $0.lowercased().contains("quasar") || $0.contains("Mina") },
            "nothing without: \(place) \(kept)")
        check(try !replies(false)[3].contains("\"places\":[{"), "not even the visit: \(place)")
        let moment = ["time": writeTime(mac.saved[0].date)]
        do {
            _ = try pictureAnswer(
                arguments: moment, store: store, blocked: [], sharesPictures: true, sharesChats: false)
            check(false, "a picture got out: \(place)")
        } catch {}
        do {
            _ = try answer(
                tool: "person_memory", arguments: ["name": "Mina"], store: store, blocked: [], sharesChats: false)
            check(false, "a person got out: \(place)")
        } catch {}
    }
}

/// Zoom and others joined the list only for "Save chats" and AI Access. With chats on they are saved like any other
/// app, as before.
@MainActor
func testCallsAreNotWatched() async throws {
    /// How often it looked for new messages in three lines, and what was saved at the end.
    func saved(_ app: FrontApp, _ url: String?) async throws -> (looks: Int, texts: [String]) {
        let mac = FakeMac()
        let time = ScreenTime(recorder: mac.recorder, eyes: mac.eyes)
        var now = readTime("2026-03-02T14:05")!
        var looks = 0
        (mac.front, mac.url, mac.title, mac.pageTitle) = (
            app, url, url == nil ? "Weekly" : "Weekly - Google Chrome - Sam", "Weekly"
        )
        mac.text = "Weekly\nMina: hello"
        mac.lists = [ListEnd(list: AXUIElementCreateApplication(1), count: 5, last: nil)]
        mac.recorder.start()
        await time.tick(now: now)
        await mac.recorder.capture()
        let began = Date()
        for number in 1...3 {  // captions, and a longer list
            mac.text += "\nMina: line \(number)"
            mac.lists[0].count += 1
            now += 5
            let known = mac.saved.count
            let before = looks
            mac.during["text"] = { looks += 1 }
            await time.tick(now: now)
            try await Task.sleep(for: .milliseconds(20))
            await mac.recorder.peek()
            for _ in 0..<500 where looks > before && mac.saved.count == known {
                try await Task.sleep(for: .milliseconds(10))
            }
        }
        // On a busy Mac the planned look, a second after the start, can come in between. Then once more.
        if looks > 0, began.timeIntervalSinceNow < -0.5, !isWatchedChat(app.bundleID, url) {
            return try await saved(app, url)
        }
        mac.during = [:]
        mac.text += "\nMina: bye"
        await mac.recorder.capture()
        return (looks, mac.saved.map { "\($0.text) \($0.onlyNew ?? false)" })
    }
    let other = try await saved(FakeMac.notes, nil)
    let page = try await saved(FakeMac.chrome, "https://example.com/call")
    check(
        other.looks == 0 && page.looks == 0 && other.texts.count == 2 && page.texts.count == 2,
        "other apps are not looked at for each new line: \(other) \(page)")
    for id in newChatApps {
        let found = try await saved(FrontApp(pid: 9, bundleID: id, name: "Call"), nil)
        check(chatApps.contains(id) && found == other, "\(id) is saved like any other app: \(found)")
    }
    for url in newChatPages {
        let found = try await saved(FakeMac.chrome, url)
        check(
            isChatPage(url) && found == page && activityName(title: "Weekly", url: url) == "Weekly",
            "\(url) is saved like any other page: \(found)")
    }
    let old = try await saved(FrontApp(pid: 9, bundleID: "com.hnc.Discord", name: "Discord"), nil)
    let oldPage = try await saved(FakeMac.chrome, "https://web.whatsapp.com/")
    check(
        old.looks == 3 && oldPage.looks == 3 && old.texts.count == 5,
        "a chat is still looked at for each new message: \(old) \(oldPage)")
}

@MainActor
func testChats() async throws {
    let mac = FakeMac()
    let time = ScreenTime(recorder: mac.recorder, eyes: mac.eyes)
    var now = readTime("2026-03-02T14:05")!
    let list = "Chats\nList of chats\nPim\nYour message, elsewhere, 14:05, Sent to Pim, Read\n"
    func pass(_ text: String) async {
        mac.text = text
        now += 5
        await time.tick(now: now)
    }
    mac.front = FakeMac.whatsapp
    mac.recorder.start()
    await time.tick(now: now)
    let open = list + "Messages in chat Sam Lee\nYour message, hello, 14:05, Sent to Sam Lee, Read\n"
    await pass(open)
    await pass(open)
    check(
        time.today?.apps[FakeMac.whatsapp.bundleID]?.sent == [:], "what was there when the chat opened is not counted")
    await pass(open + "Your message, two\nlines, 14:05, Sent to Sam Lee\nYour photo, 14:04, Sent to Sam Lee")
    await pass(
        open + "Your message, two\nlines, 14:05, Sent to Sam Lee, Delivered\nYour photo, 14:04, Sent to Sam Lee, Read")
    await pass(open + "message, 14:05, Received from Sam Lee\nYour message, old, 09:12, Sent to Sam Lee, Read")
    await pass(list + "Messages in chat Pim\nmessage, hi, 14:05, Received from Pim")
    await pass(list)
    let rows = timeRows(time.today!, blocked: [])
    check(
        rows[0].name == "WhatsApp"
            && rows[0].children!.map { "\($0.name) \(duration($0.seconds)) \($0.note ?? "-")" }
                == ["Sam Lee 25s 2 sent", "Pim 5s chat open", "Unknown 5s -"],
        "chats: \(rows[0].children!)")
    let saved = String(decoding: try JSONEncoder().encode(time.today!), as: UTF8.self)
    check(
        !saved.contains("hello") && !saved.contains("lines") && !saved.contains("elsewhere"),
        "messages are not in screen time")

    let noon = readTime("2026-03-02T14:05")!
    for (message, fresh) in [
        ("a, 14:05", true), ("a, 2:04 PM", true), ("a, 2:04\u{202F}PM", true), ("14:03", true), ("a, 14:02", false),
        ("a, 4:05", false), ("a, 12:05", false), ("at 14:05 we met, 09:00", false),
    ] {
        check(isFresh(message, now: noon) == fresh, "just sent? \(message)")
    }

    check(activityName(title: "Plan.txt") == "Plan.txt" && activityName(title: " ") == nil, "window names")
    check(
        activityName(title: "Sam • Direct", url: "https://www.instagram.com/direct/t/1") == "Messages",
        "no names from chat pages")
    check(
        activityName(title: "YouTube", url: "https://www.youtube.com/watch?v=1") == nil, "a video without a title yet")
    check(
        activityName(title: "", url: "https://web.whatsapp.com/") == "Messages"
            && activityName(title: "WhatsApp", url: "https://web.whatsapp.com/") == "WhatsApp",
        "WhatsApp Web without a title")
    check(isChatPage("https://web.whatsapp.com/") && !isChatPage("https://x.com/home"), "chat pages")

    // Chats reach the AI only with their own switch.
    time.save()
    try mac.store.save(
        Capture(
            date: now, app: "WhatsApp", bundleID: FakeMac.whatsapp.bundleID, title: "Sam Lee", url: nil,
            text: "green lanterns", fromPicture: false), image: nil)
    let day = ["from": "2026-03-02", "to": "2026-03-02"]
    for (tool, arguments) in [("time_summary", day), ("read_history", day), ("search_history", ["query": "lanterns"])] {
        func ask(_ shares: Bool) throws -> String {
            try answer(
                tool: tool, arguments: arguments, store: mac.store, blocked: [], sharesChats: shares, now: now + 60)
        }
        let without = try ask(false)
        let with = try ask(true)
        check(
            !without.contains("Sam") && !without.contains("Pim") && !without.contains("green"),
            "\(tool) keeps chats out: \(without)")
        check(with.contains("Sam Lee"), "\(tool) can share them: \(with)")
        check(tool != "time_summary" || without.contains("WhatsApp"), "the app's total stays")
    }
    let ai = AIAccess(recorder: mac.recorder)
    ai.sharesChats = true
    ai.turnOff()
    check(!ai.sharesChats, "turning AI access off also stops sharing chats")
    ai.sharesPictures = true
    ai.turnOff()
    check(!ai.sharesPictures, "and pictures")
    ai.sharesMail = true
    ai.turnOff()
    check(!ai.sharesMail, "and mail")
}
