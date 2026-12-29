// Reading made-up chats, and who wrote what.

import CryptoKit
import Foundation
import SQLite3
import Synchronization

func whatsApp(_ chat: String, _ lines: [String], minute: Double = 0) -> Capture {
    Capture(
        date: readTime("2026-03-02T14:00")! + minute * 60, app: "WhatsApp", bundleID: "net.whatsapp.WhatsApp",
        title: "WhatsApp", url: nil,
        text: (["Chats", "message, from the list, 13:00, Received from Nobody", "Messages in chat with " + chat] + lines)
            .joined(separator: "\n"), fromPicture: false)
}

/// A chat as WhatsApp Web's page gives it, here as the app that Chrome makes of it.
let whatsAppWebApp = "com.google.Chrome.app.test"

func whatsAppWeb(_ top: String, _ name: String, _ lines: [String], minute: Double = 0) -> Capture {
    Capture(
        date: readTime("2026-03-02T14:00")! + minute * 60, app: "WhatsApp Web", bundleID: whatsAppWebApp, title: "",
        url: "https://web.whatsapp.com/",
        text: (["\(top) info \(name)", name, "Video call", "Voice call", "Search", "Menu"] + lines + [
            "Type a message to \(name)", "Voice message",
        ]).joined(separator: "\n"), fromPicture: false)
}

/// A chat as Instagram's page gives it. Each message is its lines and who wrote it: "me.99" is you.
func instagram(_ name: String, _ handle: String?, _ messages: [(who: String, lines: [String])], minute: Double = 0)
    -> Capture
{
    var lines = ["Instagram • Messages", "Home", "me.99's profile picture", "Create new", "More"]
    lines += handle.map { ["Open the profile page of " + $0, name, $0] } ?? [name]
    lines += ["Audio call", "Video call", "Conversation information"]
    for message in messages {
        lines +=
            message.lines + ["Message actions"]
            + ["React to message from ", "Reply to message from ", "See more options for message from "].map {
                $0 + message.who
            }
    }
    return Capture(
        date: readTime("2026-03-02T14:00")! + minute * 60, app: "Chrome", bundleID: "com.google.Chrome",
        title: "Instagram • Messages - Google Chrome",
        url: "https://www.instagram.com/direct/t/77/",
        text: (lines + ["Choose an emoji", "Voice Clip"]).joined(separator: "\n"), fromPicture: false)
}

/// While the mouse is over a message, the page names its buttons. They are not what somebody wrote.
func testButtonWords() throws {
    func texts(_ capture: Capture) -> [String] {
        conversation(in: capture)!.messages.map { ($0.isMine ? "(you) " : "") + $0.text }
    }
    let pim = "+66 81 234 5678"
    let ana = "Open chat details for Ana"
    let maybe = "Open chat details for Maybe Pim \(pim)"
    let group = whatsAppWeb(
        "Group", "Kite club",
        [
            "Today",
            maybe,
            "Maybe Pim \(pim) so many kites 🥀 00:08 Context menu for message from Pim React reaction 🙌. View reactions",
            "Maybe Pim", pim, "so many kites", "🥀", "00:08",
            maybe, "Maybe Pim \(pim) Quoted message which one 00:07", "Maybe Pim", pim, "Quoted message", "Maybe Tom",
            "~", "Tom", "+66 81 999 5678", "the red kite", "which one", "00:09",
            maybe, "React", "Maybe Pim", pim, "Quoted message", "Ana", "who is in", "me", "00:10",
            ana, "Ana Quoted message I am in too 22:19 React", "Ana", "Quoted message", "Maybe Pim", "~", "Pim", pim,
            "who is in", "I am in too", "22:19",
            ana, "Ana wind at noon 22:20", "Ana", "wind at noon", "22:20",
            "bring the red one 🙏 22:21 Reactions ❤️ 2 in total. View reactions", "bring the red one", "🙏", "22:21",
            "Context menu for message from Ana", "React", "and string", "22:22", "and glue",
            "Context menu for message from Ana", "React", "22:23", "Close", "22:24", "React", "22:25", "see you 22:26",
            "ok", "22:26",
            ana, "Ana", "Edited", "22:27", ana, "Ana", "Quoted message", "You", "which", "Edited", "22:28", "fixed",
            "Edited", "22:29",
        ])
    check(
        texts(group) == [
            "so many kites\n🥀",
            "Maybe Pim \(pim) Quoted message which one 00:07\nMaybe Pim\n\(pim)\nQuoted message\nMaybe Tom\n~\nTom\n+66 81 999 5678\nthe red kite\nwhich one",
            "me", "I am in too", "wind at noon", "bring the red one\n🙏",
            "and string", "and glue", "Close", "React", "see you 22:26\nok", "Edited", "Edited", "fixed",
        ], "WhatsApp: \(texts(group))")
    let two = conversation(
        in: whatsAppWeb(
            "Contact", "Sam Lee",
            [
                "Today", "Sam Lee:", "Context menu for message from Sam Lee", "React", "Quoted message", "You", "Photo",
                "nice kite", "Edited", "13:05", "Edited", "13:06", "React", "to this", "13:07",
            ]))!
    check(
        two.messages.map(\.text) == ["nice kite", "Edited", "React\nto this"]
            && two.messages[0].reply == Reply(text: "Photo", isMine: true), "a chat of two: \(two.messages)")

    // Instagram: a toolbar, a heart and "New messages" stand between two messages, and a post names its owner twice.
    let post = ["kite.club Verified Fly high #kites", "kite.club", "Verified", "Fly high #kites"]
    let direct = conversation(
        in: instagram(
            "Sam Lee", "sam.lee",
            [
                ("sam.lee", ["Close", "Sam Lee", "12:26 PM"] + post),
                ("sam.lee", ["❤️", "Sun 7:45 PM", "kites Verified Clip", "kites", "Verified", "Clip"]),
                ("sam.lee", ["New messages"] + post), ("sam.lee", ["New messages"]), ("me.99", ["Close"]),
                ("sam.lee", ["Verified"]), ("me.99", ["8", "9:15 PM", "or later"]), ("sam.lee", ["❤️"]),
                ("sam.lee", ["look at this"] + post),
                ("me.99", ["?", "9:15 PM", "or later"]), ("me.99", ["👍", "8:30", "see you"]),
                ("me.99", ["Close", "8:30 PM", "or 9"]), ("sam.lee", ["done", "Verified"]),
            ]))!
    check(
        direct.messages.map(\.text) == [
            "kite.club\nFly high #kites", "Reel by kites", "kite.club\nFly high #kites", "New messages", "Close",
            "Verified", "8\n9:15 PM\nor later", "❤️", "look at this\nkite.club\nFly high #kites",
            "?\n9:15 PM\nor later", "👍\n8:30\nsee you", "Close\n8:30 PM\nor 9", "done\nVerified",
        ], "Instagram: \(direct.messages.map(\.text))")
    check(
        direct.messages[0].time == "12:26 PM" && direct.messages[1].time == "Sun 7:45 PM",
        "and the time belongs to what is below it")

    // What an older version saved is shown without them, and stays as it is.
    let key = SymmetricKey(size: .bits256)
    let store = newStore("button words", key: key)
    func see(_ capture: Capture) throws {
        try store.save(capture, image: nil)
        while try store.organise() {}
    }
    try see(
        whatsAppWeb(
            "Group", "Kite club",
            [
                "Today", maybe, "Maybe Pim", pim, "hi", "00:07", ana, "Ana", "one", "22:19", "two", "22:20", "three",
                "22:21", "four", "22:22", "Close", "22:23",
            ]))
    try see(
        instagram(
            "Sam Lee", "sam.lee",
            [
                ("sam.lee", ["12:20 PM", "old post"]), ("sam.lee", ["old heart"]), ("me.99", ["Verified"]),
                ("me.99", ["old words"]),
            ], minute: 1))
    let junk = [
        "hi": "Context menu for message from Pim\nReact\nMaybe Pim\n\(pim)\nhi all",
        "one":
            "Ana Quoted message I am in too 22:19 React\nAna\nQuoted message\nMaybe Pim\n~\nPim\n\(pim)\nwho is in\nI am in too",
        "two": "Context menu for message from Ana\nReact\nQuoted message\nMaybe Pim\n~\nPim\n\(pim)\nhow many\nthree",
        "three": "three", "old words": "done\nVerified", "four": "Context menu for message from Ana",
        "old post": "Close\nSam Lee\n12:26 PM\nkite.club Verified Fly\nkite.club\nVerified\nFly",
        "old heart": "❤️\n12:30 PM\nkite.club\nVerified",
    ]
    var file: OpaquePointer?
    sqlite3_open(store.file.path, &file)
    defer { sqlite3_close(file) }
    for one in try store.everyMessage() {
        guard let text = junk[one.message.text] else { continue }
        var old = one.message
        (old.text, old.key) = (text, nil)
        if text.hasSuffix("three") { (old.time, old.sent) = ("Today at 22:21", readTime("2026-03-01T22:21")) }
        let data = try AES.GCM.seal(JSONEncoder().encode(old), using: key).combined!.map { String(format: "%02x", $0) }
            .joined()
        sqlite3_exec(file, "UPDATE messages SET data = x'\(data)' WHERE id = \(one.message.id)", nil, nil, nil)
    }
    let before = try Data(contentsOf: store.file)
    let shown = try store.everyMessage()
    let names = Dictionary(uniqueKeysWithValues: try store.people().accounts.map { ($0.id, $0.name) })
    func all(_ name: String) -> [String] {
        shown.filter { names[$0.account] == name }.sorted { $0.message.id < $1.message.id }.map(\.message.text)
    }
    check(
        all(pim) == ["hi all"] && all("Ana") == ["I am in too", "three", "Close"],
        "shown without them, and once: \(names.values.map { ($0, all($0)) })")
    check(
        all("Sam Lee") == ["kite.club\nFly", "kite.club", "Verified", "done\nVerified"], "Instagram: \(all("Sam Lee"))")
    check(
        shown.first { $0.message.text == "I am in too" }?.message.reply
            == Reply(text: "who is in", by: pim, isMine: false), "and it is a reply")
    check(
        shown.first { $0.message.text == "three" }?.message.reply?.text == "how many",
        "the reply of the copy that is not shown is kept")
    check(
        shown.first { $0.message.text == "kite.club\nFly" }?.message.sent == readTime("2026-03-02T12:26"),
        "with its own time")
    for (id, name) in names {
        check(
            try store.messages(accounts: [id]).map(\.text).sorted() == all(name).sorted(),
            "the same on the page of \(name)")
    }
    check(try Data(contentsOf: store.file) == before, "nothing saved is changed")
}

