// What is recorded, and what never is.

import Foundation

func testRules() {
    check(
        mustMoveFirst(URL(filePath: "/private/var/folders/x/T/AppTranslocation/1/d/Mycelium.app")),
        "macOS opened a copy, because it was not moved")
    check(
        !mustMoveFirst(URL(filePath: "/Applications")) && !mustMoveFirst(URL(filePath: "/nowhere")),
        "an app in Applications may start")
    check(
        isNewer("v0.10", than: "0.9") && isNewer("0.2.1", than: "0.2") && !isNewer("v0.2", than: "0.2")
            && !isNewer("v0.2", than: "0.10"), "which version is newer")

    let chrome = "com.google.Chrome"
    check(isPrivateWindow(bundleID: chrome, title: "New Tab - Google Chrome (Incognito)"), "Chrome private window")
    check(isPrivateWindow(bundleID: "com.brave.Browser", title: "News - Brave (Private)"), "Brave private window")
    check(isPrivateWindow(bundleID: "org.mozilla.firefox", title: "News — Private Browsing"), "Firefox private window")
    check(isPrivateWindow(bundleID: chrome, title: nil), "a browser window with no title counts as private")
    check(!isPrivateWindow(bundleID: chrome, title: "News - Google Chrome"), "normal Chrome window")
    check(!isPrivateWindow(bundleID: "com.apple.TextEdit", title: "incognito.txt"), "only browsers are checked")
    // Endings that were seen in real windows, or that are in the browsers' own translations.
    let brave = "com.brave.Browser"
    for (browser, title, isPrivate) in [
        (chrome, "News - Google Chrome - Sam", false), (chrome, "ข่าว - Google Chrome", false),
        (chrome, "News – Google Chrome", false),
        (chrome, "News - Chrome", false), (chrome, "News – „Google Chrome“", false),
        (chrome, "(3) How incognito works - Google Chrome", false),
        (brave, "News - Brave", false), (chrome, "News - Google Chrome (โหมดไม่ระบุตัวตน)", true),
        (chrome, "News - Google Chrome (Navigation privée)", true),
        (chrome, "News - Google Chrome \u{200F}(التصفح المتخفي)", true), (chrome, "ニュース - Google Chrome（ゲスト）", true),
        (chrome, "News – „Google Chrome“ (svečias)", true),
        (brave, "News - Brave (プライベート)", true), (chrome, "About - Google Chrome - Google Chrome (Inkognito)", true),
        (chrome, "About - Brave", true), (chrome, "Only a page title", true), (chrome, "", true),
    ] { check(isPrivateWindow(bundleID: browser, title: title) == isPrivate, "private? \(title)") }
    for browser in ["com.apple.Safari", "org.mozilla.firefox", "com.microsoft.edgemac", "company.thebrowser.Browser"] {
        check(isPrivateWindow(bundleID: browser, title: "News"), "\(browser) cannot be checked")
    }
    check(
        isPrivateWindow(bundleID: "test.new.browser", title: "News", isBrowser: { _ in true }),
        "a browser nobody has heard of")
    check(
        opensWebLinks("com.apple.Safari") && !opensWebLinks("com.apple.TextEdit") && !opensWebLinks("test.example"),
        "it asks the Mac which apps are browsers")

    // The same made-up number, as WhatsApp shows it and as it spells it out.
    check(
        tidyName("+ 6 6,8 1,2 3 4,5 6 7 8") == "+66 81 234 5678" && tidyName("+66 81 234 5678") == "+66 81 234 5678",
        "a number that is spelled out")
    check(
        ["+ 6 6,8 1,2 3 4,5 6 7 8", "+66 81 234 5678", "+66 81-234-5678"].allSatisfy {
            contactKey($0) == "+66812345678"
        }, "one contact")
    check(
        ["Sam", "1 2 3 4 5 6 7", "+1", "Sam +66 81 234 5678"].allSatisfy { tidyName($0) == $0 && contactKey($0) == $0 },
        "names stay as they are")

    let now = Date()
    check(nextCapture(after: now, last: now, isAppSwitch: false).timeIntervalSince(now) == 10, "clicks wait 10 s")
    check(nextCapture(after: now, last: now, isAppSwitch: true).timeIntervalSince(now) == 2, "app switches wait 2 s")
    check(
        nextCapture(after: now, last: now, isAppSwitch: false, isChat: true).timeIntervalSince(now) == 3,
        "in a chat, a scroll waits 3 s")
    check(nextCapture(after: now, last: .distantPast, isAppSwitch: false).timeIntervalSince(now) == 1, "settling time")

    func found(_ search: String, _ text: String) -> Bool { matches(searchWords(search), in: clean(text).lowercased()) }
    check(found("AI", "Notes about AI, today") && found("ai", "AI"), "AI is found")
    check(!found("AI", "I said the mail failed"), "AI is not found inside other words")
    check(found("AI", "ใช้AIช่วย"), "AI is found between Thai letters")
    check(found("งบ", "ประชุมเรื่องงบประมาณปีนี้"), "two Thai letters inside a sentence")
    check(found("ดี", "วันนี้อากาศดีมาก") && found("ทีม", "พบทีมงาน"), "short Thai words")
    check(found("น้ำ", "ตลาดน\u{0E49}\u{0E4D}\u{0E32}"), "Thai vowels stored another way")
    check(found("budget red", "Red folder\nBudget 2026") && !found("budget blue", "Budget"), "every word is needed")

    let full = "The survey covered 64 gardens and 11 rooftops. บทนี้อธิบายประวัติของสะพานไม้"
    check(coverage(ofImageText: full, byAppText: full) == 1, "same text")
    check(coverage(ofImageText: full, byAppText: "File Edit View") < enoughCoverage, "only the menus")
    check(
        combine(appText: "Page", known: "File Edit View Page", imageLines: ["File Edit View", "Red fox"])
            == "Page\nRed fox",
        "only missing lines are added, and menus do not come back")
    check(newLines(in: "a\nb\nb\nc", since: "b\na") == "b\nc", "only new lines")

    func kind(_ role: String, _ subrole: String? = nil, _ label: String? = nil, in parent: Part?, browser: Bool = false)
        -> Part
    {
        part(role: role, subrole: subrole, label: label, parent: parent, inBrowser: browser)
    }
    check(
        kind("AXWindow", in: nil, browser: true) == .never
            && kind("AXRadioButton", "AXTabButton", in: .never, browser: true) == .never,
        "a browser's own tabs are never saved")
    check(
        kind("AXWebArea", in: .never, browser: true) == .main
            && kind("AXGroup", "AXLandmarkNavigation", in: .main, browser: true) == .clutter,
        "the page is kept, without its menu")
    check(
        kind("AXWindow", in: nil) == .main && kind("AXToolbar", in: .main) == .clutter
            && kind("AXButton", in: .clutter) == .clutter
            && kind("AXOutline", nil, "Sidebar", in: .main) == .clutter, "other apps")
    let page: [(text: String, part: Part)] = [
        ("Other tab", .never), ("Home", .clutter), ("A story about seven lanterns", .main),
    ]
    check(windowText(page).main == "A story about seven lanterns", "only the main content")
    check(
        windowText([page[0], page[1]]).main == "Home", "menus are kept if there is nothing else, but never other tabs")
    let list: [(text: String, part: Part)] = [
        ("Tab", .never), ("kites today", .clutter), ("Mina", .clutter), ("The open chat with Mina Park", .main),
    ]
    check(
        windowText(list) == ("The open chat with Mina Park", "kites today\nMina")
            && windowText([page[0], page[1]]).side.isEmpty, "the list beside the main content is kept apart")
    check(
        windowText([("Messages in chat Sam", .clutter), page[2]]).main.hasPrefix("Messages in chat Sam"),
        "a chat's label is never lost")

    let grey = [UInt8](repeating: 100, count: 4096)
    var cursor = grey
    var video = grey
    cursor[7] = 0
    for i in 0..<400 { video[i] = 0 }
    check(looksTheSame(grey, cursor) && !looksTheSame(grey, video), "a cursor is no change, a new picture is")
}
