// Words in pictures, and passwords in them. Pictures and windows are made up here.

import AppKit
import CryptoKit
import Synchronization

/// A page of a chat site in a browser: other tabs and the address on top, a note in the column at the side, and the
/// open chat.
func drawChatPage(note: [String], open: String = "Lunch at noon?", tab: String = "Inbox of Ivo Berg") -> CGImage {
    let image = NSImage(size: NSSize(width: 1400, height: 900), flipped: true) { area in
        NSColor.white.setFill()
        area.fill()
        func write(_ text: String, _ x: Double, _ y: Double, _ size: Double) {
            text.draw(
                at: NSPoint(x: x, y: y),
                withAttributes: [.font: NSFont.systemFont(ofSize: size), .foregroundColor: NSColor.black])
        }
        write(tab, 60, 12, 18)
        write("Messages", 420, 12, 18)
        write("instagram.com/direct/t/1", 160, 60, 18)
        for (row, line) in note.enumerated() { write(line, 40, 170 + Double(row) * 34, 20) }
        write("Olli Tan", 40, 420, 20)
        write(open, 640, 420, 24)
        return true
    }
    return image.cgImage(forProposedRect: nil, context: nil, hints: nil)!
}

/// "sunflower" in the picture of a chat window, and only the chat around it says that it is a password.
func testWindowPasswords() async throws {
    let now = readTime("2026-03-02T20:00")!
    let chrome = "com.google.Chrome"
    let ask = "message, what's the wifi password?, 13:00, Received from Bo Tan"
    let hello = "message, we fly the red kite, 13:05, Received from Bo Tan"
    func inbox(_ minute: Double, _ text: String = "Chats\nArchived", app: String = "net.whatsapp.WhatsApp") -> Capture {
        Capture(
            date: readTime("2026-03-02T14:00")! + minute * 60, app: "WhatsApp", bundleID: app, title: "WhatsApp",
            url: nil, text: text, fromPicture: false)
    }

    /// What Claude and Qwen can find of a picture with these words, which belongs to the last of these looks unless
    /// `at` says which.
    func found(_ looks: [Capture], at place: Int? = nil, words: String = "Blue Cafe\nsunflower", beside: String? = nil)
        async throws -> [String]
    {
        let store = newStore()
        var picture = PictureWords(result: .read, beside: beside, words: words)
        picture.rules = pictureRulesVersion
        for (index, look) in looks.enumerated() {
            let id = try store.save(look, image: Data([1]))!
            if index == place ?? looks.count - 1 { check(try store.save(picture, of: id), "saved") }
        }
        while try store.organise() {}
        var all: [String] = []
        for sending in [ClaudeChoice(sendsChats: true, sendsLists: true), nil] {
            var library = try Library(store: store, memory: try store.people(), blocked: [], sending: sending, now: now)
            try await library.use(
                PictureReader(
                    store: store, sending: sending, rules: { PictureRules(blocked: [], savesChats: true) },
                    read: { _ in [] }))
            let looked = await library.lookInPictures(["words": "sunflower", "place": "whatsapp"])
            let again = await library.readCloser(["[p0]"], about: "sunflower") ?? ""
            all.append(
                ["sunflower", "cafe"].map { lookUp("search", ["words": $0], in: library) }.joined() + looked + again
                    + library.things.filter { $0.picture != nil }.flatMap { $0.page!.moments.map(\.capture.text) }
                    .joined())
        }
        return all
    }

    func holds(_ name: String, _ got: [String]) {
        check(
            got.allSatisfy { !$0.contains("sunflower") && !$0.contains("Blue Cafe") },
            "\(name): none of its words: \(got)")
    }

    func keeps(_ name: String, _ got: [String]) {
        check(got.allSatisfy { $0.contains("sunflower") && $0.contains("Blue Cafe") }, "\(name): \(got)")
    }
    let window = whatsApp("Bo Tan", [hello], minute: 60)
    holds("asked in an earlier window", try await found([whatsApp("Bo Tan", [ask]), window]))
    holds(
        "in a later one",
        try await found(
            [
                window,
                whatsApp("Bo Tan", ["Your message, whats the wifi password, 13:07, Sent to Bo Tan, Read"], minute: 120),
            ], at: 0))
    holds(
        "in Thai", try await found([whatsApp("Bo Tan", ["message, รหัสไวไฟอะไร, 13:00, Received from Bo Tan"]), window]))
    holds(
        "in Thai, later",
        try await found(
            [window, whatsApp("Bo Tan", ["Your message, ขอรหัสไวไฟหน่อย, 13:07, Sent to Bo Tan, Read"], minute: 120)],
            at: 0))
    // The chat of the window is not known: what was in the same app in the half hour before and after.
    holds("not known, asked before", try await found([whatsApp("Bo Tan", [ask], minute: 40), inbox(60)]))
    holds("not known, asked after", try await found([inbox(60), whatsApp("Bo Tan", [ask], minute: 80)], at: 0))
    holds(
        "an app whose messages are not filed",
        try await found([inbox(50, "Ana\nwhat's the wifi password?"), inbox(60)]))
    // The same password in the text of the window and in its picture: both checks look at the windows as they were
    // saved.
    let telegram = "org.telegram.desktop"
    let twice = try await found([
        inbox(50, "Ana\nwhat's the wifi password?", app: telegram),
        inbox(52, "Ana\nsunflower\nthe kite fair", app: telegram),
    ])
    check(
        !twice[0].contains("sunflower") && !twice[0].contains("Blue Cafe") && twice[1].contains("sunflower")
            && !twice[1].contains("Blue Cafe"),
        "hidden from Claude in both, and on this Mac only the picture is left out: \(twice)")
    keeps("not known, and asked long before", try await found([whatsApp("Bo Tan", [ask]), inbox(60)]))
    holds(
        "the list beside it shows another chat",
        try await found(
            [
                {
                    var one = whatsApp(
                        "Mia Fox", ["message, what's the wifi password?, 13:50, Received from Mia Fox"], minute: 50)
                    one.aside = nil
                    return one
                }(), window,
            ], words: "kite", beside: "Blue Cafe\nsunflower"))
    // The chat is known, but it still loads: only its name, or messages that are not saved.
    let asked = whatsApp("Bo Tan", [ask], minute: 50)
    let empty = whatsApp("Bo Tan", [], minute: 60)
    holds("only the name of the chat", try await found([asked, empty]))
    holds("only the name, and asked after it", try await found([empty, whatsApp("Bo Tan", [ask], minute: 70)], at: 0))
    keeps("only the name, and nothing asked", try await found([whatsApp("Bo Tan", [hello], minute: 50), empty]))
    func isHeld(_ window: Capture, asked minute: Double) throws -> Bool {
        let store = newStore()
        try store.save(whatsApp("Bo Tan", [ask], minute: minute), image: nil)
        while try store.organise() {}
        var window = window
        window.pictureWords = "sunflower"
        return PasswordQuestions(
            try store.everyMessage().map { Asked(account: $0.account, message: $0.message, name: "Bo Tan") }, [window],
            since: .distantPast
        ).mayBeAnswered(in: window, try store.people().people.flatMap(\.accounts))
    }
    let unsaved = whatsApp("Bo Tan", ["message, the kite is torn, 14:55, Received from Bo Tan"], minute: 60)
    check(try isHeld(unsaved, asked: 50) && !isHeld(unsaved, asked: 0), "messages there, but none saved")
    // Ask looks only so far back. A window with the question counts also if it is no page there, and what is older than
    // that can't be checked.
    func reading(
        _ looks: [Capture], picture: Int, most: Int = 3000, mostRead: Int = 10_000, filed: Int = 0,
        within limit: Duration = .seconds(60)
    ) async throws -> Bool {
        // Only the first `filed` are organised, so the messages of the others are only in the windows
        let store = newStore()
        var words = PictureWords(result: .read, words: "Blue Cafe\nsunflower")
        words.rules = pictureRulesVersion
        for (index, look) in looks.enumerated() {
            let id = try store.save(look, image: Data([1]))!
            while try index == filed - 1 && store.organise() {}
            if index == picture { check(try store.save(words, of: id), "saved") }
        }
        let sending = ClaudeChoice(sendsChats: true, sendsLists: true)
        var library = try Library(
            store: store, memory: try store.people(), blocked: [], sending: sending, most: most, mostRead: mostRead,
            now: now)
        try await library.use(
            PictureReader(
                store: store, sending: sending, rules: { PictureRules(blocked: [], savesChats: true) },
                read: { _ in [] }), checking: limit)
        let said = lookUp("search", ["words": "sunflower"], in: library)
        if limit == .zero {
            check(library.unchecked == 1 && said.contains("not everything was looked through"), "it says so: \(said)")
        } else {
            check(library.unchecked == 0, "all were checked")
        }
        return said.contains("sunflower")
    }

    func page(_ number: Int, _ minute: Double) -> Capture {
        var one = inbox(minute, "Kites \(number)")
        (one.app, one.bundleID, one.title, one.url) = (
            "Google Chrome", chrome, "Kites \(number) - Google Chrome", "https://kites.example/\(number)"
        )
        return one
    }
    let question = whatsApp("Bo Tan", [ask], minute: 50)
    let plain = whatsApp("Bo Tan", [hello], minute: 50)
    let newer = [page(1, 100), page(2, 110)]
    check(try await !reading([question, inbox(60)] + newer, picture: 1), "asked in a window that is no page")
    check(try await reading([plain, inbox(60)] + newer, picture: 1), "and nothing asked there")
    check(try await !reading([question, inbox(60)] + newer, picture: 1, most: 2), "it stopped before the question")
    check(try await !reading([question, inbox(60)] + newer, picture: 1, mostRead: 3), "it stopped before the question")
    check(
        try await !reading([plain, inbox(60)] + newer, picture: 1, most: 2),
        "a picture from before what was read can't be checked")
    check(
        try await !reading([plain, inbox(60)] + newer, picture: 1, mostRead: 2),
        "a picture from before what was read can't be checked")
    check(
        try await reading(
            (0..<30).map { page(10 + $0, Double($0) - 20) } + [plain, inbox(60)] + newer, picture: 31, mostRead: 24),
        "all of its half hour was read")
    // The last one that was read was saved while the clock was wrong. That does not mean that it looked so far back.
    check(try await !reading([question, inbox(60), page(3, -500_000)] + newer, picture: 1, most: 3), "a wrong clock")
    // A known chat, with a question that is too new to be filed: in the same window, in another one of it, and in
    // another chat.
    let filedHello = whatsApp("Bo Tan", [hello], minute: 40)
    let after = whatsApp("Bo Tan", [hello], minute: 60)
    check(
        try await !reading(
            [
                filedHello,
                whatsApp(
                    "Bo Tan", [hello, "message, whats the wifi password, 14:58, Received from Bo Tan"], minute: 60),
            ], picture: 1, filed: 1), "asked in the same window, not filed")
    check(
        try await !reading(
            [
                filedHello, after,
                whatsApp(
                    "Bo Tan", [hello, "message, whats the wifi password, 15:02, Received from Bo Tan"], minute: 65),
            ], picture: 1, filed: 1), "and in the next window")
    check(
        try await reading(
            [
                filedHello, after,
                whatsApp("Mia Fox", ["message, whats the wifi password, 15:02, Received from Mia Fox"], minute: 65),
            ], picture: 1, filed: 1), "asked in another chat")
    check(
        try await reading(
            [
                filedHello, after,
                whatsApp(
                    "Bo Tan", [hello, "message, whats the wifi password, 16:02, Received from Bo Tan"], minute: 125),
            ], picture: 1, filed: 1), "asked an hour later")
    // No time to check: no words of a chat go out, and it says that not everything was looked through.
    check(try await !reading([filedHello, after], picture: 1, filed: 1, within: .zero), "no time")
    check(try await reading([filedHello, after], picture: 1, filed: 1), "and with time")
    let order = [("green lamp", 1.0), ("red kite", 2), ("green kite", 3), ("nothing", 4)].enumerated().map {
        index, one -> Found in
        var look = inbox(one.1)
        look.pictureWords = one.0
        return Found(id: Int64(index), capture: look)
    }
    check(
        Library.bestFirst(order, about: "where is the green kite").map(\.id) == [2, 1, 0, 3]
            && Library.bestFirst(order, about: "").map(\.id) == [3, 2, 1, 0], "the best are checked first")
    // Judging only the last line changes no answer.
    let said = [
        "what's the wifi password?", "send me the code", "the password is", "รหัสไวไฟอะไร", "when is dinner?", "one sec",
        "we fly the red kite", "ok", "blue boat", "4821", "tulip77", "at 6", "my email password changed",
    ]
    let answers =
        said + [
            "sunflower", "try greenboat maybe", "482913", "Blue Cafe", "kestrel 41", "noon", "it is walrus-parade", "",
        ]
    var number = 7
    var other = 0
    var hiding = 0
    func next(_ count: Int) -> Int {
        number = (number &* 1_103_515_245 &+ 12_345) & 0x7fff_ffff
        return (number >> 8) % count
    }
    for _ in 0..<1_500 {
        let sides = (0..<next(4)).map { _ in
            (0..<next(32)).map { _ in
                (text: said[next(said.count)], apart: [0, 30, 600, 5_000, 90_000][next(5)] as Double)
            }.sorted { $0.apart > $1.apart }
        }
        let line = answers[next(answers.count)]
        let old = (sides.filter { $0.contains { asksForPassword($0.text) } } + [[]]).contains { side in
            hideAnnounced(
                side.map { ($0.text, Date(timeIntervalSince1970: -$0.apart), true) } + [
                    (line, Date(timeIntervalSince1970: 0), true)
                ]
            ).last == hiddenMark
        }
        if isAnnounced([line], around: sides) != old { other += 1 }
        if old { hiding += 1 }
    }
    check(
        (said + answers + ["wifi\nkey?", "Netflix login?", "need the PSWD", "whats the gate combo"]).allSatisfy {
            !asksForPassword($0) || mayAskForPassword($0)
        }, "no question is skipped")
    check(other == 0 && hiding > 100 && hiding < 1_400, "\(other) are judged in another way, \(hiding) are hidden")
    // The whole check, compared with a slow one that goes through all of a chat for each picture.
    let filing = newStore()
    let whats = "net.whatsapp.WhatsApp"
    let day = readTime("2026-03-02T00:00")!
    try filing.save(whatsApp("Bo Tan", [hello]), image: nil)
    while try filing.organise() {}
    let accounts = try filing.people().people.flatMap(\.accounts)
    let bo = accounts.first { $0.name == "Bo Tan" }!
    func slow(_ messages: [Asked], _ windows: [Capture], _ capture: Capture) -> Bool {
        let chat = conversation(in: capture)
        let filed = messages.map(\.message).enumerated().filter {
            messages[$0.offset].account == bo.id && chat?.key == bo.key
        }.map(\.element)
        let shown = Set(filed.filter { one in chat!.messages.contains(where: one.isSame) }.map(\.id))
        var sides: [[(text: String, apart: Double)]] = []
        for order in [filed.sorted { ($0.date, $0.id) < ($1.date, $1.id) }, filed.sorted { $0.id < $1.id }]
        where !shown.isEmpty {
            for ask in order.indices where asksForPassword(order[ask].text) {
                func side(_ some: [ChatMessage], _ at: Int) -> [(text: String, apart: Double)] {
                    some.map {
                        (
                            $0.text,
                            min(
                                abs($0.date.timeIntervalSince(order[at].date)),
                                abs($0.seen.timeIntervalSince(order[at].seen)))
                        )
                    }
                }
                if let at = (ask...min(order.count - 1, ask + 30)).first(where: { shown.contains(order[$0].id) }) {
                    sides.append(side(Array(order[ask..<max(at, ask + 1)]), at))
                }
                if let at = (max(0, ask - 30)...ask).last(where: { shown.contains(order[$0].id) }) {
                    sides.append(side(order[min(at + 1, ask)...ask].reversed(), at))
                }
            }
        }
        if let chat, !shown.isEmpty {
            let open =
                [chat]
                + windows.filter { abs($0.date.timeIntervalSince(capture.date)) <= 1800 }.compactMap {
                    conversation(in: $0, all: true)
                }
            sides += open.flatMap(\.messages).filter { one in
                asksForPassword(one.text) && !filed.contains { $0.isSame(one) }
            }.map { [($0.text, 0)] }
        }
        if shown.isEmpty || capture.pictureBeside != nil {
            let near =
                (messages.flatMap { one in [one.message.date, one.message.seen].map { ($0, [one.message.text]) } }
                + windows.map {
                    (
                        $0.date,
                        $0.text.components(separatedBy: "\n")
                            + (conversation(in: $0, all: true)?.messages.map(\.text) ?? [])
                    )
                }).filter { abs($0.0.timeIntervalSince(capture.date)) <= 1800 }
            if shown.isEmpty, near.isEmpty { return true }
            sides += near.flatMap(\.1).filter(asksForPassword).map { [($0, 0)] }
        }
        return !sides.isEmpty
            && [capture.pictureBeside, capture.pictureWords].compactMap { $0 }.flatMap {
                $0.components(separatedBy: "\n")
            }.contains { line in
                (sides + [[]]).contains { side in
                    hideAnnounced(
                        side.map { ($0.text, Date(timeIntervalSince1970: -$0.apart), true) } + [
                            (line, Date(timeIntervalSince1970: 0), true)
                        ]
                    ).last == hiddenMark
                }
            }
    }

    var wrong = 0
    var results = [0, 0]
    for (count, pictures) in Array(repeating: (12, 6), count: 60) + Array(repeating: (80, 10), count: 20) + [
        (2_000, 40)
    ] {
        // Equal times and texts, some without a time, some numbered in another order, and some of somebody else.
        let messages = (0..<count).map { index -> Asked in
            let date = day + Double(count == 2_000 ? index * 2 / 3 : index * 2 + 700 + next(2)) * 60
            let asks = count == 12 ? next(4) == 0 : next(40) == 0
            return Asked(
                account: next(12) == 0 ? 999 : bo.id,
                message: ChatMessage(
                    id: Int64((next(9) == 0 ? 10_000 : 1) + index),
                    text: asks ? said[next(4)] : answers[4 + next(answers.count - 5)], isMine: next(2) == 0, time: "",
                    sent: next(8) == 0 ? nil : date, seen: next(5) == 0 ? day + 85_000 : date + 20, app: whats),
                name: "Bo Tan")
        }
        let windows = (0..<pictures).map { number -> Capture in
            let start = next(count)
            let some = messages[start..<min(count, start + next(7))].map(\.message)
            var one = whatsApp(
                "Bo Tan",
                some.map {
                    "\($0.isMine ? "Your message" : "message"), \($0.text), \(writeTime($0.date).dropFirst(11).prefix(5)), \($0.isMine ? "Sent to Bo Tan, Read" : "Received from Bo Tan")"
                }, minute: count == 2_000 ? 590 : Double(next(200)))
            (one.pictureWords, one.pictureBeside) = (
                ["Green hill", answers[4 + next(answers.count - 5)]].joined(separator: "\n"),
                number % 5 == 0 ? answers[4 + next(answers.count - 5)] : nil
            )
            return one
        }
        let quick = PasswordQuestions(messages, windows, since: .distantPast)
        for one in windows {
            let old = slow(messages, windows, one)
            if quick.mayBeAnswered(in: one, accounts) != old { wrong += 1 }
            results[old ? 1 : 0] += 1
        }
    }
    check(
        wrong == 0 && results.min()! > 60,
        "\(wrong) of \(results.reduce(0, +)) pictures are judged in another way. Held back: \(results[1])")
    // Looking for the questions once for each window changes no answer, also at the edge of the half hour.
    let menu = ["Chats", "Archived", "what's the wifi password?", "รหัสไวไฟอะไร", "the kite is red", "sunflower"]
    let looks = (0..<60).map {
        inbox(
            [0, 14.9, 29.99, 30, 30.01, 59, 60, 61, 240][$0 % 9] + Double($0 / 9) * 97,
            menu[$0 % 6] + "\n" + menu[$0 % 5], app: $0 % 4 == 0 ? "test.other" : "net.whatsapp.WhatsApp")
    }

    var unlike = 0
    var held = 0
    var free = 0
    let from = looks[0].date + 3 * 3600
    for since in [Date.distantPast, from] {
        let once = PasswordQuestions([], looks, since: since)
        for minute in stride(from: 0.0, through: 700, by: 7.5) {
            var picture = inbox(minute)
            picture.pictureWords = "Blue Cafe\nsunflower"
            let around = looks.filter {
                $0.bundleID == picture.bundleID && abs($0.date.timeIntervalSince(picture.date)) <= 1800
            }
            let asks = around.flatMap { $0.text.components(separatedBy: "\n") }.filter(asksForPassword)
            let old =
                around.isEmpty || picture.date.addingTimeInterval(-1800) < since
                || !asks.isEmpty && isAnnounced(["Blue Cafe", "sunflower"], around: asks.map { [($0, 0)] })
            if once.mayBeAnswered(in: picture, []) != old { unlike += 1 }
            if old { held += 1 } else { free += 1 }
        }
    }
    check(
        unlike == 0 && held > 0 && free > 0, "\(unlike) of \(held + free) are judged in another way, \(held) held back")
    // Looking at the time first changes no answer.
    let texts = [
        "photo", "HD photo", "Open picture", "Photo, at the lake", "ok", "ok ", "video", "Open video",
        "https://a.example/x", "https://a.example/y", "sticker", "",
    ]
    let times: [Date?] = [nil] + [0, 59.9, 60, 61, -59.9, -60, 86_400, .nan].map { now + $0 }
    var different = 0
    var same = 0
    for a in texts {
        for b in texts {
            for one in times {
                for other in times {
                    for isMine in [true, false] {
                        let mine = ChatMessage(text: a, isMine: isMine, time: "", sent: one, seen: now, app: "a")
                        let theirs = Conversation.Message(text: b, sender: nil, isMine: true, time: "", sent: other)
                        let gap = one.flatMap { one in other.map { abs(one.timeIntervalSince($0)) } }
                        let (x, y) = (inWords(a), inWords(b))
                        let old =
                            isMine
                            && (a == b
                                ? gap.map { $0 < 60 } ?? true
                                : x.isShare && y.isShare && gap.map { $0 < 60 } == true
                                    && x.text.components(separatedBy: ":")[0] == y.text.components(separatedBy: ":")[0])
                        if mine.isSame(theirs) != old { different += 1 }
                        if old, a != b { same += 1 }
                    }
                }
            }
        }
    }
    check(
        different == 0 && same > 0,
        "\(different) pairs are judged in another way, and \(same) with other words are the same")
    // Harmless: nothing is asked, something else is asked, or another chat asked long ago.
    keeps(
        "a harmless chat",
        try await found([
            whatsApp("Bo Tan", ["message, which flower do you like?, 13:00, Received from Bo Tan"]), window,
        ]))
    keeps(
        "another chat asked",
        try await found([
            whatsApp("Mia Fox", ["message, what's the wifi password?, 13:00, Received from Mia Fox"]), window,
        ]))
    keeps(
        "a page is no chat",
        try await found([
            whatsApp("Bo Tan", [ask]),
            {
                var one = window
                (one.bundleID, one.url, one.title, one.text) = (
                    chrome, "https://whatsapp.example/", "Flowers - Google Chrome", "Flowers"
                )
                return one
            }(),
        ]))
    let nothing = PasswordQuestions([], [], since: .distantPast)
    var alone = inbox(60)
    alone.pictureWords = "sunflower"
    check(
        nothing.mayBeAnswered(in: alone, [])
            && PasswordQuestions([], [alone], since: alone.date).mayBeAnswered(in: alone, [])
            && !PasswordQuestions([], [alone], since: .distantPast).mayBeAnswered(in: alone, []),
        "nothing to check it with, so it stays here")
}

