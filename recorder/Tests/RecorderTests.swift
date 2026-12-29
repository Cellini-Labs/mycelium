// The recorder, with a made-up Mac.

import AppKit
import SQLite3

@MainActor
final class FakeMac {
    static let notes = FrontApp(pid: 1, bundleID: "test.notes", name: "Notes")
    static let bank = FrontApp(pid: 2, bundleID: "test.bank", name: "Bank")
    static let whatsapp = FrontApp(pid: 4, bundleID: "net.whatsapp.WhatsApp", name: "\u{200E}WhatsApp")
    static let chrome = FrontApp(pid: 3, bundleID: "com.google.Chrome", name: "Chrome")

    var front = FakeMac.notes
    var permission = true
    var title = "Shopping list"
    var text = "Buy seven green lanterns for the garden party"
    var url: String?
    var everything: String?
    var usage: Usage?
    var subject: String?  // the title that the app's own reader gives
    var aside = ""
    var incomplete = false
    var image: CGImage? = draw(["Buy seven green lanterns", "for the garden party"])
    var words = ["Buy seven green lanterns", "for the garden party"]
    var appsRead: [String] = []
    var picturesRead = 0
    var addressesRead = 0
    var pageTitle: String?
    var lists: [ListEnd] = []
    var away = false
    var playing = false

    /// Lets a test do something in the middle of a capture: "window", "text", "picture" or "words".
    var during: [String: () -> Void] = [:]

    let store = newStore()
    lazy var recorder = Recorder(eyes: eyes, store: store, blocked: [FakeMac.bank.bundleID], storageLimit: .max)

    var eyes: Eyes {
        Eyes(
            hasPermission: { self.permission },
            frontApp: { self.front },
            window: { app in
                self.appsRead.append(app.bundleID)
                let info = WindowInfo(title: self.title, frame: nil, element: nil)
                self.happen("window")
                return info
            },
            text: { _ in
                let result = WindowText(
                    text: self.text, aside: self.aside, url: self.url, title: self.subject, usage: self.usage,
                    everything: self.everything, incomplete: self.incomplete, lists: self.lists)
                self.happen("text")
                return result
            },
            lists: { _ in self.lists },
            picture: { _, _ in
                self.happen("picture")
                return self.image
            },
            wordsInPicture: { _ in
                self.picturesRead += 1
                self.happen("words")
                return self.words
            },
            page: { _ in
                self.addressesRead += 1
                self.happen("address")
                return WebPage(url: self.url, title: self.pageTitle)
            },
            chat: { _ in
                self.happen("chat")
                return openChat(in: self.text)
            },
            isAway: { _ in self.away },
            isPlaying: { _ in self.playing })
    }

    private func happen(_ step: String) { during.removeValue(forKey: step)?() }

    var saved: [Capture] { try! store.search("").map(\.capture) }
}

@MainActor
func testRecorder() async {
    var mac = FakeMac()
    mac.recorder.start()
    await mac.recorder.capture()
    check(mac.saved.count == 1 && mac.saved[0].text == mac.text, "a normal window is saved")
    check(mac.picturesRead == 1, "the first time, the picture is compared with the text")
    await mac.recorder.capture()
    check(mac.saved.count == 1, "nothing changed, nothing saved")
    mac.text += " tonight"
    await mac.recorder.capture()
    check(mac.saved.count == 2 && mac.picturesRead == 1, "good app text means the picture is not read again")

    // Blocked and private windows are not even read.
    mac = FakeMac()
    mac.front = FakeMac.bank
    mac.recorder.start()
    await mac.recorder.capture()
    check(mac.saved.isEmpty && mac.appsRead.isEmpty, "a blocked app is never read")
    mac.front = FakeMac.chrome
    mac.title = "New Tab - Google Chrome (Incognito)"
    mac.during["text"] = { check(false, "a private window's text must not be read") }
    await mac.recorder.capture()
    check(mac.saved.isEmpty, "a private window is not saved")
    mac.recorder.pause()
    mac.front = FakeMac.notes
    await mac.recorder.capture()
    check(mac.saved.isEmpty, "nothing is saved while paused")

    // Something happens in the middle, at every step: the text must be thrown away.
    let interruptions: [(String, (FakeMac) -> Void)] = [
        ("pause", { $0.recorder.pause() }),
        (
            "pause and start again",
            {
                $0.recorder.pause()
                $0.recorder.start()
            }
        ),
        ("blocked app comes to the front, macOS has not told us yet", { $0.front = FakeMac.bank }),
        ("blocked app comes and goes", { $0.recorder.appSwitched() }),
        ("this app gets blocked", { $0.recorder.setBlocked([FakeMac.notes.bundleID]) }),
        ("all data is deleted", { $0.recorder.forget() }),
    ]
    for (name, interrupt) in interruptions {
        for step in ["window", "text", "picture", "words"] {
            let mac = FakeMac()
            mac.recorder.start()
            mac.during[step] = { interrupt(mac) }
            await mac.recorder.capture()
            check(mac.during.isEmpty, "the test did reach the step \(step)")
            check(mac.saved.isEmpty, "\(name) during \(step) must discard the text")
        }
    }
    mac = FakeMac()
    mac.front = FakeMac.chrome
    mac.title = "News - Google Chrome"
    mac.recorder.start()
    mac.during["words"] = { mac.title = "New Tab - Google Chrome (Incognito)" }
    await mac.recorder.capture()
    check(mac.saved.isEmpty, "a private window that opens while reading discards the text")

    // A password in the window: neither it nor the picture is saved. Other parts of the page are.
    mac = FakeMac()
    mac.text = "Seven lanterns\nPassword: walrus-parade"
    mac.words = ["Seven lanterns", "Password: walrus-parade"]
    mac.title = "Password: walrus-parade"
    mac.recorder.start()
    await mac.recorder.capture()
    check(
        mac.saved.count == 1 && mac.saved[0].text == "Seven lanterns\nPassword: \(hiddenMark)"
            && !mac.saved[0].title.contains("walrus"), "secrets: \(mac.saved)")
    check(try! mac.store.image(id: 1) == nil, "and no picture")
    check(
        mac.saved[0].pictureLeftOut == true
            && (try! mac.store.moments(from: .distantPast, to: .distantFuture, hiding: [])).first?.pictureLeftOut
                == true,
        "and the timeline can say why")
    let page = (1...30).map { "Lantern number \($0) hangs in the garden" }
    for (title, words) in [
        ("Password: walrus-parade", page), ("Garden", page + ["Password: walrus-parade"]),
        ("Garden", page + ["Password\u{A0}: walrus-parade"]), ("Garden", page),
    ] {
        mac = FakeMac()
        (mac.text, mac.title, mac.words) = (page.joined(separator: "\n"), title, words)
        mac.recorder.start()
        await mac.recorder.capture()
        check(mac.saved.count == 1 && mac.saved[0].text == mac.text, "the page is saved")
        check(
            (try! mac.store.image(id: 1) == nil) == (title != "Garden" || words != page),
            "no picture if only the title or the picture shows a password: \(title), \(words.count)")
    }

    // An app that gives no text, and one that gives only part of it.
    mac = FakeMac()
    mac.text = ""
    mac.recorder.start()
    await mac.recorder.capture()
    check(mac.saved.first?.text.contains("green lanterns") == true, "no app text: words come from the picture")
    mac = FakeMac()
    mac.front = FakeMac.chrome
    mac.title = "Report - Google Chrome"
    mac.url = "https://docs.example.com/1"
    mac.text = "File Edit View Insert Format Tools Help"
    mac.recorder.start()
    await mac.recorder.capture()
    check(mac.saved.first?.text == mac.text + "\nBuy seven green lanterns\nfor the garden party", "part of the text")
    check(mac.saved.first?.fromPicture == true, "and the capture says so")
    mac.text += " Saved"
    await mac.recorder.capture()
    check(
        mac.saved.first?.text == mac.text && mac.saved.first?.onlyNew == true, "only the new line: \(mac.saved[0].text)"
    )
    check(mac.picturesRead == 2, "an app that hides text keeps getting its picture read")

    // Other tabs' names are in the picture too. They must not come back through it.
    mac = FakeMac()
    mac.front = FakeMac.chrome
    mac.title = "Story - Google Chrome"
    mac.text = "A story about seven lanterns"
    mac.everything = "Secret surprise party\n" + mac.text
    mac.words = ["Secret surprise party", "Hand-drawn words nobody typed, long enough to matter here"]
    mac.recorder.start()
    await mac.recorder.capture()
    check(mac.saved[0].text == mac.text + "\n" + mac.words[1], "no other tabs from the picture: \(mac.saved[0].text)")

    // The same page again: only new lines. Another page, or a chat: everything.
    mac = FakeMac()
    mac.text = "One lantern\nTwo kites"
    mac.words = ["One lantern", "Two kites"]
    mac.recorder.start()
    await mac.recorder.capture()
    mac.text += "\nThree boats"
    await mac.recorder.capture()
    mac.title = "Another list"
    mac.text += "\nFour bridges"
    await mac.recorder.capture()
    check(
        mac.saved.map(\.text) == [mac.text, "Three boats", "One lantern\nTwo kites"],
        "changes only: \(mac.saved.map(\.text))")
    mac.front = FakeMac.whatsapp
    await mac.recorder.capture()
    mac.text += "\nFive hats"
    await mac.recorder.capture()
    check(mac.saved[0].text == mac.text && mac.saved[0].onlyNew == nil, "chats are saved whole")

    mac = FakeMac()
    mac.image = nil
    mac.recorder.start()
    await mac.recorder.capture()
    check(mac.saved.count == 1, "text is saved even without a picture")
    mac.permission = false
    await mac.recorder.capture()
    check(!mac.recorder.isRecording && mac.recorder.problem != nil, "losing permission stops recording and says so")

    // Ten quick clicks make one capture.
    mac = FakeMac()
    mac.recorder.start()
    for _ in 1...10 { mac.recorder.somethingHappened() }
    try? await Task.sleep(for: .seconds(2))
    check(mac.appsRead.count == 2, "ten clicks, one capture (which looks at the window twice)")
}

