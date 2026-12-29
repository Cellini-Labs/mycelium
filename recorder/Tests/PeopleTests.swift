// People, their names, and the same person in two apps.

import CryptoKit
import Foundation
import SQLite3

/// The list and the page say the same time, nobody has an empty name, and two with the same time stay in their order.
func testPeopleList() throws {
    let store = newStore()
    let old = Date(timeIntervalSince1970: 1_790_000_000)
    check(
        isVisible("Bo") && isVisible("🌱") && !isVisible(" \u{200E}\u{3164}") && !isVisible("\u{2800}"),
        "letters that nobody can see")
    var blank = Account(
        id: 1, service: "WhatsApp", key: "a", name: "\u{3164}", handle: "kite.fox", first: old, last: old)
    check(Person(id: blank.person, accounts: [blank]).name == "kite.fox", "the user name")
    blank.otherNames = ["Fox"]
    check(
        Person(id: blank.person, accounts: [blank]).name == "Fox" && blank.visibleName == "Fox",
        "your own nickname first")
    var memory = PeopleMemory()
    memory.accounts = (2...30).map {
        Account(id: $0, service: "WhatsApp", key: "\($0)", name: "P\($0)", first: old, last: old)
    }
    let order = memory.people.map(\.id)
    check((0..<20).allSatisfy { _ in memory.people.map(\.id) == order }, "the same order every time")
    memory.lastMessages = [9: old + 60]
    check(memory.people[0].name == "P9" && memory.people[0].lastMessage == old + 60, "the last message counts")
    check(try store.lastMessages(accounts: [], hiding: []).isEmpty, "no messages yet")
}

/// A second name that was accepted is kept with its messages, and names that wait do not stay for good.
func testSecondNames() throws {
    let store = newStore()
    func look(_ minute: Double, _ top: String, _ lines: [String]) throws {
        try store.save(whatsAppWeb("Contact", top, lines, minute: minute), image: nil)
        while try store.organise() {}
    }

    func all() throws -> [String] {
        let names = Dictionary(uniqueKeysWithValues: try store.people().accounts.map { ($0.id, $0.name) })
        return try store.everyMessage(hiding: []).sorted { $0.message.id < $1.message.id }.map {
            "\(names[$0.account]!): \($0.message.isMine ? "(you) " : "")\($0.message.text)"
        }
    }
    let own = ["Today", "Sammy:", "my own words", "12:01"]
    let other = ["Today", "Samuel Lee:", "mail me at lee@example.com", "13:01", "You:", "ok", "13:02 Read"]
    try look(0, "Sammy", own)
    try look(1, "Sammy", other)
    try look(3, "Sammy", other)
    check(
        try all() == ["Sammy: my own words", "Sammy: mail me at lee@example.com", "Sammy: (you) ok"],
        "accepted: \(try all())")
    let sammy = try store.people().accounts.first { $0.name == "Sammy" }!
    check(
        try sammy.secondNames == ["Samuel Lee"] && sammy.said == ["lee@example.com"]
            && (store.people().progress.namePairs ?? [:]).isEmpty, "\(sammy)")
    check(
        try store.everyMessage(hiding: []).map(\.message).sorted { $0.id < $1.id }.map(\.under) == [
            nil, "Samuel Lee", "Samuel Lee",
        ], "and the messages know it")
    try look(4, "Sammy", ["Today", "Samuel Lee:", "my own words", "12:01"])
    check(
        try store.everyMessage(hiding: []).map(\.message.under) == ["Samuel Lee", "Samuel Lee", "Samuel Lee"],
        "also one that was saved without it, and it stays one message")

    // The clock was a day ahead when the two names were first seen.
    let ahead = newStore()
    for minute in [1440.0, 0, 2] {
        try ahead.save(whatsAppWeb("Contact", "Sammy", other, minute: minute), image: nil)
        while try ahead.organise() {}
    }
    check(try ahead.everyMessage(hiding: []).count == 2, "a wrong clock does not make it wait for good")
    // Names that wait are forgotten when an app is blocked.
    let waiting = newStore()
    try waiting.save(whatsAppWeb("Contact", "Sammy", other), image: nil)
    while try waiting.organise() {}
    check(try waiting.people().progress.namePairs?.count == 1, "it waits")
    try waiting.forgetWaitingNames()
    check(try waiting.people().progress.namePairs == nil && waiting.people().progress.id > 0, "forgotten")
}

/// Days that were guessed before guesses were marked are marked once. Days that were seen, and today's in the app, are
/// not.
func testMarkedGuesses() throws {
    let key = SymmetricKey(size: .bits256)
    let store = newStore("old guesses", key: key)
    let both = ["Sam Lee:", "shall we fly kites", "13:01", "ok", "13:02"]
    try store.save(whatsAppWeb("Contact", "Sam Lee", ["Today"] + both), image: nil)
    try store.save(whatsAppWeb("Contact", "Sam Lee", both + ["at five", "13:40"], minute: 60), image: nil)
    try store.save(
        Capture(
            date: readTime("2026-03-02T15:10")!, app: "WhatsApp", bundleID: "net.whatsapp.WhatsApp", title: "",
            url: nil,
            text: "Messages in chat Sam Lee\nmessage, in the app, 15:01, Received from Sam Lee", fromPicture: false),
        image: nil)
    while try store.organise() {}
    func all() throws -> [ChatMessage] { try store.everyMessage(hiding: []).map(\.message).sorted { $0.id < $1.id } }
    let before = try all()
    check(
        before.map(\.isDayGuessed) == [nil, nil, true, nil] && before.allSatisfy { $0.sent != nil },
        "\(before.map { "\($0.text) \($0.time) \($0.isDayGuessed as Any)" })")
    // As the version before left it.
    var file: OpaquePointer?
    sqlite3_open(store.file.path, &file)
    func seal(_ value: some Encodable) throws -> String {
        "x'"
            + (try AES.GCM.seal(JSONEncoder().encode(value), using: key).combined!).map { String(format: "%02x", $0) }
            .joined() + "'"
    }
    for var one in before {
        one.isDayGuessed = nil
        sqlite3_exec(file, "UPDATE messages SET data = \(try seal(one)) WHERE id = \(one.id)", nil, nil, nil)
    }

    var progress = try store.people().progress
    progress.hasMarkedGuesses = nil
    sqlite3_exec(file, "UPDATE progress SET data = \(try seal(progress))", nil, nil, nil)
    sqlite3_close(file)
    check(try all().allSatisfy { $0.isDayGuessed == nil }, "none is marked")
    while try store.organise() {}
    let after = try all()
    check(after.map(\.isDayGuessed) == [nil, nil, true, nil], "only the guess is: \(after.map(\.isDayGuessed))")
    check(
        after.map(\.sent) == before.map(\.sent) && after.map(\.time) == before.map(\.time)
            && after.map(\.id) == before.map(\.id), "and nothing else changes")
}