func testPictureWords() async throws {
    let key = SymmetricKey(size: .bits256)
    let store = newStore("picture words", key: key)
    let now = readTime("2026-12-26T18:00")!
    let chrome = "com.google.Chrome"
    let direct = "https://www.instagram.com/direct/t/"

    /// Pictures whose words the made-up reader knows by the number that is drawn in them as black and white bars, so
    /// that this needs no Vision.
    let known = Mutex<[Int: [PictureLine]]>([:])
    let read = Mutex<[Int]>([])
    func picture(_ number: Int, _ lines: [String]) -> Data {
        let context = CGContext(
            data: nil, width: 1600, height: 800, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        context.setFillColor(gray: 1, alpha: 1)
        for bit in 0..<8 where number >> bit & 1 == 1 {
            context.fill(CGRect(x: bit * 200, y: 0, width: 200, height: 800))
        }
        known.withLock {
            $0[number] = lines.enumerated().map {
                PictureLine(text: $1, box: CGRect(x: 0.1, y: 0.7 - Double($0) * 0.05, width: 0.3, height: 0.03))
            }
        }
        return compress(context.makeImage()!)!
    }

    @discardableResult func save(
        _ day: String, _ title: String, _ url: String?, _ image: Data?, app: String = chrome,
        text: String = "Lunch at noon?"
    ) throws -> Int64 {
        let name = app == chrome ? "Google Chrome" : "Bank"
        try store.save(
            Capture(
                date: readTime(day)!, app: name, bundleID: app,
                title: app == chrome && !title.hasSuffix(")") ? title + " - Google Chrome" : title, url: url,
                text: text, fromPicture: false), image: image)
        return try store.search("", limit: 1)[0].id
    }
    let rules = Mutex<PictureRules?>(PictureRules(blocked: ["test.bank"], savesChats: true))
    let during = Mutex<(@Sendable () -> Void)?>(nil)
    let slow = Mutex(0.0)
    func reader(_ sending: ClaudeChoice? = nil, isTired: Bool = false) -> PictureReader {
        PictureReader(store: store, sending: sending, rules: { rules.withLock { $0 } }, isTired: { isTired }) { image in
            let dots = tinyCopy(image)
            let number = (0..<8).reduce(0) { $0 | (dots[32 * 64 + $1 * 8 + 4] > 128 ? 1 << $1 : 0) }
            read.withLock { $0.append(number) }
            Thread.sleep(forTimeInterval: slow.withLock { $0 })
            during.withLock { $0 }?()
            guard let lines = known.withLock({ $0[number] }) else { throw StoreError("made up") }
            return lines
        }
    }

    func library(_ sending: ClaudeChoice? = nil, isTired: Bool = false) async throws -> Library {
        var library = try Library(
            store: store, memory: try store.people(), blocked: rules.withLock { $0?.blocked ?? [] }, sending: sending,
            now: now)
        try await library.use(reader(sending, isTired: isTired))
        return library
    }

    func reads() -> [Int] {
        read.withLock {
            let all = $0
            $0 = []
            return all
        }
    }

    // The note is only in the picture, on one of many pages.
    let noted = try save(
        "2026-12-22T10:00", "Messages", direct + "1/",
        picture(1, ["climbing on friday anyone?", "mina.park", "Olli Tan"]))
    try save("2026-12-22T10:05", "Messages", direct + "2/", picture(2, ["Nothing here"]))
    try save("2026-12-22T11:00", "Bank", nil, picture(3, ["climbing fund 777"]), app: "test.bank")
    try save("2026-12-22T11:10", "Garden", "https://garden.example/", picture(4, ["climbing roses"]))
    let secret = try save(
        "2026-12-22T11:20", "Messages", direct + "3/", picture(5, ["climbing club", "Password: walrus-parade"]))
    let damaged = try save("2026-12-22T11:30", "Messages", direct + "4/", Data("no picture".utf8))
    try save("2026-12-22T11:40", "Messages", direct + "5/", nil)
    let incognito = try save(
        "2026-12-22T11:50", "Tab - Google Chrome (Incognito)", direct + "6/", picture(6, ["climbing in private"]))
    while try store.organise() {}
    check(try store.search("climbing").isEmpty, "the note is not in the saved text")
    var all = try await library()
    check(lookUp("search", ["words": "climbing"], in: all).contains("Nothing has"), "so search does not find it")
    check(
        await all.lookInPictures(["words": "climbing"]).contains("Give a site") && reads().isEmpty,
        "never every picture")
    check(await all.lookInPictures(["words": "climbing", "from": "tuesday"]).contains("is not a day"), "a wrong day")
    let found = await all.lookInPictures([
        "words": "climbing friday", "place": "Insta", "person": "Mina", "from": "2026-12-22", "to": "2026-12-22",
    ])
    let ones = reads()
    check(
        ones.sorted() == [1, 2, 5],
        "only this site, and nothing blocked, private or without a picture: \(ones) \(found)")
    check(
        found.contains("climbing on friday anyone? / mina.park")
            && found.contains("saved picture of “Messages (read from the picture)”")
            && found.contains("3 pictures were read now") && found.contains("0 more that fit were not read"), found)
    check(
        !found.contains("walrus") && !found.contains("climbing club") && found.contains("1 seemed to show a password")
            && found.contains("1 could not be read") && !found.contains("777"), "a likely password: \(found)")
    check(all.pictures?.note == "I read 3 saved pictures for this.", "\(all.pictures?.note ?? "none")")
    let states = Dictionary(uniqueKeysWithValues: try store.readPictures().map { ($0.found.id, $0.picture) })
    check(
        states[noted]?.words?.contains("climbing") == true && states[secret]?.result == .secret
            && states[secret]?.words == nil && states[damaged]?.result == .damaged && states[incognito] == nil
            && states.count == 4, "\(states)")
    check(try store.image(id: secret) != nil, "the picture itself stays")
    check(try !store.everyMessage().contains { $0.message.text.contains("climbing") }, "never a message")

    // Each picture once, and search finds it from now on: in the Library, on the Search screen, and for AI apps only
    // with chats.
    check(
        await all.lookInPictures(["words": "climbing", "place": "instagram"]).contains("and 2 before")
            && reads().isEmpty, "not read twice")
    all = try await library()
    let again = lookUp("search", ["words": "climbing"], in: all)
    let id = String(again.firstMatch(of: #/\[(p\d+)\]/#)?.1 ?? "")
    check(
        again.contains("climbing on friday") && lookUp("open", ["id": id], in: all).contains("mina.park")
            && all.evidence(id)?.picture == noted, "found by search afterwards: \(again)")
    let hits = try SearchResults.find("climbing friday", store: store, blocked: ["test.bank"]).pages
    check(
        hits.count == 1 && hits[0].name.contains("read from the picture") && hits[0].moments[0].id == noted,
        "on the Search screen: \(hits.map(\.name))")
    func ai(_ chats: Bool) throws -> String {
        try answer(
            tool: "search_history", arguments: ["query": "climbing friday"], store: store, blocked: [],
            sharesChats: chats, now: now)
    }
    check(
        try !ai(true).contains("climbing on") && !ai(false).contains("climbing on"),
        "AI Access never gets words from the picture of a chat")
    // The picture of a chat also shows the list of other chats, and for Claude that needs its own switch. Other pages
    // need only chats.
    let withLists = ClaudeChoice(sendsChats: true, sendsMail: true, sendsLists: true)
    let listed = try await library(withLists)
    let unlisted = try await library(ClaudeChoice(sendsChats: true, sendsMail: true))
    check(
        lookUp("search", ["words": "climbing"], in: listed).contains("friday")
            && !lookUp("search", ["words": "climbing"], in: unlisted).contains("friday") && unlisted.pictures != nil,
        "the switch for the lists")
    let noChats = try await library(ClaudeChoice(sendsMail: true))
    check(
        noChats.pictures == nil && !lookUp("search", ["words": "climbing"], in: noChats).contains("friday"),
        "and so does Claude")

    // Save chats is off, or the app was blocked, also for what was read before.
    rules.withLock { $0?.savesChats = false }
    var off = try await library()
    check(!lookUp("search", ["words": "climbing"], in: off).contains("friday"), "chats are off")
    let garden = await off.lookInPictures(["words": "climbing", "from": "2026-12-22"])
    check(reads() == [4] && garden.contains("climbing roses"), "with chats off only other pages are read")
    func roses(_ chats: Bool) throws -> String {
        try answer(
            tool: "search_history", arguments: ["query": "climbing roses"], store: store, blocked: [],
            sharesChats: chats, now: now)
    }
    check(
        try roses(true).contains("words read from the saved picture") && !roses(false).contains("words read"),
        "AI Access needs Include chats for those of other pages")
    rules.withLock { $0 = PictureRules(blocked: ["test.bank", chrome], savesChats: true) }
    var blocked = try await library()
    check(
        await blocked.lookInPictures(["words": "climbing", "from": "2026-12-22"]).contains("0 pictures were read")
            && reads().isEmpty, "blocked since")
    rules.withLock { $0 = nil }
    check(try await library().pictures == nil, "nothing after damaged settings")
    rules.withLock { $0 = PictureRules(blocked: ["test.bank"], savesChats: true) }

    // The limit, the days asked about first, and one of each page before a second one of the same.
    for number in 10..<30 {
        try save(
            "2026-12-\(number < 20 ? "10" : "12")T10:\(number)", number % 10 < 5 ? "Shop" : "Shop \(number)",
            "https://shop.example/", picture(number, ["offer \(number)"]))
    }

    var shop = try await library()
    let first = await shop.lookInPictures([
        "words": "kettle", "place": "shop.example", "from": "2026-12-12", "to": "2026-12-12",
    ])
    let order = reads()
    check(
        order.count == 8 && order.allSatisfy { $0 >= 20 } && Set(order.prefix(6)) == [24, 25, 26, 27, 28, 29],
        "the best first: \(order)")
    check(
        first.contains("8 pictures were read now") && first.contains("12 more that fit were not read")
            && first.contains("does not mean that it was not there"), first)
    check(
        shop.pictures?.note
            == "I read 8 saved pictures for this. 12 more that fit were not read. Ask me to look further.",
        shop.pictures?.note ?? "none")
    check(
        await shop.lookInPictures(["words": "kettle", "place": "shop.example"]).contains("0 pictures were read now")
            && reads().isEmpty, "one limit for a question, however often it looks")
    shop = try await library(isTired: true)
    _ = await shop.lookInPictures(["words": "kettle", "place": "shop.example"])
    check(reads().count == 3, "fewer when hot or in Low Power Mode")
    slow.withLock { $0 = 5 }
    let start = Date()
    let late = try await library(isTired: true)
    shop = late
    let stopped = await shop.lookInPictures(["words": "kettle", "place": "shop.example"])
    check(
        Date().timeIntervalSince(start) < 4.9 && stopped.contains("stopped early")
            && stopped.contains("0 pictures were read now") && stopped.contains("9 more"), "a slow reader: \(stopped)")
    slow.withLock { $0 = 0 }
    _ = reads()

    // The button in Search: moments that have some of the words, and without any, the newest week. Only what Search
    // does not have.
    try save("2026-12-11T10:00", "Lamp of Mina", "https://lamp.example/", picture(80, ["kettle in blue"]))
    try save("2026-12-11T10:01", "Mina kettle", "https://lamp.example/2", picture(81, ["kettle in red"]))
    var button = reader()
    let pressed = try await button.look(terms: [["mina", "kettle"], ["unheard"]])
    check(
        reads() == [80] && pressed.now == 1 && pressed.left == 0,
        "only the page about Mina without the word: \(pressed.inWords)")
    check(try SearchResults.find("mina kettle", store: store, blocked: []).pages.count == 2, "and then Search has both")
    try save("\(writeTime(Date()).prefix(16))", "Newest", "https://new.example/", picture(82, ["teapot"]))
    button = reader()
    check(try await button.look(terms: [["teapot"]]).now == 1 && reads() == [82], "the newest week")

    // Nearly the same as one that was read, such as a note that changed: last in the order, counted as left until it is
    // read.
    for number in 40..<43 {
        try save("2026-12-14T10:\(number)", "Same", "https://same.example/", picture(40, ["same \(number)"]))
    }
    for number in 43..<45 {
        try save("2026-12-14T09:\(number)", "Same", "https://same.example/", picture(number, ["other \(number)"]))
    }

    var same = try await library(isTired: true)
    let twins = await same.lookInPictures(["words": "same", "place": "same.example"])
    let once = reads()
    check(
        once.sorted() == [40, 43, 44] && twins.contains("2 look nearly like one that was read")
            && twins.contains("3 pictures were read now") && twins.contains("2 more that fit were not read"),
        "\(once) \(twins)")
    same = try await library()
    check(
        await same.lookInPictures(["words": "same", "place": "same.example"]).contains(
            "2 pictures were read now, and 3 before. 0 more") && reads() == [40, 40], "look further")

    // What happens while a picture is read: the app is blocked, the moment is deleted.
    func whileReading(_ number: Int, _ change: @escaping @Sendable () -> Void) async throws -> (
        said: String, isSaved: Bool
    ) {
        let id = try save(
            "2026-12-16T10:\(number)", "Late \(number)", "https://late\(number).example/",
            picture(number, ["late words"]))
        var one = try await library()
        during.withLock { $0 = change }
        let said = await one.lookInPictures(["words": "late", "place": "late\(number).example"])
        during.withLock { $0 = nil }
        rules.withLock { $0 = PictureRules(blocked: ["test.bank"], savesChats: true) }
        return (said, try store.readPictures().contains { $0.found.id == id })
    }
    let whenBlocked = try await whileReading(50) {
        rules.withLock { $0 = PictureRules(blocked: [chrome], savesChats: true) }
    }
    let whenLocked = try await whileReading(51) { rules.withLock { $0 = nil } }
    check(
        !whenBlocked.isSaved && !whenBlocked.said.contains("late words") && !whenLocked.isSaved
            && !whenLocked.said.contains("late words"), "not saved and not used: \(whenBlocked) \(whenLocked)")
    let gone = try await whileReading(52) { try? store.keepUnder(bytes: 1) }
    check(
        try !gone.isSaved && !gone.said.contains("late words") && store.readPictures().isEmpty,
        "deleting a moment deletes its words: \(gone)")

    // A moment can get another picture later, and that one was not read.
    let changed = try save("2026-12-22T08:00", "Changed", "https://changed.example/", picture(90, ["old words"]))
    check(
        try store.save(PictureWords(result: .read, words: "old words"), of: changed)
            && store.readPictures().contains { $0.found.id == changed }, "saved")
    try store.save(store.search("", limit: 1)[0].capture, image: picture(91, ["new words"]), replacing: changed)
    check(try !store.readPictures().contains { $0.found.id == changed }, "another picture is read again")

    // The whole way, with an AI that looks in pictures, and a question as people type it.
    try save("2026-12-22T10:00", "Messages", direct + "1/", picture(60, ["climbing on friday anyone?", "mina.park"]))
    for number in 61..<71 {
        try save(
            "2026-12-22T09:\(number - 50)", "Messages", direct + "\(number)/", picture(number, ["Nothing \(number)"]))
    }
    let talk = Mutex<[Data]>([])
    let step: Step = { request in
        let count = talk.withLock {
            $0.append(request)
            return $0.count
        }
        let last = String(decoding: request, as: UTF8.self)
        let id = last.firstMatch(of: #/\[(p\d+)\] saved picture of [^\n]*?It has/#)?.1 ?? "p0"
        return Data(
            (count == 1
                ? #"{"tool_calls":[{"id":"a","function":{"name":"look_in_pictures","arguments":"{\"words\":\"climbing\",\"place\":\"instagram\"}"}}]}"#
                : #"{"content":"Notes: a note.\nAnswer: A note says climbing on friday anyone? (\#(id))."}"#).utf8)
    }
    let asked = "can you look through my insta screenshots for the note about climbing"
    check(
        asksInPictures(asked) && asksInPictures("find the climbing note in the instagram screenshots")
            && !asksInPictures("show me the screenshot I sent Mina") && !asksInPictures("open the last picture"),
        "words in pictures, and a picture itself")
    let told = try await reply(
        to: asked, earlier: [], store: store, memory: try store.people(), blocked: ["test.bank"],
        think: { _, _, _ in nil }, step: step, isStrong: false, pictures: reader(), now: now)
    check(
        told.headline == "In a saved picture: A note says climbing on friday anyone?."
            || told.headline == "In a saved picture: A note says climbing on friday anyone?", told.headline)
    check(
        told.notes.contains("I read 8 saved pictures for this. 3 more that fit were not read. Ask me to look further.")
            && told.thoughts.contains("place: instagram") && told.picked.first?.picture != nil,
        "\(told.notes) \(told.thoughts)")
    let without = Mutex<[Data]>([])
    _ = try await reply(
        to: "what was the climbing note", earlier: [], store: store, memory: try store.people(), blocked: [],
        think: { _, _, _ in nil },
        step: { request in
            without.withLock { $0.append(request) }
            return nil
        }, isStrong: false, sending: ClaudeChoice(), pictures: reader(ClaudeChoice()), now: now)
    check(
        !String(decoding: without.withLock { $0[0] }, as: UTF8.self).contains("look_in_pictures")
            && String(decoding: talk.withLock { $0[0] }, as: UTF8.self).contains("look_in_pictures"),
        "Claude is not offered it without chats")

    // With Apple Vision: a note in the column at the side, Thai, and no name of another tab.
    let real = newStore("real pictures")
    let picture = compress(drawChatPage(note: ["climbing on friday?", "ไปปีนเขาวันศุกร์ไหม", "mina.park"]))!
    try real.save(
        Capture(
            date: now, app: "Google Chrome", bundleID: chrome, title: "Messages - Google Chrome", url: direct + "1/",
            text: "Lunch at noon?", fromPicture: false), image: picture)
    try real.save(
        Capture(
            date: now, app: "Google Chrome", bundleID: chrome, title: "Messages - Google Chrome", url: direct + "2/",
            text: "Lunch at noon?", fromPicture: false),
        image: compress(
            drawChatPage(note: ["Password: walrus-parade"], open: "Seven green lanterns for the garden party"))!)
    var seen = try Library(store: real, memory: PeopleMemory(), blocked: [], now: now)
    var plain = PictureReader(store: real) { PictureRules(blocked: [], savesChats: true) }
    plain.isTired = { false }
    try await seen.use(plain)
    // The first reading of a new build can take longer than the limit, because macOS prepares its reader.
    _ = try readPicture(draw(["Warm"]))
    let begin = Date()
    let used = clock()
    let real1 = await seen.lookInPictures(["words": "climbing", "place": "instagram"])
    print(
        "Reading 2 made-up pictures took \(Int(Date().timeIntervalSince(begin) * 1000)) ms, \(Int(Double(clock() - used) / Double(CLOCKS_PER_SEC) * 1000)) ms of processor time in this program."
    )
    let words = try real.readPictures().map { "\($0.picture.beside ?? "")\n\($0.picture.words ?? "")" }.joined()
    check(
        real1.contains("climbing on friday") && real1.contains("1 seemed to show a password") && !words.contains("Ivo")
            && !words.contains("walrus") && !words.contains("instagram.com"), "\(real1) \(words)")
    check(coverage(ofImageText: "ไปปีนเขาวันศุกร์ไหม", byAppText: words) > 0.7, "Thai: \(words)")
    let parts = try real.readPictures().first { $0.picture.result == .read }!.picture
    check(
        parts.beside?.contains("mina.park") == true && parts.beside?.contains("Lunch") == false
            && parts.words?.contains("Lunch at noon?") == true && parts.words?.contains("climbing") == false,
        "the column with the notes apart from the open chat: \(parts)")
}

@MainActor
func testPictureQueue() async throws {
    let mac = FakeMac()
    let store = mac.store
    let recorder = mac.recorder
    let chrome = "com.google.Chrome"
    let direct = "https://www.instagram.com/direct/t/"
    var state = MacState()
    var isBusy = false
    var isAsking = false
    let texts = Mutex<[String]>([])
    let order = Mutex<[Int]>([])
    let during = Mutex<(@Sendable () async -> Void)?>(nil)
    let isBroken = Mutex(false)

    /// The made-up reader gives the next of these texts, or fails.
    func queue() -> PictureQueue {
        PictureQueue(
            recorder: recorder, mac: { state }, isBusy: { isBusy }, rest: .zero,
            reading: { image in
                order.withLock { $0.append(image.height) }
                if let work = during.withLock({ $0 }) {
                    let done = DispatchSemaphore(value: 0)
                    Task {
                        await work()
                        done.signal()
                    }
                    done.wait()
                }
                guard !isBroken.withLock({ $0 }) else { throw StoreError("made up") }
                return texts.withLock { $0.isEmpty ? ["words \(image.height)"] : [$0.removeFirst()] }.map {
                    PictureLine(text: $0, box: CGRect(x: 0.5, y: 0.5, width: 0.2, height: 0.03))
                }
            }, isAsking: { isAsking })
    }

    /// The height of a picture is its number.
    @discardableResult func save(_ number: Int, app: String = "test.notes", title: String = "Plan", url: String? = nil)
        throws -> Int64
    {
        let context = CGContext(
            data: nil, width: 1600, height: number, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        try store.save(
            Capture(
                date: Date(), app: "App", bundleID: app, title: title, url: url, text: "Text \(number)",
                fromPicture: false), image: compress(context.makeImage()!)!)
        return try store.search("", limit: 1)[0].id
    }

    func done() -> [Int] {
        order.withLock {
            let all = $0
            $0 = []
            return all
        }
    }

    func words(_ id: Int64) throws -> PictureWords? { try store.readPictures().first { $0.found.id == id }?.picture }

    // The newest first, and what blocked apps, private windows and, with Save chats off, chats left behind is not even
    // opened.
    let first = try save(101)
    try save(102)
    try save(103)
    try save(104, app: FakeMac.bank.bundleID)
    try save(105, app: chrome, title: "Tab - Google Chrome (Incognito)", url: "https://garden.example/")
    let chat = try save(106, app: chrome, title: "Messages - Google Chrome", url: direct + "1/")
    recorder.savesChats = false
    let one = queue()
    await one.run()
    check(
        done() == [103, 102, 101] && one.inWords == "Words read in 3 of 3 pictures",
        "the newest first, and nothing hidden: \(one.inWords)")
    check(try words(first)?.words == "words 101" && words(chat) == nil, "saved")
    recorder.savesChats = true
    await one.run()
    check(done() == [106] && one.inWords == "Words read in 4 of 4 pictures", "allowed again: \(one.inWords)")
    await one.run()
    check(done().isEmpty, "each picture once")

    // The same picture with another short note is read by itself.
    for note in ["see you at 5", "see you at 6"] {
        texts.withLock { $0 = [note] }
        try save(110, title: "Notes")
        await one.run()
    }
    check(
        try done() == [110, 110]
            && store.readPictures().filter { $0.picture.words?.hasPrefix("see you") == true }.count == 2,
        "a changed note")

    // When it waits, and why.
    try save(120)
    for (change, why) in [
        ({ state.isLowPower = true }, "in Low Power Mode"),
        ({ (state.isCharging, state.battery) = (false, 0.19) }, "until the battery"),
        ({ state.heat = .serious }, "cooled down"),
        ({ isBusy = true }, "is busy"), ({ isAsking = true }, "an answer"),
    ] as [(() -> Void, String)] {
        change()
        await one.run()
        check(done().isEmpty && one.inWords.contains("6 of 7") && one.inWords.contains(why), "\(why): \(one.inWords)")
        (state, isBusy, isAsking) = (MacState(), false, false)
    }
    (state.isCharging, state.battery) = (false, 0.5)
    await one.run()
    check(done() == [120] && one.pause == nil, "on battery it goes on")

    // Stopped after one, and after a restart it goes on with the rest.
    for number in 121..<124 { try save(number) }
    during.withLock { $0 = { @MainActor in isAsking = true } }
    await one.run()
    check(done() == [123] && one.pause != nil, "a question comes first")
    during.withLock { $0 = nil }
    isAsking = false
    let two = queue()
    await two.run()
    check(done() == [122, 121] && two.pause == nil, "after a restart")

    // A picture that fails is tried twice at most, and then counted.
    isBroken.withLock { $0 = true }
    let broken = try save(130)
    await two.run()
    await queue().run()
    check(
        try done() == [130, 130] && words(broken)?.result == .damaged && two.inWords.contains("1 could not be read"),
        "twice: \(two.inWords)")
    isBroken.withLock { $0 = false }

    // While it is read: blocked, deleted. Nothing is kept, and it is not a failed try.
    let locked = try save(140)
    during.withLock { $0 = { @MainActor in recorder.setBlocked([FakeMac.bank.bundleID, "test.notes"]) } }
    await two.run()
    check(try done() == [140] && words(locked) == nil, "blocked while it was read")
    during.withLock { $0 = nil }
    recorder.setBlocked([FakeMac.bank.bundleID])
    texts.withLock { $0 = ["Password: walrus-parade"] }
    await two.run()
    check(try done() == [140] && words(locked)?.result == .secret && words(locked)?.words == nil, "a likely password")
    try save(141)
    during.withLock { $0 = { try? store.keepUnder(bytes: 1) } }
    await two.run()
    check(try done() == [141] && store.readPictures().isEmpty, "deleted while it was read")
    during.withLock { $0 = nil }

    // Ask finds the words without a look first. For Claude, the second reading gives only the lines near the words.
    let rules = PictureRules(blocked: [], savesChats: true)
    let found = try save(150, app: chrome, title: "Garden - Google Chrome", url: "https://garden.example/")
    let far = (0..<12).map {
        PictureLine(text: "other line \($0)", box: CGRect(x: 0.1, y: 0.9 - Double($0) * 0.05, width: 0.3, height: 0.02))
    }
    let lines =
        far + [
            PictureLine(text: "climbing on friday", box: CGRect(x: 0.6, y: 0.5, width: 0.2, height: 0.02)),
            PictureLine(text: "mina.park", box: CGRect(x: 0.6, y: 0.47, width: 0.2, height: 0.02)),
        ]
    check(try store.save(PictureWords(lines, of: store.search("", limit: 1)[0].capture), of: found), "read before")
    let slow = Mutex(0.0)
    let allowed = Mutex<PictureRules?>(rules)
    let reads = Mutex(0)
    func library(_ choice: ClaudeChoice?) async throws -> Library {
        var library = try Library(store: store, memory: PeopleMemory(), blocked: [], sending: choice, now: Date() + 60)
        try await library.use(
            PictureReader(store: store, sending: choice, rules: { allowed.withLock { $0 } }, isTired: { false }) { _ in
                reads.withLock { $0 += 1 }
                Thread.sleep(forTimeInterval: slow.withLock { $0 })
                return lines
            })
        return library
    }
    let choice = ClaudeChoice(sendsChats: true, sendsMail: true, sendsLists: true)
    var asked = try await library(choice)
    let result = lookUp("search", ["words": "climbing"], in: asked)
    let id = String(result.firstMatch(of: #/\[(p\d+)\] saved picture/#)?.1 ?? "")
    let closer = await asked.readCloser([result], about: "who is climbing") ?? ""
    check(
        result.contains("climbing on friday") && closer.contains("climbing on friday / mina.park")
            && !closer.contains("other line"), "\(result) \(closer)")
    let opened = lookUp("open", ["id": id, "about": "climbing"], in: asked)
    check(
        opened.contains("mina.park") && !opened.contains("other line 1\n") && opened.contains("only the lines near"),
        "never the whole picture: \(opened)")
    check(
        await asked.readCloser([result], about: "climbing") == nil && reads.withLock { $0 } == 1, "once for a question")
    slow.withLock { $0 = 5 }
    asked = try await library(choice)
    let start = Date()
    check(
        await asked.readCloser([result], about: "climbing") == nil && Date().timeIntervalSince(start) < 4,
        "after three seconds the first words have to do")
    slow.withLock { $0 = 0 }
    asked = try await library(choice)
    allowed.withLock { $0 = PictureRules(blocked: [chrome], savesChats: true) }
    check(await asked.readCloser([result], about: "climbing") == nil, "blocked since the search")
    allowed.withLock { $0 = rules }

    // The whole way: Claude gets the closer lines with the result of its search.
    let talk = Mutex<[String]>([])
    _ = try await reply(
        to: "who is climbing", earlier: [], store: store, memory: PeopleMemory(), blocked: [],
        think: { _, _, _ in nil },
        step: { request in
            let count = talk.withLock {
                $0.append(String(decoding: request, as: UTF8.self))
                return $0.count
            }
            return Data(
                (count == 1
                    ? #"{"tool_calls":[{"id":"a","function":{"name":"search","arguments":"{\"words\":\"climbing\"}"}}]}"#
                    : #"{"content":"Notes: a note.\nAnswer: Mina (\#(id))."}"#).utf8)
        }, isStrong: true, sending: choice, pictures: asked.pictures, now: Date() + 60)
    check(
        talk.withLock {
            $0.dropFirst().first?.contains("read again, only the lines near") == true
                && !$0.contains { $0.contains("other line 1 ") }
        }, "\(talk.withLock { $0.last ?? "" }.suffix(1500))")
}

func testPictureSecrets() async throws {
    func hide(_ lines: [String]) -> String {
        let all = hidePictureSecrets(lines)
        return all.isSecret ? "" : all.texts.joined(separator: "\n")
    }

    func places(_ lines: [(String, Double, Double)]) -> [PictureLine] {
        lines.map { PictureLine(text: $0.0, box: CGRect(x: $0.1, y: $0.2, width: 0.12, height: 0.02)) }
    }
    // 1. Labels that were read wrong.
    for label in [
        "Pass Word", "Passvvord", "P assword", "Passw0rd", "Pas5word", "Password", "PASSWCRD", "Passwoad", "Pasword",
        "P a s s w o r d", "My Pass word", "Wifi Passvvord", "Pass code", "Securlty code", "รหัสผ่าน", "รหสผ่าน",
        "รหัส ผ่าน", "รหัสผาน", "พาสเวิร์ด", "พาสเวิรด",
    ] {
        for lines in [
            ["\(label): walrus-parade"], ["\(label) : walrus parade"], ["\(label) is walrus-parade"],
            [label, "walrus-parade"], ["\(label):", "walrus-parade", "Sign in"],
        ] {
            check(!hide(["Garden"] + lines + ["Seven kites"]).contains("walrus"), "a label read wrong: \(lines)")
        }
        // Beside it and below it, with a line of another column in between.
        for value in [("walrus parade", 0.45, 0.6), ("walrus parade", 0.2, 0.56)] {
            let shown = hidePictureSecrets(
                places([
                    ("Garden", 0.2, 0.9), (label, 0.2, 0.6), ("Seven kites at noon", 0.75, 0.3), value,
                    ("Lunch at noon", 0.2, 0.2),
                ])
            ).lines.map(\.text).joined(separator: "|")
            check(
                !shown.contains("walrus") && shown.contains("Seven kites") && shown.contains("Lunch"),
                "a value beside \(label): \(shown)")
        }
    }
    // 2. A question and its answer, with names and times in between.
    for asks in ["what's the wifi password?", "whats the wifi passvvord", "can u send me the wifi password"] {
        for between in [
            [], ["Mina Park"], ["10:32"], ["Mina Park", "Yesterday 10:32 PM"],
            ["Olli Tan", "10:31", "Mina Park", "10:32", "Seen"], ["mina.park", "Delivered", "10:32 AM"],
        ] {
            for answer in ["tulip77", "greenboat", "its greenboat", "Blue!sky9", "48213377", "Sunflower"] {
                let shown = hide(["Garden plan", asks] + between + [answer, "see you on friday then"])
                // Right under the question, none of the words are kept.
                check(
                    shown.isEmpty
                        || !shown.contains(answer.split(separator: " ").last!) && shown.contains("Garden plan")
                            && shown.contains("friday"),
                    "an answer after \(asks) \(between): \(shown)")
            }
        }
    }
    // 3. Bank and card numbers. Made up, with right check digits.
    for number in [
        "GB82 WEST 1234 5698 7654 32", "GB82WEST12345698765432", "DE89 3704 0044 0532 0130 00",
        "DE89-3704-0044-0532-0130-00", "DE89 3704 0O44 0532 0130 00", "4111 1111 1111 1111", "4111-1111-1111-1111",
        "4111.1111.1111.1111", "4111111111111111", "3782 822463 10005",
    ] {
        let shown = hide(["Rent for Olli \(number)", "Lunch at noon"])
        check(
            !shown.contains { $0.isNumber } && shown.contains("Rent for Olli") && shown.contains("Lunch"),
            "\(number): \(shown)")
    }
    let halves = hide(["Pay to DE89 3704 0044", "0532 0130 00", "Lunch at noon"])
    let cards = hide(["Card 4111 1111", "1111 1111", "Lunch"])
    check(
        !halves.contains { $0.isNumber } && halves.contains("Pay to") && !cards.contains("1111"),
        "over two lines: \(halves) \(cards)")
    for lines in [
        ["Account 123-4-56789-0"], ["Bank account number", "1234567890"], ["บัญชี 123-4-56789-0"],
        ["ธนาคารกรุงเก่า", "123 4 56789 0"], ["1234567890", "Harbour Bank"], ["Acct no. 12345678901"],
    ] {
        check(!hide(lines).contains("56789"), "an account: \(hide(lines))")
    }
    // What has to stay.
    for lines in [
        ["password manager review"], ["I forgot my password again"],
        ["Order number 4471209311845", "arrives on friday"], ["Order 4471209311845", "Your account"],
        ["Call me on 081 234 5678"], ["Phone 0812345678"], ["parcel TH0123456789"], ["Passport renewal: friday"],
        ["Saved passwords: 214"],
        ["Pass the salt", "climbing on friday?"], ["mina.park", "climbing on friday anyone?"],
        ["The crossword: seven down"], ["ไปปีนเขาวันศุกร์ไหม"],
        ["รหัสไปรษณีย์ 10110"].map { $0.replacingOccurrences(of: "รหัสไปรษณีย์ ", with: "ไปรษณีย์ ") },
    ] {
        let all = hidePictureSecrets(lines)
        check(!all.isSecret && all.texts == lines, "ordinary: \(all)")
    }

    // Short labels and ID numbers: only the value goes. The Thai ID and the others are made up.
    for (lines, value, kept) in [
        (["PW: walrus parade"], "walrus", "PW"), (["wifi pw tulip77"], "tulip77", "wifi"),
        (["PW", "tulip77"], "tulip77", "PW"), (["Harbour Guest WiFi", "Key: walrus-77"], "walrus", "Harbour"),
        (["Network: Harbour", "Key", "walrus77"], "walrus", "Harbour"),
        (["PIN 4471"], "4471", "PIN"), (["My PIN is 447188"], "4471", "PIN"), (["PIN", "4471"], "4471", "PIN"),
        (["CVV 123"], "123", "CVV"), (["CVC", "123"], "123", "CVC"), (["รหัส PIN 4471"], "4471", "PIN"),
        (["รหัสพิน: 4471"], "4471", "Garden"),
        (["Passport No. AB1234567"], "1234", "Passport"), (["Passport number", "AB1234567"], "1234", "Passport"),
        (["หนังสือเดินทาง AB1234567"], "1234", "หนังสือเดินทาง"), (["SSN 123-45-6789"], "6789", "SSN"),
        (["Olli 123-45-6789"], "6789", "Olli"),
        (["เลขบัตรประชาชน 1-1234-56789-01-2"], "56789", "เลขบัตรประชาชน"),
        (["เลขประจำตัวประชาชน", "1 1234 56789 01 2"], "56789", "Garden"), (["Olli 1-2345-67890-12-1"], "67890", "Olli"),
    ] {
        let all = hidePictureSecrets(["Garden"] + lines + ["Lunch at noon"])
        let shown = all.texts.joined(separator: "\n")
        check(
            !shown.contains(value) && (all.isSecret || shown.contains(kept) && shown.contains("Lunch at noon")),
            "a value of \(lines): \(shown)")
    }
    // Looser signs between the label and the value, and more labels. Made up.
    for label in ["PW", "Pwd", "the pw", "wifi pw", "Password", "Passvvord", "Wi-Fi", "WiFi", "Wifi key", "Key"] {
        for sign in [": ", " - ", " – ", "; ", ". ", " is ", " = "] {
            for value in ["tulip77", "Blue!sky9", "48213377", "greenboat"]
            where !(label == "Key" && sign == " is " && value == "greenboat") {
                let shown = hide(["Garden", label + sign + value, "Lunch at noon"])
                check(!shown.contains(value), "\(label + sign + value): \(shown)")
            }
        }
    }
    for line in [
        "the pw is walrus parade", "PW - walrus parade", "Wi-Fi: walrus parade", "pw for the boat is walrus",
        "wifi walrus77", "door key - walrus77",
    ] { check(!hide(["Garden", line, "Lunch at noon"]).contains("walrus"), "\(line): \(hide([line]))") }
    for line in [
        "Wi-Fi: free in the lobby", "Key: C major", "Key: A minor", "Wi-Fi: Connected", "Wi-Fi: On",
        "wifi is slow today", "the wifi is down", "the pw is wrong", "pw - can you send it again",
        "Wi-Fi - System Settings", "Wi-Fi: 5 GHz", "Wi-Fi 802.11ax", "Reset password - Harbour Bank",
        "Forgot password. Click here", "Password manager - Harbour", "I forgot my password. Can you help",
        "Key. Red is closed", "The key is under the mat", "key - see the table below", "Key: Completed tasks",
        "monkey - walrus77", "Wi-Fi: 192.168.1.1", "the key is to start early", "Free Wi-Fi - open until 10",
    ] {
        let all = hidePictureSecrets(["Garden", line, "Lunch at noon"])
        check(!all.isSecret && all.texts[1] == line, "ordinary: \(all.texts)")
    }
    // Words that older rules checked come back once they were checked again, and without what is hidden now.
    let olds = newStore()
    try olds.save(
        Capture(
            date: Date(), app: "App", bundleID: "test.notes", title: "Plan", url: nil, text: "Text", fromPicture: false),
        image: Data("a".utf8))
    let aged = try olds.search("", limit: 1)[0].id
    check(
        try olds.save(
            PictureWords(
                result: .read, beside: "Mina\nkites", words: "climbing plan\nWi-Fi: walrus77\nlunch", rules: 1),
            of: aged) && olds.readPictures()[0].picture.words == nil, "not before")
    try olds.checkWordsAgain { true }
    let again = try olds.readPictures()[0].picture
    check(
        again.words == "climbing plan\nWi-Fi: \(hiddenMark)\nlunch" && again.beside == "Mina\nkites",
        "checked again: \(again)")
    check(
        PictureWords(result: .read, words: "Password: walrus parade", rules: 1).checkedAgain.words == nil,
        "none of the words beside a password")
    // Every pattern, and every word it can begin with: what finds something is never skipped. Made up.
    let labels = [
        "pass", "password", "passcode", "passphrase", "passwd", "pwd", "secret", "api key", "access_key", "private-key",
        "secretkey", "encryption key", "recovery code", "recovery key", "recovery phrase", "seed phrase", "cvv", "cvv2",
        "cvc", "security code", "รหัสผ่าน", "รหัสลับ", "รหัส", "pin", "token",
    ]
    let keys = [
        "sk-", "sk_live_", "rk_live_", "sk_test_", "rk_test_", "whsec_", "ghp_", "gho_", "ghu_", "ghs_", "ghr_",
        "github_pat_", "glpat-", "xoxb-", "xapp-", "hf_", "npm_", "shpat_", "AIza", "AKIA", "ASIA", "ya29.", "SG.",
    ]
    let samples =
        labels.flatMap { ["\($0): walrus7", "\($0.uppercased()) is walrus7", "\($0)\nwalrus7", "my \($0):\nwalrus7"] }
        + keys.map { $0 + "abcdefghij12" }
        + [
            "-----BEGIN PRIVATE KEY-----\nabc", "-----BEGIN RSA PRIVATE KEY-----\nabc", "eyJabcdefghij.abcdefghij",
            "Bearer abcdefghij", "https://me:walrus@x.example", "Abcdefgh1234567890Abcdefgh1234567890",
            "0123456789abcdef0123456789abcdef", "0123456789ABCDEF0123456789ABCDEF",
            "482913 is your Google PIN", "482913 IS YOUR number", "482 913 is your one", "482913 เป็นรหัส",
            "482913 คือรหัส", "your code is 482913", "OTP 482913", "รหัส 482913",
        ]
    var everyFound: Set<Int> = []
    for text in samples {
        let one = patternCheck(text)
        check(!one.found.isEmpty && one.found.isSubset(of: one.run), "a pattern was skipped: \(text) \(one)")
        everyFound.formUnion(one.found)
    }
    check(everyFound.count == patternCheck("").count, "each pattern has an example: \(everyFound.sorted())")
    check(!hideSecrets("482913 is your Google PIN").contains("482913"), "the number first")
    // Each kind of secret alone in ordinary text: the quick look before the patterns must not leave out the one that
    // finds it. Made up.
    for (text, secret) in [
        ("-----BEGIN PRIVATE KEY-----\nabc", "abc"), ("SK-abcdefghij12".lowercased(), "abcdefghij"),
        ("rk_live_abcdefghij", "abcdefghij"), ("AKIAABCDEFGHIJ", "ABCDEFGHIJ"),
        ("eyJabcdefghij.abcdefghij", "abcdefghij"), ("BEARER abcdefghij", "abcdefghij"),
        ("https://me:walrus@x.example", "walrus"),
        ("PIN: walrus", "walrus"), ("Token\nabcdefgh1", "abcdefgh1"), ("PaSsWoRd: walrus", "walrus"),
        ("paßword: walrus", "walrus"), ("Secret = walrus", "walrus"), ("api key: walrus", "walrus"),
        ("Passcode\nwalrus", "walrus"), ("Seed phrase: walrus", "walrus"), ("CVC: 123", "123"),
        ("รหัส: walrus", "walrus"),
        ("Abcdefgh1234567890Abcdefgh1234567890", "1234567890"), ("0123456789abcdef0123456789abcdef", "0123456789"),
        ("your code is 482913", "482913"), ("OTP 482913", "482913"), ("4111 1111 1111 1111", "1111"),
        ("๔111 1111 1111 1111", "1111"),
    ] {
        check(
            !hideSecrets("Seven kites\n\(text)\n").contains(secret),
            "each kind of secret: \(text.prefix(20)): \(hideSecrets(text))")
    }
    // The quick look finds every form of an address that the long one does.
    for text in [
        "see garden.example/a?b=c now", "a?b=c", "localhost", "https://x.example", "http:/x", "mina@garden.example/x",
        "me:pw@garden", "garden。example／x",
    ] { check(!hasNoAddress(text), "an address: \(text)") }

    let aside = hidePictureSecrets(
        places([("PIN", 0.2, 0.6), ("Seven kites at noon", 0.75, 0.3), ("4471", 0.45, 0.6)])
    ).lines.map(\.text)
    check(aside == ["PIN", "Seven kites at noon", hiddenMark], "beside it: \(aside)")
    for lines in [
        ["pin this message"], ["Pin 3 posts"], ["key points"], ["Key: three ideas for the garden"],
        ["passport office opening hours"], ["passport office opens at 9"], ["Pinned 12 posts"], ["monkey: 4471"],
        ["Order number 4471209311845"], ["pwned: 7 boats"], ["The keynote is at 10"], ["cvs 123"],
    ] {
        let all = hidePictureSecrets(lines)
        check(!all.isSecret && all.texts == lines, "ordinary: \(all)")
    }

    // Everywhere the words leave the store. Those that older rules checked are not used at all.
    let store = newStore()
    let now = Date()
    let site = "https://garden.example/"
    let moment = Capture(
        date: now - 60, app: "Google Chrome", bundleID: "com.google.Chrome", title: "Garden - Google Chrome", url: site,
        text: "Seven kites", fromPicture: false)
    try store.save(moment, image: Data("a".utf8))
    let id = try store.search("", limit: 1)[0].id
    let raw = [
        "climbing money", "Pay Olli DE89 3704 0044 0532 0130 00", "what's the wifi password for the boat", "Mina Park",
        "10:32", "tulip77",
    ]
    check(
        try store.save(PictureWords(result: .read, words: raw.joined(separator: "\n")), of: id)
            && store.readPictures()[0].picture.words == nil
            && SearchResults.find("climbing", store: store, blocked: []).pages.isEmpty, "words that older rules checked"
    )
    check(
        try store.save(
            PictureWords(
                raw.enumerated().map {
                    PictureLine(text: $1, box: CGRect(x: 0.4, y: 0.7 - Double($0) * 0.05, width: 0.3, height: 0.02))
                }, of: moment), of: id), "saved")
    let secrets = ["3704", "tulip77"]
    let choice = ClaudeChoice(sendsChats: true, sendsMail: true, sendsLists: true)
    func has(_ text: String) -> Bool { secrets.contains { text.contains($0) } }
    check(
        try store.readPictures()[0].picture.words?.contains("Pay Olli") == true
            && !has(store.readPictures()[0].picture.words ?? ""), "from the store")
    check(
        try !has("\(SearchResults.find("climbing", store: store, blocked: []).pages)")
            && SearchResults.find("tulip77", store: store, blocked: []).pages.isEmpty
            && !SearchResults.find("climbing", store: store, blocked: []).pages.isEmpty, "Search")
    let given = try answer(
        tool: "search_history", arguments: ["query": "climbing"], store: store, blocked: [], sharesChats: true, now: now
    )
    check(given.contains("climbing money") && !has(given), "AI Access: \(given)")
    // The second reading: the label stands beside the line that fits, and the line comes without the password.
    let context = CGContext(
        data: nil, width: 1600, height: 80, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    try store.save(
        Capture(
            date: now - 50, app: "App", bundleID: "test.notes", title: "Plan", url: nil, text: "Text",
            fromPicture: false), image: compress(context.makeImage()!)!)
    let second = try store.search("", limit: 1)[0].id
    let box = places([
        ("climbing money", 0.4, 0.62), ("Passvvord", 0.4, 0.59), ("climbing walrus parade", 0.55, 0.59),
        ("Harbour", 0.4, 0.2),
    ])
    check(
        try store.save(PictureWords(result: .read, words: "climbing money", rules: pictureRulesVersion), of: second),
        "saved")
    var library = try Library(store: store, memory: PeopleMemory(), blocked: [], sending: choice, now: now)
    try await library.use(
        PictureReader(
            store: store, sending: choice, rules: { PictureRules(blocked: [], savesChats: true) }, isTired: { false }
        ) { _ in box })
    let result = lookUp("search", ["words": "climbing"], in: library)
    let closer = await library.readCloser([result], about: "climbing") ?? "none"
    check(
        result.contains("climbing money") && !has(result) && closer.contains("climbing money")
            && !closer.contains("walrus"), "Ask, and the second reading: \(closer)")
}

/// Bo wrote it in a chat, and Mina stands only in a picture.
func testPicturePeople() async throws {
    let store = newStore()
    let now = readTime("2026-12-24T18:00")!
    let choice = ClaudeChoice(sendsChats: true, sendsMail: true, sendsLists: true)
    try store.save(
        Capture(
            date: now - 600, app: "Google Chrome", bundleID: "com.google.Chrome", title: "Kite Cup - Google Chrome",
            url: "https://kitecup.example/", text: "Kite cup results: Bo Berg got into the kite cup", fromPicture: false
        ), image: nil)
    try store.save(
        Capture(
            date: now - 500, app: "Google Chrome", bundleID: "com.google.Chrome", title: "Board - Google Chrome",
            url: "https://board.example/", text: "Seven boats", fromPicture: false), image: Data("a".utf8))
    let picture = try store.search("", limit: 1)[0].id
    check(
        try store.save(
            PictureWords(result: .read, words: "Mina Park got into the kite cup", rules: pictureRulesVersion),
            of: picture), "saved")
    func ask(_ write: @escaping @Sendable (_ page: String, _ picture: String) -> String) async throws -> Answer {
        let count = Mutex(0)
        return try await reply(
            to: "who got into the kite cup", earlier: [], store: store, memory: PeopleMemory(), blocked: [],
            think: { _, _, _ in nil },
            step: { request in
                let text = String(decoding: request, as: UTF8.self)
                let isFirst = count.withLock {
                    $0 += 1
                    return $0 == 1
                }

                func id(_ pattern: Regex<(Substring, Substring)>) -> String {
                    String(text.firstMatch(of: pattern)?.1 ?? "p99")
                }
                if isFirst {
                    return Data(
                        #"{"tool_calls":[{"id":"a","function":{"name":"search","arguments":"{\"words\":\"kite cup\"}"}}]}"#
                            .utf8)
                }
                let said = write(
                    id(#/\[(p\d+)\] (?!saved picture)[^\n\[]*?Kite Cup/#), id(#/\[(p\d+)\] saved picture/#))
                return try? JSONSerialization.data(withJSONObject: ["content": "Answer: " + said])
            }, isStrong: true, sending: choice,
            pictures: PictureReader(
                store: store, sending: choice, rules: { PictureRules(blocked: [], savesChats: true) },
                isTired: { false }
            ) { _ in [] }, now: now)
    }
    let rows = try await ask {
        "Two got in.\nRows:\nBo Berg | got in, on the results (\($0))\nMina Park | on the board (\($1))"
    }
    check(
        rows.headline == "One person, and maybe one more: Bo Berg, and maybe Mina Park, seen in a saved picture.",
        rows.headline)
    let cells = rows.table?.rows.map { $0.cells[1] } ?? []
    check(
        cells.count == 2 && !cells[0].contains("picture") && cells[1].hasPrefix("In a saved picture")
            && cells[1].hasSuffix("(maybe)"), "\(cells)")
    let both = try await ask { "Two got in.\nRows:\nBo Berg | got in, on the results and the board (\($0), \($1))" }
    check(
        both.table?.rows.first?.cells[1].contains("picture") == false,
        "known from a page too: \(both.headline) \(String(describing: both.table?.rows.map(\.cells)))")
    let one = try await ask { "Mina got in.\nRows:\nMina Park | on the board (\($1))" }
    check(one.headline == "In a saved picture: maybe Mina got in.", one.headline)
    let partly = try await ask {
        "Bo Berg got in.\nRows:\nBo Berg | got in, on the results (\($0))\nMina Park | on the board (\($1))"
    }
    check(partly.headline == "Bo Berg got in, and maybe Mina Park, seen in a saved picture.", partly.headline)
    func line(_ line: String, _ rows: [(String, Bool)], _ question: String = "who got in", isYes: Bool = false)
        -> String
    {
        withPictured(
            line,
            rows.map {
                .init(
                    cells: [$0.0, $0.1 ? "In a saved picture (maybe)" : isYes ? "got in" : "on the results"],
                    evidence: nil)
            }, question)
    }
    check(
        line("Two got in.", [("Bo Berg", false), ("Mina Park", true)])
            == "Two got in. Maybe Mina Park: seen only in a saved picture.",
        "nobody is called sure without a sure reason")
    check(
        line("Mina got in.", [("Bo Berg", false), ("Mina Park", true)], isYes: true)
            == "Maybe Mina (seen in a saved picture) got in, and also Bo Berg.",
        line("Mina got in.", [("Bo Berg", false), ("Mina Park", true)], isYes: true))
    check(
        line("Nobody got in.", [("Mina Park", true)]) == "Nobody got in."
            && line("Bo Berg won.", [("Bo Berg", false), ("Mina Park", true)], "who won") == "Bo Berg won.",
        "nobody is added to another kind of answer")
    let said = try await ask { "Bo Berg and Mina Park got into the kite cup (\($0), \($1))." }
    check(
        said.headline.contains("maybe Mina Park (seen in a saved picture)") && !said.headline.contains("aybe Bo"),
        said.headline)
}

/// The words of pictures are checked while Claude reads the question. That gives the same things with the same numbers,
/// and before it is done none of the words.
func testPicturesLater() async throws {
    let store = newStore()
    let now = readTime("2026-03-02T20:00")!
    let choice = ClaudeChoice(sendsChats: true, sendsMail: true, sendsLists: true)
    for index in 0..<11 {
        try store.save(
            Capture(
                date: now - 900 + Double(index), app: "Google Chrome", bundleID: "com.google.Chrome",
                title: "Board \(index) - Google Chrome", url: "https://board.example/\(index)",
                text: "Seven boats \(index)", fromPicture: false), image: Data([1]))
        let words = index == 4 ? "climbing club\nPassword: walrus-parade" : "climbing on day \(index)"
        check(
            try store.save(
                PictureWords(
                    result: .read, beside: index % 3 == 0 ? "Harbour \(index)" : nil, words: words,
                    rules: pictureRulesVersion), of: store.search("", limit: 1)[0].id), "saved")
    }

    func library(later: Bool) async throws -> Library {
        var library = try Library(store: store, memory: PeopleMemory(), blocked: [], sending: choice, now: now)
        try await library.use(
            PictureReader(
                store: store, sending: choice, rules: { PictureRules(blocked: [], savesChats: true) },
                isTired: { false }
            ) { _ in [] }, about: "climbing", later: later)
        return library
    }

    func texts(_ library: Library) -> [String] {
        library.things.map { $0.id + "\n" + ($0.page?.moments.map(\.capture.text).joined(separator: "\n") ?? "") }
    }
    let whole = try await library(later: false)
    var later = try await library(later: true)
    check(
        later.pictures != nil && later.things.allSatisfy { $0.picture == nil }
            && !lookUp("search", ["words": "climbing"], in: later).contains("climbing on day"),
        "none before they are checked")
    await later.finishPictures()
    await later.finishPictures()
    check(
        whole.things.count { $0.picture != nil } == 15 && texts(later) == texts(whole)
            && later.unchecked == whole.unchecked, "the same, in the same places: \(texts(later)) \(texts(whole))")
    for one in [whole, later] {
        let found = lookUp("search", ["words": "climbing club"], in: one)
        let guess = lookUp("search", ["words": "walrus-parade"], in: one)
        check(
            found.contains("climbing club") && !found.contains("walrus")
                && guess.hasPrefix("Nothing has any of these words"), "a hidden password is not confirmed: \(guess)")
    }
    // The first lookup waits for them.
    let requests = Mutex<[String]>([])
    _ = try await reply(
        to: "what did i read about climbing", earlier: [], store: store, memory: PeopleMemory(), blocked: [],
        think: { _, _, _ in nil },
        step: { request in
            let isFirst = requests.withLock {
                $0.append(String(decoding: request, as: UTF8.self))
                return $0.count == 1
            }
            return Data(
                (isFirst
                    ? #"{"tool_calls":[{"id":"a","function":{"name":"search","arguments":"{\"words\":\"climbing\"}"}}]}"#
                    : #"{"content":"Answer: Nothing."}"#).utf8)
        }, isStrong: true, sending: choice,
        pictures: PictureReader(
            store: store, sending: choice, rules: { PictureRules(blocked: [], savesChats: true) }, isTired: { false }
        ) { _ in [] }, now: now)
    let sent = requests.withLock { $0 }
    check(
        sent.count > 1 && sent[1].contains("climbing on day") && !sent.contains { $0.contains("walrus") },
        "\(sent.dropFirst().first?.suffix(600) ?? "")")
}

func testPictureColumns() {
    func at(_ x: Double, _ y: Double, _ text: String, width: Double = 0.2) -> PictureLine {
        PictureLine(text: text, box: CGRect(x: x, y: y, width: width, height: 0.02))
    }

    func page(
        _ lines: [PictureLine], url: String? = "https://www.instagram.com/direct/t/1/",
        text: String = "Lunch at noon by the harbour\nBring the blue folder please", app: String = "com.google.Chrome"
    ) -> (beside: String, words: String) {
        pageWords(
            lines,
            of: Capture(
                date: Date(), app: "Google Chrome", bundleID: app, title: "Messages", url: url, text: text,
                fromPicture: false))
    }
    let top = [at(0.1, 0.97, "Secret tab of Ivo"), at(0.2, 0.92, "instagram.com/direct/t/1")]
    let list = [at(0.05, 0.8, "climbing on friday?"), at(0.05, 0.76, "mina.park")]
    let chat = [at(0.4, 0.6, "Lunch at noon by the harbour"), at(0.75, 0.5, "Bring the blue folder please")]
    let whole = page(top + list + chat)
    check(
        whole.beside == "climbing on friday?\nmina.park"
            && whole.words == "Lunch at noon by the harbour\nBring the blue folder please", "\(whole)")
    // In a narrow window there is no list, and what others wrote stands at the left.
    check(
        page([
            at(0.05, 0.6, "Lunch at noon by the harbour"), at(0.05, 0.55, "Something new"),
            at(0.6, 0.5, "Bring the blue folder please"),
        ]).beside.isEmpty, "the open chat is no list")
    check(
        page(list + [at(0.4, 0.6, "Words that the app did not give")]).beside.isEmpty
            && page(list + chat + [at(0.1, 0.4, "a line across both sides", width: 0.6)]).beside.isEmpty,
        "not when it is unsure")
    check(
        page(list + chat, url: "https://garden.example/").beside.isEmpty
            && page(list + chat, url: "https://garden.example/").words.contains("mina.park"), "only on chat pages")
    check(
        !page([at(0.1, 0.97, "Secret tab of Ivo"), at(0.1, 0.83, "Bookmarks"), at(0.1, 0.5, "The page")], url: nil)
            .words.contains("Ivo")
            && page([at(0.1, 0.97, "First line")], url: nil, app: "test.notes").words == "First line",
        "without an address the top goes, and only in a browser")
}

func testPictureReading() throws {
    let lines = ["The survey covered 64 gardens", "นักเรียนสำรวจต้นไม้สามสิบต้น", "AI"]
    let image = draw(lines)
    let words = try readPicture(image).joined(separator: "\n")
    check(coverage(ofImageText: lines[0], byAppText: words) > 0.9, "English read from a picture: \(words)")
    check(coverage(ofImageText: lines[1], byAppText: words) > 0.7, "Thai read from a picture: \(words)")
    let small = compress(image)
    check(small != nil && NSImage(data: small!) != nil, "the picture can be compressed and opened")
}

@MainActor
func testPracticeWindow() {
    NSApplication.shared.setActivationPolicy(.accessory)
    NSApp.finishLaunching()
    let window = NSWindow(
        contentRect: NSRect(x: 100, y: 100, width: 400, height: 200), styleMask: [.titled],
        backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    let label = NSTextField(labelWithString: "Seven green lanterns")
    label.frame = NSRect(x: 20, y: 120, width: 300, height: 24)
    let password = NSSecureTextField(string: "hunter-made-up")
    password.frame = NSRect(x: 20, y: 60, width: 300, height: 24)
    window.contentView!.addSubview(label)
    window.contentView!.addSubview(password)
    window.orderFront(nil)
    let pid = getpid()
    var text: String?
    var finished = false
    DispatchQueue.global().async {
        let windows = attribute(AXUIElementCreateApplication(pid), kAXWindowsAttribute) as? [AXUIElement]
        let result = windows?.first.map { readWindow($0).text }
        DispatchQueue.main.async {
            text = result
            finished = true
        }
    }
    // Our own window answers from the main thread, so keep that thread running while we read.
    let end = Date().addingTimeInterval(5)
    while !finished, Date() < end { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }
    window.close()
    if !finished { print("The real window did not answer in 5 seconds.") }
    check(
        text?.contains("Seven green lanterns") == true,
        "the reader finds text in a real window, got \(text ?? "nothing")")
    check(text?.contains("hunter") == false, "the reader never reads a password box")
}

/// Words from a picture can show a chat behind the window, so without "Include chats" they stay here, and so does what
/// was saved before this was noted.
func testPictureWordsStay() async throws {
    let store = newStore()
    let now = readTime("2026-12-25T12:00")!
    let day = ["from": "2026-12-25", "to": "2026-12-25"]
    let marks: [(String, Bool?)] = [("orange", false), ("purple", true), ("silver", nil)]
    for (place, (words, mark)) in marks.enumerated() {
        try store.save(
            Capture(
                date: now - 3600 + Double(place) * 60, app: "Google Chrome", bundleID: "com.google.Chrome",
                title: "Board \(place) - Google Chrome", url: "https://board\(place).example/",
                text: "Notes about \(words) lanterns", fromPicture: mark), image: nil)
    }

    func went(_ sending: ClaudeChoice) throws -> String {
        let library = try Library(store: store, memory: PeopleMemory(), blocked: [], sending: sending, now: now)
        return lookUp("search", ["words": "lanterns"], in: library)
            + library.things.indices.map { lookUp("open", ["id": "p\($0)"], in: library) }.joined()
    }

    func asked(_ tool: String, _ shares: Bool) throws -> String {
        try answer(
            tool: tool, arguments: tool == "search_history" ? ["query": "lanterns"] : day, store: store, blocked: [],
            sharesChats: shares, now: now)
    }
    for (name, without, with) in [
        ("Ask", try went(ClaudeChoice()), try went(ClaudeChoice(sendsChats: true))),
        ("a search", try asked("search_history", false), try asked("search_history", true)),
        ("a day", try asked("read_history", false), try asked("read_history", true)),
    ] {
        check(
            without.contains("orange") && !without.contains("purple") && !without.contains("silver"),
            "\(name): without chats, no words of a picture: \(without)")
        check(
            with.contains("orange") && with.contains("purple") && with.contains("silver"),
            "\(name): with chats, all: \(with)")
    }
    // A deleted question also leaves "What was asked". What was sent when stays.
    for text in ["what are lanterns", "who has the raft"] {
        try store.log(AIRequest(client: OnlineAI.claude.client, tool: "question", details: text, charactersSent: 7))
        try store.save(SavedAnswer(Answer(question: text, headline: "Lights."), blocked: [])!)
    }
    try store.log(AIRequest(client: "Another app", tool: "search_history", details: "lanterns"))
    try store.deleteAnswers(store.savedAnswers(hiding: []).first { $0.question == "what are lanterns" }!.id)
    check(
        try store.requests().map(\.details) == ["lanterns", "who has the raft", "A question that you deleted"]
            && store.requests().last?.charactersSent == 7, "one deleted: \(try store.requests().map(\.details))")
    try store.deleteAnswers()
    check(
        try store.requests().map(\.details) == [
            "lanterns", "A question that you deleted", "A question that you deleted",
        ], "all deleted: \(try store.requests().map(\.details))")
}