@MainActor
func testQuickLooks() async {
    check(
        quickGap(lastTook: 0.01) == 0.7 && abs(quickGap(lastTook: 0.2) - 2) < 0.001 && quickGap(lastTook: 3) == 10,
        "a slow app is read less often")
    func same(_ text: String) -> (raw: String, shown: String) { (text, text) }
    check(mergeLooks("a\nb", from: same("a\nb"), to: same("b\nc")) == "a\nb\nc", "a scroll adds lines")
    check(mergeLooks("a\nb\nc", from: same("b\nc"), to: same("a\nb")) == "a\nb\nc", "and going back adds none")
    check(
        mergeLooks("Item 1", from: same("Item 1"), to: same("Item 12\nItem 13")) == "Item 1\nItem 12\nItem 13",
        "a list that is scrolled is not somebody writing")
    check(
        mergeLooks("Dear S", from: same("Letter\nDear S"), to: same("Letter\nDear Sam")) == "Dear Sam",
        "a line that is being written is kept once")
    check(
        mergeLooks("Dear Sam", from: same("Dear Sam"), to: same("Dear am")) == "Dear am",
        "also when something in it is deleted")
    check(
        mergeLooks("4111 1111 11", from: same("4111 1111 11"), to: ("4111 1111 1111 1111", hiddenMark)) == hiddenMark,
        "half a card number does not stay")
    check(
        mergeLooks("", from: same("Password:"), to: ("Password:\nwalrus-parade", "Password:\n\(hiddenMark)"))
            == hiddenMark, "only what was hidden with its label in view is added")

    // Scrolling down a page: a first moment with its picture, and one more that grows and then gets its picture.
    let lines = (1...60).map { "Lantern number \($0) hangs in the garden" }
    func screen(_ from: Int) -> String { lines[from..<from + 10].joined(separator: "\n") }
    var mac = FakeMac()
    var pictures = 0
    func image(_ words: String) { mac.image = draw([words]) }
    func new(_ front: FrontApp = FakeMac.notes) {
        mac = FakeMac()
        mac.front = front
        mac.text = screen(0)
        mac.words = Array(lines[0..<10])
        mac.recorder.start()
    }
    new()
    await mac.recorder.capture()
    for start in [8, 16, 24] {
        mac.text = screen(start)
        mac.during["picture"] = { pictures += 1 }
        await mac.recorder.capture(isQuick: true)
    }
    check(
        mac.saved.count == 2 && mac.saved[0].text == lines[10..<34].joined(separator: "\n")
            && mac.saved[0].onlyNew == true, "one moment has all that went by: \(mac.saved.map(\.text))")
    check(pictures == 0 && (try! mac.store.image(id: 2)) == nil, "without a picture so far")
    await mac.recorder.capture(isQuick: true)
    check(mac.saved.count == 2, "nothing new")
    mac.during = [:]
    mac.text = screen(30)
    image("further down")
    await mac.recorder.capture()
    check(
        mac.saved.count == 2 && mac.saved[0].text == lines[10..<40].joined(separator: "\n")
            && (try! mac.store.image(id: 2)) != nil, "the next normal look ends it with a picture: \(mac.saved.count)")
    mac.text = screen(40)
    await mac.recorder.capture(isQuick: true)
    check(mac.saved.count == 3 && mac.saved[0].text == screen(40), "then a new one starts")
    await mac.recorder.capture()
    check(mac.saved.count == 3 && (try! mac.store.image(id: 3)) != nil, "a picture without new text goes to it as well")
    await mac.recorder.capture()
    check(mac.saved.count == 3, "and then nothing is new")

    // Secrets, also one that comes into view later, and one that is half there.
    new()
    await mac.recorder.capture()
    mac.text += "\nCard 4111 1111 11"
    await mac.recorder.capture(isQuick: true)
    mac.text = screen(0) + "\nCard 4111 1111 1111 1111\nPassword: walrus-parade"
    await mac.recorder.capture(isQuick: true)
    await mac.recorder.capture()
    check(
        !mac.saved.contains { $0.text.contains("4111 1111 1111") || $0.text.contains("walrus") }
            && (try! mac.store.image(id: 2)) == nil && mac.saved[0].pictureLeftOut == true,
        "secrets in quick looks: \(mac.saved.map(\.text))")

    // Another page is saved at once with its picture. Private windows, blocked apps and a pause stay out.
    new(FakeMac.chrome)
    (mac.title, mac.url) = ("Garden - Google Chrome", "https://garden.example/1")
    await mac.recorder.capture()
    try? await Task.sleep(for: .seconds(3.3))  // 1 s until the look that starting asks for, and 2 s after it
    (mac.title, mac.url, mac.text) = ("Boats - Google Chrome", "https://garden.example/2", screen(20))
    await mac.recorder.capture(isQuick: true)
    check(
        mac.saved.count == 2 && mac.saved[0].text == screen(20) && (try! mac.store.image(id: 2)) != nil,
        "another page: \(mac.saved.count)")
    let count = mac.appsRead.count
    mac.front = FakeMac.bank
    await mac.recorder.capture(isQuick: true)
    check(mac.appsRead.count == count, "a blocked app is never read")
    mac.front = FakeMac.chrome
    mac.title = "New Tab - Google Chrome (Incognito)"
    mac.during["text"] = { check(false, "a private window's text must not be read") }
    await mac.recorder.capture(isQuick: true)
    (mac.title, mac.text, mac.during) = ("Boats - Google Chrome", screen(40), ["text": { mac.recorder.pause() }])
    await mac.recorder.capture(isQuick: true)
    check(mac.saved.count == 2, "nothing of those is saved")

    // A page whose words are only in the picture waits for the look with one.
    new()
    mac.text = "File Edit"
    await mac.recorder.capture()
    mac.text = "File Edit View"
    await mac.recorder.capture(isQuick: true)
    check(mac.saved.count == 1, "no quick look without words")

    // Chats: every look is saved whole, a draft is nothing new, and the picture goes to the last one.
    func chat(_ last: Int, draft: String = "") -> String {
        "Search\nSam\n"
            + (last - 3...last).map { "message, Kite number \($0), 25 March at 10:\($0 + 10), Received from Sam" }
            .joined(separator: "\n") + draft
    }
    new(FakeMac.whatsapp)
    (mac.title, mac.text, mac.words) = ("WhatsApp", chat(10), [])
    await mac.recorder.capture()
    for last in [13, 16] {
        mac.text = chat(last)
        await mac.recorder.capture(isQuick: true)
    }
    check(
        mac.saved.map(\.text) == [16, 13, 10].map { chat($0) } && mac.saved[0].onlyNew == nil,
        "a chat is saved whole: \(mac.saved.map(\.text))")
    await mac.recorder.capture()
    check(
        mac.saved.count == 3 && (try! mac.store.image(id: 3)) != nil && (try! mac.store.image(id: 2)) == nil,
        "the last one gets the picture")
    mac.recorder.savesChats = false
    mac.text = chat(19)
    await mac.recorder.capture(isQuick: true)
    check(mac.saved.count == 3, "Save chats is off")

    // The address changes first, and the title and text a second later: only one moment, all of the new page.
    for text in [screen(20), screen(3)] {  // a page with other lines, and one that shares most with the page before
        new(FakeMac.chrome)
        (mac.title, mac.url) = ("Garden - Google Chrome", "https://garden.example/1")
        await mac.recorder.capture()
        try? await Task.sleep(for: .seconds(3.3))
        mac.recorder.touched(isClick: true)
        try? await Task.sleep(for: .seconds(0.2))
        mac.url = "https://garden.example/2"
        try? await Task.sleep(for: .seconds(0.75))
        (mac.title, mac.text) = ("Boats - Google Chrome", text)
        try? await Task.sleep(for: .seconds(1.6))
        check(
            mac.saved.count == 2 && mac.saved[0].url == "https://garden.example/2"
                && mac.saved[0].title.hasPrefix("Boats") && mac.saved[0].text == text,
            "a new address with the old page: \(mac.saved.map { ($0.url ?? "", $0.title, $0.text.prefix(40)) })")
    }

    // Every new address waits, also one that was there before.
    new(FakeMac.chrome)
    let pages = [
        1: ("Garden - Google Chrome", "https://garden.example/1", screen(0)),
        2: ("Boats - Google Chrome", "https://garden.example/2", screen(20)),
    ]
    (mac.title, mac.url, mac.text) = pages[1]!
    await mac.recorder.capture()
    for number in [2, 1, 2] {
        mac.url = pages[number]!.1
        let count = mac.saved.count
        await mac.recorder.capture(isQuick: true)
        check(mac.saved.count == count, "the old page under address \(number) is not saved")
        (mac.title, mac.url, mac.text) = pages[number]!
        await mac.recorder.capture()
        check(mac.saved.count == count + 1 && mac.saved[0].title == pages[number]!.0, "page \(number)")
    }

    // Discord's app has one address for each chat, which can be new before its messages are.
    let sam = discord("Sam", "@me/812345678901234567", [("Sam", "the kite is green", "")])
    let pim = discord("Pim", "@me/812345678901234568", [("Pim", "the boat is red", "")])
    new(FrontApp(pid: 9, bundleID: "com.hnc.Discord", name: "Discord"))
    (mac.title, mac.url, mac.text, mac.words) = (
        sam.title, "https://discord.com/channels/@me/812345678901234567", sam.text, []
    )
    await mac.recorder.capture()
    try? await Task.sleep(for: .seconds(1.2))
    mac.recorder.touched(isClick: true)
    (mac.title, mac.url) = (pim.title, "https://discord.com/channels/@me/812345678901234568")
    try? await Task.sleep(for: .seconds(0.7))
    check(mac.saved.count == 1, "Sam's messages are not saved as Pim's: \(mac.saved.map(\.title))")
    mac.text = pim.text
    try? await Task.sleep(for: .seconds(2.5))
    check(
        mac.saved.count == 2 && mac.saved[0].text.contains("the boat is red")
            && mac.saved.allSatisfy { $0.title.contains("Pim") == $0.text.contains("boat") },
        "then Pim's: \(mac.saved.map(\.title))")

    // Another chat or mail opens while the picture is taken: the moment has no picture, and the next look saves the
    // other with its own.
    for isMail in [false, true] {
        new(
            FrontApp(
                pid: 12, bundleID: isMail ? "com.apple.mail" : "com.hnc.Discord", name: isMail ? "Mail" : "Discord"))
        func open(_ one: Capture, _ address: String, _ subject: String, _ text: String) {
            if isMail {
                (mac.title, mac.subject, mac.text) = ("Inbox", subject, text)
            } else {
                (mac.title, mac.url, mac.text) = (one.title, "https://discord.com/channels/@me/" + address, one.text)
            }
        }
        open(sam, "812345678901234567", "Kites", screen(0))
        mac.words = []
        mac.during["picture"] = { open(pim, "812345678901234568", "Boats", screen(5)) }
        await mac.recorder.capture()
        check(
            mac.saved.count == 1 && mac.saved[0].text == (isMail ? screen(0) : sam.text)
                && (try! mac.store.image(id: 1)) == nil, "the picture of another one is not kept, mail \(isMail)")
        await mac.recorder.capture()
        check(
            mac.saved.count == 2 && mac.saved[0].text == (isMail ? screen(5) : pim.text)
                && (try! mac.store.image(id: 2)) != nil && (try! mac.store.image(id: 1)) == nil,
            "the next look has the right one, mail \(isMail)")
    }

    // Activity Monitor has its own times, so a quick look leaves it alone. In Mail the subject tells one mail from the
    // other.
    new(FrontApp(pid: 10, bundleID: "com.apple.ActivityMonitor", name: "Activity Monitor"))
    mac.usage = Usage(tab: "CPU", rows: [(name: "Kite", value: "80.0")])
    await mac.recorder.capture(isQuick: true)
    check(mac.saved.isEmpty, "no quick look at Activity Monitor")
    await mac.recorder.capture()
    check(mac.saved.count == 1, "a normal one saves it")
    new(FrontApp(pid: 11, bundleID: "com.apple.mail", name: "Mail"))
    (mac.title, mac.subject, mac.text) = ("Inbox", "Kites", screen(0))
    await mac.recorder.capture()
    try? await Task.sleep(for: .seconds(3.3))  // the look 1 second after the start counts as well
    (mac.subject, mac.text) = ("Boats", screen(5))
    await mac.recorder.capture(isQuick: true)
    check(
        mac.saved.map(\.title) == ["Boats", "Kites"] && mac.saved[0].text == screen(5)
            && (try! mac.store.image(id: 2)) != nil, "each mail is a moment of its own: \(mac.saved.map(\.title))")

    // A chat that opens after a click: its name can stand over the old messages, and the messages can come one after
    // the other.
    func named(_ name: String, _ lines: ClosedRange<Int>, by: String) -> String {
        "Search\nMessages in chat \(name)\n"
            + lines.map { "message, Kite number \($0), 25 March at 10:\($0 + 10), Received from \(by)" }.joined(
                separator: "\n")
    }
    new(FakeMac.whatsapp)
    (mac.title, mac.text, mac.words) = ("WhatsApp", named("Sam", 10...14, by: "Sam"), [])
    await mac.recorder.capture()
    try? await Task.sleep(for: .seconds(1.2))
    mac.recorder.touched(isClick: true)
    mac.text = named("Pim", 10...14, by: "Pim")
    mac.during["text"] = {
        mac.text = named("Pim", 20...21, by: "Pim")
        mac.during["text"] = { mac.text = named("Pim", 20...24, by: "Pim") }
    }
    try? await Task.sleep(for: .seconds(0.9))
    check(mac.saved.count == 1, "nothing is saved while a chat opens: \(mac.saved.map(\.text))")
    try? await Task.sleep(for: .seconds(1.8))
    check(
        mac.saved.count == 2 && mac.saved[0].text == named("Pim", 20...24, by: "Pim"),
        "then all of the new one: \(mac.saved.map(\.text))")

    // The label of a password scrolls out of view, or comes into view only later.
    let secret = "walrus-parade"
    let around = { (from: Int, to: Int) in lines[from..<to].joined(separator: "\n") }
    for looks in [
        [around(12, 20) + "\nPassword:\n" + secret, secret + "\n" + around(20, 29)],
        [secret + "\n" + around(20, 29), around(12, 20) + "\nPassword:\n" + secret],
    ] {
        new()
        await mac.recorder.capture()
        for look in looks {
            mac.text = look
            await mac.recorder.capture(isQuick: true)
        }
        check(
            mac.saved.count == 2 && !mac.saved[0].text.contains(secret) && mac.saved[0].text.contains("number 29")
                && mac.saved[0].text.contains("number 13"), "a password without its label: \(mac.saved.map(\.text))")
        mac.text = secret + "\n" + around(20, 30)
        await mac.recorder.capture()
        check(
            !mac.saved.contains { $0.text.contains(secret) } && (try! mac.store.image(id: 2)) == nil,
            "nor in the picture")
    }

    // An app with one title for all: each note that is clicked is a moment with its own picture.
    new()
    await mac.recorder.capture()
    for start in [20, 40] {
        try? await Task.sleep(for: .seconds(3.3))
        mac.recorder.touched(isClick: true)
        mac.text = screen(start)
        try? await Task.sleep(for: .seconds(0.8))
        check(
            mac.saved[0].text == screen(start) && (try! mac.store.image(id: Int64(mac.saved.count))) != nil,
            "its own moment and picture: \(mac.saved.map(\.text))")
    }
    check(mac.saved.count == 3, "one for each note: \(mac.saved.count)")
    mac.recorder.touched(isClick: true)  // too soon after the last picture
    mac.text = screen(10)
    try? await Task.sleep(for: .seconds(0.6))
    check(mac.saved.count == 4 && mac.saved[0].text == screen(10), "its text is saved at once")
    try? await Task.sleep(for: .seconds(2))
    check(mac.saved.count == 4 && (try! mac.store.image(id: 4)) != nil, "and its picture follows: \(mac.saved.count)")

    // When: 0.3 seconds after a click and once more after a second, and while a scroll goes on.
    new()
    await mac.recorder.capture()
    var times: [Double] = []
    var start = Date()
    func watch() {
        mac.during["text"] = {
            times.append(Date().timeIntervalSince(start))
            watch()
        }
    }
    try? await Task.sleep(for: .seconds(1.2))  // the look that starting asks for
    watch()
    (times, start) = ([], Date())
    mac.recorder.touched(isClick: true)
    try? await Task.sleep(for: .seconds(2))
    check(
        times.count == 2 && (0.29...0.6).contains(times[0]) && (0.99...1.4).contains(times[1]),
        "after a click: \(times)")
    (times, start) = ([], Date())
    for _ in 0..<30 {
        mac.recorder.touched(isClick: false)
        try? await Task.sleep(for: .milliseconds(100))
    }
    let stopped = Date().timeIntervalSince(start)
    try? await Task.sleep(for: .seconds(2))
    check(
        times.first! < 0.3 && (4...7).contains(times.count) && (0.6...1.5).contains(times.last! - stopped),
        "during a scroll of \(stopped) s: \(times)")
    times = []
    mac.recorder.touched(isClick: true)
    mac.recorder.pause()
    try? await Task.sleep(for: .seconds(1.3))
    check(times.isEmpty, "a pause ends the quick looks")
}