/// An empty day leads to the last day with something on it, or nowhere.
func testLastThing() throws {
    let store = newStore()
    let now = readTime("2026-03-09T00:00")!
    func at(_ day: String, _ app: String) -> Capture {
        Capture(
            date: readTime(day + "T12:00")!, app: "Made-up", bundleID: app, title: "", url: nil,
            text: "words of \(day)", fromPicture: false)
    }
    check(try store.lastThing(before: now, hiding: []) == nil, "nothing is saved")
    for one in [at("2026-03-02", "test.a"), at("2026-03-05", "test.b"), at("2026-03-09", "test.a")] {
        try store.save(one, image: nil)
    }
    check(try store.lastThing(before: now, hiding: []).map(dayName) == "2026-03-05", "not the day itself")
    check(try store.lastThing(before: now, hiding: ["test.b"]).map(dayName) == "2026-03-02", "and not in a blocked app")
    check(
        try store.lastThing(before: readTime("2026-03-02T00:00")!, hiding: []) == nil,
        "the first day has none before it")
    // A day with only visits.
    let start = readTime("2026-03-07T12:00")!
    try store.save(
        ScreenDay(day: "2026-03-07"),
        visits: [
            Visit(
                app: "test.b", place: "app test.b", placeName: "Made-up", kind: .window, start: start, end: start + 600,
                seconds: 600)
        ])
    check(
        try store.lastThing(before: now, hiding: []).map(dayName) == "2026-03-07"
            && store.lastThing(before: now, hiding: ["test.b"]).map(dayName) == "2026-03-02",
        "a day with app time and no pictures")
}

