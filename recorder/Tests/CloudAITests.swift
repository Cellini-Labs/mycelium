// What goes to Claude or GPT, with a made-up server.

import AppKit
import CryptoKit
import Synchronization

/// Many ways to ask for a password and to give it, and many ordinary messages that only look a bit like one.
func testHardPasswords() {
    let asks = [
        "whats the wifi pasword", "wifi pw?", "whats ur netflix pass", "code for the gate?", "yo send me the passwrod",
        "i need the door code", "รหัสไวไฟอะไร", "ขอรหัส wifi หน่อย", "anyone know the alarm code", "can i get the login",
        "what was the pass again", "whats the wifi password",
    ]
    let ways = [
        "%", "its %", "here you go %", "try % maybe", "% i think", "it should be %", "% all lowercase", "ok its % now",
        "pw %", "รหัสคือ %",
    ]
    let secrets = ["tulip77", "Blue!sky9", "58213344", "mk9x2qv7", "greenboat"]
    let between = [[], ["one sec"], ["one sec", "let me check with my mom", "ok found it"]]
    var all: [String: Int] = [:]
    var out: [String: Int] = [:]
    var outByWay: [String: Int] = [:]
    for ask in asks {
        for way in ways {
            for secret in secrets {
                for wait in between {
                    let texts =
                        ["see you at the pier then", ask] + wait + [
                            way.replacingOccurrences(of: "%", with: secret), "thanks!!",
                        ]
                    let shown = hideAnnounced(
                        texts.enumerated().map {
                            ($1, Date(timeIntervalSince1970: 1_772_460_000 + Double($0) * 90), true)
                        }
                    ).map { hideSecrets($0) }
                    all[secret, default: 0] += 1
                    if shown.contains(where: { $0.contains(secret) }) {
                        out[secret, default: 0] += 1
                        outByWay[way, default: 0] += 1
                    }
                }
            }
        }
    }
    let lone = ["tulip77", "Blue!sky9", "mk9x2qv7", "sunny_day22", "Kite2009!", "p4ssw0rd99"].filter {
        hideAnnounced([("see you", Date(), true), ($0, Date(), true)])[1] != hiddenMark
    }
    let ordinary = [
        "8pm", "10mins", "2weeks", "gr8", "l8r", "2morrow", "every1", "any1 there", "covid19", "iphone15",
        "iphone15pro", "ps5", "rtx4090", "wh1000xm5", "gpt4", "gpt-5.5", "math101", "room204", "ba2490", "b2b", "mp3",
        "h2o", "windows11", "1st", "22nd", "3x3", "10:30am", "7.30pm", "25dec", "chapter12", "lesson4", "level99",
        "formula1",
        "euro2028", "worldcup2026", "season3", "ep12", "s01e04", "500baht", "20usd", "100%", "50/50", "24/7",
        "kites.example", "https://kites.example/a1b2c3", "@sam_77", "#kites2026", "sam77@mail.example", "notes_v2.pdf",
        "img_2041.jpg", "good-night", "co-op", "wait...what", "omg!!!", "sh*t", "bullsh*t", "rock&roll", "and/or",
        "it's", "hahaha", "55555", "2026", "1450", "ok", "yes", "lol",
        "see you at 8", "the boat is red", "bring 2 ropes", "i passed the exam", "did you pass?", "pass me the salt",
        "my bus pass is lost", "this code is so bad", "i hate passwords", "the secret is practice", "airbus380",
        "boeing747", "galaxy24", "pixel10pro", "5g", "4k", "1080p", "v2.0", "f1", "100k", "12345 steps today",
        "call me on 0812345678",
    ]
    let hidden = ordinary.filter {
        hideAnnounced([("see you at the pier then", Date(), true), ($0, Date(), true), ("sure", Date(), true)])[1]
            == hiddenMark
    }
    let hiddenAfter = ordinary.filter { text in
        hideAnnounced(
            ["whats the wifi password", "tulip77", "thanks!!", "how was the trip?", text].enumerated().map {
                ($1, Date(timeIntervalSince1970: 1_772_460_000 + Double($0) * 90), true)
            })[4] == hiddenMark
    }
    check(
        Set(out.keys).isSubset(of: ["greenboat"]) && out.values.reduce(0, +) <= 24 && lone.isEmpty && hidden.isEmpty
            && hiddenAfter.count <= 4, "only a plain word gets through, and ordinary messages stay")
    print(
        "Passwords in hard ways: \(out.values.reduce(0, +)) of \(all.values.reduce(0, +)) not hidden \(out) \(outByWay). Alone, not hidden: \(lone). Ordinary ones hidden: \(hidden.count) of \(ordinary.count) \(hidden), after another question \(hiddenAfter)"
    )
}

/// Ordinary messages soon after somebody asked for a password. A hidden price or time makes answers worse. Half of them
/// is only counted (`isNew`): no rule was written while looking at those.
let everyday: [String] = [
    "450", "at 6", "6", "6:30", "at 6:30 pls", "around 7", "7ish", "like 8", "by 9", "after 5", "in 10 min", "10 mins",
    "2 hours", "tomorrow", "tmr", "tonight", "today", "friday", "on friday", "next week", "monday morning", "sunday?",
    "later", "soon", "now", "rn", "never", "always", "maybe", "probably", "definitely",
    "300 baht", "20 bucks", "$45", "45 dollars", "its 120", "only 80", "too expensive", "so cheap", "free", "at home",
    "home", "school", "at school", "the pier", "in the park", "upstairs", "downstairs", "outside", "im here", "omw",
    "on my way", "almost there", "where r u", "wya", "wyd", "nothing much", "nm", "same", "me too", "not me", "who?",
    "why", "how come", "what", "wdym",
    "mom", "my mom", "ask mina", "mina", "leo and ana", "with leo", "mina is coming", "just me", "everyone", "both",
    "all of them", "neither", "red", "the red one", "blue one", "big", "small one", "pizza", "noodles pls", "rice",
    "im hungry", "so hungry", "tired", "im tired", "sleepy", "good night", "gn", "good morning", "gm", "good luck",
    "congrats", "congrats bro", "happy birthday", "hbd", "love you", "miss u", "sorry", "my bad", "np", "no problem",
    "no worries", "ofc", "of course", "exactly", "true", "fr", "for real", "ong", "ngl", "tbh", "bet", "deal", "done",
    "finished", "i passed", "i got in", "got it", "found it", "sent", "check insta", "call me", "calling", "brb", "gtg",
    "ttyl", "see you", "cya", "its raining", "so hot", "its broken", "it works", "works now", "not working",
    "try again", "let me see", "let me check", "one sec", "wait what", "hold on", "omg", "wtf", "damn", "crazy",
    "insane", "thats crazy", "nooo", "yesss", "haha", "lmaooo", "555", "55555", "ครับ", "ขอบคุณ", "โอเค", "👍", "😂😂", "❤️",
    "k thx", "ty bro", "yw", "math", "math homework", "page 45", "chapter 3", "room 204", "bus 12", "gate 5", "level 9",
    "3 of us", "2 tickets", "50%", "2-1", "3 to 1", "age 16", "im 16", "grade 11", "2026", "in 2027",
]

let everydayNew: [String] = [
    "620", "at 11", "4", "9:15", "at 5 then", "about 3", "half past 8", "20 mins", "an hour", "3 days", "yesterday",
    "this weekend", "on tuesday", "saturday night", "in march", "2 march", "march", "noon", "midnight", "early", "late",
    "im late", "not yet", "already", "again", "often", "150 each", "99 cents", "€30", "its 75", "around 200",
    "expensive af", "worth it", "at work", "the gym", "library", "in class", "at the mall", "bus stop",
    "near the bridge", "over there", "here", "leaving now", "just arrived", "where", "which one", "how much",
    "how many", "whos that", "what time", "huh", "nobody", "sam", "sam too", "tell leo", "ana said no", "with my dad",
    "dad", "teacher", "us two", "none", "green", "the big one", "black shirt", "coffee", "burgers", "chicken rice",
    "thirsty", "bored", "so bored", "im sick", "headache", "sleep well", "sweet dreams", "well done", "proud of you",
    "nice one", "take care", "forgive me", "all good", "its fine", "whatever", "obviously", "facts", "same here",
    "lowkey", "idc", "idgaf", "smh", "istg", "deadass", "perfect", "ready", "im done", "i failed", "i won", "we lost",
    "she left", "he knows", "forgot", "i forgot", "text me", "pick up", "bbl", "talk later", "goodbye", "peace",
    "its cold", "sunny", "windy today", "battery died", "phone died", "restart it", "still loading", "too slow",
    "give me a min", "hang on", "bruhh", "jeez", "wild", "no way", "hell no", "yayyy", "hehe", "lolll", "5555", "ค่ะ",
    "ไม่เป็นไร", "ได้เลย", "🙏", "🔥🔥", "🥲", "kk", "tysm!!", "science", "english essay", "question 7", "unit 6", "seat 14",
    "platform 2", "row 8", "5 people", "1 left", "80 percent", "4-0", "top 10", "im 15", "class of 2027", "2025",
    "since 2019",
]

func testEverydayMessages() {
    let asks = [
        "whats the wifi password", "whats the wifi pasword?", "can u send me the login", "i need the door code",
        "wifi password pls", "whats ur netflix pass", "anyone know the wifi password",
    ]
    let start = Date(timeIntervalSince1970: 1_772_460_000)
    func count(_ list: [String]) -> (hidden: Int, all: Int, text: String) {
        var out: [String: Int] = [:]
        var all = 0
        var hidden = 0
        var words: [String: Int] = [:]
        for ask in asks {
            for text in list {
                for (name, before) in [
                    ("next", []), ("after one sec", ["one sec"]), ("after the password", ["tulip77", "thanks!!"]),
                    ("after a question", ["tulip77", "how was it?"]),
                    ("later", ["tulip77", "thanks!!", "see you at the pier then", "ok", "bring the long rope please"]),
                ] as [(String, [String])] {
                    all += 1
                    if hideAnnounced(
                        (["see you at the pier then", ask] + before + [text]).enumerated().map {
                            ($1, start + Double($0) * 90, true)
                        }
                    ).last == hiddenMark {
                        hidden += 1
                        out[name, default: 0] += 1
                        words[text, default: 0] += 1
                    }
                }
            }
        }
        return (
            hidden, all,
            "\(hidden) of \(all) \(out) \(words.sorted { ($1.value, $0.key) < ($0.value, $1.key) }.prefix(45).map { "\($0.key) \($0.value)" })"
        )
    }
    let old = count(everyday)
    let new = count(everydayNew)
    check(old.hidden * 50 < old.all && new.hidden * 40 < new.all, "ordinary messages stay: \(old.text) \(new.text)")
    print(
        "Passwords in everyday messages, hidden wrongly: \(old.text)\nPasswords in new everyday messages, hidden wrongly: \(new.text)"
    )
    // Two words are hidden only as the very next answer.
    func next(_ text: String, _ between: [String] = []) -> Bool {
        hideAnnounced(
            (["whats the wifi password"] + between + [text]).enumerated().map { ($1, start + Double($0) * 90, true) }
        ).last == hiddenMark
    }
    let pairs = [
        "blue boat", "purple monkey", "Correct Horse", "its red kite", "try green rope", "kite boat bro",
        "here you go silver moon",
    ].filter { !next($0) }
    let replies = [
        "one sec", "no idea", "not sure", "ask mina", "at home", "my bad", "good luck", "wait what", "let me",
        "im busy", "hold on", "dont know", "nothing much", "haha same", "two mins", "in class", "the pier", "sorry bro",
        "gimme sec", "blue boat?", "so tired", "leo knows", "check insta", "found it",
    ].filter { next($0) }
    check(
        pairs.isEmpty && replies.isEmpty && next("blue boat", ["one sec", "lemme check"])
            && !next("blue boat", ["what are you wearing"]),
        "two words right after the question: out \(pairs), hidden wrongly \(replies)")
    // Other passwords than in testHardPasswords, also plain words.
    let secrets = [
        "sunflower", "ilovekites", "Summer2026", "welcome1", "hello123", "qwerty", "0812345678", "12345",
        "kitesandboats", "Walrus", "moon_boat", "7391", "boat-kite-9", "P@pier", "zxkqpw",
    ]
    let ways = [
        "%", "its %", "it's %", "try %", "ok its %", "here you go %", "i think its %", "should be %", "its % i think",
        "% bro", "pw is %", "wifi: %",
    ]
    var out: [String: Int] = [:]
    var outByWay: [String: Int] = [:]
    var all = 0
    for ask in asks {
        for secret in secrets {
            for way in ways {
                for before in [[], ["one sec"], ["wait", "let me look", "ok"]] {
                    let shown = hideAnnounced(
                        ([ask] + before + [way.replacingOccurrences(of: "%", with: secret), "thanks!!"]).enumerated()
                            .map { ($1, start + Double($0) * 90, true) }
                    ).map { hideSecrets($0) }
                    all += 1
                    if shown.contains(where: { $0.contains(secret) }) {
                        out[secret, default: 0] += 1
                        outByWay[way, default: 0] += 1
                    }
                }
            }
        }
    }
    check(out.values.reduce(0, +) <= 84, "other passwords do not go out: \(out)")
    print("Passwords in other ways: \(out.values.reduce(0, +)) of \(all) not hidden \(out) \(outByWay)")
}