/// Made-up chats of several days, some around midnight, looked at through a small window that moves up and down. The
/// same numbers come each time.
func testMovingWindow() throws {
    struct Dice: RandomNumberGenerator {
        var state: UInt64
        mutating func next() -> UInt64 {
            state = state &* 6364136223846793005 &+ 1442695040888963407
            return state ^ (state >> 29)
        }
    }
    typealias One = (who: String, text: String, date: Date)  // "" is you
    let words = [
        "ok", "yes", "lol", "no", "shall we fly kites at the hill", "the red boat is at the pier",
        "bring the long rope please",
    ]
    let calendar = Calendar(identifier: .gregorian)
    for (isWeb, isGroup) in [(true, false), (true, true), (false, false), (false, true)] {
        var guessed = 0
        var badGuess = 0
        var seenCount = 0
        var savedCount = 0
        var wrongDay = 0
        var noDay = 0
        var extra = 0
        var noWriter = 0
        var changed = 0
        var again = 0
        for round in 0..<40 {
            var dice = Dice(state: UInt64(round) &* 977 &+ 11)
            var chat: [One] = []
            var date = readTime(round % 2 == 0 ? "2026-03-02T09:00" : "2026-03-02T23:30")!
            var looked: Set<Int> = []
            let others = isGroup ? ["ana.b", "leo.k", "sam.lee"] : ["sam.lee"]
            for index in 0..<40 {
                date +=
                    Double(Int.random(in: 1...(Int.random(in: 0..<8, using: &dice) == 0 ? 900 : 40), using: &dice)) * 60
                // In some chats everything is sent at two minutes of an hour, so the same words come at the same time
                // on other days.
                if round % 5 == 4 {
                    date = Date(
                        timeIntervalSince1970: (date.timeIntervalSince1970 / 14_400).rounded(.up) * 14_400
                            + (Bool.random(using: &dice) ? 0 : 60))
                }
                // Often several by one person in a row.
                let who =
                    index > 0 && Bool.random(using: &dice)
                    ? chat[index - 1].who : (others + [""]).randomElement(using: &dice)!
                chat.append((who, words.randomElement(using: &dice)!, date))
            }

            func isNewDay(_ index: Int) -> Bool {
                index == 0 || !calendar.isDate(chat[index - 1].date, inSameDayAs: chat[index].date)
            }

            /// Instagram shows a time only after a pause.
            func hasTime(_ index: Int) -> Bool {
                isNewDay(index) || chat[index].date.timeIntervalSince(chat[index - 1].date) > 3600
            }

            func shownDate(_ index: Int) -> Date {
                isWeb ? chat[index].date : chat[(0...index).last(where: hasTime)!].date
            }

            func day(_ index: Int, _ now: Date) -> String {
                let back = calendar.dateComponents(
                    [.day], from: calendar.startOfDay(for: chat[index].date), to: calendar.startOfDay(for: now)
                ).day!
                let parts = calendar.dateComponents([.day, .month, .year], from: chat[index].date)
                return back == 0
                    ? "Today"
                    : back == 1
                        ? "Yesterday"
                        : isWeb
                            ? "\(parts.day!)/\(parts.month!)/\(parts.year!)"
                            : "\(parts.month!)/\(parts.day!)/\(parts.year!)"
            }

            func clock(_ index: Int) -> String { String(writeTime(chat[index].date).dropFirst(11).prefix(5)) }
            func screen(_ range: Range<Int>, at now: Date) -> Capture {
                let minute = now.timeIntervalSince(readTime("2026-03-02T14:00")!) / 60
                guard isWeb else {
                    return instagram(
                        isGroup ? "Kite club" : "Sam Lee", isGroup ? nil : "sam.lee",
                        range.map { index in
                            let one = chat[index]
                            let name = day(index, now)
                            let time =
                                name == "Today"
                                ? clock(index)
                                : name == "Yesterday" ? "Yesterday \(clock(index))" : "\(name), \(clock(index))"
                            return (one.who.isEmpty ? "me.99" : one.who, (hasTime(index) ? [time] : []) + [one.text])
                        }, minute: minute)
                }

                var lines: [String] = []
                for index in range {
                    let one = chat[index]
                    if isNewDay(index) { lines.append(day(index, now)) }
                    if isNewDay(index) || chat[index - 1].who != one.who {
                        lines +=
                            one.who.isEmpty
                            ? ["You:"] : isGroup ? ["Open chat details for \(one.who)", one.who] : ["Sam Lee:"]
                    }
                    lines += [one.text, clock(index) + (one.who.isEmpty ? " Read" : "")]
                }
                return whatsAppWeb(
                    isGroup ? "Group" : "Contact", isGroup ? "Kite club" : "Sam Lee", lines, minute: minute)
            }
            let store = newStore()
            var before: [Int64: (account: Int64, message: ChatMessage)] = [:]

            /// Saves one look, and compares what was there before with what is there now.
            func look(_ range: Range<Int>, at now: Date, isAgain: Bool = false) throws {
                looked.formUnion(range)
                try store.save(screen(range, at: now), image: nil)
                while try store.organise() {}
                let after = Dictionary(
                    uniqueKeysWithValues: try store.everyMessage(hiding: []).map { ($0.message.id, $0) })
                for (id, old) in before {
                    guard let new = after[id], new.message.text == old.message.text,
                        new.message.isMine == old.message.isMine, new.message.seen == old.message.seen,
                        new.account == old.account,
                        new.message.sent == old.message.sent || old.message.sent == nil
                            || old.message.isDayGuessed == true && new.message.isDayGuessed != true
                    else {
                        changed += 1
                        continue
                    }
                }
                if isAgain { again += after.count - before.count }
                before = after
            }
            // First scrolled up, so without most of the days
            if round % 4 > 1 { for from in [20, 10, 24, 4] { try look(from..<(from + 6), at: date) } }
            for count in 1...chat.count where count == 1 || Int.random(in: 0..<3, using: &dice) > 0 {
                try look(max(0, count - 6)..<count, at: max(date, chat[count - 1].date + 20))
            }
            for _ in 0..<8 {
                let from = Int.random(in: 0...(chat.count - 6), using: &dice)
                try look(from..<(from + 6), at: date + 3600)
                for _ in 0..<2 { try look(from..<(from + 6), at: date + 3700, isAgain: true) }
            }
            let people = try store.people().accounts
            var left = looked.map { (truth: chat[$0], date: shownDate($0)) }
            seenCount += left.count
            savedCount += before.count
            for (account, one) in before.values.sorted(by: {
                ($0.message.sent != nil ? 0 : 1, $0.message.id) < ($1.message.sent != nil ? 0 : 1, $1.message.id)
            }) {
                let writer = one.isMine ? "" : isGroup ? people.first { $0.id == account }!.name : "sam.lee"
                if one.sent == nil { noDay += 1 }
                if one.isDayGuessed == true { guessed += 1 }
                func fits(_ truth: One, _ shown: Date) -> Bool {
                    guard truth.who == writer, truth.text == one.text else { return false }
                    return one.sent.map { $0 == shown }
                        ?? (!isWeb || one.time.hasSuffix(writeTime(truth.date).dropFirst(11).prefix(5)))
                }
                if let index = left.firstIndex(where: { fits($0.truth, $0.date) }) {
                    left.remove(at: index)
                } else if isGroup && !one.isMine && !others.contains(writer) {
                    noWriter += 1
                } else if one.sent == nil {
                    extra += 1
                } else if one.isDayGuessed == true {
                    badGuess += 1
                } else {
                    wrongDay += 1
                }
            }
        }
        let name = "\(isWeb ? "WhatsApp Web" : "Instagram"), \(isGroup ? "a group" : "two people")"
        print(
            "\(name): \(seenCount) on screen, \(savedCount) saved, \(noDay) without a day, \(guessed) days guessed and \(badGuess) of them wrong, \(wrongDay) wrong, \(extra) too many, \(noWriter) without a writer, \(changed) changed, \(again) added by looking again."
        )
        check(
            wrongDay == 0 && changed == 0 && again == 0 && extra == 0,
            "\(name): nothing wrong, doubled, changed or gone")
    }
}