/// Answers with the same saved page keep its text once, and nothing they show changes.
func testSharedText() {
    func answer(_ text: String, id: Int64 = 1) -> Answer {
        let one = Found(
            id: id,
            capture: Capture(
                date: Date(timeIntervalSince1970: 0), app: "Chrome", bundleID: "c", title: "Kites", url: nil,
                text: String(Array(text))))
        let item = Evidence(
            id: "p", title: "Kites", text: "", date: .now,
            source: .page(PageHit(id: "p", key: "k", name: "Kites", moments: [one])))
        return Answer(
            question: "q", lookedAt: [item], picked: [item], grounds: [item],
            groups: [AnswerGroup(name: "g", symbol: "s", items: [item])], seen: [item])
    }

    func texts(_ answer: Answer) -> [String] {
        (answer.picked + answer.grounds + answer.seen + answer.lookedAt + answer.groups.flatMap(\.items)).compactMap {
            if case .page(let hit) = $0.source { hit.moments[0].capture.text } else { nil }
        }
    }

    func place(_ text: String) -> UInt {
        var text = text
        return text.withUTF8 { UInt(bitPattern: $0.baseAddress) }
    }
    let long = String(repeating: "a kite in the wind ", count: 20)
    let first = answer(long)
    let second = answer(long)
    check(place(texts(first)[0]) != place(texts(second)[0]), "two copies before")
    let shared = second.sharing([first])
    check(
        texts(shared) == texts(second) && texts(shared).count == 5
            && texts(shared).allSatisfy { place($0) == place(texts(first)[0]) }, "one copy after, in all five lists")
    check(
        texts(answer(long + "more").sharing([first])) == texts(answer(long + "more"))
            && place(texts(answer(long, id: 2).sharing([first]))[0]) != place(texts(first)[0]),
        "other words or another moment stay as they are")
}