/// Passwords in made-up chats, each right after somebody asked for it, looked at through a small window that moves up
/// and down.
/// None may reach Claude, also when the day was never on screen, or both have the same minute.
func testPasswordsInChats() throws {
    struct Dice: RandomNumberGenerator {
        var state: UInt64
        mutating func next() -> UInt64 {
            state = state &* 6364136223846793005 &+ 1442695040888963407
            return state ^ (state >> 29)
        }
    }
    let calendar = Calendar(identifier: .gregorian)
    let asks = [
        "whats the wifi password", "what's the wifi password?", "can u send me the wifi password", "wifi password pls",
    ]
    let words = [
        "ok", "yes", "lol", "shall we fly kites at the hill", "the red boat is at the pier",
        "bring the long rope please", "how many kites do we need?", "see you at the pier then",
    ]
    var out: [String: Int] = [:]
    var all: [String: Int] = [:]
    var hiddenOthers: [String: Int] = [:]
    var others = 0
    var wrong = 0
    var prices = 0
    for (isWeb, isGroup) in [(true, false), (true, true), (false, false), (false, true)] {
        for round in 0..<33 {
            var dice = Dice(state: UInt64(round) &* 7919 &+ 5)
            var chat: [(who: String, text: String, date: Date)] = []
            var date = readTime(round % 2 == 0 ? "2026-03-02T09:00" : "2026-03-02T23:30")!
            var secrets: [String: String] = [:]
            let people = isGroup ? ["ana.b", "leo.k", "sam.lee", ""] : ["sam.lee", ""]
            func say(_ text: String, _ gap: ClosedRange<Int>, who: String? = nil) {
                date += Double(Int.random(in: gap, using: &dice)) * 60
                chat.append((who ?? people.randomElement(using: &dice)!, text, date))
            }
            for part in 0..<3 {
                for _ in 0..<Int.random(in: 4...9, using: &dice) {
                    say(words.randomElement(using: &dice)!, 1...(Int.random(in: 0..<6, using: &dice) == 0 ? 900 : 40))
                }
                let asker = people.randomElement(using: &dice)!
                let letters = String((0..<7).map { _ in "abcdefghiklmnoprstuvw".randomElement(using: &dice)! })
                let kind = (round + part) % 4
                let secret = [
                    letters + "77", "B" + letters + "!9", String(Int.random(in: 10_000_000...99_999_999, using: &dice)),
                    letters,
                ][kind]
                secrets[secret] = ["letters and digits", "with a sign", "a number", "a plain word"][kind]
                say(asks.randomElement(using: &dice)!, 1...30, who: asker)
                say(secret, 0...1, who: people.filter { $0 != asker }.randomElement(using: &dice)!)
                if part == 1 {
                    for _ in 0..<4 { say("the boat leaves from the far side of the pier", 5...20) }
                    say("how much is the trip?", 5...20)
                    say("1\(round + 400)", 1...3)
                }
            }

            func isNewDay(_ index: Int) -> Bool {
                index == 0 || !calendar.isDate(chat[index - 1].date, inSameDayAs: chat[index].date)
            }

            func screen(_ range: Range<Int>, at now: Date) -> Capture {
                func day(_ index: Int) -> String {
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
                let minute = now.timeIntervalSince(readTime("2026-03-02T14:00")!) / 60
                guard isWeb else {
                    return instagram(
                        isGroup ? "Kite club" : "Sam Lee", isGroup ? nil : "sam.lee",
                        range.map { index in
                            let hasTime =
                                isNewDay(index) || chat[index].date.timeIntervalSince(chat[index - 1].date) > 3600
                            let name = day(index)
                            return (
                                chat[index].who.isEmpty ? "me.99" : chat[index].who,
                                (hasTime
                                    ? [
                                        name == "Today"
                                            ? clock(index)
                                            : name == "Yesterday"
                                                ? "Yesterday \(clock(index))" : "\(name), \(clock(index))"
                                    ] : []) + [chat[index].text]
                            )
                        }, minute: minute)
                }

                var lines: [String] = []
                for index in range {
                    let one = chat[index]
                    if isNewDay(index) { lines.append(day(index)) }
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
            var looks: [(Range<Int>, Date)] = []
            // Read as it comes in, or found later and scrolled up, or both.
            if round % 3 != 1 {
                for count in 1...chat.count where Int.random(in: 0..<3, using: &dice) > 0 {
                    looks.append((max(0, count - 6)..<count, max(date, chat[count - 1].date + 20)))
                }
            }
            if round % 3 != 0 {
                for from in stride(from: chat.count - 6, through: 0, by: -Int.random(in: 2...5, using: &dice)) {
                    looks.append((from..<(from + 6), date + 3600 + Double(chat.count - from) * 5))
                }
            }
            for (range, now) in looks { try store.save(screen(range, at: now), image: nil) }
            while try store.organise() {}
            let library = try Library(
                store: store, memory: store.people(), blocked: [], sending: ClaudeChoice(sendsChats: true),
                now: date + 90_000)
            let saved = try store.everyMessage(hiding: []).map(\.message.text)
            let sent = library.messages.map(\.message.text).joined(separator: "\n")
            for (secret, kind) in secrets where saved.contains(secret) {
                all[kind, default: 0] += 1
                if sent.contains(secret) { out["\(kind), \(isWeb ? "WhatsApp Web" : "Instagram")", default: 0] += 1 }
            }
            for text in saved where secrets[text] == nil {
                others += 1
                if !library.messages.contains(where: { $0.message.text == text }) {
                    hiddenOthers[text, default: 0] += 1
                    wrong += 1
                }
            }
            prices += saved.contains("1\(round + 400)") && sent.contains("1\(round + 400)") ? 1 : 0
        }
    }
    check(
        all.values.reduce(0, +) > 350 && out.values.reduce(0, +) <= 4 && prices > 100,
        "passwords in chats stay here: \(out)")
    print(
        "Passwords in chats: \(all.values.reduce(0, +)) saved \(all), \(out.values.reduce(0, +)) not hidden \(out). Others hidden: \(wrong) of \(others) \(hiddenOthers). Prices still there: \(prices)"
    )
}

/// Claude in Ask, with made-up saved data, a made-up key and written replies. Nothing here goes online.
func refusal(_ why: String) -> Data {
    try! JSONSerialization.data(withJSONObject: [
        "type": "error", "error": ["type": "invalid_request_error", "message": why],
    ])
}

/// What Anthropic refuses with 400, from its pages "Handle tool calls", "Thinking with tool use" and "Claude API
/// errors", December 2026.
/// One for each question: thoughts go back only while Claude works on that one.
final class ClaudeRules: Sendable {
    private let known = Mutex<(ids: Set<String>, before: [String: [Data]], thoughts: [String: [String]])>(
        ([], [:], [:]))
    private func pack(_ body: [String: Any], _ count: Int) -> Data {
        try! JSONSerialization.data(
            withJSONObject: [
                "system": body["system"] ?? "", "tools": body["tools"] ?? [],
                "messages": Array((body["messages"] as! [[String: Any]]).prefix(count)),
            ], options: .sortedKeys)
    }

    func broken(_ data: Data) -> String? {
        guard let body = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            let messages = body["messages"] as? [[String: Any]], !messages.isEmpty
        else { return "no messages" }
        let tools = Set((body["tools"] as? [[String: Any]] ?? []).compactMap { $0["name"] as? String })
        let known = known.withLock { $0 }
        var seen: Set<String> = []
        var open: [String] = []
        if messages.first?["role"] as? String != "user" { return "the first message must be the user's" }
        if messages.last?["role"] as? String != "user" { return "the conversation must end with a user message" }
        for (place, message) in messages.enumerated() {
            let blocks = message["content"] as? [[String: Any]] ?? []
            let role = message["role"] as? String ?? ""
            guard ["user", "assistant"].contains(role) else { return "messages.\(place): role \(role)" }
            if blocks.isEmpty { return "messages.\(place): content must not be empty" }
            let results = blocks.filter { $0["type"] as? String == "tool_result" }.map {
                $0["tool_use_id"] as? String ?? ""
            }
            // All answers to the message before, and before any text.
            if role == "user"
                ? Set(results) != Set(open) || results.count != open.count : !results.isEmpty || !open.isEmpty
            {
                return
                    "messages.\(place): tool_use ids \(open) need tool_result blocks immediately after, and got \(results)"
            }
            if blocks.prefix(results.count).contains(where: { $0["type"] as? String != "tool_result" }) {
                return "messages.\(place): text before a tool_result"
            }
            open = []
            for (index, block) in blocks.enumerated() {
                switch block["type"] as? String {
                case "text":
                    if (block["text"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        return "messages.\(place).content.\(index): text content blocks must be non-empty"
                    }
                case "tool_use":
                    let id = block["id"] as? String ?? ""
                    if role != "assistant" || id.wholeMatch(of: #/[A-Za-z0-9_-]+/#) == nil
                        || !tools.contains(block["name"] as? String ?? "") || !(block["input"] is [String: Any])
                    {
                        return "messages.\(place).content.\(index): not a tool_use"
                    }
                    if !seen.insert(id).inserted {
                        return "messages.\(place).content.\(index): `tool_use` ids must be unique"
                    }
                    open.append(id)
                    if let thoughts = known.thoughts[id], blocks.compactMap({ $0["signature"] as? String }) != thoughts
                    {
                        return "messages.\(place): thinking blocks cannot be modified"
                    }
                case "thinking":
                    if known.before[block["signature"] as? String ?? ""]?.contains(pack(body, place)) != true {
                        return
                            "messages.\(place).content.\(index): Invalid `signature` in `thinking` block. The block is bound to a different conversation."
                    }
                default: break
                }
            }
        }
        return nil
    }

    /// A made-up reply as Claude would give it: no id comes twice, and its thoughts belong to this conversation.
    func given(_ reply: Data, for request: Data) -> Data {
        guard var whole = try? JSONSerialization.jsonObject(with: reply) as? [String: Any],
            var blocks = whole["content"] as? [[String: Any]],
            let body = try? JSONSerialization.jsonObject(with: request) as? [String: Any],
            let messages = body["messages"] as? [[String: Any]]
        else { return reply }
        let used = Set(messages.flatMap { $0["content"] as? [[String: Any]] ?? [] }.compactMap { $0["id"] as? String })
        known.withLock { known in
            let thoughts = blocks.compactMap { $0["signature"] as? String }
            for thought in thoughts { known.before[thought, default: []].append(pack(body, messages.count)) }
            for index in blocks.indices {
                if var id = blocks[index]["id"] as? String {
                    while used.contains(id) || !known.ids.insert(id).inserted { id += "x" }
                    blocks[index]["id"] = id
                    known.thoughts[id] = thoughts
                }
            }
        }
        whole["content"] = blocks
        return try! JSONSerialization.data(withJSONObject: whole)
    }
}

func testClaude() async throws {
    let store = try Store(file: folder.appending(path: "claude.db"), key: SymmetricKey(size: .bits256))
    let now = readTime("2026-12-26T18:00")!
    func save(_ app: String, _ id: String, _ title: String, _ url: String?, _ text: String) throws {
        try store.save(
            Capture(date: now - 3600, app: app, bundleID: id, title: title, url: url, text: text, fromPicture: false),
            image: nil)
    }
    try save(
        "WhatsApp", "net.whatsapp.WhatsApp", "WhatsApp", nil,
        "Messages in chat with Mina Park\nmessage, the blue kayak costs 450, 24 December at 10:05, Received from Mina Park"
    )
    try save(
        "WhatsApp", "net.whatsapp.WhatsApp", "WhatsApp", nil,
        "Messages in chat with Mina Park\nmessage, the kayak shed password is, 24 December at 10:06, Received from Mina Park\nmessage, kayakwalrus9, 24 December at 10:07, Received from Mina Park"
    )
    try save(
        "Google Chrome", "com.google.Chrome", "Kayak shop - Google Chrome", "https://kayaks.example/",
        "Red kayak for 320\nPassword: hunter2horse")
    try save(
        "Google Chrome", "com.google.Chrome", "Telegram Web - Google Chrome", "https://web.telegram.org/k/",
        "kayak secret plan 99")
    try save("Google Chrome", "com.google.Chrome", "Sam Lee - Google Chrome", nil, "kayak meeting 555")
    try save("Bank", "com.example.bank", "Bank", nil, "kayak loan 777")
    try save(
        "Google Chrome", "com.google.Chrome", "Inbox - Google Chrome", "https://mail.google.com/mail/u/0/",
        "kayak invoice 611")
    try save("Mail", "com.apple.mail", "Inbox", nil, "kayak receipt 612")
    try save("ChatGPT", "com.openai.chat", "ChatGPT", nil, "kayak advice 613")
    try save(
        "Google Chrome", "com.google.Chrome", "Boat house - Google Chrome", "https://boats.example/",
        "Boat house\nPassword\nboatkayak7")
    while try store.organise() {}
    let memory = try store.people()
    let all = ClaudeChoice(sendsChats: true, sendsMail: true, sendsLists: true)
    typealias Sent = [[String: Any]]
    func content(_ blocks: String, _ stop: String) -> String {
        #"{"content":\#(blocks),"stop_reason":"\#(stop)","usage":{"input_tokens":1000,"cache_read_input_tokens":2000,"output_tokens":100}}"#
    }
    let looks = content(
        #"[{"type":"thinking","thinking":"","signature":"abc/+="},{"type":"tool_use","id":"t1","name":"search","input":{"words":"kayak"}},{"type":"tool_use","id":"t2","name":"search","input":{"words":"boat"}}]"#,
        "tool_use")
    func ask(
        _ replies: [(Int, String)], sending: ClaudeChoice = ClaudeChoice(), earlier: [Answer] = [],
        _ text: String = "how much is the kayak"
    ) async throws -> (answer: Answer, use: ClaudeUse, bodies: [Data]) {
        let bodies = Mutex<[Data]>([])
        let rules = ClaudeRules()
        let answer = try await askClaude(
            text, key: "made-up", sending: sending, earlier: earlier, store: store, memory: memory,
            blocked: ["com.example.bank"],
            send: { request in
                let count = bodies.withLock {
                    $0.append(request.httpBody!)
                    return $0.count
                }
                guard request.url?.absoluteString == "https://api.anthropic.com/v1/messages",
                    request.value(forHTTPHeaderField: "x-api-key") == "made-up"
                else { return (Data(), 0) }
                let reply = replies[min(count, replies.count) - 1]
                if let broken = rules.broken(request.httpBody!) {
                    check(false, "Anthropic would refuse this: \(broken)")
                    return (refusal(broken), 400)
                }
                return (rules.given(Data(reply.1.utf8), for: request.httpBody!), reply.0)
            }, local: { _, _, _ in nil }, now: now)
        return (answer, answer.sent ?? ClaudeUse(), bodies.withLock { $0 })
    }
    // Without the random ids of lookups: "555" can be in one by chance.
    func text(_ bodies: [Data]) -> String {
        bodies.map { String(decoding: $0, as: UTF8.self) }.joined().replacing(#/own-[0-9A-F-]{36}/#, with: "own")
    }
    let page = content(#"[{"type":"text","text":"Notes: price.\nAnswer: The red kayak is 320 (p0)."}]"#, "end_turn")
    let alone = try await ask([(200, looks), (200, page)], sending: ClaudeChoice())
    let sent = text(alone.bodies)
    check(
        alone.answer.model == "Claude" && alone.answer.headline.contains("320"),
        "Claude looks things up and answers: \(alone.answer.headline)")
    check(
        sent.contains("Red kayak for 320") && !sent.contains("Mina") && !sent.contains("450")
            && !sent.contains("plan 99") && !sent.contains("555"),
        "without chats, no message, name or chat page is sent")
    check(!sent.contains("611") && !sent.contains("612") && !sent.contains("613"), "nor mail, nor talks with AI apps")
    check(
        !sent.contains("777") && !sent.contains("hunter2horse") && !sent.contains("boatkayak7"),
        "blocked apps and passwords are not sent, also not one with its label on the line above")
    check(
        alone.answer.notes.contains { $0.contains("did not get your chats, mail and talks with AI apps") },
        "an answer without them says so")
    let body = try JSONSerialization.jsonObject(with: alone.bodies.last!) as! [String: Any]
    let talk = body["messages"] as! Sent
    check(
        body["model"] as? String == "claude-haiku-5-5" && body["temperature"] == nil
            && (body["tools"] as? Sent)?.allSatisfy { $0["input_schema"] != nil } == true,
        "a request that Haiku 5.5 takes")
    check(
        (body["thinking"] as? [String: String])?["type"] == "adaptive"
            && (body["output_config"] as? [String: String])?["effort"] == "high" && !sent.contains("Notes:")
            && !sent.contains("In the notes"), "Claude thinks by itself, and is not asked for notes")
    check(
        zip(talk, talk.dropFirst()).allSatisfy { $0["role"] as? String != $1["role"] as? String }
            && talk.first?["role"] as? String == "user", "the two sides take turns")
    let back = talk.first { ($0["content"] as? Sent)?.first?["type"] as? String == "thinking" }?["content"] as? Sent
    check(back?.count == 3 && back?[0]["signature"] as? String == "abc/+=", "its thoughts go back unchanged")
    check(
        talk.contains { ($0["content"] as? Sent)?.compactMap { $0["tool_use_id"] as? String } == ["t1", "t2"] },
        "the results of one step are one message")
    let first = (try JSONSerialization.jsonObject(with: alone.bodies[0]) as! [String: Any])["messages"] as! Sent
    check(
        NSArray(array: Array(talk.prefix(first.count))).isEqual(to: first),
        "a later request only adds to the one before")
    check(
        alone.use.requests == 3
            && ["Red kayak for 320", #"Lookup: search {"words":"boat"}"#, "Claude's own thoughts"].allSatisfy(
                alone.use.sent.contains)
            && abs(alone.use.dollars - 0.00051) < 0.000001,
        "all that was sent is shown, and what it cost: \(alone.use.dollars)")
    check(alone.answer.toCopy.hasSuffix("Written by Claude, online"), "copied text says who wrote it")

    let open = try await ask([(200, looks), (200, page)], sending: all)
    let chats = try await ask([(200, looks), (200, page)], sending: ClaudeChoice(sendsChats: true))
    let talks = try await ask([(200, looks), (200, page)], sending: all, "what did chatgpt say about the kayak")
    let mailOnly = text(try await ask([(200, looks), (200, page)], sending: ClaudeChoice(sendsMail: true)).bodies)
    check(
        mailOnly.contains("611") && !["450", "555", "plan 99", "Mina"].contains(where: mailOnly.contains),
        "mail without chats, and without a page that may be one: \(["450", "555", "plan 99", "Mina"].compactMap { word in mailOnly.range(of: word).map { mailOnly[(mailOnly.index($0.lowerBound, offsetBy: -60, limitedBy: mailOnly.startIndex) ?? mailOnly.startIndex)...].prefix(130) } })"
    )
    let closed = try await ask([(200, looks), (200, page)], "what did chatgpt say about the kayak")
    check(
        !["450", "611", "612", "613"].contains(
            where: text(closed.bodies).replacingOccurrences(
                of: "own-[0-9A-Fa-f-]{36}", with: "", options: .regularExpression
            ).contains), "also not when the question asks for a talk with an AI")
    check(
        ["450", "611", "612"].allSatisfy(text(open.bodies).contains) && text(talks.bodies).contains("613")
            && !open.answer.notes.contains { $0.contains("did not get") }, "all of it, if you include it")
    check(
        text(chats.bodies).contains("kayak shed password")
            && !text(open.bodies + chats.bodies).contains("kayakwalrus9"),
        "a password sent as its own message stays here")
    check(
        text(chats.bodies).contains("450") && !["611", "612", "613"].contains(where: text(chats.bodies).contains),
        "chats without mail")
    var local = Answer(question: "how much is the blue one", headline: "Mina wrote 450.")
    local.model = "Qwen"
    let later = try await ask([(200, looks), (200, page)], earlier: [local])
    check(!text(later.bodies).contains("450"), "an answer made from chats on this Mac is not sent later")
    let named = try await ask([(200, looks), (200, page)], "what did mina say about it")
    check(!text(named.bodies).contains("Mina Park"), "the full name of a person is not added to the question")

    // A page that tricks Claude into asking for everything at once.
    let many = content(
        "["
            + (0..<30).map { #"{"type":"tool_use","id":"n\#($0)","name":"search","input":{"words":"kayak \#($0)"}}"# }
            .joined(separator: ",") + "]", "tool_use")
    let greedy = try await ask([(200, many), (200, page)])
    let refusals = text([greedy.bodies[1]]).components(separatedBy: "Not looked up").count - 1
    check(refusals == 26, "at most four lookups at once: \(refusals) refused")
    for (status, reply, words) in [
        (401, "{}", "did not accept the key"), (307, "", "307"),
        (400, #"{"error":{"message":"Your credit balance is too low"}}"#, "no credit"),
        (400, #"{"error":{"message":"needs a workspace"}}"#, "needs a workspace"), (429, "", "limit"),
        (529, "", "busy"),
        (200, "x", "could not be read"), (200, content("[]", "refusal"), "declined"),
        (200, content("[]", "max_tokens"), "cut off"),
    ] {
        let failed = try await ask([(status, reply)], sending: all)
        check(
            failed.answer.notes.contains { $0.contains(words) } && failed.answer.model != "Claude"
                && failed.use.sent.contains("kayak"),
            "a failure is told in words, with what was sent: \(failed.answer.notes)")
    }

    // One shared word is not an answer: it stands below, and never large. Also if an AI on this Mac was asked and wrote
    // nothing.
    let desk = newStore()
    try desk.save(
        Capture(
            date: now - 3_600, app: "Writer", bundleID: "com.example.writer", title: "essay-walrus.pages", url: nil,
            text: "Lanterns and kites", fromPicture: false), image: nil)
    for said in [nil, "NONE"] as [String?] {
        let due = try await askClaude(
            "when is the essay due", key: "made-up", sending: all, earlier: [], store: desk, memory: desk.people(),
            blocked: [], send: { _ in (Data(), 529) }, local: { _, _, _ in said }, now: now)
        check(
            due.headline.hasPrefix("I couldn't work that out without Claude. ") && !due.headline.contains("walrus")
                && due.groups.flatMap(\.items).contains { $0.title.contains("walrus") }
                && due.notes.contains { $0.contains("Nothing has all of these words") },
            "one shared word is not the answer: \(due.headline) \(due.notes) \(due.groups.flatMap(\.items).map(\.title))"
        )
    }

    // A hidden number can be the new price.
    let kiteShop = newStore()
    try kiteShop.save(
        whatsAppWeb(
            "Contact", "Sam Lee",
            [
                "Today", "Sam Lee:", "the green rope is 200", "13:00", "the kite is 300", "13:01",
                "whats the wifi password", "13:02", "58213344", "13:03",
            ]), image: nil)
    while try kiteShop.organise() {}
    let shop = try Library(store: kiteShop, memory: kiteShop.people(), blocked: [], sending: all, now: now)
    let kite = shop.messages.first { $0.message.text == "the kite is 300" }!
    let sentLine = shop.line(kite)
    check(
        sentLine.hasSuffix("(A later message with a number is hidden here.)")
            && !shop.lines(shop.messages).contains("58213344")
            && !shop.line(shop.messages.first { $0.message.text.hasPrefix("whats") }!).contains("later message"),
        "Claude is told that a later number is hidden: \(sentLine)")
    let price = content(#"[{"type":"text","text":"Answer: The kite is 300 (m\#(kite.message.id))."}]"#, "end_turn")
    let priced = try await askClaude(
        "how much is the kite", key: "made-up", sending: all, earlier: [], store: kiteShop, memory: kiteShop.people(),
        blocked: [], send: { _ in (Data(price.utf8), 200) }, local: { _, _, _ in nil }, now: now)
    check(
        priced.headline.contains("300")
            && priced.notes.contains { $0.contains("later message with a number in the chat with Sam Lee was hidden") },
        "and so are you: \(priced.headline) \(priced.notes)")
    // No Claude, and no AI on this Mac: that is not the same as "your messages don't say".
    for (status, words) in [(401, "did not accept the key"), (402, "no credit"), (529, "busy")] {
        let kayak = try await ask([(status, "")], sending: all, "when did mina buy the kayak").answer
        let shoe = try await ask([(status, "")], sending: all, "what is mina's shoe size").answer
        let none = try await ask([(status, "")], sending: all, "how much is the submarine").answer
        for one in [kayak, shoe, none] {
            check(
                one.headline.hasPrefix("I couldn't work that out without Claude. ") && one.headline.contains(words)
                    && !one.notes.contains { $0.contains("simpler way") },
                "it says that it was not worked out, and why: \(one.headline) \(one.notes)")
        }
        check(
            kayak.picked.contains { $0.text.contains("blue kayak costs 450") }
                && kayak.notes.contains { $0.contains("share the most words") } && !shoe.picked.isEmpty
                && shoe.notes.contains { $0.contains("newest messages") },
            "with the closest messages: \(kayak.picked.map(\.text)) \(kayak.notes) \(shoe.notes)")
        check(
            none.picked.isEmpty
                && none.notes.contains { $0.contains("only for its words: I found nothing saved about “submarine”") },
            "or that no word was found: \(none.notes)")
    }
    let readHere = try await reply(
        to: "what is mina's shoe size", earlier: [], store: store, memory: memory, blocked: [],
        think: { _, _, _ in "NONE" }, isStrong: false, now: now)
    let nobody = try await reply(
        to: "what is mina's shoe size", earlier: [], store: store, memory: memory, blocked: [],
        think: { _, _, _ in nil }, isStrong: false, now: now)
    check(
        readHere.headline.contains("don't say") && nobody.headline.contains("No AI on this Mac answered")
            && !nobody.picked.isEmpty, "without Claude too: \(readHere.headline) \(nobody.headline)")
    // Long talks, with lists, chats, checks and lookups in all of them, also some that Claude makes in one step.
    let threeLists = content(
        ##"[{"type":"thinking","thinking":"","signature":"s1"},{"type":"text","text":"Let me look."},{"type":"tool_use","id":"l1","name":"list","input":{"what":"pages"}},{"type":"tool_use","id":"l2","name":"list","input":{"what":"messages"}},{"type":"tool_use","id":"l3","name":"list","input":{"what":"videos"}}]"##,
        "tool_use")
    let fiveLooks = content(
        ##"[{"type":"tool_use","id":"m1","name":"search","input":{"words":"kayak"}},{"type":"tool_use","id":"m2","name":"search","input":{"words":"boat"}},{"type":"tool_use","id":"m3","name":"open","input":{"id":"p0"}},{"type":"tool_use","id":"m4","name":"activity","input":{}},{"type":"tool_use","id":"m5","name":"chat","input":{"name":"Mina"}}]"##,
        "tool_use")
    let unproven = content(
        ##"[{"type":"thinking","thinking":"","signature":"s2"},{"type":"text","text":"Answer: Yes, Mina bought 48 kayaks on 3 May for 9999."}]"##,
        "end_turn")
    let noReply = content("[]", "end_turn")
    let short = content(##"[{"type":"text","text":"<answer>The red kayak is 320 (p0).</answer>"}]"##, "end_turn")
    let longTalks = [
        [
            "how much is the kayak", "show me in a list", "and the pages", "in a table", "what about mina",
            "show all of them", "and yesterday?", "give me in list",
        ],
        [
            "show me all the pages i opened", "show me in a list", "show me in a list", "show me in a list",
            "all of them", "what did mina say",
        ],
        [
            "what did mina say", "who got the kayak", "and who all", "did mina buy the kayak", "are you sure",
            "list them", "what did i do today", "show me in a list",
        ],
    ]
    var asked = 0
    for (round, talk) in longTalks.enumerated() {
        for replies in [
            [(200, threeLists), (200, page)],
            [(200, looks), (200, threeLists), (200, fiveLooks), (200, unproven), (200, short)],
            [(200, unproven), (200, noReply), (200, page)],
            [(200, threeLists), (200, unproven), (200, fiveLooks), (200, noReply), (200, short), (200, page)],
        ] {
            var earlier: [Answer] = []
            for text in talk {
                let one = try await ask(replies, sending: all, earlier: earlier, text)
                check(one.use.problem == nil, "talk \(round), \(text): \(one.use.problem ?? "")")
                asked += one.use.requests
                earlier.append(one.answer)
            }
        }
    }
    check(asked > 200, "long talks: \(asked) requests")
    // Refused once for its form, the question goes out again with only the last answer.
    let start = try await ask([(200, threeLists), (200, page)], sending: all, "show me all the pages i opened")
    let why = String(decoding: refusal("messages.15.content.1: `tool_use` ids must be unique"), as: UTF8.self)
    let again = try await ask(
        [(400, why), (200, page)], sending: all, earlier: [start.answer, start.answer], "show me in a list")
    check(
        again.answer.model == "Claude" && again.use.problem == nil && again.bodies.count == 2
            && again.bodies[1].count < again.bodies[0].count
            && again.answer.notes.contains { $0.contains("only your last question") },
        "a refused request goes out once more, shorter: \(again.answer.headline) \(again.answer.notes) \(again.bodies.map(\.count))"
    )
    check(
        text([again.bodies[1]]).contains("Answer: \(start.answer.headline)") && again.answer.isList
            && again.answer.lists.count == 3,
        "with the last answer in words, and its lists looked up again: \(start.answer.headline) \(again.answer.lists)")
    let twice = try await ask([(400, why)], sending: all, earlier: [start.answer], "show me in a list")
    check(
        twice.bodies.count == 2 && twice.answer.model != "Claude"
            && ([twice.answer.headline] + twice.answer.notes).contains { $0.contains("Anthropic refused") },
        "and not a third time: \(twice.bodies.count) \(twice.answer.notes)")
    let unpaid = try await ask(
        [(400, String(decoding: refusal("Your credit balance is too low"), as: UTF8.self))], sending: all,
        earlier: [start.answer], "show me in a list")
    let badKey = try await ask([(401, why)], sending: all, earlier: [start.answer], "show me in a list")
    check(unpaid.bodies.count == 1 && badKey.bodies.count == 1, "nor for the money or the key")
    let offline = ClaudeTalk(key: "made-up", send: { _ in throw URLError(.notConnectedToInternet) }, log: { _ in })
    _ = await offline.step(Data(#"{"messages":[{"role":"user","content":"hello"}]}"#.utf8))
    check(
        offline.use.requests == 0 && offline.use.sent.isEmpty && offline.use.problem?.contains("internet") == true,
        "without internet nothing counts as sent")
    let said = hideAnnounced(
        [
            ("the shed password is", now), ("walrus7", now + 20), ("see you at six then ok", now + 40),
            ("bye", now + 60), ("what's the pin?", now + 5000), ("one sec", now + 5010), ("4411", now + 5020),
            ("the kayak is red", now + 9000), ("nice", now + 9001),
        ].map { ($0.0, $0.1, true) })
    check(
        said[1] == hiddenMark && said[6] == hiddenMark && said[2] == "see you at six then ok" && said[3] == "bye"
            && said[8] == "nice" && said[0] == "the shed password is", "a password in its own message: \(said)")
    let late = hideAnnounced(
        ([
            "whats the wifi password", "one sec", "let me look", "its on the router", "k", "here it is: tulip77",
            "Blue!sky9", "58213344", "thanks!!", "be there in 10mins", "see https://a.example/b2", "@sam77 look",
            "party at 19:30", "tulips",
        ].enumerated().map { ($1, now + Double($0) * 200) } + [("walrus88", now + 200_000)]).map { ($0.0, $0.1, true) })
    check(late.indices.filter { late[$0] == hiddenMark } == [5, 6, 7, 14], "and one that comes later: \(late)")
    func hides(_ texts: [String]) -> [String] {
        let all = hideAnnounced(texts.enumerated().map { ($1, now + Double($0) * 600, true) })
        return zip(texts, all).filter { $0 != $1 }.map(\.0)
    }
    let mixed = [
        "whats the wifi password", "one sec pls bro wait", "ok no hurry at all", "how much is the trip", "1450", "2026",
        "iphone15", "Blue!sky9",
    ]
    check(hides(mixed) == ["Blue!sky9"], "a number after another question is no password: \(hides(mixed))")
    check(
        hides([
            "whats the wifi password", "wait let me go look", "math101 is at 9", "write to ana7@mail.example",
            "it's tulip77",
        ]) == ["it's tulip77"] && hides(["i hate password rules so much", "same here", "lol", "4411"]).isEmpty,
        "nor what only looks a bit like it")
    check(
        hides(["whats the wifi password", "ok", "yes bro"]).isEmpty
            && hides(["whats the wifi password", "okra"]) == ["okra"]
            && hides(["whats the wifi password", "yes99"]) == ["yes99"], "a plain yes is no password")
    let minute = Date(timeIntervalSince1970: 1_772_460_000)
    check(
        hideAnnounced([
            ("tulip77", minute, true), ("walrus", minute, true), ("whats the wifi password", minute, true),
            ("58213344", minute + 60, true),
        ]) == [hiddenMark, hiddenMark, "whats the wifi password", hiddenMark],
        "in one minute the question counts as the first")
    check(
        hideAnnounced(
            [
                ("tulip77", minute, true), ("see you at the pier then", minute, true),
                ("whats the wifi password", minute + 300, false),
            ], bySaving: true)[0] == hiddenMark, "without a day the question can stand on either side")
    check(
        hideAnnounced(
            [
                ("how much is the trip", minute, false), ("1450", minute, false),
                ("whats the wifi password", minute, false), ("lol sure", minute, false),
            ], bySaving: true
        ).prefix(2) == ["how much is the trip", "1450"], "but a number right after its own question stays")
    for start in ["whats ur door code", "the code is", "can u send me the login", "what's the pin?"] {
        check(
            hides([start, "4411"]) == ["4411"]
                && hides([start, "one moment i have to look", "sorry my phone is slow", "44112"]) == ["44112"],
            "asked for: \(start)")
    }

    var worked = ChatMessage(
        text: "the boat leaves tomorrow", isMine: false, time: "10:05", sent: readTime("2026-03-02T10:05")!, seen: now,
        app: "x")
    let known = Asked(account: 1, message: worked, name: "Ana")
    worked.isDayGuessed = true
    let guessed = Asked(account: 1, message: worked, name: "Ana")
    check(
        messageLine(guessed, "Ana", names: ["Ana"]).hasPrefix("Probably Mon")
            && messageLine(guessed, "Ana", names: ["Ana"]).contains("tomorrow")
            && messageLine(known, "Ana", names: ["Ana"]).hasPrefix("Mon"),
        "a day that was worked out: \(messageLine(guessed, "Ana", names: ["Ana"]))")
    let days = ["2026-12-31T20:00", "2027-01-02T10:00", "2027-03-03T10:00"].map {
        String(messageLine(known, "Ana", names: ["Ana"], now: readTime($0)!).prefix(14))
    }
    check(days == ["Mon 2 Mar at 1", "Mon 2 Mar at 1", "Mon, 2 Mar 202"], "an old message has its year: \(days)")
    check(
        messageEvidence(guessed).when.hasPrefix("probably ") && !messageEvidence(known).when.hasPrefix("probably")
            && AnswerGroup(name: "Messages", symbol: "", items: [messageEvidence(guessed)]).table.rows[0].cells[2]
                .hasPrefix("probably "),
        "also in a list")
    let elsewhere = URLRequest(url: URL(string: "https://elsewhere.example/")!)
    let task = URLSession.shared.dataTask(with: elsewhere)
    let followed = await NoRedirects().urlSession(
        .shared, task: task,
        willPerformHTTPRedirection: HTTPURLResponse(
            url: elsewhere.url!, statusCode: 307, httpVersion: nil, headerFields: nil)!, newRequest: elsewhere)
    check(followed == nil, "a redirect is not followed")
    for (app, url, isIt) in [
        ("com.google.Chrome", "https://mail.google.com/mail/u/0/", true),
        ("com.google.Chrome", "https://www.perplexity.ai/search", true), ("com.google.Chrome", nil, true),
        ("com.apple.mail", nil, true),
        ("com.google.Chrome", "https://mailchimp.example/", false),
        ("com.google.Chrome", "https://notclaude.ai/", false), ("com.apple.TextEdit", nil, false),
    ] as [(String, String?, Bool)] {
        check(isMailOrAITalk(app: app, url: url) == isIt, "mail or a talk with an AI: \(app) \(url ?? "no address")")
    }

    let keychain = ClaudeKeychain(service: "local.startup1.mycelium.test.\(UUID())")
    let saves = Mutex(0)
    defer { try? keychain.write("key", nil) }
    let settings = await ClaudeSettings(keychain: keychain) { request in
        (Data(), request.value(forHTTPHeaderField: "x-api-key") == "good" && request.httpBody == nil ? 200 : 401)
    }
    await MainActor.run {
        settings.changed = { saves.withLock { $0 += 1 } }
        settings.load(ClaudeChoice())
        settings.choose(ClaudeChoice())
        check(!settings.isOn, "Claude cannot be on without a key")
    }
    await settings.save("bad")
    let refused = await (settings.hasKey, settings.problem)
    check(
        !refused.0 && refused.1?.contains("did not accept") == true && !keychain.has("key"),
        "a key that does not work is not kept")
    await settings.save(" good\n")
    await MainActor.run {
        check(settings.hasKey && !settings.isOn && keychain.read("key") == "good", "a key alone turns nothing on")
        settings.choose(ClaudeChoice(sendsChats: true))
        check(
            settings.choice == ClaudeChoice(sendsChats: true, sendsMail: false) && saves.withLock { $0 } == 1,
            "the choice is saved")
        settings.changed = { throw StoreError("full") }
        settings.choose(ClaudeChoice(sendsChats: true, sendsMail: true))
        check(!settings.isOn && settings.problem?.contains("not saved") == true, "off, if the choice cannot be saved")
        settings.changed = {}
        settings.choose(ClaudeChoice())
        settings.removeKey()
        settings.forgetOff()
        check(
            !settings.hasKey && !settings.isOn && !keychain.has("key"), "the key can be removed, and Claude is off then"
        )
    }

    // What cannot be written into the list is not sent.
    let nothing = Mutex(0)
    let talkWithoutLog = ClaudeTalk(
        key: "made-up",
        send: { _ in
            nothing.withLock { $0 += 1 }
            return (Data(), 200)
        }, log: { _ in throw StoreError("full") })
    let unlogged = await talkWithoutLog.step(Data(#"{"messages":[{"role":"user","content":"hello"}]}"#.utf8))
    check(
        unlogged == nil && nothing.withLock { $0 } == 0 && talkWithoutLog.use.problem == "full",
        "what cannot be logged is not sent, and it says why")
}

/// What OpenAI refuses, from its pages "Function calling" and "Reasoning models", December 2026. Made up from what they
/// say, not tried there.
func brokenForGPT(_ data: Data) -> String? {
    guard let body = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
        let input = body["input"] as? [[String: Any]], !input.isEmpty
    else { return "no input" }
    let tools = Set(
        (body["tools"] as? [[String: Any]] ?? []).compactMap {
            $0["type"] as? String == "function" ? $0["name"] as? String : nil
        })
    var open: Set<String> = []
    var seen: Set<String> = []
    for (place, item) in input.enumerated() {
        // Its own items come back whole. Of ours, only the text of an answer has no parts.
        let own = item["id"] != nil
        switch item["type"] as? String {
        case "message" where item["content"] is String:
            if item["role"] as? String != "assistant" || (item["content"] as! String).isEmpty || own {
                return "input.\(place): plain content"
            }
        case "message":
            if item["role"] as? String == "assistant", !own || item["status"] == nil {
                return "input.\(place): its own message without id and status"
            }
            let parts = item["content"] as? [[String: Any]] ?? []
            let kind = item["role"] as? String == "assistant" ? "output_text" : "input_text"
            if parts.isEmpty
                || parts.contains(where: { $0["type"] as? String != kind || ($0["text"] as? String ?? "").isEmpty })
            {
                return "input.\(place): content"
            }
            if !open.isEmpty { return "input.\(place): no output for \(open)" }
        case "function_call":
            let id = item["call_id"] as? String ?? ""
            if id.isEmpty || id.count > 64 || !seen.insert(id).inserted
                || !tools.contains(item["name"] as? String ?? "") || !(item["arguments"] is String)
            {
                return "input.\(place): function_call \(id)"
            }
            if !own, !id.hasPrefix("own-") { return "input.\(place): its own call without its id" }
            open.insert(id)
        case "function_call_output":
            if open.remove(item["call_id"] as? String ?? "") == nil || !(item["output"] is String) {
                return "input.\(place): an output without its call"
            }
        case "reasoning":
            if (item["encrypted_content"] as? String ?? "").isEmpty || item["summary"] == nil || !own {
                return "input.\(place): reasoning without its content"
            }
        default: return "input.\(place): type"
        }
    }
    return open.isEmpty ? nil : "no output for \(open)"
}

/// The model, the effort and fast mode. All answers are made up, so nothing is sent or paid.
@MainActor
func testClaudeWay() async throws {
    let plain = ClaudeWay()
    let fast = ClaudeWay(model: .fable, effort: .max, isFast: true)
    func choice(_ way: ClaudeWay) -> ClaudeChoice {
        var one = ClaudeChoice()
        one.way = way
        return one
    }

    func fields(_ way: ClaudeWay) throws -> [String: Any] {
        let request = Data(
            #"{"messages":[{"role":"system","content":"rules"},{"role":"user","content":"hello"}],"tools":[]}"#.utf8)
        return try JSONSerialization.jsonObject(with: ClaudeTalk.translate(request, way)!) as! [String: Any]
    }
    check(
        ClaudeChoice().way == plain && plain.model.rawValue == claudeModel && plain.effort == .high
            && choice(plain) == ClaudeChoice(), "Haiku 5.5 with high effort, until you choose")
    let old = try JSONDecoder().decode(ClaudeChoice.self, from: Data(#"{"sendsChats":true,"sendsMail":false}"#.utf8))
    check(old.way == plain && old.sendsChats, "a choice from before stays as it was")
    let odd = try JSONDecoder().decode(
        ClaudeChoice.self,
        from: Data(
            #"{"sendsChats":true,"sendsMail":false,"model":"claude-made-up-9","effort":"huge","isFast":true}"#.utf8))
    check(odd.way == plain && odd.sendsChats, "a model and an effort that nobody knows count as not chosen")
    check(
        try JSONDecoder().decode(ClaudeChoice.self, from: JSONEncoder().encode(choice(fast))).way == fast,
        "the choice is kept")
    for model in ClaudeModel.allCases {
        let asked = try fields(choice(ClaudeWay(model: model, effort: .low, isFast: true)).way)
        check(
            asked["model"] as? String == model.rawValue
                && (asked["output_config"] as? [String: String])?["effort"] == "low"
                && (asked["speed"] as? String == "fast") == [.olderOpus, .fable].contains(model),
            "\(model.name) is asked, and fast mode only where it has one")
    }
    let before = try fields(plain)
    check(
        before["speed"] == nil && before["max_tokens"] as? Int == 16000
            && (before["output_config"] as? [String: String])?["effort"] == "high", "the request is the same as before")
    check(try fields(fast)["max_tokens"] as? Int == 32000, "room for longer thoughts")
    let million: [String: Any] = ["input_tokens": 1_000_000, "output_tokens": 1_000_000]
    func costs(_ usage: [String: Any], _ way: ClaudeWay, _ dollars: Double) -> Bool {
        abs(ClaudeTalk.dollars(usage, way) - dollars) < 1e-9
    }
    check(
        costs(million, ClaudeWay(model: .sonnet), 12) && costs(million, ClaudeWay(model: .opus), 24)
            && costs(million, fast, 96) && costs(million, plain, 3), "each model has its price")
    check(
        costs(million.merging(["speed": "standard"]) { $1 }, fast, 48)
            && costs(
                ["cache_read_input_tokens": 1_000_000, "cache_creation_input_tokens": 1_000_000],
                ClaudeWay(model: .opus), 5.2),
        "fast mode is only paid if it was used, and the cache has its own price")
    check(
        [ClaudeWay(model: .sonnet), ClaudeWay(model: .opus), ClaudeWay(model: .olderOpus, isFast: true), fast].map(
            \.times) == [20, 40, 80, 160], "how many times the price of Haiku")

    let store = try Store(file: folder.appending(path: "way.db"), key: SymmetricKey(size: .bits256))
    let now = readTime("2026-12-26T18:00")!
    try store.save(
        Capture(
            date: now - 3600, app: "Google Chrome", bundleID: "com.google.Chrome", title: "Kayak shop - Google Chrome",
            url: "https://kayaks.example/", text: "Red kayak for 320", fromPicture: false), image: nil)
    while try store.organise() {}
    let memory = try store.people()
    func reply(_ blocks: String, _ stop: String) -> String {
        #"{"content":\#(blocks),"stop_reason":"\#(stop)","usage":{"input_tokens":1000,"output_tokens":100}}"#
    }
    let looks = reply(
        #"[{"type":"thinking","thinking":"","signature":"abc"},{"type":"tool_use","id":"t1","name":"search","input":{"words":"kayak"}}]"#,
        "tool_use")
    let page = reply(#"[{"type":"text","text":"Answer: The red kayak is 320 (p0)."}]"#, "end_turn")

    /// `answer` says what comes back for a model at a speed. Nil is a good reply.
    func ask(_ way: ClaudeWay, _ answer: @escaping @Sendable (String, Bool, Int) -> (Int, String)?) async throws -> (
        answer: Answer, asked: [String]
    ) {
        let asked = Mutex<[String]>([])
        let rules = ClaudeRules()
        let result = try await askClaude(
            "how much is the kayak", key: "made-up", sending: choice(way), earlier: [], store: store, memory: memory,
            blocked: [],
            send: { request in
                let body = try JSONSerialization.jsonObject(with: request.httpBody!) as! [String: Any]
                let model = body["model"] as! String
                let isFast = body["speed"] != nil
                let count = asked.withLock {
                    $0.append(model + (isFast ? " fast" : ""))
                    return $0.count
                }
                if let (status, text) = answer(model, isFast, count) { return (Data(text.utf8), status) }
                let hasLooked = String(decoding: request.httpBody!, as: UTF8.self).contains("tool_result")
                return (rules.given(Data((hasLooked ? page : looks).utf8), for: request.httpBody!), 200)
            }, local: { _, _, _ in nil }, now: now)
        return (result, asked.withLock { $0 })
    }
    let haiku = claudeModel
    let opus = ClaudeModel.olderOpus.rawValue
    let good = try await ask(ClaudeWay(model: .olderOpus, isFast: true)) { _, _, _ in nil }
    check(
        good.answer.headline.contains("320") && Set(good.asked) == [opus + " fast"]
            && good.answer.sent?.way.name == "Opus 5.5, fast" && !good.answer.notes.contains { $0.contains("5.5") },
        "the chosen model answers: \(good.asked)")
    check(SavedAnswer(good.answer, blocked: [])?.writer == "Claude (\(opus))", "the list names the model that answered")
    for status in [429, 529, 400] {
        let slow = try await ask(ClaudeWay(model: .olderOpus, isFast: true)) { _, isFast, _ in
            isFast ? (status, "{}") : nil
        }
        check(
            slow.answer.model == "Claude" && slow.asked.first == opus + " fast"
                && slow.asked.dropFirst().allSatisfy { $0 == opus }
                && slow.answer.notes.contains {
                    $0.contains("Fast mode") && $0.contains("Opus 5.5 answered at normal speed")
                }, "\(status): without fast mode it goes on at normal speed: \(slow.asked) \(slow.answer.notes)")
    }
    for status in [400, 403, 404] {
        let other = try await ask(ClaudeWay(model: .opus)) { model, _, _ in model == haiku ? nil : (status, "{}") }
        check(
            other.answer.model == "Claude" && other.asked.filter { $0 != haiku }.count == 1
                && other.answer.notes.contains {
                    $0.contains("Opus 5.6 did not work") && $0.contains("Haiku 5.5 answered")
                } && other.answer.sent?.way == plain,
            "\(status): Haiku answers, and you are told: \(other.asked) \(other.answer.notes)")
    }
    let both = try await ask(fast) { model, _, _ in model == haiku ? nil : (403, "{}") }
    check(
        both.asked.prefix(3) == ["claude-fable-5-2 fast", "claude-fable-5-2", haiku]
            && both.answer.headline.contains("320"), "first without fast mode, then Haiku: \(both.asked)")
    let refusal = reply("[]", "refusal")
    let declined = try await ask(ClaudeWay(model: .opus)) { model, _, _ in model == haiku ? nil : (200, refusal) }
    check(
        declined.answer.notes.contains { $0.contains("Opus 5.6 declined") } && declined.answer.headline.contains("320"),
        "if it declines, Haiku answers")
    let middle = try await ask(ClaudeWay(model: .opus)) { model, _, count in
        model == haiku || count == 1 ? nil : (404, "{}")
    }
    check(
        middle.answer.headline.contains("320") && middle.asked.contains(haiku),
        "also in the middle of an answer: \(middle.asked)")
    for (status, text) in [(401, "{}"), (429, "{}"), (400, #"{"error":{"message":"Your credit balance is too low"}}"#)]
    {
        let failed = try await ask(ClaudeWay(model: .opus)) { _, _, _ in (status, text) }
        check(
            !failed.asked.contains(haiku) && failed.answer.model != "Claude"
                && !failed.answer.notes.contains { $0.contains("Haiku") },
            "\(status): the key or the money is the reason, so no other model is tried")
    }
    let none = try await ask(fast) { _, _, _ in (403, "{}") }
    check(
        none.answer.model != "Claude" && !none.answer.notes.contains { $0.contains("Haiku 5.5 answered") }
            && none.asked.count == 3, "if Haiku does not work either, nobody says that it answered: \(none.asked)")

    // A Claude that never stops looking by itself.
    func endless(_ way: ClaudeWay, written: Int, _ stop: String = "tool_use") async throws -> (
        answer: Answer, choices: [String], room: [Int]
    ) {
        let seen = Mutex<[(String, Int)]>([])
        let rules = ClaudeRules()
        let result = try await askClaude(
            "how much is the kayak", key: "made-up", sending: choice(way), earlier: [], store: store, memory: memory,
            blocked: [],
            send: { request in
                if let broken = rules.broken(request.httpBody!) {
                    check(false, "Anthropic would refuse this: \(broken)")
                }
                let body = try JSONSerialization.jsonObject(with: request.httpBody!) as! [String: Any]
                let must = (body["tool_choice"] as? [String: String])?["type"] ?? "free"
                check((body["tools"] as? [Any])?.isEmpty == false, "the lookups stay in the list")
                let count = seen.withLock {
                    $0.append((must, body["max_tokens"] as! Int))
                    return $0.count
                }
                let blocks =
                    must == "none"
                    ? #"[{"type":"text","text":"Answer: The red kayak is 320 (p0)."}]"#
                    : #"[{"type":"tool_use","id":"t\#(count)","name":"search","input":{"words":"kayak \#(count)"}}]"#
                return (
                    rules.given(
                        Data(
                            #"{"content":\#(blocks),"stop_reason":"\#(must == "none" ? "end_turn" : stop)","usage":{"input_tokens":0,"output_tokens":\#(written)}}"#
                                .utf8), for: request.httpBody!), 200
                )
            }, local: { _, _, _ in nil }, now: now)
        return (result, seen.withLock { $0.map(\.0) }, seen.withLock { $0.map(\.1) })
    }
    let looking = try await endless(ClaudeWay(model: .opus), written: 20000)
    check(
        looking.choices == ["free", "free", "free", "none"] && looking.answer.headline.contains("320")
            && abs((looking.answer.sent?.dollars ?? 0) - 1.6) < 1e-9,
        "after $1 it has to answer: \(looking.choices) \(looking.answer.headline)")
    let dear = try await endless(fast, written: 25000)
    check(
        dear.choices == ["free"] && dear.answer.model != "Claude"
            && dear.answer.notes.contains { $0.contains("cost about $2.00") },
        "at $2 it stops and says so: \(dear.choices) \(dear.answer.notes)")
    check(
        dear.room[0] < 25000 && dear.room[0] > 15000 && looking.room.dropLast().allSatisfy { $0 == 16000 },
        "no single request can cost more than what is left: \(dear.room)")
    let short = try await endless(fast, written: 20000, "max_tokens")
    check(
        short.answer.notes.contains { $0.contains("cut off") && $0.contains("$1.60") },
        "an answer that the limit cuts off says what it cost: \(short.answer.notes)")
    let cheap = try await endless(plain, written: 3000)
    check(
        cheap.choices.count == 11 && Set(cheap.choices) == ["free"] && Set(cheap.room) == [16000],
        "Haiku looks as often as before: \(cheap.choices)")
    let bodies = Mutex<[String]>([])
    let hello = Data(#"{"messages":[{"role":"user","content":"hello"}],"tools":[]}"#.utf8)
    for ago in [200.0, 301] {
        let talk = ClaudeTalk(
            key: "made-up", began: Date() - ago,
            send: { request in
                bodies.withLock { $0.append(String(decoding: request.httpBody!, as: UTF8.self)) }
                return (Data(page.utf8), 200)
            }, log: { _ in })
        _ = await talk.step(hello)
    }
    check(
        bodies.withLock { $0.map { $0.contains("tool_choice") } } == [false, true],
        "after five minutes it has to answer too")
    let late = ClaudeTalk(key: "made-up", send: { _ in throw URLError(.timedOut) }, log: { _ in })
    check(
        await late.step(hello) == nil && late.use.problem?.contains("may still charge") == true,
        "after a time-out it says that this can cost money")

    // Choosing it in Settings.
    let lab = TopicLab(ClaudeChoice(sendsChats: true, sortsTopics: true, makesTopics: true))
    let claude = lab.claude
    let yes = claude.choice!
    var saves = 0
    var changes = 0
    var isFull = false
    claude.changed = { changes += 1 }
    claude.save = {
        if isFull { throw StoreError("full") }
        saves += 1
    }
    claude.answer(ClaudeWay(model: .opus, effort: .low))
    check(
        claude.choice?.way == ClaudeWay(model: .opus, effort: .low) && claude.choice?.sendsChats == true && saves == 1
            && changes == 0 && lab.sorter.claudeChoice == yes,
        "it is saved, the conversation and the sorting go on, and topics stay with Haiku")
    isFull = true
    claude.answer(fast)
    check(
        claude.choice?.way.model == .opus && claude.problem?.contains("not changed") == true,
        "what cannot be saved is not used")
    isFull = false
    claude.answer(plain)
    check(claude.choice == yes && claude.problem == nil, "and back")
}

/// GPT in Ask, with made-up saved data, a made-up key and written replies. Nothing here goes online. It has to get
/// exactly what Claude gets.
func testGPT() async throws {
    let store = newStore()
    let now = readTime("2026-12-26T18:00")!
    func save(_ app: String, _ id: String, _ title: String, _ url: String?, _ text: String) throws {
        try store.save(
            Capture(date: now - 3600, app: app, bundleID: id, title: title, url: url, text: text, fromPicture: false),
            image: nil)
    }
    try save(
        "WhatsApp", "net.whatsapp.WhatsApp", "WhatsApp", nil,
        "Messages in chat with Mina Park\nmessage, the blue kayak costs 450, 24 December at 10:05, Received from Mina Park"
    )
    try save(
        "WhatsApp", "net.whatsapp.WhatsApp", "WhatsApp", nil,
        "Messages in chat with Mina Park\nmessage, the kayak shed password is, 24 December at 10:06, Received from Mina Park\nmessage, kayakwalrus9, 24 December at 10:07, Received from Mina Park"
    )
    try save(
        "Google Chrome", "com.google.Chrome", "Kayak shop - Google Chrome", "https://kayaks.example/",
        "Red kayak for 320\nPassword: hunter2horse")
    try save(
        "Google Chrome", "com.google.Chrome", "Telegram Web - Google Chrome", "https://web.telegram.org/k/",
        "kayak secret plan 99")
    try save("Google Chrome", "com.google.Chrome", "Sam Lee - Google Chrome", nil, "kayak meeting 555")
    try save("Bank", "com.example.bank", "Bank", nil, "kayak loan 777")
    try save(
        "Google Chrome", "com.google.Chrome", "Inbox - Google Chrome", "https://mail.google.com/mail/u/0/",
        "kayak invoice 611")
    try save("ChatGPT", "com.openai.chat", "ChatGPT", nil, "kayak advice 613")
    try save(
        "Google Chrome", "com.google.Chrome", "Boat house - Google Chrome", "https://boats.example/",
        "Boat house\nPassword\nboatkayak7")
    while try store.organise() {}
    let memory = try store.people()
    let count = Mutex(0)
    func json(_ value: Any) -> String {
        String(decoding: try! JSONSerialization.data(withJSONObject: value, options: .sortedKeys), as: UTF8.self)
    }

    /// The same step in the form of each company.
    func looks(_ ai: OnlineAI, _ calls: [(String, [String: String])]) -> String {
        let number = count.withLock {
            $0 += 1
            return $0
        }
        return ai == .claude
            ? json(
                [
                    "content": calls.enumerated().map {
                        ["type": "tool_use", "id": "c\(number)_\($0)", "name": $1.0, "input": $1.1] as [String: Any]
                    }, "stop_reason": "tool_use",
                ] as [String: Any])
            : json(
                [
                    "status": "completed",
                    "usage": [
                        "input_tokens": 3000, "input_tokens_details": ["cached_tokens": 2000, "cache_write_tokens": 0],
                        "output_tokens": 100,
                    ] as [String: Any],
                    "output": [
                        ["type": "reasoning", "id": "rs_1", "summary": [], "encrypted_content": "locked"]
                            as [String: Any],
                        [
                            "type": "message", "id": "msg_0", "role": "assistant", "status": "completed",
                            "phase": "commentary", "content": [["type": "output_text", "text": "Let me look."]],
                        ],
                    ]
                        + calls.enumerated().map {
                            [
                                "type": "function_call", "id": "fc_\($0)", "call_id": "c\(number)_\($0)", "name": $1.0,
                                "arguments": json($1.1), "status": "completed",
                            ] as [String: Any]
                        },
                ] as [String: Any])
    }

    func says(_ ai: OnlineAI, _ text: String) -> String {
        ai == .claude
            ? json(["content": [["type": "text", "text": text]], "stop_reason": "end_turn"] as [String: Any])
            : json(
                [
                    "status": "completed", "usage": ["input_tokens": 1000, "output_tokens": 100],
                    "output": [
                        ["type": "reasoning", "id": "rs_2", "summary": [], "encrypted_content": "locked"]
                            as [String: Any],
                        [
                            "type": "message", "id": "msg_1", "role": "assistant", "status": "completed",
                            "phase": "final_answer",
                            "content": [["type": "output_text", "text": text, "annotations": []] as [String: Any]],
                        ] as [String: Any],
                    ],
                ] as [String: Any])
    }

    func ask(
        _ replies: [(Int, String)], sending: ClaudeChoice, earlier: [Answer] = [],
        _ text: String = "how much is the kayak"
    ) async throws -> (answer: Answer, use: ClaudeUse, bodies: [Data]) {
        let bodies = Mutex<[Data]>([])
        let ai = sending.maker
        let answer = try await askClaude(
            text, key: "made-up", sending: sending, earlier: earlier, store: store, memory: memory,
            blocked: ["com.example.bank"],
            send: { request in
                let count = bodies.withLock {
                    $0.append(request.httpBody!)
                    return $0.count
                }
                if ai == .gpt {
                    check(
                        request.url?.absoluteString == "https://api.openai.com/v1/responses"
                            && request.value(forHTTPHeaderField: "authorization") == "Bearer made-up"
                            && request.value(forHTTPHeaderField: "x-api-key") == nil,
                        "it goes to OpenAI: \(request.url?.absoluteString ?? "")")
                    if let broken = brokenForGPT(request.httpBody!) {
                        check(false, "OpenAI would refuse this: \(broken)")
                    }
                } else {
                    check(
                        request.url?.host() == "api.anthropic.com"
                            && request.value(forHTTPHeaderField: "authorization") == nil, "and Claude's to Anthropic")
                }
                let reply = replies[min(count, replies.count) - 1]
                return (Data(reply.1.utf8), reply.0)
            }, local: { _, _, _ in nil }, now: now)
        return (answer, answer.sent ?? ClaudeUse(), bodies.withLock { $0 })
    }

    func text(_ bodies: [Data]) -> String {
        bodies.map { String(decoding: $0, as: UTF8.self) }.joined().replacing(#/own-[0-9A-F-]{36}/#, with: "own")
    }

    func steps(_ ai: OnlineAI) -> [(Int, String)] {
        [
            (200, looks(ai, [("search", ["words": "kayak"]), ("search", ["words": "boat"])])),
            (
                200,
                looks(
                    ai,
                    [
                        ("chat", ["name": "Mina"]), ("list", ["what": "pages"]), ("open", ["id": "p0"]),
                        ("activity", [:]),
                    ])
            ), (200, says(ai, "Answer: The red kayak is 320 (p0).")),
        ]
    }

    /// All the words that went out, without the marks of each company.
    func words(_ use: ClaudeUse) -> [String] {
        use.sent.components(separatedBy: "\n").filter {
            !$0.isEmpty && !$0.hasPrefix("Lookup:") && !$0.contains("own thoughts") && $0 != "Let me look."
        }
    }
    for (chats, lists, mail) in [
        (false, false, false), (true, false, false), (true, true, false), (false, false, true), (true, true, true),
    ] {
        func choice(_ ai: OnlineAI?) -> ClaudeChoice {
            ClaudeChoice(sendsChats: chats, sendsMail: mail, sendsLists: lists, ai: ai)
        }
        for question in [
            "how much is the kayak", "what did chatgpt say about the kayak", "whats the kayak shed password",
            "what did mina say about it",
        ] {
            let one = try await ask(steps(.claude), sending: choice(nil), question)
            let other = try await ask(steps(.gpt), sending: choice(.gpt), question)
            let sent = text(other.bodies)
            check(
                !words(other.use).isEmpty && words(one.use) == words(other.use),
                "GPT gets the same words as Claude, chats \(chats), lists \(lists), mail \(mail), \(question): \(Set(words(other.use)).symmetricDifference(words(one.use)))"
            )
            check(
                !["hunter2horse", "kayakwalrus9", "boatkayak7", "777"].contains(where: sent.contains),
                "never a password or a blocked app")
            check(
                chats || !["450", "plan 99", "555", "Mina Park"].contains(where: sent.contains),
                "nothing of chats without its switch")
            check(
                mail || !["611", "613"].contains(where: sent.contains),
                "nothing of mail and AI talks without its switch")
        }
    }
    let plain = OnlineAI.gpt.firstYes
    let first = try await ask(steps(.gpt), sending: plain)
    check(
        plain == ClaudeChoice(ai: .gpt) && plain.leftOut == "chats, mail and talks with AI apps",
        "the first yes is for pages only")
    check(
        first.answer.model == "GPT" && first.answer.isOnline && first.answer.headline.contains("320")
            && first.answer.notes.contains { $0.hasPrefix("GPT did not get your chats") },
        "GPT looks things up and answers: \(first.answer.headline) \(first.answer.notes)")
    let body = try JSONSerialization.jsonObject(with: first.bodies.last!) as! [String: Any]
    let input = body["input"] as! [[String: Any]]
    check(
        body["model"] as? String == "gpt-6-luna" && body["store"] as? Bool == false
            && body["previous_response_id"] == nil && (body["instructions"] as? String)?.isEmpty == false,
        "OpenAI is told to keep nothing of it")
    let replied = try JSONSerialization.jsonObject(with: Data(steps(.gpt)[0].1.utf8)) as! [String: Any]
    let own = replied["output"] as! [[String: Any]]
    check(
        input.filter { $0["type"] as? String == "reasoning" }.count == 2
            && input.contains { NSDictionary(dictionary: $0).isEqual(to: own[0]) }
            && input.contains { NSDictionary(dictionary: $0).isEqual(to: own[1]) },
        "its thoughts and words go back as they came")
    let price = 0.00049  // two steps of 170 and one of 150, in millionths
    check(
        first.use.requests == 3 && abs(first.use.dollars - price) < 1e-9 && first.use.ai == .gpt
            && first.use.sent.contains("Red kayak for 320") && first.use.sent.contains("GPT's own thoughts"),
        "all that was sent is shown, and what it cost: \(first.use.dollars)")
    check(
        first.answer.toCopy.hasSuffix("Written by GPT, online")
            && SavedAnswer(first.answer, blocked: [])?.writer == "GPT (gpt-6-luna)",
        "copied and saved with who wrote it")
    check(
        try store.requests().contains { $0.client == "Ask, with GPT" }
            && store.requests().contains { $0.client == "Ask, with Claude" }, "the list says who got it")
    check(
        abs(gptDollars(["input_tokens": 300_000, "output_tokens": 1000]) - 0.06075) < 1e-9,
        "a very long request costs more")

    // A conversation goes on, and none goes over to another company.
    let second = try await ask(steps(.gpt), sending: plain, earlier: [first.answer], "and the blue one?")
    check(
        second.use.problem == nil && text(second.bodies).contains("The red kayak is 320"),
        "a follow-up has the conversation")
    let before =
        (try JSONSerialization.jsonObject(with: second.bodies[0]) as! [String: Any])["input"] as! [[String: Any]]
    check(
        before.count > input.count && zip(before, input).allSatisfy { NSDictionary(dictionary: $0).isEqual(to: $1) },
        "with all of its own items: \(before.map { $0["type"] ?? "?" }) after \(input.map { $0["type"] ?? "?" })")
    let full = ClaudeChoice(sendsChats: true, sendsMail: true, sendsLists: true)
    let asClaude = try await ask(
        [
            (200, looks(.claude, [("search", ["words": "kayak"])])),
            (200, says(.claude, "Answer: The walnut one is 450 (m1).")),
        ], sending: full)
    let over = try await ask(
        [(200, says(.gpt, "Answer: The red kayak is 320 (p0)."))],
        sending: ClaudeChoice(sendsChats: true, sendsMail: true, sendsLists: true, ai: .gpt),
        earlier: [asClaude.answer], "show me the page of it")
    check(
        !text(over.bodies).contains(asClaude.answer.headline) && !text(over.bodies).contains("how much is the kayak"),
        "what Claude was asked and wrote does not go to OpenAI: \(asClaude.answer.headline)")
    let back = try await ask(
        [(200, says(.claude, "Answer: The red kayak is 320 (p0)."))], sending: full, earlier: [first.answer],
        "show me the page of it")
    check(!text(back.bodies).contains("how much is the kayak"), "nor the other way")
    let onMac = Mutex<[Data]>([])
    let library = try Library(store: store, memory: memory, blocked: ["com.example.bank"], sending: nil, now: now)
    _ = await answerInSteps(
        readQuestion("and the blue one?", people: memory.people, last: nil, now: now), earlier: [first.answer],
        library: library, now: now,
        step: { request in
            onMac.withLock { $0.append(request) }
            return try? JSONSerialization.data(withJSONObject: [
                "content": "Notes: p0.\nAnswer: The red kayak is 320 (p0)."
            ])
        })
    let local = text(onMac.withLock { $0 })
    check(
        first.answer.talk != nil && !local.isEmpty && !local.contains("locked") && !local.contains("function_call"),
        "and what GPT looked up is not given to the model on this Mac")

    for (status, reply, words) in [
        (401, #"{"error":{"message":"Incorrect API key provided: sk-made-up"}}"#, "did not accept the key"),
        (429, #"{"error":{"type":"insufficient_quota","code":"credit_balance_exhausted"}}"#, "no credit"),
        (429, #"{"error":{"type":"insufficient_quota","code":"project_spend_limit_exceeded"}}"#, "spending limit"),
        (429, #"{"error":{"code":"rate_limit_exceeded"}}"#, "limit for this key"), (403, "", "did not allow"),
        (404, "", "may not use GPT-6 Luna"), (503, "", "busy"),
        (400, #"{"error":{"message":"bad form"}}"#, "OpenAI refused the request (400). bad form"),
        (200, "x", "could not be read"),
        (200, #"{"status":"incomplete","incomplete_details":{"reason":"max_output_tokens"},"output":[]}"#, "cut off"),
        (
            200, #"{"status":"completed","output":[{"type":"message","content":[{"type":"refusal","refusal":"no"}]}]}"#,
            "declined"
        ),
    ] {
        let failed = try await ask([(status, reply)], sending: plain)
        let all = ([failed.answer.headline] + failed.answer.notes).joined(separator: " ")
        check(
            all.contains(words) && !all.contains("sk-made-up") && !all.contains("Claude") && !failed.answer.isOnline,
            "a failure is told in words: \(all)")
    }
    let offline = ClaudeTalk(
        .gpt, key: "made-up", send: { _ in throw URLError(.notConnectedToInternet) }, log: { _ in })
    _ = await offline.step(Data(#"{"messages":[{"role":"user","content":"hello"}]}"#.utf8))
    check(
        offline.use.requests == 0 && offline.use.problem == "There is no connection to OpenAI. Check the internet.",
        "without internet nothing counts as sent")
}

/// Who answers in Ask is only what you chose, and each AI needs a yes of its own.
@MainActor
func testChoosingAI() async throws {
    let lab = TopicLab(ClaudeChoice(sendsChats: true, sortsTopics: true, makesTopics: true))
    let recorder = lab.mac.recorder
    let claude = lab.claude
    let gpt = ClaudeSettings(.gpt, keychain: ClaudeKeychain(service: "local.startup1.mycelium.test.\(UUID())")) {
        request in
        (
            Data(),
            request.url?.absoluteString == "https://api.openai.com/v1/models/gpt-6-luna"
                && request.value(forHTTPHeaderField: "authorization") == "Bearer good" && request.httpBody == nil
                ? 200 : 401
        )
    }
    defer {
        try? gpt.keychain.write("key", nil)
        gpt.forgetOff()
    }
    let asker = Asker(recorder: recorder, organiser: Organiser(recorder: recorder), claude: claude, gpt: gpt)
    var saved: [AppSettings] = []
    var isFull = false
    for one in asker.online {
        one.changed = {
            try lab.sorter.choiceChanged()
            if isFull { throw StoreError("full") }
            saved.append(
                AppSettings(recorder, lab.sorter, claude, gpt, limitGB: 1, sorting: SortingSettings(), savesChats: true)
            )
        }
    }
    let yes = claude.choice!
    check(
        OnlineAI.claude.keychain.service != OnlineAI.gpt.keychain.service
            && OnlineAI.claude.keychain.service == ClaudeKeychain().service,
        "each key has its own place, and Claude's stays where it was")
    check(asker.answering == .claude && !gpt.isReady, "settings from before keep Claude, and GPT has nothing")
    asker.answer(with: .gpt)
    asker.answer(with: .gpt, first: OnlineAI.gpt.firstYes)
    check(asker.answering == .claude && saved.isEmpty, "without a key GPT cannot be chosen")
    await gpt.save("bad")
    check(!gpt.hasKey && gpt.problem?.contains("OpenAI did not accept") == true, "a wrong key is not kept")
    await gpt.save("good")
    asker.answer(with: .gpt)
    asker.answer(with: .gpt, first: yes)
    gpt.choose(yes)
    gpt.load(yes, kept: yes)
    check(
        gpt.hasKey && asker.answering == .claude && !gpt.isReady, "a key is no yes, and a yes to Claude is none to GPT")
    asker.answer(with: .gpt, first: OnlineAI.gpt.firstYes)
    check(
        asker.answering == .gpt && gpt.choice == ClaudeChoice(ai: .gpt) && claude.choice == nil && claude.kept == yes,
        "GPT answers with nothing but pages, and Claude waits")
    check(
        lab.sorter.claudeChoice == nil && saved.last?.claude == nil
            && saved.last?.others == OtherChoices(gpt: ClaudeChoice(ai: .gpt), claudeKept: yes),
        "Claude gets nothing meanwhile, not even for topics")
    let asked = lab.fake.texts.count
    let page = try lab.open("Green lanterns at the harbour")
    await lab.run()
    check(
        try lab.label(page)?.topic != nil && lab.fake.texts.count == asked,
        "a new item gets a topic all the same, on this Mac")
    asker.answer(with: nil)
    check(
        asker.answering == nil && saved.last?.claude == nil && saved.last?.others?.gpt == nil && gpt.isReady
            && claude.isReady && lab.sorter.claudeChoice == nil, "on this Mac, nobody online has anything")
    asker.answer(with: .claude)
    check(
        asker.answering == .claude && claude.choice == yes && gpt.kept == ClaudeChoice(ai: .gpt)
            && lab.sorter.claudeChoice == yes, "one click goes back, with what you allowed before")
    // Opened again.
    let data = try JSONDecoder().decode(AppSettings.self, from: JSONEncoder().encode(saved.last!))
    data.apply(recorder, lab.sorter, claude, gpt)
    check(asker.answering == .claude && gpt.kept == ClaudeChoice(ai: .gpt), "also after a restart")
    var both = data
    both.others = OtherChoices(gpt: ClaudeChoice(ai: .gpt))
    gpt.forgetOff()  // as if both had been saved as on
    both.apply(recorder, lab.sorter, claude, gpt)
    check(asker.answering == nil && claude.isReady && gpt.isReady, "never two at once")
    isFull = true
    asker.answer(with: .gpt)
    check(asker.answering == nil && gpt.problem?.contains("GPT is off now") == true, "what cannot be saved is not on")
    isFull = false
    // The disk with the data is away: nothing is changed, so nobody loses a yes.
    claude.choose(yes)
    gpt.load(nil, kept: ClaudeChoice(ai: .gpt))
    let (count, open) = (saved.count, recorder.store)
    recorder.store = nil
    asker.answer(with: .gpt)
    asker.answer(with: nil)
    recorder.store = open
    check(
        asker.answering == .claude && claude.choice == yes && gpt.isReady && saved.count == count,
        "with the data closed, no other AI can be chosen")
    // The same with Claude on in the settings that could not be replaced. Opened again, it must not answer.
    for next in [OnlineAI.gpt, nil] {
        claude.choose(yes)
        gpt.load(nil, kept: ClaudeChoice(ai: .gpt))
        let old = saved.last!
        check(old.claude == yes && asker.answering == .claude, "Claude is saved as the one that answers")
        isFull = true
        asker.answer(with: next)
        isFull = false
        old.apply(recorder, lab.sorter, claude, gpt)
        check(
            asker.answering == nil && !claude.isReady && lab.sorter.claudeChoice == nil,
            "a switch to \(next?.name ?? "this Mac") that was not saved stays off after a restart, and asks again")
    }
    claude.choose(yes)
    saved.last!.apply(recorder, lab.sorter, claude, gpt)
    check(asker.answering == .claude, "a new yes counts after a restart")
    claude.removeKey()
    check(!claude.hasKey && !claude.isReady && claude.kept == nil, "without its key the yes is gone too")
    // An old version drops what it doesn't know, and then this Mac answers.
    check(
        try JSONDecoder().decode(
            AppSettings.self,
            from: Data(#"{"blocked":[],"limitGB":5,"claude":{"sendsChats":true,"sendsMail":false}}"#.utf8)
        ).claude?.maker == .claude, "a yes from before is for Claude")
}

/// The answer has no word of the question, or it was kept from Claude. Made up.
func testHeldBack() async throws {
    let store = newStore()
    let now = readTime("2026-12-26T21:00")!
    let all = ClaudeChoice(sendsChats: true, sendsMail: true)
    let server = "kitebay.harbour.me:41822"
    for (name, lines) in [
        (
            "Ivo Lund",
            [
                "message, the kite server is nearly done and ill give you its ip later, 24 December at 10:05, Received from Ivo Lund",
                "Your message, cant wait to try it, 24 December at 10:06, Sent to Ivo Lund",
                "message, \(server), 24 December at 12:40, Received from Ivo Lund",
                "message, call me 0812345678, 24 December at 15:30, Received from Ivo Lund",
            ]
        ),
        (
            "Runa Vik",
            [
                "Your message, whats the wifi password, 23 December at 09:00, Sent to Runa Vik",
                "message, tulip77, 23 December at 09:01, Received from Runa Vik",
                "message, 482913 is your boat code, 23 December at 12:00, Received from Runa Vik",
            ]
        ),
    ] {
        try store.save(
            Capture(
                date: now - 3600, app: "WhatsApp", bundleID: "net.whatsapp.WhatsApp", title: "WhatsApp", url: nil,
                text: "Messages in chat with \(name)\n" + lines.joined(separator: "\n"), fromPicture: false), image: nil
        )
    }
    while try store.organise() {}
    func ask(_ text: String, _ replies: [String]) async throws -> (answer: Answer, sent: [String]) {
        let sent = Mutex([String]())
        let library = try Library(store: store, memory: store.people(), blocked: [], sending: all, now: now)
        let answer = try await reply(
            to: text, earlier: [], store: store, memory: store.people(), blocked: [], think: { _, _, _ in nil },
            step: { request in
                let step = replies[
                    min(
                        sent.withLock {
                            $0.append(String(decoding: request, as: UTF8.self))
                            return $0.count
                        }, replies.count) - 1]
                if step.hasPrefix("{") { return Data(#"{"tool_calls":[{"id":"a","function":\#(step)}]}"#.utf8) }
                let said = step.replacing(#/m:([\w ]+?);/#) { found in
                    library.messages.first {
                        $0.message.text.contains(found.1)
                            || found.1 == "hid" && $0.message.text == hiddenMark && $0.name == "Runa Vik"
                    }.map { "m\($0.message.id)" } ?? "m0"
                }
                return try? JSONSerialization.data(withJSONObject: ["content": said])
            }, isStrong: true, sending: all, now: now)
        return (answer, sent.withLock { $0 })
    }

    func search(_ words: String) -> String { #"{"name":"search","arguments":"{\"words\":\"\#(words)\"}"}"# }
    // Asked for the server, its address goes along, found by its look. Asked for anything else, it does not.
    let address = try await ask("what was the server ip from ivo", [search("ivo ip"), "Answer: It is \(server)."])
    check(
        address.sent.last!.contains("41822") && address.answer.headline.contains(server) && address.answer.held.isEmpty,
        "an address that was asked for: \(address.answer.headline)")
    let other = try await ask("what did ivo offer", [search("ivo"), "Answer: Ivo offered something (m:kite server;)."])
    check(!other.sent.joined().contains("41822"), "and else it stays here")
    let phone = try await ask("what is ivos phone number", [search("ivo phone number"), "Answer: It is 0812345678."])
    check(
        phone.sent.last!.contains("look like what is asked for") && phone.sent.last!.contains("0812345678"),
        "a number without the word for it")
    // Kept back, it is shown here, and neither sent, copied nor saved.
    for (question, said, secret) in [
        ("whats the wifi password from runa", "The wifi password is not saved.", "tulip77"),
        ("whats the wifi password", "Runa sent it, but it is hidden (m:wifi password;).", "tulip77"),
        ("whats the boat code from runa", "The saved data doesn't say.", "482913"),
    ] {
        let one = try await ask(question, [search("runa wifi code"), "Answer: " + said])
        check(
            one.answer.held.map(\.text).joined().contains(secret)
                && one.answer.headline.hasPrefix("I found what is probably it."),
            "shown on this Mac: \(question): \(one.answer.headline) \(one.answer.held.count)")
        let saved = String(decoding: try JSONEncoder().encode(SavedAnswer(one.answer, blocked: [])!), as: UTF8.self)
        check(
            one.sent.count == 2
                && !(one.sent.joined() + one.answer.toCopy + one.answer.headline + saved
                    + String(decoding: one.answer.talk?.messages ?? Data(), as: UTF8.self)).contains(secret),
            "and nowhere else: \(question) \(one.sent.count)")
    }
    for question in ["what is runas shoe size", "whats the netflix password", "whats the netflix password from runa"] {
        let one = try await ask(question, [search("runa"), "Answer: The saved data doesn't say."])
        check(
            one.answer.held.isEmpty && one.answer.headline.contains("doesn't say"),
            "another secret is no answer: \(question) \(one.answer.headline)")
    }
    // A good answer stays, also if it names something hidden.
    for (question, said) in [
        (
            "why was runa upset",
            "Probably because you forgot the boat (m:wifi password;). One message is hidden (m:hid;)."
        ),
        (
            "why did runa want a new wifi password",
            "Probably because the neighbours had it (m:wifi password;).\nRows:\nRuna | one message is hidden (m:hid;)"
        ), ("where is runas boat key", "It is hidden under the mat (m:wifi password;)."),
    ] {
        let one = try await ask(question, [search("runa wifi"), "Answer: " + said])
        check(
            one.answer.held.isEmpty && !one.answer.headline.contains("I found what"),
            "a good answer stays: \(question) \(one.answer.headline)")
    }
    for text in ["whats the server password", "server ip and password", "whats the wifi password"] {
        check(!asksForServer(text), "asks for a password: \(text)")
    }
    let first = Answer(
        question: "what was the server ip from ivo",
        read: readQuestion("what was the server ip from ivo", people: try store.people().people, now: now))
    for (text, isOut) in [("and the password?", false), ("and what was it again?", true)] {
        let sent = Mutex("")
        _ = try await reply(
            to: text, earlier: [first], store: store, memory: store.people(), blocked: [], think: { _, _, _ in nil },
            step: { request in
                sent.withLock {
                    $0 += String(decoding: request, as: UTF8.self)
                    return $0.contains("tool_call_id")
                }
                    ? Data(#"{"content":"Answer: The saved data doesn't say."}"#.utf8)
                    : Data(
                        #"{"tool_calls":[{"id":"a","function":{"name":"chat","arguments":"{\"name\":\"Ivo Lund\"}"}}]}"#
                            .utf8)
            }, isStrong: true, sending: all, now: now)
        check(sent.withLock { $0.contains("41822") } == isOut, "the next question: \(text)")
    }
    // Two Sams: only the password of the one who was picked, and none if it can be of either.
    let two = newStore()
    for (name, secret) in [("Sam Lee", "tulip77"), ("Sam Holt", "walrus88")] {
        try two.save(
            Capture(
                date: now - 3600, app: "WhatsApp", bundleID: "net.whatsapp.WhatsApp", title: "WhatsApp", url: nil,
                text:
                    "Messages in chat with \(name)\nYour message, whats the wifi password, 23 December at 09:00, Sent to \(name)\nmessage, \(secret), 23 December at 09:01, Received from \(name)",
                fromPicture: false), image: nil)
    }
    while try two.organise() {}
    let sams = try two.people().people.filter { $0.name.hasPrefix("Sam") }
    check(sams.count == 2, "two Sams: \(sams.map(\.name))")
    for sam in sams {
        let one = try await reply(
            to: "whats the wifi password from sam", person: sam, earlier: [], store: two, memory: two.people(),
            blocked: [], think: { _, _, _ in nil },
            step: { _ in Data(#"{"content":"Answer: The saved data doesn't say."}"#.utf8) }, isStrong: true,
            sending: all, now: now)
        check(
            one.held.map(\.text) == [sam.name == "Sam Lee" ? "tulip77" : "walrus88"],
            "the password of the one who was picked: \(sam.name) \(one.held.map(\.title))")
    }
    // Qwen reads the password on this Mac, and what it looked up never goes on to Claude.
    let local = try await reply(
        to: "what did sam lee write", earlier: [], store: two, memory: two.people(), blocked: [],
        think: { _, _, _ in nil },
        step: { request in
            let id =
                String(decoding: request, as: UTF8.self).firstMatch(of: #/\[(m\d+)\][^\[]*tulip77/#).map {
                    String($0.1)
                } ?? "m0"
            return Data("{\"content\":\"Notes: x\\nAnswer: Sam Lee wrote to you about the wifi (\(id)).\"}".utf8)
        }, isStrong: true, now: now)
    check(
        local.talk.map { String(decoding: $0.messages, as: UTF8.self).contains("tulip77") } == true,
        "Qwen has read it: \(local.headline)")
    let online = Mutex("")
    _ = try await reply(
        to: "and what else", earlier: [local], store: two, memory: two.people(), blocked: [], think: { _, _, _ in nil },
        step: { request in
            online.withLock { $0 += String(decoding: request, as: UTF8.self) }
            return Data(#"{"content":"Answer: The saved data doesn't say."}"#.utf8)
        }, isStrong: true, sending: all, now: now)
    check(
        online.withLock { $0.contains("wifi") && !$0.contains("tulip77") },
        "Claude gets the question before, and nothing that only Qwen may read")
    let either = try Library(store: two, memory: two.people(), blocked: [], sending: all, now: now)
    check(
        either.keptBack(
            readQuestion("whats the wifi password from sam", people: sams, now: now),
            named: either.messages.map { "m\($0.message.id)" }
        ).isEmpty, "of either: none")

    // In a group: by who wrote it, if somebody is named, and never from another chat.
    try two.save(
        Capture(
            date: now - 1800, app: "WhatsApp", bundleID: "net.whatsapp.WhatsApp", title: "WhatsApp", url: nil,
            text:
                "Messages in chat with Harbour Club\nYour message, whats the wifi password, 24 December at 09:00, Sent to Harbour Club\nmessage, kestrel41, 24 December at 09:01, Received from Sam Lee, Received in Harbour Club\nmessage, osprey52, 24 December at 09:02, Received from Nils Aker, Received in Harbour Club",
            fromPicture: false), image: nil)
    while try two.organise() {}
    let members = try two.people()
    let harbour = members.people.first { $0.isGroup && $0.name == "Harbour Club" }
    check(harbour != nil, "a group: \(members.people.map(\.name))")
    for (question, who, shown) in [
        ("whats the wifi password in harbour club", [harbour], ["kestrel41"]),
        (
            "whats the wifi password from sam lee in harbour club",
            [harbour, members.people.first { $0.name == "Sam Lee" }], ["kestrel41"]
        ),
        (
            "whats the wifi password from sam holt in harbour club",
            [harbour, members.people.first { $0.name == "Sam Holt" }], []
        ),
        // Only the group has its whole name here. There are two Sams.
        ("whats the wifi password from nils in harbour club", [harbour], ["osprey52"]),
        ("whats the wifi password from sam in harbour club", [harbour], []),
    ] {
        var read = readQuestion(question, people: members.people, now: now)
        var library = try Library(store: two, memory: members, blocked: [], sending: all, now: now)
        (read.people, library.wanted) = (who.compactMap { $0 }, Set(who.compactMap { $0?.id }))
        check(
            library.keptBack(read, named: []).map(\.message.text) == shown,
            "in a group: \(question) \(library.keptBack(read, named: []).map(\.message.text))")
        let one = try await reply(
            to: question, earlier: [], store: two, memory: members, blocked: [], think: { _, _, _ in nil },
            step: { _ in Data(#"{"content":"Answer: The saved data doesn't say."}"#.utf8) }, isStrong: true,
            sending: all, now: now)
        check(
            one.held.map(\.text) == shown,
            "and in Ask: \(question) \(readQuestion(question, people: members.people, now: now).people.map(\.name)) \(one.headline)"
        )
    }

    for word in [
        "185.23.4.9", "185.23.4.9:25565", "play.kites.example", "play.kites.example:25565", server,
        "Kitebay.harbour.me:41822",
    ] { check(isServerAddress(word), "a server: \(word)") }
    for word in [
        "tulip77", "Blue7.me", "Tulip7.sky", "a1.b2:77", "300.1.1.1", "sam@kites.example:41", "sunny_day22", "mk9x2qv7",
        "Blue!sky9", "walrus:41822",
    ] {
        check(
            !isServerAddress(word)
                && hideAnnounced([("see you at the pier then", now, true), (word, now + 60, true)], addresses: true)
                    == hideAnnounced([("see you at the pier then", now, true), (word, now + 60, true)]),
            "no server: \(word)")
    }
    check(
        hideAnnounced([("whats the server ip and password", now, true), (server, now + 60, true)], addresses: true)[1]
            == hiddenMark, "after a password was asked for, it can be that")
}

/// Chats don't use up the moments that are looked through, and an older page is not called unsaved.
func testOlderPages() throws {
    let store = newStore()
    let now = readTime("2026-12-26T21:00")!
    for (place, page) in ["Oldest kiln", "Old glaze", "Kite fair", "Soup night"].enumerated() {
        try store.save(
            Capture(
                date: now - 90_000 + Double(place) * 600, app: "Google Chrome", bundleID: "com.google.Chrome",
                title: page + " - Google Chrome", url: "https://site\(place).example/",
                text: "\(page)\nSame line\nword\(place) here", fromPicture: false), image: nil)
    }
    // The title and the time of the oldest one are here, whatever is looked through.
    try store.save(
        ScreenDay(day: "2026-12-25"),
        visits: [
            Visit(
                app: FakeMac.chrome, title: "Oldest kiln", url: "https://site0.example/", seconds: 60, playing: false,
                now: now - 90_000)!
        ])
    for place in 0..<5 {
        var chat = whatsApp(
            "Edda Voss", ["message, boat \(place), 14:0\(place), Received from Edda Voss"], minute: Double(place))
        (chat.date, chat.aside) = (now - 3600 + Double(place) * 60, place == 0 ? "Joss Berg\nsold the oar" : nil)
        try store.save(chat, image: nil)
    }
    while try store.organise() {}
    func library(_ most: Int, _ mostRead: Int = 100, lists: Bool = true) throws -> Library {
        try Library(
            store: store, memory: store.people(), blocked: [],
            sending: ClaudeChoice(sendsChats: true, sendsMail: true, sendsLists: lists), most: most, mostRead: mostRead,
            now: now)
    }
    let some = try library(3)
    let old = some.things.firstIndex { $0.name.contains("Oldest") }
    check(
        some.things.filter { $0.page != nil && $0.isOpened }.count == 3
            && some.search("word1", .distantPast, .distantFuture).contains("Old glaze"),
        "five chats take no place of a page: \(some.things.map(\.name))")
    check(
        some.search("oar", .distantPast, .distantFuture).contains("sold the oar"),
        "the list beside a chat is still there")
    check(
        try !library(3, lists: false).search("oar", .distantPast, .distantFuture).contains("sold the oar"),
        "and only if it may be")
    let opened = old.map { some.open("p\($0)", about: "") } ?? "none"
    check(
        opened.contains("older than the pages") && !opened.contains("Its text was not saved"),
        "an older page: \(opened)")
    check(
        some.search("word0", .distantPast, .distantFuture).contains("only the titles and addresses"),
        "a search says how far it went: \(some.search("word0", .distantPast, .distantFuture))")
    let all = try library(100)
    check(
        all.search("word0", .distantPast, .distantFuture).contains("Oldest kiln")
            && !all.search("nowhere", .distantPast, .distantFuture).contains("only the titles"),
        "with all of them there is nothing to say")
    check(
        try library(100, 6).things.filter { $0.page != nil && $0.isOpened }.count == 1,
        "it stops after so many were read")
    for (word, text) in [
        ("kite", "the kite fair"), ("ip", "a trip, ip: 4"), ("ip", "a trip"), ("ว่าว", "ไปเล่นว่าวกัน"), ("é", "café"),
        ("é", "cafe\u{301}"), ("kite", ""), ("", "kite"), ("ß", "strasse"), ("🪁x", "a 🪁x b"),
    ] {
        let plain = text.range(of: word, options: .literal)
        let isAlone = word == "ip"
        check(
            isAlone
                ? (find(word, in: text) != nil) == text.contains(" ip")
                : find(word, in: text) == plain && find(word, in: text[...].description) == plain,
            "the look at the bytes changes nothing: \(word) in \(text)")
    }
}

/// Of Telegram only the text of the window is saved, so nothing says which line is a message. A password there must not
/// go to Claude either.
func testTextWindowPasswords() throws {
    let now = readTime("2026-12-26T21:00")!
    let telegram = "org.telegram.desktop"
    let choice = ClaudeChoice(sendsChats: true, sendsMail: true, sendsLists: true)
    func window(_ minute: Double, _ lines: String, app: String = "org.telegram.desktop", url: String? = nil) -> Capture
    {
        Capture(
            date: now - 7200 + minute * 60, app: "App", bundleID: app, title: "Chat", url: url, text: lines,
            fromPicture: false)
    }

    func all(_ windows: [Capture], sending: ClaudeChoice? = choice, most: Int = 3000) throws -> String {
        let store = newStore()
        for one in windows { try store.save(one, image: nil) }
        while try store.organise() {}
        let library = try Library(
            store: store, memory: store.people(), blocked: [], sending: sending, most: most, now: now)
        return library.things.indices.map { library.open("p\($0)", about: "") }.joined(separator: "\n")
            + ["tulip77", "greenboat", "kite"].map {
                library.search($0, .distantPast, .distantFuture).replacingOccurrences(of: "[hidden]", with: "")
            }.joined(separator: "\n")
    }
    let asked = "Nils\nthe kite fair is on friday\nwhats the wifi password?\n10:42\nRead"
    for (what, windows, word) in [
        ("the next line", [window(0, asked + "\ntulip77\n10:43\nMessage")], "tulip77"),
        ("a plain word", [window(0, asked + "\ngreenboat\n10:43\nMessage")], "greenboat"),
        ("two windows", [window(0, asked + "\nMessage"), window(4, "Nils\ntulip77\nMessage")], "tulip77"),
        ("a plain word in two windows", [window(0, asked), window(4, "greenboat\nMessage")], "greenboat"),
        (
            "in a sentence, much later",
            [window(0, asked), window(20, "Nils\nsorry was out\nits tulip77 i think\nMessage")], "tulip77"
        ),
        ("the question seen later", [window(0, "Nils\ntulip77\nMessage"), window(6, asked + "\nMessage")], "tulip77"),
    ] {
        let sent = try all(windows)
        check(!sent.contains(word) && sent.contains("kite fair"), "\(what): \(sent)")
        check(try all(windows, sending: nil).contains(word), "and on this Mac it stays: \(what)")
    }
    check(
        try !all([window(0, asked), window(5, "tulip77\nMessage"), window(6, "nothing here")], most: 2).contains(
            "tulip77"), "the question is right before the oldest one")
    for (what, windows) in [
        ("an hour later", [window(0, asked), window(70, "tulip77\nMessage")]),
        ("another app", [window(0, asked), window(4, "tulip77", app: "jp.naver.line.mac")]),
        ("nobody asked", [window(0, "Nils\ntulip77")]),
    ] {
        check(try all(windows).contains("tulip77"), "it stays: \(what)")
    }
    // The password of a saved chat, said again in a window and on a page, and one that is an ordinary word.
    var chat = whatsApp(
        "Edda Voss",
        [
            "Your message, whats the wifi password, 14:01, Sent to Edda Voss",
            "message, tulip77, 14:02, Received from Edda Voss",
            "Your message, and the netflix password?, 14:05, Sent to Edda Voss",
            "message, sunflower, 14:05, Received from Edda Voss",
        ])
    chat.date = now - 9000
    let again = try all(
        [
            chat, window(60, "she said tulip77 and sunflower"),
            window(
                61, "Glaze notes\ntulip77 for the hall\nsunflower seeds", app: "com.google.Chrome",
                url: "https://notes.example/"),
        ].map { one in
            var one = one
            if one.bundleID == "com.google.Chrome" { one.title = "Notes - Google Chrome" }
            return one
        })
    check(
        !again.contains("tulip77") && again.contains("sunflower seeds") && !again.contains("and sunflower"),
        "said again: \(again)")
}