/// Going to a chat, or turning "Save chats" off, while something else is being read.
@MainActor
func testChatDuringReading() async throws {
    func open(_ mac: FakeMac, chat: Bool) {
        mac.url = chat ? "https://web.whatsapp.com/" : "https://example.com/kites"
        (mac.pageTitle, mac.title) =
            chat ? ("Sam Lee", "Sam Lee - Google Chrome - Sam") : ("Kites", "Kites - Google Chrome - Sam")
        mac.text = chat ? "Messages in chat Sam Lee, hello again" : "Seven red kites above the harbour"
        mac.words = [mac.text]
    }
    for saves in [false, true] {
        for step in ["window", "address", "text", "picture"] {
            for toChat in [true, false] {
                let mac = FakeMac()
                mac.front = FakeMac.chrome
                open(mac, chat: !toChat)
                mac.recorder.savesChats = saves
                mac.recorder.start()
                mac.during[step] = { open(mac, chat: toChat) }
                await mac.recorder.capture()
                check(mac.during.isEmpty || !toChat && !saves, "the test did reach \(step)")
                for one in mac.saved {
                    check(
                        one.url?.contains("whatsapp") == true
                            ? saves && one.title.contains("Sam Lee") && one.text.contains("Sam Lee")
                            : !"\(one)".contains("Sam Lee"), "a chat under another name at \(step): \(one)")
                }
                if ["text", "picture"].contains(step) {
                    check(
                        mac.saved.isEmpty, "a page that changed while it was read is left out at \(step): \(mac.saved)")
                }
                open(mac, chat: false)
                await mac.recorder.capture()
                check(
                    mac.saved.contains { $0.title.contains("Kites") },
                    "and the next look is saved: \(mac.recorder.lastEvent)")
            }
        }
    }

    // An address that changes at every look, within one site.
    for saves in [false, true] {
        for address in [
            "https://www.google.com/maps/@13.7,100.%d,15z", "https://www.youtube.com/watch?v=abc&t=%d",
            "https://news.example/story/%d",
        ] {
            let mac = FakeMac()
            mac.front = FakeMac.chrome
            (mac.title, mac.pageTitle) = ("Kites - Google Chrome - Sam", "Kites")
            mac.recorder.savesChats = saves
            mac.recorder.start()
            var step = 0
            func move() {
                step += 1
                mac.url = address.replacingOccurrences(of: "%d", with: "\(step)")
            }
            for look in 1...5 {
                move()
                mac.text = "Look number \(look) at the harbour"
                for part in ["address", "text", "picture"] { mac.during[part] = move }
                await mac.recorder.capture()
            }
            check(mac.saved.count == 5, "every look is saved, though the address moves: \(address), \(mac.saved.count)")
        }
    }
    // From one chat to another on the same site, to another site, and to a page without an address.
    let chat = "https://www.instagram.com/direct/t/"
    for (from, to) in [
        (chat + "1/", chat + "2/"), (chat + "1/", "https://www.instagram.com/"),
        ("https://www.instagram.com/", chat + "2/"),
        ("https://a.example/", "https://b.example/"), ("https://a.example/", nil), ("file:///a", "file:///b"),
    ] as [(String, String?)] {
        let mac = FakeMac()
        mac.front = FakeMac.chrome
        (mac.title, mac.url) = ("Kites - Google Chrome - Sam", from)
        mac.recorder.start()
        mac.during["picture"] = { mac.url = to }
        await mac.recorder.capture()
        check(
            mac.saved.isEmpty && mac.recorder.due != nil,
            "left out, and looked at again soon: \(from) to \(to ?? "none")")
        mac.recorder.pause()
    }

    // The list of chats and the notes beside the open one are saved apart from it, and only with chats.
    for (address, saves, secret) in [
        (chat + "1/", true, false), (chat + "1/", true, true), (chat + "1/", false, false),
        ("https://a.example/", true, false),
    ] {
        let mac = FakeMac()
        mac.front = FakeMac.chrome
        (mac.title, mac.url, mac.aside) = (
            "Kites - Google Chrome - Sam", address, "seven kites today\nMina\nPassword: tulip-4821-river"
        )
        if !secret { mac.aside = "seven kites today\nMina" }
        mac.everything = mac.text + "\n" + mac.aside
        mac.recorder.savesChats = saves
        mac.recorder.start()
        await mac.recorder.capture()
        let saved = mac.saved
        let isChat = address.contains("direct")
        check(
            saved.count == (isChat && !saves ? 0 : 1)
                && saved.first?.aside == (isChat && saves && !secret ? "seven kites today\nMina" : nil)
                && !saved.contains { $0.text.contains("Mina") },
            "beside the chat: \(address), \(saves), \(secret): \(saved)")
    }

    let native = FakeMac()
    (native.front, native.aside) = (FakeMac.whatsapp, "Mina\nsee you")
    native.recorder.start()
    await native.recorder.capture()
    check(native.saved.count == 1 && native.saved[0].aside == nil, "only in a browser")

    // To a chat and back while the text is read: the text came with another address.
    let trip = FakeMac()
    trip.front = FakeMac.chrome
    open(trip, chat: false)
    trip.recorder.start()
    for tries in 1...4 {
        trip.during["window"] = { trip.during["window"] = { open(trip, chat: true) } }
        trip.during["text"] = { open(trip, chat: false) }
        await trip.recorder.capture()
        check(
            trip.during.isEmpty && trip.saved.isEmpty && trip.recorder.quickLooks == tries,
            "a chat between two looks at a page: \(trip.saved)")
    }
    await trip.recorder.capture()
    check(trip.saved.count == 1 && trip.recorder.quickLooks == 0, "then the page is saved")

    // Another page of the same site with a password, and a small chat on Instagram: the picture could show them.
    for (address, more) in [
        ("https://a.example/", "Password: tulip-4821-river"),
        ("https://www.instagram.com/", "React to message from lea.7"),
    ] {
        for saves in [true, false] {
            for comes in [true, false] {
                let mac = FakeMac()
                mac.front = FakeMac.chrome
                (mac.title, mac.url) = ("Kites - Google Chrome - Sam", address)
                mac.recorder.savesChats = saves
                mac.recorder.start()
                if comes { mac.during["picture"] = { mac.text += "\n" + more } }
                await mac.recorder.capture()
                check(mac.saved.count == 1 && !mac.saved[0].text.contains(more), "the text is saved: \(mac.saved)")
                check(
                    try mac.store.savedPictures().count == (comes ? 0 : 1),
                    "without the picture if \(more) came: \(comes)")
            }
        }
    }

    // The address changed while the picture was taken, as from one reel to the next: it could show either, so it is
    // left out.
    let next = FakeMac()
    next.front = FakeMac.chrome
    (next.title, next.url) = ("Kites - Google Chrome - Sam", "https://a.example/1")
    next.recorder.start()
    next.during["picture"] = { (next.url, next.text) = ("https://a.example/2", "Eight blue kites") }
    await next.recorder.capture()
    check(try next.saved.count == 1 && next.store.savedPictures().isEmpty, "no picture of the page before or after")

    // Another chat in WhatsApp, which has the same address: the text is saved without the picture.
    for isWeb in [true, false] {
        func open(_ mac: FakeMac, _ name: String) {
            mac.text =
                isWeb
                ? whatsAppWeb("Contact", name, ["Today", name + ":", "The quasar of \(name)", "13:05"]).text
                : "Messages in chat with \(name)\nmessage, The quasar of \(name), 13:05, Received from \(name)"
            mac.words = [mac.text]
        }
        // Another chat, and a new message in the same one
        for (name, keeps) in [("Tariq Aziz", false), ("Mina Park", true)] {
            let mac = FakeMac()
            mac.front = isWeb ? FakeMac.chrome : FakeMac.whatsapp
            (mac.title, mac.url) =
                isWeb ? ("WhatsApp - Google Chrome - Sam", "https://web.whatsapp.com/") : ("WhatsApp", nil)
            open(mac, "Mina Park")
            mac.recorder.start()
            mac.during["picture"] = {
                open(mac, name)
                if keeps { mac.text = mac.text.replacingOccurrences(of: "The quasar of", with: "One more from") }
            }
            await mac.recorder.capture()
            check(
                mac.saved.count == 1 && mac.saved[0].text.contains("Mina Park")
                    && !mac.saved[0].text.contains("Tariq Aziz"), "only the chat that was read: \(mac.saved)")
            check(
                try mac.store.savedPictures().count == (keeps ? 1 : 0),
                "only a picture of another chat is left out, web \(isWeb), \(name)")
        }
    }

    // It is not certain that the picture shows the same: a second reading that is incomplete, or WhatsApp in another
    // language whose text changed. A new picture is taken at the next look, though nothing changed since.
    for isWhatsApp in [true, false] {
        for changes in [true, false] {
            let mac = FakeMac()
            mac.front = isWhatsApp ? FakeMac.whatsapp : FakeMac.chrome
            if !isWhatsApp { (mac.title, mac.url) = ("Kites - Google Chrome - Sam", "https://a.example/") }
            let text = mac.text
            mac.recorder.start()
            if changes {
                mac.during["picture"] = {
                    if isWhatsApp { mac.text = "Nachrichten im Chat mit Tariq" } else { mac.incomplete = true }
                }
            }
            await mac.recorder.capture()
            check(
                try mac.saved.count == 1 && mac.store.savedPictures().count == (changes ? 0 : 1),
                "a doubtful picture is left out, WhatsApp \(isWhatsApp), \(changes)")
            (mac.text, mac.incomplete) = (text, false)
            await mac.recorder.capture()
            check(
                try mac.store.savedPictures().count == 1 && mac.saved.count == 1,
                "and taken again, for the same moment: WhatsApp \(isWhatsApp), \(changes)")
        }
    }
    // The second reading stops early every time. That is one moment, and only a few tries for its picture.
    let hard = FakeMac()
    hard.front = FakeMac.chrome
    (hard.title, hard.url) = ("Kites - Google Chrome - Sam", "https://a.example/")
    hard.recorder.start()
    for _ in 1...10 {
        hard.incomplete = false
        hard.during["picture"] = { hard.incomplete = true }
        await hard.recorder.capture()
    }
    check(
        try hard.saved.count == 1 && hard.store.savedPictures().isEmpty,
        "ten looks at a page that is hard to read: \(try hard.saved.count) moments")
    // The next look shows something else with the same words, has another title, or its moment was deleted: that one
    // gets no picture.
    for change in ["picture", "title", "deleted"] {
        let mac = FakeMac()
        mac.front = FakeMac.chrome
        (mac.title, mac.url) = ("Kites - Google Chrome - Sam", "https://a.example/")
        mac.recorder.start()
        mac.during["picture"] = { mac.incomplete = true }
        await mac.recorder.capture()
        mac.incomplete = false
        let first = try mac.store.search("")[0].id
        switch change {
        case "picture": mac.image = draw((1...12).map { "Another photo in the viewer, number \($0)" })
        case "title": mac.title = "Kites - Google Chrome - Lea"
        default:
            mac.during["picture"] = {
                var db: OpaquePointer?
                check(
                    sqlite3_open(mac.store.file.path, &db) == SQLITE_OK
                        && sqlite3_exec(db, "DELETE FROM captures", nil, nil, nil) == SQLITE_OK, "delete it")
                sqlite3_close(db)
            }
        }
        await mac.recorder.capture()
        let pictures = try mac.store.savedPictures()
        check(
            !pictures.contains(first) && pictures.count == (change == "picture" ? 1 : 0)
                && mac.saved.count == ["picture": 2, "title": 1, "deleted": 0][change]!
                && mac.recorder.lastEvent.hasPrefix("Saved") == (change == "picture"),
            "a later picture of something else, \(change): \(pictures), \(mac.saved.count), \(mac.recorder.lastEvent)")
    }
    // A picture that comes later is looked through for passwords too, and its words go to the same moment.
    for hasSecret in [true, false] {
        let mac = FakeMac()
        mac.front = FakeMac.chrome
        (mac.title, mac.url, mac.text) = ("Kites - Google Chrome - Sam", "https://a.example/", "Menu")
        mac.words = hasSecret ? ["Password: made-up-9Xk2!"] : ["Seven kites over the harbour today"]
        mac.recorder.start()
        mac.during["picture"] = { mac.incomplete = true }
        await mac.recorder.capture()
        mac.incomplete = false
        await mac.recorder.capture()
        let saved = try mac.saved
        check(
            try saved.count == 1 && mac.store.savedPictures().count == (hasSecret ? 0 : 1)
                && saved[0].text.contains("harbour") == !hasSecret
                && !saved[0].text.contains("made-up"), "a later picture, secret \(hasSecret): \(saved.map(\.text))")
    }

    // The name in Screen Time.
    for (app, step) in [(FakeMac.whatsapp, "chat"), (FakeMac.chrome, "address")] {
        let mac = FakeMac()
        let time = ScreenTime(recorder: mac.recorder, eyes: mac.eyes)
        mac.front = app
        open(mac, chat: true)
        mac.recorder.start()
        let now = readTime("2026-03-02T14:05")!
        await time.tick(now: now)
        mac.during[step] = { mac.recorder.savesChats = false }
        await time.tick(now: now + 5)
        time.save()
        check(mac.during.isEmpty, "the test did reach \(step)")
        check(
            try !"\(String(describing: time.today)) \(mac.store.visits(from: .distantPast, to: .distantFuture))"
                .contains("Sam Lee"), "turned off while the name was read: \(app.name)")
    }
    let mac = FakeMac()
    let time = ScreenTime(recorder: mac.recorder, eyes: mac.eyes)
    mac.front = FakeMac.chrome
    open(mac, chat: true)
    mac.recorder.savesChats = false
    mac.recorder.start()
    let now = readTime("2026-03-02T14:05")!
    await time.tick(now: now)
    mac.during["window"] = {
        open(mac, chat: false)
        mac.pageTitle = nil
    }
    await time.tick(now: now + 5)
    time.save()
    let kept = "\(String(describing: time.today)) \(try mac.store.visits(from: .distantPast, to: .distantFuture))"
    check(
        kept.contains("example.com") && !kept.contains("Sam Lee"),
        "the window's old title is not the name of the next page: \(kept)")
}