func testPeople() throws {
    // Reading a chat
    let chat = conversation(
        in: whatsApp(
            "Lee, Sam",
            [
                "Your message, two", "lines, 14:05, Sent to Lee, Sam, Read",
                "message, see you, 22 December at 9:07 PM, Received from Lee, Sam",
                "Your photo, 14:06, Sent to Lee, Sam", "Compose message",
            ]))!
    check(
        chat.name == "Lee, Sam" && !chat.isGroup
            && chat.messages == [
                .init(text: "two\nlines", sender: nil, isMine: true, time: "14:05", sent: readTime("2026-03-01T14:05")),
                .init(
                    text: "see you", sender: "Lee, Sam", isMine: false, time: "22 December at 9:07 PM",
                    sent: readTime("2025-12-22T21:07")),
                .init(text: "photo", sender: nil, isMine: true, time: "14:06", sent: readTime("2026-03-01T14:06")),
            ], "a WhatsApp chat: \(chat)")
    let group = conversation(
        in: whatsApp("Kite club", ["message, wind!, 14:05, Received from Pim, Received in Kite club"]))!
    check(group.isGroup && group.messages[0].sender == "Pim", "a group: \(group)")
    let replies = conversation(
        in: whatsApp(
            "Sam",
            [
                "message, first, 14:01, Received from Sam", "Replying to You.", "message, ., 14:02, Received from Sam.",
                "Quoted message.", "the old one",
                "Replying to Sam.", "Your message, yes, 14:03, Sent to Sam, Read.", "Quoted message.", "first",
                "message, last, 14:04, Received from Sam",
            ]))!
    check(
        !replies.isGroup && replies.messages.map(\.text) == ["first", ".", "yes", "last"]
            && replies.messages.map(\.sender) == ["Sam", "Sam", nil, "Sam"],
        "a reply does not make a chat a group: \(replies)")
    let spelled = conversation(
        in: whatsApp(
            "+66 81 234 5678", ["message, hi, 14:02, Received from + 6 6,8 1,2 3 4,5 6 7 8.", "Quoted message.", "old"])
    )!
    check(!spelled.isGroup && spelled.messages.map(\.sender) == ["+66 81 234 5678"], "also from a number: \(spelled)")
    let named = conversation(
        in: whatsApp(
            "Kite club",
            [
                "Message from Maybe Pim, wind, now!, 14:05, Received in Kite club",
                "Photo from Ana, 14:06, Received in Kite club",
            ]))!
    check(
        named.isGroup && named.messages.map(\.sender) == ["Maybe Pim", "Ana"]
            && named.messages.map(\.text) == ["wind, now!", "Photo"], "names in a group: \(named)")
    check(
        conversation(in: example("Messages in chat Sam\nmessage, hi, 14:05, Received from Sam")) == nil,
        "only chat apps")
    let link = "Open the profile page of sam.lee"
    let direct = conversation(
        in: instagram(
            "Sam Lee 🌟", "sam.lee",
            [
                ("me.99", ["Fri 9:41 PM", "cooking.club Clip", "cooking.club", "Clip"]),
                ("sam.lee", [link, "hello", "there"]),
                ("sam.lee", ["Sat 10:00 AM", "Sam Lee 🌟 replied to you", "Clip", link, "looks good"]),
                ("me.99", ["You replied to Sam", "looks good", "it was"]),
                ("me.99", ["ok"]),
            ]))!
    check(
        direct.name == "Sam Lee 🌟" && direct.key == "sam.lee" && !direct.isGroup
            && direct.messages.map(\.text)
                == ["Reel by cooking.club", "hello\nthere", "looks good", "it was", "ok"],
        "an Instagram chat: \(direct)")
    check(
        direct.messages.map(\.isMine) == [true, false, false, true, true]
            && direct.messages.map { $0.sent.map(writeTime)?.prefix(16) }
                == [
                    "2026-02-27T21:41", "2026-02-27T21:41", "2026-02-28T10:00", "2026-02-28T10:00", "2026-02-28T10:00",
                ],
        "who and when: \(direct.messages)")
    let club = conversation(
        in: instagram("Kite club", nil, [("sam.lee", ["wind!"]), ("me.99", ["yes"]), ("ana.b", [])]))!
    check(
        club.isGroup && club.name == "Kite club" && club.messages.map(\.sender) == ["sam.lee", nil],
        "an Instagram group: \(club)")
    var nameless = instagram(
        instagramGroupButton, nil,
        [
            (
                "sam.lee",
                [
                    "Pinned message icon Pinned message preview Attachment", "Sat 10:00 AM",
                    "Message unavailable It was deleted.", "Message unavailable", "It was deleted.",
                ]
            ),
            (
                "me.99",
                ["not certain who", "You replied to Sam", "old", "kites Verified Clip", "kites", "Verified", "Clip"]
            ),
        ])
    let found = conversation(in: nameless)!
    check(
        found.isGroup && found.name == "Instagram group 77" && found.key == "77"
            && found.messages.map(\.text) == ["Message unavailable\nIt was deleted.", "Reel by kites"]
            && found.messages[0].sent != nil, "a group without a name: \(found)")
    nameless.url = "https://www.instagram.com/"
    check(conversation(in: nameless) == nil, "and without an address")
    // A small chat over the feed, where the first picture is somebody else's.
    let page = instagram("Sam Lee", "sam.lee", [("sam.lee", ["8:49 AM", "hello"]), ("me.99", ["hi"])]).text.split(
        separator: "\n"
    ).map(String.init)
    let start = page.firstIndex(of: link)!
    let rest = page.firstIndex(of: conversationLabels[1])!
    nameless.text = (["ana.b's profile picture", "ana.b", "Go back", link, "Sam Lee", "Expand"] + page[(rest + 1)...])
        .joined(separator: "\n")
    let small = conversation(in: nameless)
    check(
        start < rest && small?.name == "Sam Lee" && small?.key == "sam.lee" && small?.isGroup == false
            && small?.messages.map(\.isMine) == [false, true], "a small chat: \(small as Any)")
    check(isChat(nameless), "it counts as a chat for Include chats")
    nameless.text = "ana.b's profile picture\nana.b\nSuggested for you"
    check(!isChat(nameless) && conversation(in: nameless) == nil, "the feed alone does not")

    let web = conversation(
        in: whatsAppWeb(
            "Contact", "Sam Lee",
            [
                "25/2/2026", "Sam Lee:", "Quoted message", "You", "the old one", "Monday", "13:05", "You:", "Today",
                "13:06 Read", "Ingredients:", "eggs", "Edited13:07 Delivered",
                "Sam Lee:", "Missed voice call Click to call back 13:08", "Yesterday", "Sam Lee:", "Play voice message",
                "Voice message", "13:09", "reaction 👍. View reactions",
                "see you at", "14:00", "14:01", "3/2/2026", "You:", "two", "lines", "1:05 PM Sent",
            ]))!
    check(
        web.name == "Sam Lee" && web.key == "Sam Lee" && !web.isGroup
            && web.messages.map(\.text)
                == ["Monday", "Today", "Ingredients:\neggs", "Voice message", "see you at\n14:00", "two\nlines"],
        "a WhatsApp Web chat: \(web)")
    check(
        web.messages.map(\.isMine) == [false, true, true, false, false, true]
            && web.messages.map { $0.sent.map(writeTime)?.prefix(16) }
                == [
                    "2026-02-25T13:05", "2026-02-25T13:06", "2026-02-25T13:07", "2026-03-01T13:09", "2026-03-01T14:01",
                    "2026-02-03T13:05",
                ],
        "who and when: \(web.messages)")
    let web2 = whatsAppWeb(
        "Contact", "+66 81 234 5678",
        ["hi", "13:05", "yes", "13:06 Sent", "3/2/2026", "+ 6 6,8 1,2 3 4,5 6 7 8:", "ok", "13:07"])
    let cut = conversation(in: web2)!
    check(
        cut.key == "+66812345678" && !cut.isGroup && cut.messages.map(\.isMine) == [false, true, false]
            && cut.messages.allSatisfy { $0.sent == nil },
        "no day is guessed: \(cut)")
    check(conversation(in: whatsAppWeb("Contact", "Sam", [], minute: 0))?.messages == [], "an empty chat")
    var mixed = whatsAppWeb("Contact", "Sam", ["Sam:", "hi", "13:05"])
    mixed.text += "\nh1 there\n13:05"
    check(conversation(in: mixed)?.messages.map(\.text) == ["hi"], "words from the picture are not a message")
    for (bundleID, isPrivate) in [
        (whatsAppWebApp, false), ("com.brave.Browser.app.test", false), ("com.google.Chrome", true),
        ("com.microsoft.edgemac", true),
    ] {
        check(isPrivateWindow(bundleID: bundleID, title: "") == isPrivate, "without a title: \(bundleID)")
    }
    let details = "Open chat details for "
    let pim = "+66 81 234 5678"
    let kitesPage = whatsAppWeb(
        "Group", "Kite club",
        [
            "whose is this", "12:59", "mine, cut off", "13:00 Read", "Today", details + "Maybe Pim \(pim)", "Maybe Pim",
            pim, "wind!", "13:05", "Sam Lee:", "13:06",
            details + "Sam Lee", "Sam Lee", "Quoted message", "Maybe Pim", "~", "Pim", pim, "wind!", "where?", "13:07",
            "Sam Lee", "Quoted message", "You", "the old one", "yes", "13:08",
            "reaction 👍, 🙏, 2 in total. View reactions", "👍", "🙏", "2", "👍", "13:08", "Yesterday", "You:",
            "Quoted message", "Sam Lee", "where?", "at the beach", "13:09 Delivered",
            "not certain", "13:10", details + "Sam Lee", details + "Lee, Ana", "Lee, Ana", "Quoted message", "Sam Lee",
            "nothing new", "13:11", "Reactions \u{2764} 2 in total. View reactions", "\u{2764}\u{FE0F}", "2", "ok",
            "@Sam Lee", "@", "Sam Lee", "13:12",
        ])
    let kites = conversation(in: kitesPage)!
    check(
        kites.isGroup && kites.name == "Kite club"
            && kites.messages.map(\.text)
                == ["mine, cut off", "wind!", "Sam Lee:", "where?", "yes", "👍", "at the beach", "ok\n@Sam Lee"],
        "a WhatsApp Web group: \(kites)")
    check(
        kites.messages.map(\.sender) == [nil, pim, pim, "Sam Lee", "Sam Lee", "Sam Lee", nil, "Lee, Ana"]
            && kites.messages.map(\.isMine)
                == [true, false, false, false, false, false, true, false],
        "who wrote it in a group: \(kites.messages)")
    check(
        kites.messages.map { $0.sent.map(writeTime)?.prefix(16) }
            == [
                nil, "2026-03-02T13:05", "2026-03-02T13:06", "2026-03-02T13:07", "2026-03-02T13:08", "2026-03-02T13:08",
                "2026-03-01T13:09", "2026-03-01T13:12",
            ], "when: \(kites.messages)")
    // The window can be cut off anywhere, so no part of a chat may crash the app.
    let bare = whatsAppWeb("Group", "Kite club", ["13:05"])
    check(conversation(in: bare)?.messages == [], "a time without a message above it")
    for whole in [
        kitesPage, bare, web2, instagram("Sam Lee", "sam.lee", [("sam.lee", ["blue boats"])], minute: 7),
        whatsApp("Kite club", ["message, wind!, 14:08, Received from Sam Lee, Received in Kite club"], minute: 8),
    ] {
        let lines = whole.text.components(separatedBy: "\n")
        for from in lines.indices {
            for to in from..<lines.count {
                var part = whole
                part.text = lines[from...to].joined(separator: "\n")
                _ = conversation(in: part)
                part.text = (lines[..<from] + lines[to...]).joined(separator: "\n")
                _ = conversation(in: part)
            }
        }
    }
    check(
        conversation(in: whatsAppWeb("Contact", "Sam", ["Sam:", "๒/๓/๒๕๖๙", "๑๓:๐๕"])) != nil
            && findWhen(in: "call at 14:๐๕", said: readTime("2026-03-02T09:00")!, seen: Date())?.date
                == readTime("2026-03-02T14:05"),
        "Thai numbers")
    var unknown = whatsAppWeb("Channel", "Kite club", ["Sam:", "wind!", "13:05"])
    check(
        isChat(unknown) && conversation(in: unknown) == nil,
        "WhatsApp Web is a chat for the switch, and a page with other labels is not guessed")
    unknown.url = nil
    check(isChat(unknown), "also if its address is missing")
    check(
        windowText([
            ("WhatsApp", .main), ("Lee", .clutter), ("from the list", .clutter), ("Contact info Sam Lee", .clutter),
            ("Sam Lee", .clutter), ("hello", .main), ("13:05", .main),
        ]).main
            == "Contact info Sam Lee\nSam Lee\nhello\n13:05",
        "the name of the chat is kept, and the list of chats is not")

    // The time at the end of a label. Seen on Monday 2 March 2026 at 14:00.
    let seen = readTime("2026-03-02T14:00")!
    for (label, words, sent) in [
        ("hi, 13:05", "hi", "2026-03-02T13:05"), ("hi, 1:05 PM", "hi", "2026-03-02T13:05"),
        ("hi, 12:05 AM", "hi", "2026-03-02T00:05"),
        ("hi, 23:59", "hi", "2026-03-01T23:59"), ("hi, 25 December BE at 20:14", "hi", "2025-12-25T20:14"),
        ("hi, 25 December 2568 BE at 20:14", "hi", "2025-12-25T20:14"),
        ("hi, 25 December BE 2567 at 20:14", "hi", "2024-12-25T20:14"),
        ("hi, December 25, 2024 at 8:14 PM", "hi", "2024-12-25T20:14"),
        ("hi, 25 Dec 2024, 20:14", "hi", "2024-12-25T20:14"),
        ("hi, Friday, 27 February at 20:14", "hi", "2026-02-27T20:14"),
        ("hi, Friday at 20:14", "hi", "2026-02-27T20:14"),
        ("hi, Yesterday at 13:00", "hi", "2026-03-01T13:00"),
        ("hi, Ramadan 1, 1447 AH at 7:00 PM", "hi", "2026-02-18T19:00"),
        ("lunch, 25 December, 13:05", "lunch, 25 December", "2026-03-02T13:05"),
        ("two\nlines, 1 March at 13:05", "two\nlines", "2026-03-01T13:05"),
        ("we met at 13:05", "we met at 13:05", nil), ("13:05", "", "2026-03-02T13:05"),
        ("25 December BE at 20:14", "", "2025-12-25T20:14"),
    ] as [(String, String, String?)] {
        let found = splitTime(label, seen: seen)
        check(found.text == words && found.sent == sent.flatMap { readTime($0) }, "\(label): \(found)")
    }

    // Clues
    func account(_ name: String, said: Set<String> = [], in service: String = "WhatsApp") -> Account {
        Account(service: service, key: name, name: name, said: said, first: Date(), last: Date())
    }
    for (a, b, similar) in [
        ("Sam Lee", "sam.lee", true), ("samlee", "Sam Lee", true), ("Sam L", "Sam Lee", true),
        ("Lee Sam", "Sam Lee", true),
        ("สมชาย ใจดี", "สมชาย ใจดี", true), ("Sam", "Sam", false), ("Sam", "Sam Lee", false),
        ("Sam Lim", "Sam Lee", false),
        ("S L", "Sam Lee", false), ("🎈", "Sam Lee", false),
    ] {
        check((clue(account(a), account(b)) != nil) == similar, "similar? \(a) and \(b)")
    }
    for (a, b, reason) in [
        ("Nandi", "Nandi 🎀", sameFirstName), ("nandi insta", "Nandi whatsapp", sameFirstName),
        ("Nandi", "nandi_22", sameFirstName),
        ("Nandi", "Nandi Rao", sameFirstName), ("Nandi Rao", "nandi.rao", "similar names"), ("Nandi", "Nando", nil),
        ("Shop 1", "Shop 2", nil), ("Kite Shop 1", "Kite Shop 2", nil),
        ("Kite Shop 1", "Kite Shop 1 🎀", "similar names"), ("Kite Shop", "Kite Shop 2", "similar names"),
    ] {
        check(clue(account(a), account(b, in: "Instagram")) == reason, "in two apps: \(a) and \(b)")
        check(reason != sameFirstName || clue(account(a), account(b)) == nil, "but not in one app")
    }
    check(
        contactDetails(in: "call +66 81 234 5678 or 081-234-5678, Me@Example.com") == [
            "+66812345678", "0812345678", "me@example.com",
        ]
            && contactDetails(in: "on 2026-03-02 at 14:05 for 1,250,000").isEmpty, "phone numbers and emails")
    check(
        clue(account("+66 81 234 5678"), account("Sam", said: ["0812345678"])) != nil, "a number in a message is a clue"
    )
    check(account("081 234 5678").proofs.isEmpty && account("+66 81 234 5678").proofs.count == 1, "but not proof")

    // Many contacts with names that are alike
    let crowd = (0..<300).map { number in
        var one = account(
            "Sam \(["Lee", "Lim", "Park", "Diaz"][number % 4]) \(number + 1000)",
            in: number % 2 == 0 ? "WhatsApp" : "Instagram")
        one.id = Int64(number + 1)
        return one
    }
    let started = Date()
    let asks = crowd.questions.count
    let took = Date().timeIntervalSince(started)
    print("Looking for the same person among 300 accounts took \(Int(took * 1000)) ms, \(asks) questions.")
    check(took < 3, "normally a tenth of a second, and much slower on a busy Mac")

    // The bookmark
    let key = SymmetricKey(size: .bits256)
    let store = newStore("people", key: key)
    try store.save(
        whatsApp("Sam Lee", ["message, green lanterns, 14:05, Received from Sam Lee"], minute: 5), image: nil)
    var note = example("not a chat")
    note.date = readTime("2026-03-02T14:05")!
    try store.save(note, image: nil)
    check(try store.people().waiting == 2 && store.people().accounts.isEmpty, "everything starts as waiting")
    while try store.organise(atMost: 1) {}
    check(try store.people().waiting == 0 && store.people().accounts.map(\.name) == ["Sam Lee"], "then it is organised")
    try store.save(
        whatsApp(
            "Sam Lee",
            [
                "message, green lanterns, 14:05, Received from Sam Lee",
                "Your message, red kites, 14:06, Sent to Sam Lee",
            ],
            minute: 6), image: nil)
    try store.save(instagram("Sam Lee", "sam.lee", [("sam.lee", ["blue boats"])], minute: 7), image: nil)
    try store.save(
        whatsApp(
            "Kite club",
            [
                "message, wind!, 14:08, Received from Sam Lee, Received in Kite club",
                "Your message, coming, 14:08, Sent to Kite club",
            ],
            minute: 8), image: nil)

    let now = readTime("2026-03-02T15:00")!
    func ask(_ arguments: [String: Any], blocked: Set<String> = []) throws -> String {
        try answer(
            tool: "person_memory", arguments: arguments, store: store, blocked: blocked, sharesChats: true, now: now)
    }
    // Before organising, the answer combines both: memory for the old, saved moments for the rest.
    var text = try ask(["name": "sam"])
    check(
        text.contains("green lanterns") && text.contains(#""chat_moments":3"#) && text.contains("blue boats")
            && !text.contains("Nobody") && text.contains(#""organised_up_to":"2026-03-02T14:05"#),
        "half organised: \(text)")
    check(
        (try? answer(tool: "person_memory", arguments: ["name": "sam"], store: store, blocked: [], now: now)) == nil,
        "only with Include chats")

    // A capture that cannot be saved into the memory must still be waiting afterwards.
    var broken: OpaquePointer?
    sqlite3_open(store.file.path, &broken)
    sqlite3_exec(
        broken, "CREATE TRIGGER stop BEFORE INSERT ON progress BEGIN SELECT RAISE(ABORT, 'made up'); END", nil, nil, nil
    )
    check((try? store.organise()) == nil, "saving fails")
    check(
        try store.people().waiting == 3 && store.people().accounts.count == 1
            && store.messages(accounts: [1]).count == 1,
        "nothing is marked done, and nothing is half saved")
    sqlite3_exec(broken, "DROP TRIGGER stop", nil, nil, nil)
    sqlite3_close(broken)

    while try store.organise() {}
    var accounts = try store.people().accounts
    check(
        accounts.map { "\($0.service) \($0.name) \($0.isGroup)" } == [
            "WhatsApp Sam Lee false", "Instagram Sam Lee false", "WhatsApp Kite club true",
        ],
        "accounts stay separate: \(accounts)")
    check(
        try store.messages(accounts: [1]).map(\.text) == ["wind!", "red kites", "green lanterns"],
        "no copies, and group messages go to the sender")
    check(
        Set(accounts.map(\.person)).count == 3 && accounts.questions.map(\.clue) == ["similar names"],
        "asked, not linked")

    // The next day WhatsApp adds the date. It is still the same message.
    try store.save(
        whatsApp(
            "Sam Lee",
            [
                "message, green lanterns, 2 March BE at 14:05, Received from Sam Lee",
                "message, green lanterns, 14:05, Received from Sam Lee",
            ], minute: 24 * 60 + 10), image: nil)
    while try store.organise() {}
    check(
        try store.messages(accounts: [1]).map { "\($0.text) \(writeTime($0.date).prefix(16))" }
            == [
                "green lanterns 2026-03-03T14:05", "wind! 2026-03-02T14:08", "red kites 2026-03-02T14:06",
                "green lanterns 2026-03-02T14:05",
            ], "one copy for each day, last sent first: \(try store.messages(accounts: [1]))")

    // After the rules change, messages are read again from the saved moments. Wrong copies go, and links and moments
    // stay.
    let before = try store.messages(accounts: [1]).map(\.text)
    let moments = try store.search("").count
    func seal(_ value: some Encodable) throws -> String {
        try "x'"
            + AES.GCM.seal(JSONEncoder().encode(value), using: key).combined!.map { String(format: "%02x", $0) }
            .joined() + "'"
    }
    try store.editAccounts { $0.join(1, 2, because: "you said so") }
    var direct2: OpaquePointer?
    sqlite3_open(store.file.path, &direct2)
    var wrong = ChatMessage(
        text: "red kites, 2 March BE at", isMine: true, chat: nil, time: "14:06",
        seen: readTime("2026-03-02T14:00")! + Double(24 * 60 + 10) * 60, app: "net.whatsapp.WhatsApp")
    sqlite3_exec(
        direct2, "INSERT INTO messages (account, mark, data) VALUES (1, x'01', \(try seal(wrong)))", nil, nil, nil)
    wrong.text = "its moment is gone"
    wrong.seen = readTime("2026-01-01")!
    sqlite3_exec(
        direct2, "INSERT INTO messages (account, mark, data) VALUES (1, x'02', \(try seal(wrong)))", nil, nil, nil)
    var old = try store.people().progress
    old.version = 1
    sqlite3_exec(direct2, "UPDATE progress SET data = \(try seal(old))", nil, nil, nil)
    sqlite3_close(direct2)
    check(
        try store.messages(accounts: [1]).count == before.count + 2 && store.people().waiting == moments,
        "everything waits again")
    try store.editAccounts { $0[0].isGroup = true }  // as a reply did before version 6
    while try store.organise() {}
    check(
        try store.messages(accounts: [1]).map(\.text) == before + ["its moment is gone"],
        "read again: \(try store.messages(accounts: [1]).map(\.text))")
    let relinked = try store.people().accounts
    check(relinked.map(\.isGroup) == [false, false, true], "what is a group is found again")
    check(
        try relinked[0].person == relinked[1].person && relinked.count == 3 && store.search("").count == moments,
        "links and moments stay")
    try store.editAccounts {
        $0.separate(2)
        $0.askAgain(2)
    }

    // Yes, undo, no, ask again
    try store.editAccounts { $0.join(1, 2, because: "you said so") }
    text = try ask(["name": "sam"])
    check(
        text.contains("red kites") && text.contains("blue boats") && text.contains(#""chat_moments":0"#)
            && text.components(separatedBy: "\"accounts\"").count == 2, "one person, both apps: \(text)")
    check(try !ask(["name": "sam"], blocked: ["net.whatsapp.WhatsApp"]).contains("kites"), "a blocked app is hidden")
    check(try !ask(["name": "sam", "from": "2026-03-02T14:07"]).contains("red kites"), "the period is kept")
    check(try ask([:]).contains("Kite club") && !ask([:]).contains("wind!"), "without a name: only the list")
    try store.editAccounts { $0.separate(2) }
    accounts = try store.people().accounts
    check(Set(accounts.map(\.person)).count == 3 && accounts.questions.isEmpty, "undone, and not asked again")
    check(try store.messages(accounts: [2]).map(\.text) == ["blue boats"], "each account kept its own messages")
    accounts.join(1, 2, because: "a mistake")
    check(accounts[0].person != accounts[1].person, "kept apart")
    accounts.askAgain(1)
    check(accounts.questions.count == 1, "can be asked again")

    // Combining by hand overrules an earlier no, and joins everyone on both sides.
    var four = ["Ann", "Bob", "Cat", "Dan"].map { account($0) }
    for index in four.indices { four[index].id = Int64(index + 1) }
    four.combine(1, 2)
    four.combine(3, 4)
    four.keepApart(2, 3)
    four.combine(1, 4)
    check(Set(four.map(\.person)).count == 1 && four[3].link?.reason == "you combined them", "all four are one person")
    four.separate(3)
    check(Set(four.map(\.person)).count == 2 && four[2].person != four[0].person, "and one can leave again")

    // Strong proof links by itself, unless you said no.
    func proven(_ apart: Bool) -> [Account] {
        var all = [account("+66 81 234 5678"), account("+66812345678"), account("Pim")]
        for index in all.indices { all[index].id = Int64(index + 1) }
        if apart { all.keepApart(1, 2) }
        all.joinIfProven(2)
        return all
    }
    let linked = proven(false)
    let apart = proven(true)
    check(
        linked[0].person == linked[1].person && linked[1].link != nil && linked[2].person != linked[0].person,
        "the same number")
    check(apart[0].person != apart[1].person, "your no wins")
    // Two people who share a number are only asked about.
    for (one, other, isLinked) in [
        ("Sam +66 81 234 5678", "Pim +66 81 234 5678", false), ("Sam +66 81 234 5678", "+66 81 234 5678", true),
        ("Sam Lee home@example.com", "Sam home@example.com", false),
        ("Sam Lee home@example.com", "Lee Sam home@example.com", true),
    ] {
        var two = [account(one), account(other)]
        for index in two.indices { two[index].id = Int64(index + 1) }
        two.joinIfProven(2)
        check(
            (two[0].person == two[1].person) == isLinked && two.questions.count == (isLinked ? 0 : 1),
            "shared: \(one) and \(other)")
    }
    // Two contacts in one app can be combined by hand, and taken apart.
    var pair = [account("Sam"), account("Sam work")]
    for index in pair.indices { pair[index].id = Int64(index + 1) }
    pair.combine(1, 2)
    check(pair[0].person == pair[1].person, "two contacts in the same app")
    pair.separate(2)
    check(pair[0].person != pair[1].person && pair.questions.isEmpty, "and undone")
    // The real name wins over a user name, whichever came first.
    for (names, shown) in [
        (["omar_k", "Omar Khalil"], "Omar Khalil"), (["Omar Khalil", "omar_k"], "Omar Khalil"),
        (["omar.k7", "Omar"], "Omar"), (["Sam", "Sam Lee"], "Sam"),
        (["omar_k", "+66 81 234 5678"], "omar_k"), (["+66 81 234 5678", "omar_k", "Omar Khalil"], "Omar Khalil"),
        (["omar_k"], "omar_k"),
    ] {
        check(Person(id: UUID(), accounts: names.map { account($0) }).name == shown, "called \(shown): \(names)")
    }

    var plain = account("omar")
    plain.handle = "omar"
    check(
        Person(id: UUID(), accounts: [plain, account("Omar Khalil")]).name == "Omar Khalil", "a user name without signs"
    )
    let khalil = Person(id: UUID(), accounts: ["omar_k", "Omar Khalil", "the_real_omar"].map { account($0) })
    let other = Person(id: UUID(), accounts: [account("omar_k")])
    check(
        [khalil].with(chat: "omar_k")?.id == khalil.id && [khalil].with(chat: "Omar Khalil")?.id == khalil.id
            && [khalil].with(chat: "Omar") == nil && [khalil].with(chat: nil) == nil,
        "a chat opens the person by the name of any account")
    check(
        [khalil, other].with(chat: "omar_k")?.id == other.id && khalil.moreNames == ["omar_k"],
        "who is shown with that name comes first: \(khalil.moreNames)")
    // Three accounts: a no between two of them also stops a link through the third.
    var three = [account("Sam Lee"), account("Sam Lee"), account("Sam Lee")]
    for index in three.indices { three[index].id = Int64(index + 1) }
    three.keepApart(1, 3)
    three.join(1, 2, because: "yes")
    three.join(2, 3, because: "yes")
    check(three[0].person == three[1].person && three[2].person != three[0].person, "a no is never overruled")

    for file in try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
    where file.lastPathComponent.hasPrefix("people") {
        let bytes = try Data(contentsOf: file)
        for word in ["lanterns", "Sam Lee", "Kite", "Instagram"] {
            check(bytes.range(of: Data(word.utf8)) == nil, "\(word) must not be readable in the file")
        }
    }

    // Captures saved by the version before this one.
    let older = #"{"date":700000000,"app":"Example","bundleID":"test.example","title":"T","text":"old words"}"#
    check(
        try JSONDecoder().decode(Capture.self, from: Data(older.utf8)).text == "old words",
        "older recordings still open")
}

func testMentions() throws {
    let store = newStore("mentions")
    func save(_ chat: String, _ lines: [String], _ minute: Double) throws {
        try store.save(whatsApp(chat, lines, minute: minute), image: nil)
    }
    try save(
        "Lysa", ["message, I am Lysa, 13:00, Received from Lysa", "Your message, hi Lysa, 13:01, Sent to Lysa"], 0)
    try save(
        "Mp4 Finch",
        [
            "Your message, did you see lysa's new hat?, 13:10, Sent to Mp4 Finch",
            "message, Lysat is a place, 13:11, Received from Mp4 Finch",
            "message, LYSA is late, 13:12, Received from Mp4 Finch",
        ], 1)
    try save(
        "Kite club",
        [
            "message, ask Lysa, 13:20, Received from Pim, Received in Kite club",
            "message, me again, 13:21, Received from Lysa, Received in Kite club",
        ], 2)
    try save("Will Rose", ["message, hello, 13:30, Received from Will Rose"], 3)
    try save(
        "Pim",
        [
            "message, will you come, 13:31, Received from Pim", "message, ask Will, 13:32, Received from Pim",
            "message, will rose says yes, 13:33, Received from Pim", "message, the mp4 is on, 13:34, Received from Pim",
            "message, mp4 finch called, 13:35, Received from Pim",
        ], 4)
    try store.save(instagram("Lysa K", "lysa.k", [("lysa.k", ["Lysa here"])], minute: 5), image: nil)
    let now = readTime("2026-03-02T15:00")!
    func ask(_ mentions: Bool, blocked: Set<String> = []) throws -> String {
        try answer(
            tool: "person_memory", arguments: ["name": "lysa", "include_mentions": mentions], store: store,
            blocked: blocked, sharesChats: true, now: now)
    }

    func testAnswers(_ when: String) throws {
        let without = try ask(false)
        let with = try ask(true)
        check(
            without.contains("I am Lysa") && without.contains("me again") && !without.contains("new hat")
                && !without.contains("late")
                && !without.contains("Mp4") && !without.contains("ask Lysa") && !without.contains("mentioned_by"),
            "\(when), mentions stay out: \(without)")
        check(
            with.contains("new hat") && with.contains("Mp4 Finch") && with.contains("mentioned_by_others"),
            "\(when), unless asked for: \(with)")
    }
    try testAnswers("while waiting")
    while try store.organise() {}
    try testAnswers("once organised")
    check(
        try !ask(true, blocked: ["net.whatsapp.WhatsApp"]).contains("new hat"), "mentions from a blocked app are hidden"
    )

    func mentions(_ name: String) throws -> [Mention] {
        let memory = try store.people()
        return try store.mentions(
            of: memory.people.first { $0.accounts.contains { $0.name == name } }!, accounts: memory.accounts)
    }

    func lines(_ name: String) throws -> [String] {
        try mentions(name).map { "\($0.message.text) | \($0.speaker ?? "you") | \($0.chat.name) | \($0.certainty)" }
    }
    let about = [
        "ask Lysa | Pim | Kite club | possible", "LYSA is late | Mp4 Finch | Mp4 Finch | possible",
        "did you see lysa's new hat? | you | Mp4 Finch | possible",
    ]
    check(try lines("Lysa").suffix(3) == about[...], "whose chat it was: \(try lines("Lysa"))")
    check(
        try lines("Will Rose") == ["will rose says yes | Pim | Pim | possible", "ask Will | Pim | Pim | possible"],
        "ordinary words: \(try lines("Will Rose"))")
    check(
        try lines("Mp4 Finch") == ["mp4 finch called | Pim | Pim | possible"],
        "a name with a number: \(try lines("Mp4 Finch"))")
    check(try lines("Lysa").count == 3, "a chat with another Lysa is about that one: \(try lines("Lysa"))")

    // Combining and separating carry the mentions along, with your answers.
    let ids = try store.people().accounts
    let first = ids.first { $0.name == "Lysa" }!.id
    let second = ids.first { $0.name == "Lysa K" }!.id
    let keys = try mentions("Lysa").map(\.key)
    try store.editAccounts {
        $0.decide(keys[0], about: [first], false)
        $0.decide(keys[1], about: [first], true)
        $0.combine(second, first)
    }
    check(
        try lines("Lysa K") == ["LYSA is late | Mp4 Finch | Mp4 Finch | yours", about[2]],
        "after combining: \(try lines("Lysa K"))")
    try store.editAccounts { $0.separate(second) }
    check(
        try lines("Lysa") == ["LYSA is late | Mp4 Finch | Mp4 Finch | yours", about[2]] && lines("Lysa K") == about,
        "after separating: \(try lines("Lysa K"))")
    try store.editAccounts { $0.decide(keys[0], about: [first], nil) }
    check(try lines("Lysa").count == 3, "a removed one can come back")
    check(
        try store.messages(accounts: [first]).map(\.text) == ["me again", "hi Lysa", "I am Lysa"],
        "own messages never change")

    // Thai names are found inside running text.
    check(
        NameSearch([Account(service: "", key: "", name: "สมชาย", first: now, last: now)]).hasFirstName(
            "เมื่อวานเจอสมชายที่ตลาด"), "Thai")

    // A message seen first without its time, then with it, is one message.
    let direct = newStore()
    try direct.save(instagram("Sam", "sam.lee", [("sam.lee", ["hello"])], minute: 1), image: nil)
    try direct.save(instagram("Sam", "sam.lee", [("sam.lee", ["1:30 PM", "hello"])], minute: 2), image: nil)
    try direct.save(instagram("Sam", "sam.lee", [("sam.lee", ["hello"])], minute: 3), image: nil)
    try direct.save(
        instagram("Kite club", nil, [("sam.lee", ["wind!"]), ("me.99", []), ("ana.b", [])], minute: 4), image: nil)
    while try direct.organise() {}
    let accounts = try direct.people().accounts
    check(
        accounts.map(\.name) == ["Sam", "Kite club"], "the same user name in a group is the same account: \(accounts)")
    check(
        try direct.messages(accounts: [1]).map { "\($0.text) \($0.sent != nil)" } == ["wind! false", "hello true"],
        "one hello")
}

func testNicknames() throws {
    let store = newStore("nicknames")
    let now = readTime("2026-03-02T15:00")!
    func save(_ chat: String, _ lines: [String], _ minute: Double) throws {
        try store.save(whatsApp(chat, lines, minute: minute), image: nil)
    }
    try save("Lysa Lim", ["message, I am here, 13:00, Received from Lysa Lim"], 0)
    try save(
        "Pim",
        [
            "message, Lilo's new hat, 13:10, Received from Pim", "message, lilox is a place, 13:11, Received from Pim",
            "message, my mum called, 13:12, Received from Pim", "message, ask Bear, 13:13, Received from Pim",
            "message, will you come, 13:14, Received from Pim",
        ], 1)
    try save("Will Rose", ["message, hello, 13:20, Received from Will Rose"], 2)
    try store.save(instagram("Bear", "bear.k", [("bear.k", ["ask lilo"])], minute: 3), image: nil)
    while try store.organise() {}
    func id(_ name: String) throws -> Int64 { try store.people().accounts.first { $0.name == name }!.id }
    let (lysa, pim, will, bear) = try (id("Lysa Lim"), id("Pim"), id("Will Rose"), id("Bear"))
    func person(_ id: Int64) throws -> Person {
        try store.people().people.first { $0.accounts.contains { $0.id == id } }!
    }

    func lines(_ id: Int64) throws -> [String] {
        try store.mentions(of: person(id), accounts: store.people().accounts).map {
            "\($0.message.text) | \($0.certainty)"
        }.sorted()
    }

    func ask(_ name: String, mentions: Bool = false) throws -> String {
        try answer(
            tool: "person_memory", arguments: ["name": name, "include_mentions": mentions], store: store, blocked: [],
            sharesChats: true, now: now)
    }
    check(try lines(lysa) == [] && !ask("lilo").contains("I am here"), "unknown before it is added")

    // Adding one looks through what is already saved.
    try store.editAccounts {
        $0.addName("  Lilo ", to: [lysa])
        $0.addName("LILO", to: [lysa])
        $0.addName("🐻 7", to: [lysa])
    }
    check(try person(lysa).otherNames == ["Lilo"], "tidy, once, and with letters: \(try person(lysa).otherNames)")
    check(
        try lines(lysa) == ["Lilo's new hat | possible", "ask lilo | possible"],
        "found in old chats: \(try lines(lysa))")
    check(
        try person(lysa).isFound(by: ["lilo"]) && person(lysa).isFound(by: ["lilo", "lim"])
            && !person(pim).isFound(by: ["lilo"]), "search")
    let plain = try ask("lilo")
    let full = try ask("lilo", mentions: true)
    check(
        plain.contains("I am here") && plain.contains("other_names") && !plain.contains("new hat"),
        "Claude finds the person, without mentions: \(plain)")
    check(full.contains("new hat") && full.contains("possible"), "and with them when asked: \(full)")

    // Everyday words, and a name that two people have, are only possible.
    try store.editAccounts {
        $0.addName("mum", to: [lysa])
        $0.addName("bear", to: [lysa])
        $0.addName("Will", to: [will])
    }
    check(
        try lines(lysa) == [
            "Lilo's new hat | possible", "ask Bear | possible", "ask lilo | possible", "my mum called | possible",
        ], "possible: \(try lines(lysa))")
    check(try lines(will) == [], "adding Will does not find every will: \(try lines(will))")
    try store.editAccounts { $0.addName("Lilo", to: [pim]) }
    check(
        try lines(lysa).contains("ask lilo | possible") && !lines(lysa).contains { $0.hasPrefix("Lilo's") },
        "Pim's chat is about that one: \(try lines(lysa))")
    try store.editAccounts {
        $0.removeName("lilo", from: [pim])
        $0.removeName("mum", from: [lysa])
    }

    // Asking, combining, separating and removing.
    check(
        try store.people().accounts.questions.map(\.clue) == ["you also call Lysa Lim “bear”"],
        "it asks: \(try store.people().accounts.questions.map(\.clue))")
    try store.editAccounts {
        $0.combine(lysa, bear)
        $0.addName("Lim Lim", to: [lysa, bear])
    }
    check(
        try person(bear).id == person(lysa).id && person(bear).otherNames == ["Lilo", "bear", "Lim Lim"],
        "one person, all names")
    try store.editAccounts { $0.separate(bear) }
    check(
        try person(bear).otherNames == ["Lim Lim"] && person(lysa).otherNames.count == 3
            && store.people().accounts.questions.isEmpty, "each keeps its names")
    try store.editAccounts { $0.removeName("Lilo", from: [lysa]) }
    check(
        try lines(lysa) == ["ask Bear | possible"] && !ask("lilo").contains("I am here"),
        "gone again: \(try lines(lysa))")

    // Moments that still wait are found by nickname too.
    try store.editAccounts { $0.addName("Lilo", to: [lysa]) }
    try save("Lysa Lim", ["message, just now, 13:50, Received from Lysa Lim"], 10)
    try save("Pim", ["message, Lysa Lim is late, 13:51, Received from Pim"], 11)
    let waiting = try ask("lilo")
    let waitingAll = try ask("lilo", mentions: true)
    check(
        waiting.contains("just now") && !waiting.contains("is late") && waitingAll.contains("is late"),
        "waiting: \(waiting) \(waitingAll)")

    func search(_ name: String, taken: Set<String> = []) -> NameSearch {
        var accounts = [Account(id: 1, service: "", key: "", name: "Tom", first: now, last: now)]
        accounts.addName(name, to: [1])
        return NameSearch(accounts, taken: taken)
    }
    check(
        search("Lysa's brother").hasOtherName("lysa's brother came")
            && search("mp4 finch").hasOtherName("the Mp4 Finch"), "more words")
    check(
        !search("my brother").hasOtherName("my brother") && search("my brother").hasFirstName("my brother"),
        "anybody's brother")
    check(search("นก").hasFirstName("เจอนกที่ตลาด") && !search("k").hasFirstName("k"), "Thai, and one letter")
    // Accounts saved by an earlier version have no such list.
    var old =
        try JSONSerialization.jsonObject(with: JSONEncoder().encode(store.people().accounts.first { $0.id == pim }!))
        as! [String: Any]
    old["otherNames"] = nil
    check(
        try JSONDecoder().decode(Account.self, from: JSONSerialization.data(withJSONObject: old)).otherNames == nil,
        "older accounts open")
}

func testDetails() throws {
    // Thursday 24 December 2026, 20:14.
    func at(_ day: Int, _ month: Int, _ hour: Int = 0, _ minute: Int = 0, year: Int = 2026) -> Date {
        Calendar(identifier: .gregorian).date(
            from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
    }
    let said = at(24, 12, 20, 14)
    for (text, date, hasTime) in [
        ("due 12 January", at(12, 1, year: 2027), false), ("by January 12th", at(12, 1, year: 2027), false),
        ("on 2027-01-12", at(12, 1, year: 2027), false),
        ("call me sunday at 7pm", at(27, 12, 19), true), ("tomorrow 18:30", at(25, 12, 18, 30), true),
        ("tonight at 9", at(24, 12, 21), true),
        ("friday", at(25, 12), false), ("next friday", at(1, 1, year: 2027), false),
        ("call at 9pm", at(24, 12, 21), true),
        ("in two weeks", at(7, 1, year: 2027), false), ("monday at 7", at(28, 12), false),
        ("day after tomorrow at noon", at(26, 12, 12), true),
        ("5 Jan 2570", at(5, 1, year: 2027), false), ("on sat", at(26, 12), false),
        ("12 dec", at(12, 12, year: 2027), false),
    ] as [(String, Date, Bool)] {
        let when = findWhen(in: text, said: said, seen: said)
        check(when?.date == date && when?.hasTime == hasTime, "\(text): \(String(describing: when))")
    }
    for text in [
        "thursday", "soon", "the sun was out", "I sat down", "at 7", "call at 7pm", "31 February", "99 January",
        "4 may be enough",
    ] {
        check(findWhen(in: text, said: said, seen: said) == nil || text == "4 may be enough", "no day in: \(text)")
    }
    check(findWhen(in: "sunday at 7pm", said: nil, seen: said) == nil, "no day if it is not known when it was sent")

    var number: Int64 = 0
    func message(_ text: String, mine: Bool = false, sent: Date? = said, group: String? = nil) -> ChatMessage {
        number += 1
        return ChatMessage(
            id: number, text: text, isMine: mine, chat: group, time: "", sent: sent, seen: said + 60, app: "app",
            key: text)
    }

    func one(_ text: String, mine: Bool = false, group: String? = nil) -> Detail? {
        findDetails(in: [message(text, mine: mine, group: group)]).first
    }
    check(
        one("btw it's my birthday on 9 March, you're coming right")?.birthday == .init(day: 9, month: 3),
        "their birthday")
    check(one("I was born on 9 March 2009")?.birthday == .init(day: 9, month: 3, year: 2009), "with the year")
    check(one("my birthday is tomorrow")?.birthday == .init(day: 25, month: 12), "a birthday tomorrow")
    check(
        one("Happy birthday!! 🎉", mine: true)?.birthday == .init(day: 24, month: 12), "you wished them a happy birthday"
    )
    for (text, mine) in [
        ("my mum's birthday is 9 March", false), ("my birthday party is on 9 March", false),
        ("my birthday is 9 March", true), ("happy birthday", false),
        ("happy belated birthday", true), ("happy birthday to your mum", true), ("Happy new year", true),
        ("Happy to help", true), ("is your birthday soon?", true),
    ] {
        check(one(text, mine: mine)?.kind != .birthday, "not their birthday: \(text)")
    }
    check(one("Happy birthday!", mine: true, group: "Trip") == nil, "in a group it is not clear whose")

    let report = one("ok the solar charger report is due 12 January, don't forget")
    check(
        report?.kind == .deadline && report?.text == "The solar charger report is due 12 January, don't forget"
            && report?.isYours == false, "a deadline: \(String(describing: report))")
    check(
        one("call me sunday at 7pm")?.kind == .call
            && one("I’ll call you sunday at 7pm", mine: true)?.saidByYou == true, "calls")
    check(one("dinner on friday?")?.kind == .plan, "a plan")
    for text in [
        "can't call sunday", "the call was on friday", "call me", "that movie was at 9pm last night",
        "meeting is cancelled on friday", "if we meet friday",
    ] {
        check(one(text) == nil, "nothing to remember: \(text)")
    }
    for (text, kind, name) in [
        ("i moved to chiang mai btw, new job", Detail.Kind.home, "Chiang Mai"), ("I live in Porto now", .home, "Porto"),
        ("I'm working at Coffee Lab.", .work, "Coffee Lab"),
        ("i study at northhill college", .school, "Northhill College"),
    ] {
        let found = one(text)
        check(found?.kind == kind && found?.text == name, "\(text): \(String(describing: found))")
    }
    for text in [
        "i work at night", "i used to live in Porto", "I wish I lived in Porto", "i moved to the sofa",
        "do you live in Porto", "if I moved to Porto",
    ] { check(one(text) == nil, "no fact: \(text)") }
    check(one("I live in Porto", mine: true) == nil, "what you say about yourself is not about them")
    check(
        findDetails(in: [message("I live in Porto", sent: at(1, 2)), message("I moved to Lyon", sent: at(1, 3))]).map(
            \.text) == ["Lyon"], "the newest counts")

    // Confirming, removing and what comes next.
    var accounts = [
        Account(id: 1, service: "WhatsApp", key: "Sam", name: "Sam", apps: ["app"], first: said, last: said),
        Account(id: 2, service: "Instagram", key: "sam", name: "sam", apps: ["web"], first: said, last: said),
    ]
    accounts[1].person = accounts[0].person
    let messages: [Int64: [ChatMessage]] = [
        1: [
            message("my birthday is 9 March"), message("the essay is due 12 January"), message("call me sunday at 7pm"),
        ]
    ]
    func person() -> Person { Person(id: accounts[0].person, accounts: accounts) }
    var found = person().details(from: messages)
    check(found.count == 3 && !found.contains(where: \.isYours), "all are only possible")
    check(
        found.upcoming(now: said).map(\.kind) == [.call, .deadline],
        "soonest first, and a birthday in March is not near")
    check(
        found.upcoming(now: at(20, 2, year: 2027)).map(\.kind) == [.birthday]
            && found.upcoming(now: at(9, 3, 23, year: 2027)).count == 1
            && found.upcoming(now: at(10, 3, year: 2027)).isEmpty, "a birthday lasts all day")
    check(
        found.upcoming(now: at(27, 12, 19, 30)).first?.kind == .call
            && found.upcoming(now: at(27, 12, 20, 30)).first?.kind == .deadline, "a call goes away after an hour")
    var birthday = found.first { $0.kind == .birthday }!
    birthday.birthday!.day = 10
    accounts.keep(birthday, on: [1, 2])
    accounts.remove(found.first { $0.kind == .call }!, from: [1, 2])
    accounts.keep(Detail(kind: .note, text: "Allergic to nuts"), on: [1, 2])
    found = person().details(from: messages)
    check(
        found.count == 3 && found.first { $0.kind == .birthday }?.birthday?.day == 10
            && found.filter(\.isYours).count == 2, "your answers count: \(found)")
    check(person().details(from: [:]).count == 2, "what you confirmed stays when the messages are gone")
    check(
        !person().details(from: [:], hiding: ["app"]).contains { $0.kind == .birthday },
        "a blocked app hides what came from it")
    accounts.bringBackDetails(of: [1, 2])
    check(person().details(from: messages).contains { $0.kind == .call }, "removed ones can come back")

    // The database: the moment behind a detail, accounts from earlier versions, and blocked apps.
    let store = newStore()
    var capture = whatsApp("Sam", ["message, my birthday is 9 March, 14:05, Received from Sam"])
    capture.date = said
    try store.save(capture, image: nil)
    while try store.organise() {}
    let saved = try store.people().people[0]
    let own = try store.messages(accounts: saved.accounts.map(\.id))
    let detail = saved.details(from: [saved.accounts[0].id: own])[0]
    check(
        try own[0].key != nil && store.everyMessage().map(\.message.key) == own.map(\.key),
        "both ways of reading give the same number")
    check(
        try store.moment(seen: detail.seen!, app: detail.app!, hiding: [])?.capture.text == capture.text,
        "it leads back to its moment")
    check(
        try store.moment(seen: detail.seen!, app: detail.app!, hiding: [detail.app!]) == nil,
        "but not to one of a blocked app")
    try store.editAccounts { accounts in
        accounts[0].apps.insert("other")
        accounts.keep(detail, on: [accounts[0].id])
    }
    check(try store.people().accounts[0].details?.first?.birthday == .init(day: 9, month: 3), "it is saved")
    let hidden = try store.hiddenItems(blocked: [detail.app!])
    check(
        try store.hiddenItems(blocked: [detail.app!], delete: true) == hidden
            && store.people().accounts[0].details == [], "and deleted with its app")
    let old =
        #"{"id":1,"service":"WhatsApp","key":"Sam","name":"Sam","isGroup":false,"apps":[],"person":"6E1F0C1E-0000-4000-8000-000000000000","separate":[],"said":[],"first":0,"last":0}"#
    check(
        (try? JSONDecoder().decode(Account.self, from: Data(old.utf8))) != nil,
        "accounts of earlier versions still open")

    check(
        checkedSubjects(
            "Poster draft  \n- Solar charger report\nHoliday in Peru\nNONE",
            in: "is the poster draft done? the solar report is due") == ["Poster draft", "Solar charger report"],
        "subjects that are not in the chat are left out")
}