/// A reply keeps what it answers, and never says those words itself.
func testReplies() throws {
    func replies(_ capture: Capture) -> [Reply?] { conversation(in: capture)!.messages.map(\.reply) }
    let app = whatsApp(
        "Sam",
        [
            "message, first one, 14:01, Received from Sam", "Replying to You.",
            "message, ok, 14:02, Received from Sam.", "Quoted message.", "the old one",
            "Replying to Sam.", "Your message, yes, 14:03, Sent to Sam, Read.", "Quoted message.", "first one",
            "Your message, no, 14:04, Sent to Sam, Read.", "Quoted message.", "message, last, 14:05, Received from Sam",
        ])
    check(
        replies(app) == [
            nil, Reply(text: "the old one", isMine: true), Reply(text: "first one", by: "Sam", isMine: false), Reply(),
            nil,
        ], "WhatsApp: \(replies(app))")
    let web = whatsAppWeb(
        "Contact", "Sam Lee",
        [
            "Today", "Sam Lee:", "Quoted message", "You", "the old one", "fine", "13:05", "You:", "Quoted message",
            "Sam Lee", "only a quote", "13:06 Read", "ok", "13:07 Read",
        ])
    check(
        conversation(in: web)!.messages.map(\.text) == ["fine", "ok"]
            && replies(web) == [Reply(text: "the old one", isMine: true), nil],
        "WhatsApp Web, and a quote alone is nobody's words: \(conversation(in: web)!)")
    let pim = "+66 81 234 5678"
    let crew = whatsAppWeb(
        "Group", "Kite club",
        [
            "Today", "Open chat details for Ana", "Ana", "Quoted message", "Maybe Pim", "~", "Pim", pim, "wind!",
            "where?", "13:07",
        ])
    check(
        conversation(in: crew)!.messages.map(\.text) == ["where?"]
            && replies(crew) == [Reply(text: "wind!", by: tidyName(pim), isMine: false)],
        "a WhatsApp group: \(replies(crew))")
    let link = "Open the profile page of sam.lee"
    let direct = instagram(
        "Sam Lee", "sam.lee",
        [
            (
                "sam.lee",
                [
                    "Sat 10:00 AM", "Sam Lee replied to you", "kites Verified Clip", "kites", "Verified", "Clip", link,
                    "nice",
                ]
            ), ("me.99", ["You replied to Sam", "looks good", "it was"]),
            ("sam.lee", ["Sam Lee replied to themself", "old", link, "new"]),
            ("me.99", ["You replied to yourself", "it was", "really"]), ("me.99", ["You replied to Sam", "only new"]),
        ])
    check(
        conversation(in: direct)!.messages.map(\.text) == ["nice", "it was", "new", "really", "only new"]
            && replies(direct)
                == [
                    Reply(text: "Reel by kites", isMine: true), Reply(text: "looks good", by: "Sam", isMine: false),
                    Reply(text: "old", by: "sam.lee", isMine: false), Reply(text: "it was", isMine: true),
                    Reply(by: "Sam", isMine: false),
                ],
        "Instagram: \(replies(direct))")
    let club = instagram(
        "Kite club", nil,
        [
            ("sam.lee", ["Sam replied to Ana", "wind!", link, "yes"]),
            ("ana.b", ["he said", "Leo replied to Ana", "lol"]), ("me.99", ["hi"]),
        ])
    check(
        conversation(in: club)!.messages.map(\.text) == ["yes", "he said\nLeo replied to Ana\nlol", "hi"]
            && replies(club) == [Reply(text: "wind!", by: "Ana", isMine: false), nil, nil],
        "an Instagram group: \(conversation(in: club)!)")

    // Saved, also if the quote was out of view at first, and found again after the chats are sorted anew.
    let store = newStore()
    func page(_ lines: [String], _ minute: Double) throws {
        try store.save(whatsAppWeb("Contact", "Sam Lee", ["Today", "Sam Lee:"] + lines, minute: minute), image: nil)
    }
    try page(["shall we fly kites on sunday", "13:01", "ok", "13:02", "ok", "13:03"], 0)
    try page(["yes, sunday", "13:05"], 1)
    try page(
        [
            "Quoted message", "Sam Lee", "shall we fly kites on sunday", "yes, sunday", "13:05", "Quoted message",
            "Sam Lee", "ok", "which", "13:06", "Quoted message", "Sam Lee", "shall we fly…", "cut", "13:07",
        ], 2)
    try page(["yes, sunday", "13:05"], 3)
    while try store.organise() {}
    let all = try store.everyMessage(hiding: []).map {
        Asked(account: $0.account, message: $0.message, name: "Sam Lee")
    }
    let targets = replyTargets(all)
    func id(_ text: String) -> Int64 { all.first { $0.message.text == text }!.message.id }
    check(
        all.count == 6
            && all.first { $0.message.text == "yes, sunday" }?.message.reply?.text == "shall we fly kites on sunday",
        "the quote is added to a saved message, once: \(all.map(\.message.text))")
    check(
        targets == [
            id("yes, sunday"): id("shall we fly kites on sunday"), id("cut"): id("shall we fly kites on sunday"),
        ], "the one it answers, and none if two fit: \(targets)")
    // Chats from before replies were kept get them from the saved moments, and what you said about contacts stays.
    let key = SymmetricKey(size: .bits256)
    let old = newStore("old replies", key: key)
    let days = 60
    for chat in 0..<8 {
        for minute in 0..<100 {
            try old.save(
                whatsAppWeb(
                    "Contact", "Friend \(chat)",
                    [
                        "Today", "Friend \(chat):", "question \(minute % days)", "13:01", "You:", "Quoted message",
                        "Friend \(chat)", "question \(minute % days)", "answer \(minute % days)", "13:02 Read",
                    ], minute: Double(minute)), image: nil)
        }
    }
    while try old.organise() {}
    try old.editAccounts {
        $0.join(1, 2, because: "you said so")
        $0.addName("Pip", to: [3])
    }

    func seal(_ value: some Encodable) throws -> String {
        "x'"
            + (try AES.GCM.seal(JSONEncoder().encode(value), using: key).combined!).map { String(format: "%02x", $0) }
            .joined() + "'"
    }

    var file: OpaquePointer?
    sqlite3_open(old.file.path, &file)
    for var one in try old.everyMessage(hiding: []).map(\.message) {
        one.reply = nil
        sqlite3_exec(file, "UPDATE messages SET data = \(try seal(one)) WHERE id = \(one.id)", nil, nil, nil)
    }

    var before = try old.people().progress
    before.version = organiserVersion - 1
    sqlite3_exec(file, "UPDATE progress SET data = \(try seal(before))", nil, nil, nil)
    sqlite3_close(file)
    let texts = try old.everyMessage(hiding: []).map(\.message.text).sorted()
    let people = try old.people().accounts
    check(
        try old.usesOldRules && !old.everyMessage(hiding: []).contains { $0.message.reply != nil }, "as it was before")
    let begin = Date()
    while try old.organise() {}
    print("Sorting 800 moments of chats again took \(Int(Date().timeIntervalSince(begin) * 1000)) ms.")
    let now = try old.everyMessage(hiding: [])
    let sorted = try old.people().accounts
    check(
        now.map(\.message.text).sorted() == texts && now.filter { $0.message.reply != nil }.count == 8 * days
            && now.allSatisfy { $0.message.isMine == ($0.message.reply != nil) },
        "older chats get their replies, and no message comes or goes")
    check(
        replyTargets(now.map { Asked(account: $0.account, message: $0.message, name: "x") }).count == 8 * days,
        "and each finds what it answers")
    check(
        sorted.map(\.person) == people.map(\.person) && sorted[0].person == sorted[1].person
            && sorted.map(\.otherNames) == people.map(\.otherNames) && sorted[2].otherNames == ["Pip"],
        "what you said stays")
    func said(
        _ id: Int64, _ text: String, _ name: String, _ reply: Reply? = nil, sent: Double? = nil, chat: String? = "Crew"
    ) -> Asked {
        Asked(
            account: Int64(name.count),
            message: ChatMessage(
                id: id, text: text, isMine: name == "me", chat: chat, time: "",
                sent: sent.map { Date(timeIntervalSince1970: $0) }, seen: Date(), app: "x", reply: reply), name: name)
    }
    let quote = Reply(text: "i got in", by: "Ana", isMine: false)
    check(
        replyTargets([said(1, "i got in", "Ana Reyes"), said(2, "i got in", "Ivo"), said(3, "wow", "me", quote)]) == [
            3: 1
        ]
            && replyTargets([
                said(1, "i got in", "Ana Reyes"), said(2, "i got in", "Ana Lim"), said(3, "wow", "me", quote),
            ]).isEmpty, "in a group the name counts, and with two called Ana nobody can tell")
    check(
        replyTargets([said(1, "i got in", "Ana", sent: 900), said(3, "wow", "me", quote, sent: 100)]).isEmpty
            && replyTargets([said(1, "i got in", "Ana", chat: "Other"), said(3, "wow", "me", quote)]).isEmpty
            && replyTargets([said(1, "i got in", "me"), said(3, "wow", "Ivo", quote)]).isEmpty,
        "not one from later, from another chat or from another side")
    check(
        try JSONDecoder().decode(
            ChatMessage.self, from: Data(#"{"id":1,"text":"hi","isMine":true,"time":"","seen":0,"app":"x"}"#.utf8)
        ).reply == nil, "messages from before can be read")
}

/// "Sam replied to Ana" and the quote were once saved as Sam's words. Seen again, that message is corrected, and none
/// is ever lost.
func testOldGroupReplies() throws {
    let link = "Open the profile page of sam.lee"

    /// What is saved after each look at the chat. Sam's lines without the link are read as before.
    func after(_ looks: [[String]], answer: Bool = false) throws -> (store: Store, sam: [ChatMessage]) {
        let store = newStore()
        for (minute, lines) in looks.enumerated() {
            try store.save(
                instagram(
                    "Kite club", nil, [("ana.b", ["hello"]), ("sam.lee", lines), ("me.99", ["hi"])],
                    minute: Double(minute)), image: nil)
            while try store.organise() {}
            if minute == 0, answer,
                let one = try store.everyMessage(hiding: []).first(where: { $0.message.text.hasSuffix("yes") })
            {
                try store.editAccounts { $0.decide(one.message.key!, about: [one.account], true) }
            }
        }
        let sam = try store.people().accounts.first { $0.name == "sam.lee" }!.id
        return (store, try store.everyMessage(hiding: []).filter { $0.account == sam }.map(\.message))
    }

    func old(_ time: String?, _ quote: String = "wind!") -> [String] {
        (time.map { [$0] } ?? []) + ["Sam replied to Ana", quote, "yes"]
    }

    func new(_ time: String?, _ quote: String = "wind!") -> [String] {
        (time.map { [$0] } ?? []) + ["Sam replied to Ana"] + (quote.isEmpty ? [] : [quote]) + [link, "yes"]
    }
    let ten = "Sat 10:00 AM"
    let noon = "Sat 12:00 PM"

    let first = try after([old(ten)]).sam[0]
    check(first.text == "Sam replied to Ana\nwind!\nyes" && first.sent != nil, "as it was saved before: \(first)")
    let (store, sam) = try after([old(ten), new(ten), new(ten)], answer: true)
    check(
        sam.map(\.text) == ["yes"] && sam[0].sent == first.sent && sam[0].seen == first.seen
            && sam[0].reply == Reply(text: "wind!", by: "Ana", isMine: false), "one message, with its own time: \(sam)")
    check(try store.people().accounts.contains { $0.mentions?[sam[0].key!] != nil }, "and your answer about it")
    // Without a time on both, nobody can tell if it is the same one, so the old one stays as it is and the new one is
    // added.
    for (before, now) in [(old(nil), new(ten)), (old(ten), new(nil)), (old(nil), new(nil))] {
        let was = try after([before]).sam[0]
        let sam = try after([before, now]).sam
        check(
            sam.count == 2 && sam.contains { $0.text == was.text && $0.sent == was.sent && $0.seen == was.seen }
                && sam.contains { $0.text == "yes" }, "both stay: \(sam)")
    }
    let answers = try after([old(nil), new(nil), new(ten, "rain?")]).sam
    check(
        answers.contains { $0.text == "Sam replied to Ana\nwind!\nyes" }
            && answers.contains { $0.reply?.text == "rain?" },
        "an answer to something else takes nothing away: \(answers.map(\.text))")

    /// Both old ones must still be there, word for word.
    func bothStay(_ one: [String], _ two: [String], _ again: [String], _ what: String) throws {
        let before = try after([one, two]).sam
        let now = try after([one, two, again]).sam
        check(
            before.count == 2
                && before.allSatisfy { old in
                    now.contains { $0.text == old.text && $0.sent == old.sent && $0.seen == old.seen }
                }, "\(what): \(now.map(\.text))")
    }
    try bothStay(old(ten), old(noon), new(nil), "the same reply twice, and nobody can tell which one it is")
    try bothStay(old(ten), old(noon), new(ten), "also with a time, because they share what you said")
    try bothStay(old(ten), old(noon, "rain!"), new(nil, ""), "without a quote in view")
    for (other, what) in [(new(ten, "no wind!"), "another quote that ends the same"), (new(noon), "another time")] {
        let sam = try after([old(ten), other]).sam
        check(
            sam.contains { $0.text == first.text && $0.sent == first.sent } && sam.count == 2,
            "\(what): \(sam.map(\.text))")
    }
    let mixed = try after([old(ten, "no wind!"), new(ten)]).sam
    check(
        mixed.count == 2 && mixed.contains { $0.text.contains("no wind!") },
        "a longer quote stays: \(mixed.map(\.text))")
}

/// WhatsApp Web can write a name above the messages in another way than on top. That is the same chat, and a page that
/// is just changing is not.
func testLabels() throws {
    func saved(_ looks: [(top: String, lines: [String])]) throws -> [String] {
        let store = newStore()
        for (index, look) in looks.enumerated() {
            try store.save(whatsAppWeb("Contact", look.top, look.lines, minute: Double(index)), image: nil)
        }
        while try store.organise() {}
        let names = Dictionary(uniqueKeysWithValues: try store.people().accounts.map { ($0.id, $0.name) })
        return try store.everyMessage(hiding: []).sorted { $0.message.id < $1.message.id }.map {
            "\(names[$0.account]!): \($0.message.isMine ? "(you) " : "")\($0.message.text)"
        }
    }

    func chat(_ name: String, _ words: String = "the red boat") -> [String] {
        ["Today", name + ":", words, "13:01", "You:", "ok", "13:02 Read", name + ":", "see you", "13:03"]
    }
    let number = "+66 81 234 5678"
    func three(_ name: String) -> [String] { ["\(name): the red boat", "\(name): (you) ok", "\(name): see you"] }
    for (top, label) in [
        (number, "Maybe Sam"), (number, "Sam"), ("Sam Lee", "Sam"), ("Sam", "Sam Lee"), ("Sam Lee 🌸", "Sam Lee"),
    ] {
        check(
            try saved([(top, chat(label))]) == three(top), "\(label) under \(top): \(try saved([(top, chat(label))]))")
    }
    // Scrolled so that the name is first, or away.
    check(
        try saved([(number, ["Maybe Sam:", "the red boat", "13:01"])]) == ["\(number): the red boat"],
        "a guessed name on the first line")
    check(
        try saved([(number, chat("Sam")), (number, ["Sam:", "the red boat", "13:01", "at five", "13:09"])]) == three(
            number) + ["\(number): at five"], "a name that was seen before")
    // Changing from one chat to another: the name on top is new, and the rest is old.
    for (old, new) in [("Sam", "Sam Lee"), ("Sam Lee", "Sam"), ("Ana", "Sam Lee"), ("Ana", number), ("Sam", number)] {
        check(
            try saved([(old, chat(old)), (new, chat(old))]) == three(old),
            "from \(old) to \(new): \(try saved([(old, chat(old)), (new, chat(old))]))")
    }
    let other = "+66 89 876 5432"
    check(
        try saved([(number, chat("Maybe Sam")), (other, chat("Maybe Sam"))]) == three(number),
        "between two strangers with one name")
    check(
        try saved([(number, chat("Maybe Sam")), (other, ["Today", "Maybe Sam:", "is this the kite shop", "14:01"])])
            .last == "\(other): is this the kite shop", "who are both kept")
    // A chat that really has two different names is one once it stays, and two chats that you switch between stay two.
    func later(_ looks: [(minute: Double, top: String, lines: [String])]) throws -> [String] {
        let store = newStore()
        for look in looks {
            try store.save(whatsAppWeb("Contact", look.top, look.lines, minute: look.minute), image: nil)
            while try store.organise() {}
        }
        let names = Dictionary(uniqueKeysWithValues: try store.people().accounts.map { ($0.id, $0.name) })
        return try store.everyMessage(hiding: []).sorted { $0.message.id < $1.message.id }.map {
            "\(names[$0.account]!): \($0.message.isMine ? "(you) " : "")\($0.message.text)"
        }
    }
    for (top, label) in [("Sammy", "Samuel Lee"), ("ส้ม", "Orange Lee")] {
        check(try later([(0, top, chat(label))]).isEmpty, "not at once")
        check(try later([(0, top, chat(label)), (0.5, top, chat(label, "a kite"))]).isEmpty, "nor within a minute")
        check(
            try later([(0, top, chat(label)), (2, top, chat(label))]) == three(top),
            "but when it stays: \(try later([(0, top, chat(label)), (2, top, chat(label))]))")
        check(
            try later([(0, top, chat(label)), (2, top, chat(label)), (2.1, top, chat(label, "a kite"))]).contains(
                "\(top): a kite"), "and then always")
    }
    check(try later([(0, "José", chat("Jose Lee"))]) == three("José"), "an accent is no other name")
    // Sam Lee is shown as "Sam", and there is another Sam.
    check(
        try later([
            (0, "Sam", chat("Sam")), (1, "Sam Lee", ["Today", "Sam:", "who has my kite", "14:01"]),
            (3, "Sam Lee", ["Today", "Sam:", "who has my kite", "14:01"]),
        ]) == three("Sam") + ["Sam Lee: who has my kite"], "another Sam")
    // Back and forth for five minutes, and each time the page shows the old messages for a moment.
    for (a, b) in [("Ana", "Samuel Lee"), ("Sam", "Sam Lee")] {
        var looks: [(minute: Double, top: String, lines: [String])] = []
        for round in 0..<10 {
            let (from, to) = round % 2 == 0 ? (a, b) : (b, a)
            let minute = Double(round) / 2
            func words(_ who: String, _ number: Int) -> [String] { chat(who, "\(who) wrote \(number)") }
            looks += [
                (minute, from, words(from, round)), (minute + 0.2, to, words(from, round)),
                (minute + 0.25, to, words(to, round)),
            ]
        }
        let all = try later(looks)
        check(
            all.filter { $0.contains("wrote") }.allSatisfy {
                $0.hasPrefix(String($0.split(separator: ": ")[1].components(separatedBy: " wrote")[0]) + ":")
            } && all.filter { $0.contains("wrote") }.count == 20, "\(a) and \(b): \(all)")
        // Also if one of the two was not looked at in between.
        check(
            try later([(0, a, chat(a)), (0.1, b, chat(a)), (3, b, chat(a))]) == three(a),
            "messages that are known stay where they are")
    }
    // Days in other languages, and other lines of the page.
    for day in [
        "Today", "วันนี้", "เมื่อวาน", "วันจันทร์", "1 March 2026", "1 มีนาคม 2569", "1 de marzo de 2026", "Hoy",
        "Messages are end-to-end encrypted.",
    ] {
        check(
            try saved([("Sam Lee", [day, "Ana:", "secret plan", "13:01", "You:", "ok", "13:02 Read"])]).isEmpty,
            "nothing of Ana below \(day)")
    }
    // What somebody wrote can look like a name.
    let list = ["shopping list:", "milk", "13:01", "You:", "ok", "13:02 Read"]
    check(
        try saved([("Sam Lee", list)]) == ["Sam Lee: shopping list:\nmilk", "Sam Lee: (you) ok"],
        "\(try saved([("Sam Lee", list)]))")
    check(
        try saved([(number, ["Today", "Maybe Sam:", "hi", "12:59"] + list)]).contains(
            "\(number): shopping list:\nmilk"), "and for a stranger")
    // Your own message, with the other name scrolled away, below a message of yours or a day.
    for above in [["ok", "13:00 Read"], ["Today", "You:"], ["Today", "You:", "ok", "13:00 Read"]] {
        let own = above + ["Shopping list:", "eggs", "13:01 Read"]
        let looks = try later([(0, "Sam Lee", own), (2, "Sam Lee", own), (4, "Sam Lee", own)])
        check(
            looks.last == "Sam Lee: (you) Shopping list:\neggs" && looks.count == (above.contains("ok") ? 2 : 1),
            "your own list below \(above): \(looks)")
    }
    check(
        try later([(0, "Sam Lee", ["Today", "Ana:", "You:", "ok", "13:02 Read"])]).isEmpty,
        "a name right above your messages is still a name")
    let thai = ["รายการ:", "นม", "13:03", "You:", "ok", "13:04 Read"]
    check(try saved([("Sam Lee", thai)]).isEmpty, "it waits if it could be a name")
    check(
        try saved([("Sam Lee", ["Today", "Sam Lee:", "hi", "12:59", "You:", "ok", "13:04 Read"]), ("Sam Lee", thai)])
            .contains("Sam Lee: รายการ:\nนม"), "until a message in view is known")

    // The day of the messages below a heading in another language.
    let store = newStore()
    try store.save(
        whatsAppWeb(
            "Contact", "Sam Lee",
            [
                "Yesterday", "Sam Lee:", "one", "13:01", "วันนี้", "Sam Lee:", "two", "13:02", "1 มีนาคม 2569", "Sam Lee:",
                "three", "13:03",
            ]), image: nil)
    while try store.organise() {}
    let times = try store.everyMessage(hiding: []).map(\.message).sorted { $0.id < $1.id }.map {
        "\($0.text) \(writeTime($0.sent!).prefix(16))"
    }
    check(times == ["one 2026-03-01T13:01", "two 2026-03-02T13:02", "three 2026-03-01T13:03"], "\(times)")
}

/// A new page never gets the name of the one before it.
func testLateTitles() {
    let app = FakeMac.chrome
    let start = readTime("2026-03-02T09:00")!
    func visits(_ looks: [(String, String?)]) -> [String] {
        var log = VisitLog()
        for (index, look) in looks.enumerated() {
            log.add(
                Visit(
                    app: app, title: look.1, url: "https://shop.example/" + look.0, seconds: 5, playing: false,
                    now: start + Double(index) * 5)!)
        }
        return log.recent.map { "\(URL(string: $0.address!)!.lastPathComponent) \($0.title ?? "-") \(Int($0.seconds))" }
    }
    check(
        visits([("tea", "Tea"), ("cups", "Tea"), ("cups", "Cups")]) == ["tea Tea 5", "cups Cups 10"],
        "\(visits([("tea", "Tea"), ("cups", "Tea"), ("cups", "Cups")]))")
    check(
        visits([("tea", "Tea"), ("cups", "Tea"), ("pots", "Pots")]) == ["tea Tea 5", "cups - 5", "pots Pots 5"],
        "left before its title came")
    check(
        visits([("tea", "Tea"), ("cups", "Tea"), ("pots", "Tea"), ("pots", "Pots")]) == [
            "tea Tea 5", "cups - 5", "pots Pots 10",
        ], "twice in a row")
    check(
        visits([("1", "Results"), ("2", "Results"), ("2", "Results")]) == ["1 Results 5", "2 Results 10"],
        "two pages that really have one name")
    check(
        visits([("tea", "Tea"), ("cups", "Cups"), ("tea", "Cups"), ("tea", "Tea")]) == ["tea Tea 15", "cups Cups 5"],
        "and back again: \(visits([("tea", "Tea"), ("cups", "Cups"), ("tea", "Cups"), ("tea", "Tea")]))")
}

/// Is each chat saved as the right kind?
func testGroupOrPerson() throws {
    var minute = 0.0
    func next() -> Double {
        minute += 1
        return minute
    }

    func app(_ name: String, _ lines: String...) -> Capture { whatsApp(name, lines, minute: next()) }
    func web(_ kind: String, _ name: String, _ lines: [String]) -> Capture {
        whatsAppWeb(kind, name, lines, minute: next())
    }

    func page(_ name: String, _ handle: String?, _ messages: [(who: String, lines: [String])], me: String = "me.99")
        -> Capture
    {
        var page = instagram(name, handle, messages, minute: next())
        page.text = page.text.replacingOccurrences(of: "me.99's profile", with: me + "'s profile")
        return page
    }
    let sam = [("sam.lee", ["hello"]), ("me.99", ["yo"])]
    let open = "Open chat details for Pim"
    let cases: [(String, [Capture])] = [
        ("Sam", [app("Sam", "message, hi, 14:05, Received from Sam", "Your message, yo, 14:06, Sent to Sam, Read")]),
        ("Sam Lee 🌟", [app("Sam Lee 🌟", "message, hi, 14:05, Received from Sam Lee")]),
        ("+66 81 234 5678", [app("+66 81 234 5678", "message, hi, 14:05, Received from Maybe Sam")]),
        ("Sam Lee", [app("Sam Lee", "message, hi, 14:05, Received from Sam")]),
        ("Sam", [app("Sam", "message, The parcel, Received in good order, thanks, 14:05, Received from Sam")]),
        ("Sam", [app("Sam", "message, Invoice paid, Received from Ana, ok?, 14:05, Received from Sam")]),
        ("Sam", [app("Sam", "message, hi, 14:05, Received from Sam, Reaction 👍 from You")]),
        (
            "Kite Shop",
            [app("Kite Shop", "message, Your order is ready, 14:05, Received from Kite Shop, Business account")]
        ),
        ("Alex (You)", [app("Alex (You)", "Your message, test note, 14:05, Sent to Alex (You), Read")]),
        (
            "Kite club*, Pim",
            [
                app("Kite club", "Your message, hello all, 14:05, Sent to Kite club, Read"),
                app("Kite club", "message, hi, 14:06, Received from Pim, Received in Kite club"),
                app("Kite club", "Your message, bye, 14:07, Sent to Kite club, Read"),
            ]
        ),
        (
            "Kite club*, Ana, Pim",
            [app("Kite club", "message, hi, 14:05, Received from Pim", "message, yes, 14:06, Received from Ana")]
        ),
        (
            "Pim, Sam, Sam*",
            [
                app("Sam", "message, hi, 14:05, Received from Sam"),
                app("Sam", "message, party, 14:09, Received from Pim, Received in Sam"),
                app("Sam", "Your message, who?, 14:10, Sent to Sam"),
            ]
        ),
        (
            "Pim, Sam, Sam*",
            [
                web("Contact", "Sam", ["Today", "Sam:", "private hi", "14:05"]),
                web("Group", "Sam", ["Today", open, "Pim", "party", "14:09"]),
            ]
        ),
        (
            "Pim, Sam, Sam*",
            [
                web("Group", "Sam", ["Today", open, "Pim", "party", "14:09"]),
                web("Contact", "Sam", ["Today", "Sam:", "private hi", "14:05"]),
            ]
        ),
        ("Kite group", [web("Contact", "Kite group", ["Today", "Kite group:", "hi", "14:05"])]),
        ("Alex (You)", [web("Contact", "Alex (You)", ["Today", "You:", "test note", "14:05 Read"])]),
        ("Kite club*", [web("Group", "Kite club", ["Today", "You:", "hello all", "14:05 Read"])]),
        ("Sam Lee", [page("Sam Lee", "sam.lee", sam)]), ("", [page("Sam Lee", nil, sam)]),
        ("", [page("Instagram User", nil, sam)]),
        ("Sam Lee", [page("Sam Lee", nil, sam), page("Sam Lee", "sam.lee", sam)]),
        ("Sam Lee", [page("Sam Lee", "sam.lee", sam, me: "ana.b")]), ("", [page("Sam Lee", nil, sam, me: "ana.b")]),
        ("Kite club*, ana.b, sam.lee", [page("Kite club", nil, sam + [("ana.b", ["yes"])])]),
        (
            "Instagram group 77*, Sam Lee, ana.b",
            [page(instagramGroupButton, nil, sam + [("ana.b", ["yes"])]), page("Sam Lee", "sam.lee", sam)]
        ),
    ]
    for (index, (wanted, captures)) in cases.enumerated() {
        let store = newStore("kind \(index)", key: SymmetricKey(size: .bits256))
        for capture in captures { try store.save(capture, image: nil) }
        while try store.organise() {}
        let accounts = try store.people().accounts
        let shown = accounts.map { $0.name + ($0.isGroup ? "*" : "") }.sorted().joined(separator: ", ")
        check(
            shown == wanted.components(separatedBy: ", ").sorted().joined(separator: ", "),
            "case \(index + 1): wanted \(wanted), got \(shown)")
        let messages = try store.everyMessage(hiding: [])
        for one in accounts where one.isGroup {
            check(
                messages.allSatisfy { $0.message.chat != nil || $0.account != one.id },
                "no private message in a group, case \(index + 1)")
        }
        if index == 9 {
            check(
                messages.count == 3 && messages.allSatisfy { $0.message.chat == "Kite club" },
                "your own first message belongs to the group as well: \(messages)")
        }
        if index == 5 {
            check(messages.map(\.message.text) == ["Invoice paid, Received from Ana, ok?"], "whole: \(messages)")
        }
    }
}

/// Discord as its accessibility text gives it, with made-up people. "Lo" is you.
func discord(
    _ name: String, _ place: String,
    header: [String] = ["Channel header", "Direct Message", "Start Voice Call", "Pinned Messages"],
    title: String? = nil, _ messages: [(who: String, words: String, extra: String)], minute: Double = 0,
    web: Bool = false
) -> Capture {
    let lines = messages.enumerated().flatMap { index, one in
        [
            "\(one.who)\(one.extra.hasPrefix(" replying") ? one.extra : "") , \(one.words)\(one.extra.hasSuffix("Reaction") ? one.extra : "") , 2/3/2569 BE, 14:0\(index)",
            "\(one.who) 2/3/2569 BE, 14:0\(index)", one.who,
            "2/3/2569 BE, 14:0\(index)", "Monday, 2 March BE 2569 at 14:0\(index)", one.words,
        ]
    }
    let text =
        [
            "\(name) - Discord", "Direct Messages", "Zed (direct message)", "User status and settings",
            "Lo profile and status", "Lo", "Online", "Mute", "User Settings",
        ] + header
        + [name, "\(name) (channel)", "Messages in \(name)", "2 March BE 2569"] + lines + ["Message \(name)"]
    return Capture(
        date: readTime("2026-03-02T15:00")! + minute * 60, app: "Discord",
        bundleID: web ? "com.google.Chrome" : "com.hnc.Discord", title: title ?? "\(name) - Discord",
        url: safeAddress("https://discord.com/channels/\(place)") {
            "chat-" + $0.map { String(UnicodeScalar(97 + UInt8(String($0))!)) }.joined()
        }, text: clean(text.joined(separator: "\n")))
}

func testDiscord() throws {
    let store = newStore("discord")
    let group = ["Channel header", "Group DM", "Edit Group", "Pinned Messages"]
    let server = "812345678901234567/812345678901234568"
    let hello = [
        (who: "Sam Lee", words: "hello, is it on , today?", extra: ""),
        (who: "Lo", words: "yes", extra: " replying to Sam Lee"),
        (who: "Sam Lee", words: "great", extra: " 🔥 2 👍 1 Add Reaction"),
    ]
    try store.save(discord("Sam Lee", "@me/872345678901234567", hello), image: nil)
    try store.save(
        discord("Kite club", "@me/872345678901234568", header: group, [("Lo", "only mine", "")], minute: 1), image: nil)
    try store.save(
        discord(
            "Kite club", "@me/872345678901234568", header: group,
            [("Lo", "only mine", ""), ("Mina, the 2nd", "Sam Lee is late", "")], minute: 2), image: nil)
    for (index, name) in ["Boats", "Trains"].enumerated() {
        try store.save(
            discord(
                "general", server, title: "#general | \(name) - Discord",
                [("Stranger \(index)", "I live in Porto, says Sam Lee", ""), ("Lo", "hi \(name)", "")],
                minute: Double(3 + index)), image: nil)
    }
    try store.save(discord("general", server, [("Stranger", "which server?", "")], minute: 6), image: nil)
    try store.save(discord("Sam Lee", "@me/872345678901234567", hello, minute: 7, web: true), image: nil)
    while try store.organise() {}
    let accounts = try store.people().accounts
    let all = try store.everyMessage()
    let names = Dictionary(uniqueKeysWithValues: accounts.map { ($0.id, $0.name) })
    check(
        accounts.map { $0.name + ($0.isGroup ? "*" : "") }.sorted()
            == ["#general in Boats*", "#general in Trains*", "Kite club*", "Mina, the 2nd", "Sam Lee"].sorted(),
        "who is who in Discord: \(accounts.map { "\($0.name) \($0.isGroup)" })")
    let shown = all.map {
        "\(names[$0.account]!) | \($0.message.chat ?? "-") | \($0.message.isMine ? "you" : $0.message.sender ?? "them") | \($0.message.text) | \($0.message.sent.map { writeTime($0).prefix(16) } ?? "?")"
    }.sorted()
    check(
        shown
            == [
                "#general in Boats | #general in Boats | Stranger 0 | I live in Porto, says Sam Lee | 2026-03-02T14:00",
                "#general in Boats | #general in Boats | you | hi Boats | 2026-03-02T14:01",
                "#general in Trains | #general in Trains | Stranger 1 | I live in Porto, says Sam Lee | 2026-03-02T14:00",
                "#general in Trains | #general in Trains | you | hi Trains | 2026-03-02T14:01",
                "Kite club | Kite club | you | only mine | 2026-03-02T14:00",
                "Mina, the 2nd | Kite club | them | Sam Lee is late | 2026-03-02T14:01",
                "Sam Lee | - | them | great | 2026-03-02T14:02",
                "Sam Lee | - | them | hello, is it on , today? | 2026-03-02T14:00",
                "Sam Lee | - | you | yes | 2026-03-02T14:01",
            ].sorted(), "Discord messages: \(shown)")
    let people = try store.people().people
    let sam = people.first { $0.name == "Sam Lee" }!
    check(
        try Set(store.mentions(of: sam, accounts: accounts).map { $0.speaker ?? "you" }) == [
            "Mina, the 2nd", "Stranger 0", "Stranger 1",
        ], "who said it")
    for one in people where one.isGroup {
        check(
            try one.details(
                from: Dictionary(
                    uniqueKeysWithValues: one.accounts.map { ($0.id, try store.messages(accounts: [$0.id])) })
            ).isEmpty, "a channel doesn't live in Porto")
    }
    // Never a group without its label, whoever writes.
    func whoIsThere(_ captures: [Capture]) throws -> [String] {
        let store = newStore()
        for capture in captures { try store.save(capture, image: nil) }
        while try store.organise() {}
        return try store.people().accounts.map {
            $0.name + ($0.isGroup ? "*" : "") + " "
                + (try! store.messages(accounts: [$0.id]).map(\.text).sorted().joined(separator: "+"))
        }.sorted()
    }
    let id = "@me/872345678901234569"
    let pim = discord("Pim", id, [("Pim Real Name", "hi", ""), ("Lo", "yo", "")])
    let bot = discord(
        "Pim", id, [("Pim", "again", ""), ("Kite Bot", "beep", ""), ("Discord", "Pim started a call", "")], minute: 1)
    let unread = discord("Pim", id, header: [], [("Pim", "later", "")], minute: 2)
    check(try whoIsThere([pim]) == ["Pim hi+yo"], "another name on their messages")
    check(
        try whoIsThere([pim, bot, unread]) == ["Pim again+hi+later+yo"],
        "a bot and a notice are not Pim: \(try whoIsThere([pim, bot, unread]))")
    check(try whoIsThere([bot, unread]) == [], "nothing is made up from a chat that is not certain")
    let club = discord(
        "Boat club", id, header: ["Channel header", "Pinned Messages", "Hide Member List"],
        [("Ana", "a", ""), ("Pim", "b", "")])
    let clubUnread = discord("Boat club", id, header: [], [("Ana", "c", "")], minute: 3)
    check(
        try whoIsThere([clubUnread]) == [] && whoIsThere([club, clubUnread]) == ["Ana a+c", "Boat club* ", "Pim b"],
        "a group without its label is no contact: \(try whoIsThere([club, clubUnread]))")
    // Two friends with one name
    let twin = discord("Pim", "@me/872345678901234570", [("Pim", "I am another", "")], minute: 4)
    check(try whoIsThere([pim, twin]) == ["Pim I am another", "Pim hi+yo"], "two friends called Pim")
    check(
        try whoIsThere([discord("Boat club", "@me/1", header: group, [("Pim", "in the group", "")]), pim]) == [
            "Boat club* ", "Pim hi+in the group+yo",
        ], "one Pim, first seen in a group")
    // Words that look like a label
    check(
        try whoIsThere([discord("Sam", id, [("Sam", "Messages in Zoo", ""), ("Lo", "Group DM", "")], minute: 5)]) == [
            "Sam Group DM+Messages in Zoo"
        ], "a message can't move the chat")
    // Every number can be read, and one like a card's is not kept
    let numbers = (0..<400).map { "87\(2345678901234567 + $0 * 7_919_317)" }
    let mark = store.discordChat
    func saved(_ path: String, host: String = "discord.com") -> String {
        safeAddress("https://\(host)/channels/\(path)", chatMark: mark)!
    }
    let direct = numbers.map { saved("@me/\($0)") }
    let marked = zip(numbers, direct).filter { $1.contains("chat-") }
    check(
        marked.count > 10
            && direct.allSatisfy { $0.hasPrefix("https://discord.com/channels/@me/") && safeAddress($0) == $0 }
            && Set(direct).count == 400, "a number like a card's")
    check(
        marked.allSatisfy { $1.hasSuffix(mark($0)) && !$1.contains($0) }
            && zip(numbers, direct).allSatisfy { $1.contains("chat-") || $1.hasSuffix($0) },
        "only such a number is replaced")
    check(
        numbers.map { saved("\($0)/\($0)") }.allSatisfy {
            $0.hasPrefix("https://discord.com/channels/") && !$0.contains("@me") && !$0.contains("hidden")
        }, "channels too")
    let other = newStore("discord-other")
    let card = marked[0].0
    check(try mark(card) == store.discordChat(card) && mark(card) != other.discordChat(card), "nothing without the key")
    check(
        saved("@me/\(card)", host: "notdiscord.com") == "https://notdiscord.com/hidden"
            && saved("@me/\(card)", host: "ptb.discord.com").hasSuffix(mark(card)), "only Discord itself")
    check(
        saved("@me/4111111111111111") == "https://discord.com/hidden"
            && safeAddress("https://discord.com/channels/@me/\(card)") == "https://discord.com/hidden",
        "a card is hidden, and so is all of it without a key")
    check(
        conversation(
            in: Capture(
                date: Date(), app: "Discord", bundleID: "com.hnc.Discord", title: "Friends - Discord",
                url: "https://discord.com/channels/@me", text: "Friends")) == nil, "the list of friends")
}

/// A few by one person have the name only in the line that says it all, and a reply has the old message above it.
func testDiscordLines() {
    var pim = discord("Pim, the 2nd", "@me/872345678901234569", [])
    func read(_ lines: [String]) -> [Conversation.Message] {
        pim.text = pim.text.replacingOccurrences(
            of: "\nMessage Pim, the 2nd", with: "\n" + lines.joined(separator: "\n") + "\nMessage Pim, the 2nd")
        defer { pim = discord("Pim, the 2nd", "@me/872345678901234569", []) }
        return conversation(in: pim)?.messages ?? []
    }
    let long = "Monday, 2 March BE 2569 at 14:0"
    let first = [
        "Pim, the 2nd , hello , 2/3/2569 BE, 14:01", "Pim, the 2nd 2/3/2569 BE, 14:01", "Pim, the 2nd",
        "2/3/2569 BE, 14:01", long + "1", "hello",
    ]
    let second = ["Pim, the 2nd , red , or blue? , 14:02", "14:02", long + "2", "red , or blue?"]
    let reply = [
        "Lo replying to Pim, the 2nd , blue , 2/3/2569 BE, 14:03", "Lo replying to Pim, the 2nd", "Jump To Reply",
        "@Pim, the 2nd", "red , or blue?", "Lo 2/3/2569 BE, 14:03", "Lo", "2/3/2569 BE, 14:03", long + "3", "blue",
    ]
    let all = read(first + second + reply)
    check(
        all.map(\.text) == ["hello", "red , or blue?", "blue"] && all.map(\.isMine) == [false, false, true],
        "a second message without a name of its own: \(all)")
    check(
        all.map { $0.sent.map { String(writeTime($0).prefix(16)) } } == [
            "2026-03-02T14:01", "2026-03-02T14:02", "2026-03-02T14:03",
        ], "each with its day")
    check(
        all.last?.reply == Reply(text: "red , or blue?", by: "Pim, the 2nd", isMine: false) && all.first?.reply == nil,
        "what it answers: \(String(describing: all.last?.reply))")
    check(read(second).map(\.text) == ["red , or blue?"], "the name scrolled away")
    check(
        read(["Pim , a , b , 14:02", "14:02", long + "2", "Open image"]).isEmpty,
        "nobody can tell who wrote it, so it is left out")
    check(
        read(["Pim, the 2nd , hello , 2/3/2569 BE, 14:01", "Pim, the 2nd", "hello"]).map(\.sent) == [nil],
        "without the long date the day is not known")
}

/// In a server anybody can have the name of a friend.
@MainActor
func testChannelWriters() async throws {
    let store = newStore()
    let server = "812345678901234567/812345678901234568"
    let title = "#general | Boats - Discord"
    let now = readTime("2026-03-02T16:00")!
    try store.save(discord("Sam Lee", "@me/872345678901234567", [("Sam Lee", "my boat is green", "")]), image: nil)
    try store.save(
        discord(
            "general", server, title: title,
            [
                ("Sam Lee", "my boat is purple", ""), ("sam", "the regatta is on Friday", ""),
                ("Kit Nolan", "my boat is orange", ""), ("Lo", "my boat is white", ""),
            ], minute: 1), image: nil)
    while try store.organise() {}
    let memory = try store.people()
    let library = try Library(
        store: store, memory: memory, blocked: [], sending: ClaudeChoice(sendsChats: true), now: now)
    let names = Dictionary(uniqueKeysWithValues: library.messages.map { ($0.message.text, $0.name) })
    check(
        names == [
            "my boat is green": "Sam Lee", "my boat is purple": "Somebody called Sam Lee",
            "the regatta is on Friday": "Somebody called sam", "my boat is orange": "Kit Nolan",
            "my boat is white": "#general in Boats",
        ], "who wrote it: \(names)")
    let sent = Mutex("")
    _ = try await reply(
        to: "what colour is the boat in general in boats", person: nil, earlier: [], store: store, memory: memory,
        blocked: [], think: { _, _, _ in nil },
        step: { request in
            sent.withLock { $0 += String(decoding: request, as: UTF8.self) }
            return Data(#"{"content":"Notes: x\nAnswer: The saved data doesn't say."}"#.utf8)
        }, isStrong: true, sending: ClaudeChoice(sendsChats: true), now: now)
    let request = sent.withLock { $0 }
    let lines = (request + "\n" + library.chat("#general in Boats", .distantPast, .distantFuture)).replacingOccurrences(
        of: "\\n", with: "\n"
    ).components(separatedBy: "\n")
    let purple = lines.filter { $0.contains("boat is purple") }
    let orange = lines.filter { $0.contains("boat is orange") }
    check(request.contains("boat is purple"), "the channel goes to Claude: \(request.suffix(3000))")
    check(
        !purple.isEmpty && purple.allSatisfy { $0.contains("Somebody called Sam Lee") } && !orange.isEmpty
            && orange.allSatisfy { $0.contains("Kit Nolan") }, "with who wrote it: \(purple) \(orange)")
    check(
        !lines.contains { $0.contains("#general in Boats wrote") && !$0.contains("white") }, "never the channel itself")
    check(
        !library.chat("Sam Lee", .distantPast, .distantFuture).contains("purple"), "and not in the chat with the friend"
    )
}

func testMail() {
    let now = readTime("2026-12-24T10:00")!
    var mail = MailMessage(
        from: ["Mina Park"], to: ["Sam Lee"], copy: ["Bo Holm"],
        header: "\u{FFFC}\nKite club on Saturday\nTo: \u{FFFC}Cc: \u{FFFC}\u{FFFC}",
        date: "23 December BE 2569 at 14:05", body: ["Hi Sam,", "At ten."])
    check(
        mail.text(seen: now)
            == "Mail from: Mina Park\nTo: Sam Lee\nCopy to: Bo Holm\nSubject: Kite club on Saturday\nDate: 2026-12-23 14:05\nHi Sam,\nAt ten.",
        "a mail: \(mail.text(seen: now))")
    (mail.header, mail.date, mail.copy) = ("\u{FFFC}\nTo: \u{FFFC}", "some day", [])
    check(
        mail.subject == nil && mail.text(seen: now).contains("Date: some day")
            && !mail.text(seen: now).contains("Subject"), "nothing is made up")
    check(MailMessage(body: ["Hi"]).text(seen: now) == "Mail, sender not known\nHi", "no sender")
    check(
        mailText(["one", "two"], isCut: false) == ("one\ntwo", false)
            && mailText(["one"], isCut: true).text.hasPrefix("one\n(Cut off here")
            && mailText(["12345"], isCut: false, most: 3) == ("123\n(Cut off here. This is not all of it.)", true),
        "a cut mail says so")
    check(
        mailTitle("Inbox — Sam · 977 messages, 101 unread") == "Inbox — Sam"
            && mailTitle("Lunch · at 3") == "Lunch · at 3", "the title of the list")
}

/// New rules read everything again. Whatever you said must still be there, and so must the old result if that fails.
func testSortAgain() throws {
    let key = SymmetricKey(size: .bits256)
    func seal(_ value: some Encodable) throws -> String {
        "x'"
            + (try AES.GCM.seal(JSONEncoder().encode(value), using: key).combined!).map { String(format: "%02x", $0) }
            .joined() + "'"
    }

    func sql(_ store: Store, _ command: String) {
        var direct: OpaquePointer?
        sqlite3_open(store.file.path, &direct)
        check(sqlite3_exec(direct, command, nil, nil, nil) == SQLITE_OK, "sql")
        sqlite3_close(direct)
    }

    func again(_ store: Store) throws {
        var old = try store.people().progress
        old.version = 6
        sql(store, "UPDATE progress SET data = \(try seal(old))")
        while try store.organise() {}
    }

    func make(_ name: String, _ captures: [Capture]) throws -> Store {
        let store = newStore("again " + name, key: key)
        for capture in captures { try store.save(capture, image: nil) }
        while try store.organise() {}
        return store
    }

    func id(_ store: Store, _ name: String, isGroup: Bool = false) throws -> Int64? {
        try store.people().accounts.first { $0.name == name && $0.isGroup == isGroup }?.id
    }

    // Your answers, a removed detail, a nickname and a note
    let store = try make(
        "answers",
        [
            whatsApp(
                "Lea",
                [
                    "message, Mina plays chess, 14:01, Received from Lea",
                    "message, Mina sings, 14:02, Received from Lea",
                    "message, I live in Porto, 14:03, Received from Lea",
                ], minute: 5),
            whatsApp("Mina Park", ["message, hello from mina, 14:06, Received from Mina Park"], minute: 7),
            whatsApp("Kite club", ["Your message, hello all, 14:08, Sent to Kite club, Read"], minute: 9),
            whatsApp(
                "Kite club", ["message, wind is good, 14:10, Received from Ana, Received in Kite club"], minute: 11),
        ])
    let mina = try id(store, "Mina Park")!
    let lea = try id(store, "Lea")!
    let club = try id(store, "Kite club", isGroup: true)!
    func answers() throws -> [String] {
        let accounts = try store.people().accounts
        return try store.mentions(
            of: Person(id: UUID(), accounts: accounts.filter { $0.id == mina }), accounts: accounts
        ).map { "\($0.message.text) \($0.certainty)" }.sorted()
    }
    let messages = try store.everyMessage()
    let porto = findDetails(in: messages.map(\.message)).first { $0.kind == .home }!
    try store.editAccounts { all in
        all.decide(messages.first { $0.message.text == "Mina plays chess" }!.message.key!, about: [mina], true)
        all.decide(messages.first { $0.message.text == "Mina sings" }!.message.key!, about: [mina], false)
        all.remove(porto, from: [lea])
        all.addName("Kites", to: [club])
        all.keep(Detail(kind: .note, text: "bring string"), on: [club])
    }
    let said = try answers()
    check(said == ["Mina plays chess yours"], "your answers: \(said)")
    for round in 1...2 {
        try again(store)
        let accounts = try store.people().accounts
        let group = accounts.first { $0.id == club }
        check(try answers() == said, "Yes and Remove stay, round \(round): \(try answers())")
        check(
            group?.isGroup == true && group?.otherNames == ["Kites"] && group?.details?.count == 1
                && accounts.filter { $0.name == "Kite club" }.count == 1, "one group with its nickname and note")
        check(
            try !accounts.first { $0.id == lea }!.removedDetails!.isDisjoint(
                with: findDetails(in: store.messages(accounts: [lea])).map(\.id)), "a removed detail stays removed")
        check(try store.everyMessage().count == messages.count && accounts.count == 4, "nothing lost, nothing twice")
    }

    // An answer about a message that only the old rules read
    var old = ChatMessage(
        text: "Mina moved x", isMine: false, chat: nil, time: "14:01", sent: readTime("2026-03-02T14:01"),
        seen: readTime("2026-03-02T14:05")!, app: "net.whatsapp.WhatsApp")
    sql(
        store,
        "INSERT INTO messages (account, mark, data) VALUES (\(lea), x'\(String(repeating: "ab", count: 64))', \(try seal(old)))"
    )
    let oldKey = Data(repeating: 0xAB, count: 32).base64EncodedString()
    try store.editAccounts { $0.decide(oldKey, about: [mina], true) }
    old.text = "nobody asked"
    sql(
        store,
        "INSERT INTO messages (account, mark, data) VALUES (\(lea), x'\(String(repeating: "ac", count: 64))', \(try seal(old)))"
    )
    try again(store)
    check(
        try answers() == ["Mina moved x yours", "Mina plays chess yours"]
            && !store.everyMessage().contains { $0.message.text == "nobody asked" },
        "stays because of your answer: \(try answers())")

    // A damaged moment: the old result stays, and later moments are still read
    let before = try store.everyMessage().map(\.message.text).sorted()
    sql(store, "UPDATE captures SET data = x'00' WHERE id = 2")
    try again(store)
    try store.save(whatsApp("Lea", ["message, still here, 14:20, Received from Lea"], minute: 21), image: nil)
    while try store.organise() {}
    check(
        try store.everyMessage().map(\.message.text).sorted() == (before + ["still here"]).sorted()
            && store.people().progress.resortProblem != nil && !answers().isEmpty, "the old result stays")
    check(
        try store.people().progress.version == 6 && !store.usesOldRules && !store.organise(),
        "going back to the version before doesn't sort again, and neither does this one")

    // A known group stays one without its label, and nobody gets words of somebody else
    let group = try make(
        "labels",
        [
            whatsApp("Kite club", ["message, hi, 14:01, Received from Ana, Received in Kite club"], minute: 2),
            whatsApp("Kite club", ["message, no label, 14:03, Received from Ana"], minute: 4),
        ])
    for _ in 1...2 {
        check(
            try group.people().accounts.map(\.name).sorted() == ["Ana", "Kite club"]
                && group.messages(accounts: [id(group, "Ana")!]).count == 2, "a known group stays one")
        try again(group)
    }
    // Instagram: three others and you are silent, and later one other in view
    let team = try make(
        "team",
        [
            instagram("Kite team", nil, [("ana.b", ["one"]), ("kai.b", ["two"]), ("sam.lee", ["three"])], minute: 1),
            instagram("Kite team", nil, [("ana.b", ["four"]), ("me.99", ["mine"])], minute: 2),
        ])
    check(
        try team.everyMessage().map(\.message.text).sorted() == ["four", "mine", "one", "three", "two"]
            && team.everyMessage().allSatisfy { $0.message.chat == "Kite team" },
        "an Instagram group: \(try team.everyMessage())")
    // Private words to Sam never go to the group Sam
    let sam = try make(
        "private",
        [
            whatsAppWeb("Contact", "Sam", ["Today", "You:", "only for you", "14:01 Read"], minute: 2),
            whatsApp("Sam", ["message, party, 14:03, Received from Pim, Received in Sam"], minute: 4),
        ])
    for _ in 1...2 {
        check(
            try sam.everyMessage().first { $0.message.text == "only for you" }?.message.chat == nil
                && id(sam, "Sam") != nil && id(sam, "Sam", isGroup: true) != nil, "private words stay private")
        try again(sam)
    }
    // A chat with one person that an old version took for a group
    let rosa = try make(
        "rosa",
        [
            whatsApp(
                "Rosa 🌟", ["message, hi, 14:01, Received from Rosa", "Your message, yo, 14:02, Sent to Rosa 🌟, Read"],
                minute: 3)
        ])
    try rosa.editAccounts {
        $0[0].isGroup = true
        $0[0].otherNames = ["Ro"]
    }
    try again(rosa)
    check(
        try rosa.people().accounts.map { "\($0.name) \($0.isGroup) \($0.otherNames ?? [])" } == [
            "Rosa 🌟 false [\"Ro\"]"
        ] && rosa.everyMessage().count == 2, "a person again")

    // Somebody and a group with one name (lives 33, 1113, 1224 and 2142). Only your own words to them were in view, so
    // nothing says that they are a person. What you said about them never goes to the group, at once or when everything
    // is sorted again.
    let mine = whatsApp("Pim", ["Your message, only for you, 14:01, Sent to Pim, Read"], minute: 2)
    let party = whatsApp("Pim", ["message, party, 14:03, Received from Ana, Received in Pim"], minute: 4)
    let changes: [(String, (inout [Account], Int64, Int64) -> Void)] = [
        ("note", { all, pim, _ in all.keep(Detail(kind: .note, text: "likes tea"), on: [pim]) }),
        ("nickname", { all, pim, _ in all.addName("Pimmy", to: [pim]) }),
        ("apart", { all, pim, lea in all.keepApart(pim, lea) }),
        ("combined", { all, pim, lea in all.combine(pim, lea) }),
    ]
    for (name, edit) in changes {
        let twins = try make(
            "twins " + name, [mine, whatsApp("Lea", ["message, hi, 14:02, Received from Lea"], minute: 3)])
        let pim = try id(twins, "Pim")!
        let lea = try id(twins, "Lea")!
        try twins.editAccounts { edit(&$0, pim, lea) }
        func holds(_ when: String) throws {
            let all = try twins.people().accounts
            let one = all.first { $0.id == pim }
            let group = all.first { $0.name == "Pim" && $0.isGroup }
            check(
                one?.isGroup == false && all.isEdited(one!) && group != nil && !all.isEdited(group!),
                "\(name) stays with the person, \(when)")
            check(
                try twins.messages(accounts: [pim]).map { "\($0.text) \($0.chat ?? "-")" } == ["only for you -"],
                "so do your words, \(when): \(try twins.everyMessage())")
        }
        // The group is only found when everything is sorted again.
        try twins.save(party, image: nil)
        var seen = try twins.people().progress
        (seen.id, seen.version) = (3, 6)
        sql(twins, "UPDATE progress SET data = \(try seal(seen))")
        while try twins.organise() {}
        try holds("sorted again")
        try again(twins)
        try holds("twice")
        let live = try make(
            "twins live " + name, [mine, whatsApp("Lea", ["message, hi, 14:02, Received from Lea"], minute: 3)])
        let (one, other) = (try id(live, "Pim")!, try id(live, "Lea")!)
        try live.editAccounts { edit(&$0, one, other) }
        try live.save(party, image: nil)
        while try live.organise() {}
        check(
            try live.people().accounts.first { $0.id == one }?.isGroup == false
                && id(live, "Pim", isGroup: true) != nil, "\(name) stays with the person at once")
    }

    // An answer never moves to the same words of somebody else, or of another day.
    for word in ["ok", "yes"] {
        for (name, time) in [("without a time", Date?.none), ("on another day", readTime("2026-02-20T14:01"))] {
            let store = try make(
                "\(word) \(name)",
                [
                    whatsApp("Lea", ["message, hello, 14:01, Received from Lea"], minute: 2),
                    whatsApp("Ana", ["message, \(word), 14:01, Received from Ana"], minute: 2),
                ])
            let lea = try id(store, "Lea")!
            let ana = try id(store, "Ana")!
            let old = ChatMessage(
                text: word, isMine: false, chat: nil, time: "", sent: time, seen: readTime("2026-03-02T14:02")!,
                app: "net.whatsapp.WhatsApp")
            sql(
                store,
                "INSERT INTO messages (account, mark, data) VALUES (\(lea), x'\(String(repeating: "ab", count: 64))', \(try seal(old)))"
            )
            try store.editAccounts { $0.decide(oldKey, about: [ana], true) }
            try again(store)
            let key = try store.people().accounts.first { $0.id == ana }?.mentions?.first?.key
            check(
                try key == store.messages(accounts: [lea]).first { $0.text == word }?.key && key != nil
                    && key != store.messages(accounts: [ana])[0].key, "“\(word)” \(name) stays with Lea")
        }
    }

    // One damaged row: the old result stays, it isn't tried for ever, and new chats are still read.
    for (table, columns) in [
        ("messages", "account, mark, data) VALUES (1, x'ff', x'00')"), ("accounts", "data) VALUES (x'00')"),
        ("visits", "data) VALUES (x'00')"),
    ] {
        let store = try make(
            "damaged " + table, [whatsApp("Lea", ["message, hello, 14:01, Received from Lea"], minute: 2)])
        sql(store, "INSERT INTO \(table) (\(columns)")
        var old = try store.people().progress
        old.version = 6
        sql(store, "UPDATE progress SET data = \(try seal(old))")
        check(store.usesOldRules, "waits for the new rules")
        while try store.organise() {}
        try store.save(whatsApp("Pim", ["message, new, 14:05, Received from Pim"], minute: 6), image: nil)
        while try store.organise() {}
        check(
            try store.everyMessage().map(\.message.text).sorted() == ["hello", "new"]
                && store.people().accounts.count == 2 && !store.usesOldRules, "a damaged row in \(table)")
        check(try (store.people().progress.resortProblem != nil) == (table != "visits"), "and it says so: \(table)")
    }

    // What the new rules leave out is still there, and the old result can be put back.
    let half = try make(
        "undo",
        [
            whatsApp("Lea", ["message, hello, 14:01, Received from Lea"], minute: 2),
            instagram("Kite team", nil, [("ana.b", ["half"])], minute: 3),
        ])
    old.text = "half"
    old.seen = readTime("2026-03-02T14:03")!
    sql(
        half,
        "INSERT INTO messages (account, mark, data) VALUES (1, x'\(String(repeating: "ab", count: 64))', \(try seal(old)))"
    )
    let was = try half.everyMessage().map(\.message.text).sorted()
    try again(half)
    check(try half.everyMessage().map(\.message.text) == ["hello"], "left out")
    try again(half)
    let undo = try String(
        contentsOf: URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../undo-sort.sql"),
        encoding: .utf8)
    for _ in 1...2 {
        sql(half, undo)
        check(
            try half.everyMessage().map(\.message.text).sorted() == was && half.usesOldRules
                && half.people().accounts.count == 1, "the old result is back")
    }
    try again(half)
    check(
        try half.hiddenItems(blocked: ["net.whatsapp.WhatsApp"], delete: true) > 0 && half.everyMessage().isEmpty,
        "deleting what is hidden")
    sql(half, undo)
    check(try half.everyMessage().isEmpty && half.people().accounts.isEmpty, "deletes it from the copy too")

    // One wrong clock doesn't make the messages go whose moment made room.
    let clock = try make(
        "clock",
        [
            whatsApp("Lea", ["message, early, 14:01, Received from Lea"], minute: 2),
            whatsApp("Lea", ["message, late, 14:03, Received from Lea"], minute: 4),
        ])
    sql(clock, "DELETE FROM captures WHERE id = 1")
    try clock.save(
        Capture(
            date: Date(timeIntervalSince1970: 0), app: "Notes", bundleID: "test.clock", title: "", url: nil,
            text: "tick", fromPicture: false), image: nil)
    while try clock.organise() {}
    try again(clock)
    check(
        try clock.everyMessage().map(\.message.text).sorted() == ["early", "late"]
            && clock.people().accounts.count == 1, "a wrong clock loses nothing")

    // A detail from a blocked app is only in the copy.
    let copy = try make("copy", [whatsApp("Lea", ["message, hello, 14:01, Received from Lea"], minute: 2)])
    var detail = Detail(kind: .note, text: "from a blocked app")
    detail.app = "test.blocked"
    try copy.editAccounts { $0.keep(detail, on: [1]) }
    try again(copy)
    try copy.editAccounts { $0[0].details = nil }
    check(
        try copy.hiddenItems(blocked: ["test.blocked"]) == 1
            && copy.hiddenItems(blocked: ["test.blocked"], delete: true) == 1
            && copy.hiddenItems(blocked: ["test.blocked"]) == 0, "cleaned in the copy on its own")
    sql(copy, undo)
    check(try copy.people().accounts[0].details ?? [] == [], "and it doesn't come back")

    // The same words in the same minute in three chats: an answer follows its own one, and nothing is there twice.
    let same = try make(
        "same words",
        ["Lea", "Ana", "Pim"].enumerated().map {
            whatsApp($1, ["message, Mina is late, 14:01, Received from \($1)"], minute: Double(2 + $0))
        } + [whatsApp("Mina", ["message, hi, 14:09, Received from Mina"], minute: 10)])
    let late = try same.messages(accounts: [id(same, "Ana")!])[0]
    try same.editAccounts { $0.decide(oldKey, about: [4], true) }
    sql(same, "UPDATE messages SET account = 1, mark = x'\(String(repeating: "ab", count: 64))' WHERE id = \(late.id)")  // as if the old rules had put it with Lea
    try again(same)
    let answered = try same.messages(accounts: [2])[0].key!
    check(
        try same.everyMessage().count == 4 && same.people().accounts.first { $0.id == 4 }?.mentions == [answered: true],
        "the answer is with Ana's message: \(try same.everyMessage().count)")

    // Moments are saved while everything is sorted again.
    let busy = try make(
        "busy",
        (0..<60).map { whatsApp("Lea", ["message, number \($0), 14:01, Received from Lea"], minute: Double($0)) })
    var sooner = try busy.people().progress
    sooner.version = 6
    sql(busy, "UPDATE progress SET data = \(try seal(sooner))")
    let saving = Thread {
        for index in 0..<20 {
            try? busy.save(
                whatsApp("Pim", ["message, during \(index), 15:01, Received from Pim"], minute: Double(100 + index)),
                image: nil)
        }
    }
    saving.start()
    while try busy.organise() {}
    while !saving.isFinished { usleep(1000) }
    while try busy.organise() {}
    check(
        try busy.everyMessage().count == 80 && busy.people().progress.resortProblem == nil,
        "nothing is lost while sorting again: \(try busy.everyMessage().count)")
}

/// One made-up number that WhatsApp writes in two ways, as it was saved before that was known.