/// A browser's page without an address can be a chat, so AI Access without chats has nothing of it.
@MainActor
func testPagesWithoutAddressAreNotShared() throws {
    let store = newStore()
    let now = Date()
    let start = now - 600
    try store.save(
        Capture(
            date: start, app: "Chrome", bundleID: FakeMac.chrome.bundleID, title: "Sam Lee - Google Chrome", url: nil,
            text: "Sam Lee: the quasar is far", fromPicture: false), image: Data("picture".utf8))
    let looks = [("example.com", String?.none), ("example.org", "https://example.org/")].map { place, address in
        Visit(
            app: FakeMac.chrome.bundleID, place: place, placeName: place, kind: .page, title: "Quasar \(place)",
            address: address, start: start, end: start + 60, seconds: 60)
    }
    try store.save(ScreenDay(day: dayName(start)), visits: looks)
    func replies(_ chats: Bool) throws -> [String] {
        try [
            ("time_summary", [:]), ("search_history", ["query": "quasar"]), ("read_history", ["to": writeTime(now)]),
            ("activity_memory", ["about": ["quasar"]]),
        ].map { tool, more in
            try answer(
                tool: tool, arguments: (more as [String: Any]).merging(["from": writeTime(start - 60)]) { $1 },
                store: store, blocked: [], sharesChats: chats, sharesMail: chats, now: now)
        }
    }
    let shared = try replies(true)
    let kept = try replies(false)
    check(
        shared.prefix(3).allSatisfy { $0.contains("Sam Lee") } && shared[3].contains("Quasar example.com"),
        "shared with chats: \(shared)")
    check(
        !kept.contains { $0.contains("Sam Lee") || $0.contains("quasar is far") || $0.contains("Quasar example.com") },
        "nothing without: \(kept)")
    check(kept[3].contains("Quasar example.org"), "a page with an address is still shared: \(kept[3])")
    var problem = ""
    do {
        _ = try pictureAnswer(
            arguments: ["time": writeTime(start)], store: store, blocked: [], sharesPictures: true, sharesChats: false)
    } catch { problem = error.localizedDescription }
    check(problem.hasPrefix("There is no moment to show"), "nor its picture: \(problem)")
}

/// A pause with an end must never start what somebody, or a problem, stopped after it.
@MainActor
func testPauseWithEnd() async throws {
    let recorder = FakeMac().recorder
    recorder.start()
    recorder.pause(for: 0.1)
    check(!recorder.isRecording && recorder.pausedUntil != nil, "paused for a while")
    try await Task.sleep(for: .seconds(0.4))
    check(recorder.isRecording && recorder.pausedUntil == nil, "it goes on by itself")
    recorder.pause(for: 0.1)
    recorder.start()
    check(recorder.isRecording && recorder.pausedUntil == nil, "started by hand, there is no end to wait for")
    recorder.pause(because: "The disk is full.")
    try await Task.sleep(for: .seconds(0.4))
    check(!recorder.isRecording && recorder.problem == "The disk is full.", "the old pause does not start it again")
    recorder.pause(for: 0.1)
    check(
        recorder.pausedUntil == nil && recorder.problem == "The disk is full.",
        "what is off can't be paused for a while")

    // The app is closed and opened again. What you chose is in the settings, inside the saved data.
    let old = UserDefaults(suiteName: "recorder-test-again-\(getpid())")!
    func opened(_ store: Store?) throws -> Recorder {
        let next = Recorder(eyes: FakeMac().eyes, store: store, blocked: [], storageLimit: .max)
        if let store {
            let settings = try store.settings(old: old).settings
            (next.needsCheck, next.recordFrom) = (settings.needsCheck == true, settings.recordFrom)
            next.onChoice = { [unowned next] in
                try! store.save(
                    AppSettings(
                        blocked: ["test.bank"], limitGB: 1, needsCheck: next.needsCheck ? true : nil,
                        recordFrom: next.recordFrom))
            }
        }
        next.goOn()
        return next
    }
    let store = newStore("again")
    let first = try opened(store)
    check(!first.isRecording, "never started: it stays paused")
    first.start()
    let second = try opened(store)
    check(second.isRecording, "it was recording, so it goes on")
    second.pause()
    check(try opened(store).isRecording, "quitting is not your choice")
    second.start()
    second.pause(because: "The disk is full.")
    check(try opened(store).isRecording, "and a problem is not either")
    second.stayPaused()
    check(try !opened(store).isRecording, "paused by hand: it stays paused")
    second.start()
    second.pause(for: 0.3)
    let next = try opened(store)
    check(!next.isRecording && next.pausedUntil == second.recordFrom, "a pause keeps its end")
    try await Task.sleep(for: .seconds(0.6))
    check(next.isRecording, "and then it goes on")
    next.pause(for: 0.3)
    next.stayPaused()
    let lasting = try opened(store)
    try await Task.sleep(for: .seconds(0.6))
    check(
        !next.isRecording && !lasting.isRecording && lasting.pausedUntil == nil,
        "Stay Paused makes it last, also after it is opened again")

    next.start()
    check(try !opened(newStore("again-empty")).isRecording, "new and empty data does not know the old choice")
    var file: OpaquePointer?
    sqlite3_open(store.file.path, &file)
    sqlite3_exec(file, "UPDATE settings SET data = x'00'", nil, nil, nil)
    sqlite3_close(file)
    let damaged = try opened(store)
    check(!damaged.isRecording && damaged.needsCheck, "damaged settings: not before you checked them")
    damaged.needsCheck = false
    damaged.stayPaused()
    damaged.onChoice()
    let confirmed = try opened(store)
    check(!confirmed.isRecording && !confirmed.needsCheck, "and after that it still waits for you")
    check(try !opened(nil).isRecording, "the saved data is not open")
}

@MainActor
func testOrganiser() async throws {
    let mac = FakeMac()
    let organiser = Organiser(recorder: mac.recorder)
    for number in 0..<120 {
        try mac.store.save(whatsApp("Sam Lee", ["message, note \(number), 14:05, Received from Sam Lee"]), image: nil)
    }
    await organiser.run()
    check(organiser.memory.waiting == 0 && organiser.memory.people.map(\.name) == ["Sam Lee"], "the worker does it all")
    check(try mac.store.messages(accounts: [1]).count == 120, "every message is there")

    // The time of the last message follows what is saved, also when messages go away.
    let other = FakeMac()
    let again = Organiser(recorder: other.recorder)
    try other.store.save(whatsApp("Sam Lee", ["message, one, 14:05, Received from Sam Lee"]), image: nil)
    await again.run()
    let last = again.memory.people[0].lastMessage
    check(
        try last != nil && last == other.store.everyMessage().map(\.message.date).max(),
        "when the last message was sent")
    _ = try other.store.hiddenItems(blocked: ["net.whatsapp.WhatsApp"], delete: true)
    try other.store.save(whatsApp("Ana", ["message, hello, 14:05, Received from Ana"]), image: nil)
    await again.run()
    check(
        again.memory.people.map(\.name) == ["Ana"] && again.memory.people[0].lastMessage != nil,
        "also for the first one after deleting: \(again.memory.people.map(\.name))")

    // "Coming up" is read again for each new message, also when its date is before the last one, as after a wrong
    // clock.
    let moved = FakeMac()
    let upcoming = Organiser(recorder: moved.recorder)
    for (minute, capture, isNew) in [
        (7200.0, whatsApp("Sam Lee", ["message, one, 14:05, Received from Sam Lee"]), true),
        (
            0,
            whatsApp(
                "Sam Lee", ["message, one, 14:05, Received from Sam Lee", "message, two, 14:06, Received from Sam Lee"]),
            true
        ),
        (1, example("A list of lanterns"), false),
    ] {
        var capture = capture
        capture.date += minute * 60
        try moved.store.save(capture, image: nil)
        let before = upcoming.peopleChanges
        await upcoming.run()
        check((upcoming.peopleChanges > before) == isNew, "read again: \(capture.text)")
    }

    // An open chat is looked at again without a click, and is in People right after it is saved.
    let time = ScreenTime(recorder: mac.recorder, eyes: mac.eyes)
    mac.recorder.onSave = { Task { await organiser.run() } }
    mac.recorder.start()
    var pictures = 0
    func look(_ app: FrontApp, _ text: String, url: String? = nil, isNew: Bool = false) async throws -> Int {
        (mac.front, mac.title, mac.text, mac.url) = (
            app, app == FakeMac.chrome ? "Chat - Google Chrome" : "", text, url
        )
        mac.during["picture"] = { pictures += 1 }
        let before = try mac.store.search("", limit: 1_000).count
        await time.tick(now: Date() - 5)
        await time.tick()
        // A busy Mac needs longer. Not without news: the regular look comes after a second
        for _ in 0..<(isNew ? 30 : 2) {
            try await Task.sleep(for: .milliseconds(100))
            if try mac.store.search("", limit: 1_000).count > before, try mac.store.people().waiting == 0 { break }
        }
        try await Task.sleep(for: .milliseconds(100))
        return try mac.store.search("", limit: 1_000).count - before
    }
    let chat = whatsApp("Sam Lee", ["message, brand new, 14:05, Received from Sam Lee"]).text
    check(try await look(FakeMac.whatsapp, chat, isNew: true) == 1 && pictures == 1, "a new message is saved at once")
    check(
        try mac.store.messages(accounts: [1]).contains { $0.text == "brand new" } && organiser.memory.waiting == 0,
        "and organised at once")
    check(
        try await look(FakeMac.whatsapp, chat + "\nCompose message\nhello, I am sti") == 0 && pictures == 1,
        "nothing new: not even a picture is taken")
    let news = "https://news.example.com/"
    _ = try await look(FakeMac.chrome, "Lanterns get dearer", url: news + "1")
    try await Task.sleep(for: .seconds(2))
    let count = try mac.store.search("", limit: 1_000).count
    _ = try await look(FakeMac.chrome, "Bridges get longer", url: news + "2")
    try await Task.sleep(for: .seconds(2))
    check(try mac.store.search("", limit: 1_000).count == count + 1, "another page is saved without a click")
    check(try await look(FakeMac.notes, "Another list") == 0, "but not at once, so that it can finish loading")
    // Between those looks, a list that gets longer is noticed.
    (mac.front, mac.title, mac.text, mac.url) = (FakeMac.whatsapp, "", chat, nil)
    let list = AXUIElementCreateApplication(1)
    mac.lists = [ListEnd(list: list, count: 5, last: nil)]
    await mac.recorder.capture()
    let known = try mac.store.search("", limit: 1_000).count
    mac.text = chat + "\nmessage, second one, 14:06, Received from Sam Lee"
    await mac.recorder.peek()
    check(try mac.store.search("", limit: 1_000).count == known, "the same list is not read again")
    mac.lists[0].count = 6
    mac.away = true
    await mac.recorder.peek()
    check(try mac.store.search("", limit: 1_000).count == known, "nor when nobody is there")
    mac.away = false
    try await Task.sleep(for: .milliseconds(50))
    await mac.recorder.peek()
    check(try mac.store.search("", limit: 1_000).count == known + 1, "a longer one is read at once")
    let page = whatsAppWeb("Contact", "Lysa", ["You:", "hi Lysa", "13:05 Sent"])
    check(
        try await look(FakeMac.chrome, page.text, url: page.url, isNew: true) == 1
            && organiser.memory.people.contains { $0.name == "Lysa" }, "a chat in the browser too")
    mac.recorder.setBlocked([FakeMac.whatsapp.bundleID])
    check(try await look(FakeMac.whatsapp, chat + "\nmore") == 0, "but never a blocked app")
    mac.recorder.pause()

    mac.store.close()
    await organiser.run()
    check(organiser.problem != nil, "a problem is shown")
    organiser.forget()
    check(organiser.memory.accounts.isEmpty, "deleting all data forgets the people")
}
