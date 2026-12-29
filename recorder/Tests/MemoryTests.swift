// Websites, apps, videos and other things that are remembered.

import CryptoKit
import Foundation

/// What a video says about itself is kept once for all browsers, so nothing may come from one whose windows can be
/// private.
func testVideoFacts() throws {
    let key = SymmetricKey(size: .bits256)
    let store = newStore("video facts", key: key)
    for (index, bundleID) in ["com.apple.Safari", "com.google.Chrome"].enumerated() {
        try store.save(
            Capture(
                date: Date() + Double(index), app: "Browser", bundleID: bundleID,
                title: "Kites - YouTube - Google Chrome", url: "https://www.youtube.com/watch?v=kite1",
                text: bundleID == "com.apple.Safari"
                    ? "4 minutes 10 seconds of 10 minutes 0 seconds\n4:10 / 10:00" : "Kites", fromPicture: false),
            image: nil)
    }
    while try store.organise() {}
    check(
        isUncheckedBrowser("com.apple.Safari") && !isUncheckedBrowser("com.google.Chrome"),
        "which browsers can be checked")
    check(try store.videoFacts(["kite1"])["kite1"]?.reached == nil, "nothing from a browser that can't be checked")
    try store.save(
        Capture(
            date: Date() + 5, app: "Browser", bundleID: "com.google.Chrome", title: "Kites - YouTube - Google Chrome",
            url: "https://www.youtube.com/watch?v=kite1", text: "2 Minutes 10 Seconds of 10 Minutes 0 Seconds",
            fromPicture: false), image: nil)
    while try store.organise() {}
    check(try store.videoFacts(["kite1"])["kite1"]?.reached == 130, "but from the others")
}

/// Many sites give everything one title, and some hold the neighbours of what you look at.
func testItems() async throws {
    func one(_ url: String, _ title: String?) -> Item {
        item(
            place: placeKey(bundleID: "com.google.Chrome", url: url)!, url: url,
            title: activityName(title: title, url: url))
    }

    func same(_ a: Item, _ b: Item) -> Bool { a.id == b.id }
    // Two things on each site with the same title, the last site is not known to the app.
    for (a, b, title, name) in [
        (
            "https://www.tiktok.com/@mina/video/1", "https://www.tiktok.com/@bo/video/2", "TikTok",
            "TikTok video by @mina"
        ),
        (
            "https://www.instagram.com/reels/R1/", "https://www.instagram.com/reels/R2/", "Instagram",
            "Instagram reel, its name was not saved"
        ),
        (
            "https://www.instagram.com/stories/mina.p/11/", "https://www.instagram.com/stories/mina.p/12/",
            "Stories • Instagram", "Instagram story by mina.p"
        ),
        (
            "https://www.youtube.com/shorts/s1", "https://www.youtube.com/shorts/s2", "YouTube",
            "YouTube Short, its name was not saved"
        ),
        (
            "https://www.facebook.com/reel/1", "https://www.facebook.com/reel/2", "Facebook",
            "Facebook reel, its name was not saved"
        ),
        ("https://x.com/mina/status/1", "https://x.com/mina/status/2", "X", "X post by mina"),
        (
            "https://www.reddit.com/r/kites/comments/a1/x/", "https://www.reddit.com/r/kites/comments/a2/x/", "Reddit",
            "Reddit post by r/kites"
        ),
        (
            "https://www.pinterest.com/pin/1/", "https://www.pinterest.com/pin/2/", "Pinterest",
            "Pinterest pin, its name was not saved"
        ),
        (
            "https://www.netflix.com/watch/1", "https://www.netflix.com/watch/2", "Netflix",
            "Netflix video, its name was not saved"
        ),
        (
            "https://open.spotify.com/track/1", "https://open.spotify.com/track/2", "Spotify",
            "Spotify music, its name was not saved"
        ),
        (
            "https://www.facebook.com/watch/?v=501&ref=x", "https://www.facebook.com/watch/?v=502", "Facebook",
            "Facebook video, its name was not saved"
        ),
        (
            "https://www.tiktok.com/@mina/video/1", "https://www.tiktok.com/@mina/video/3", "TikTok - Make Your Day",
            "TikTok video by @mina"
        ),
        (
            "https://lanterns.example/item/1", "https://lanterns.example/item/2", "Lanterns",
            "Page on lanterns.example, its name was not saved"
        ),
    ] {
        let (first, second) = (one(a, title), one(b, title))
        check(
            !same(first, second) && first.name == nil && first.unnamed == name,
            "\(a): \(first.name ?? "-"), \(first.unnamed)")
    }
    let song = "https://radio.example/play"
    check(
        !same(one(song, "First Song"), one(song, "Second Song"))
            && !same(one("https://a.example/1", "Orders"), one("https://a.example/2", "Orders")),
        "songs at one address, and one title at two")
    check(
        same(
            one("https://a.example/1/?x=1", "Orders"),
            one("https://a.example/1", "(2) Orders - Audio playing - Google Chrome - Sam")),
        "what a browser adds makes no other item")
    check(
        same(
            one("https://www.google.com/maps/@1.5,2.5,9z", "Google Maps"),
            one("https://www.google.com/maps/@1.6,2.5,9z", "Google Maps")), "a map that is moved is one")
    check(
        one("https://www.instagram.com/", "Instagram").name == "Instagram"
            && one("https://www.instagram.com/", "Instagram").isFeed && one("https://x.com/home", "Home / X").isFeed
            && !one("https://x.com/mina/status/1", "X").isFeed, "a feed is itself")
    check(
        one("https://www.instagram.com/direct/t/1/", "Instagram").id
            == one("https://www.instagram.com/direct/t/2/", "Instagram").id, "chats stay as they were")
    let (bare, real) = (one(song, nil).id, one(song, "First Song").id)
    check(
        realItems([bare, real]) == [bare: real] && realItems([bare, real, one(song, "Second Song").id]).isEmpty
            && realItems([bare, one("https://radio.example/play2", "Other").id]).isEmpty,
        "a page that was loading joins its title, if there is only one")

    check(
        realItems([bare, bare, real]) == [bare: real] && realItems([bare, real, real, bare]) == [bare: real],
        "loading twice, and the title twice")
    let video = one("https://www.facebook.com/watch/?v=501&token=abc", "A kite - Facebook")
    let again = item(place: "facebook.com", url: video.address, title: "A kite - Facebook")
    check(
        video.id == again.id && !video.address!.contains("token") && !video.isFeed
            && one("https://www.facebook.com/watch/", "Watch").isFeed, "a visit keeps only the id: \(video.address!)")
    check(
        describePage(place: "facebook.com", url: "https://www.facebook.com/watch/?v=abc-1").address
            == "https://www.facebook.com/watch/"
            && describePage(place: "a.example", url: "https://a.example/watch/?v=501").address
                == "https://a.example/watch/",
        "no other words, and on no other site")

    func reel(_ name: String, _ words: String, plays: Bool = false) -> String {
        "\(name) reels\n\(name)'s profile picture\n\(name)\nFollow\nAudio image Band · Song\nAudio image\nBand · Song\n\(words)\n"
            + (plays ? "Video player\nPause reel\nAudio is playing\n" : "") + "Like\n14\nShare post by \(name)\nSave\n"
    }

    func own(_ text: String) -> String? {
        ownPart(of: one("https://www.instagram.com/reels/R1/", "Instagram"), in: text)?.name
    }
    let feed =
        "Instagram\nReels\n" + reel("lantern.club", "how to fold a lantern")
        + reel("boat.club", "a boat in the fog", plays: true) + reel("kite.club", "kites")
    check(
        own(feed) == "Instagram reel by boat.club: a boat in the fog",
        "the one that plays, not its neighbours: \(own(feed) ?? "-")")
    check(own(reel("a.b", "x")) == nil && own(feed + reel("c.d", "x", plays: true)) == nil, "no player, or two")
    check(
        own(reel("a.b", "x") + "Pause reel\nShare post by c.d") == "Instagram reel by c.d"
            && own(reel("a.b", "x") + "Pause reel\n" + reel("c.d", "x")) == nil,
        "a top that was not saved again, and the next reel's name")

    let now = readTime("2026-12-26T18:00")!
    let address = "https://www.instagram.com/reels/"
    func visit(
        _ minute: Double, _ kind: Visit.Kind, _ place: String, _ detail: String?, _ title: String?, _ address: String
    ) -> Visit {
        Visit(
            app: "com.google.Chrome", place: place, placeName: place, kind: kind, detail: detail, title: title,
            address: address, start: now - 3600 + minute * 60, end: now - 3590 + minute * 60, seconds: 10, playing: 10)
    }

    func moment(_ minute: Double, _ title: String, _ url: String, _ text: String) -> Capture {
        Capture(
            date: now - 3600 + minute * 60, app: "Google Chrome", bundleID: "com.google.Chrome",
            title: title + " - Google Chrome", url: url, text: text, fromPicture: false)
    }

    func names(_ moments: [Capture], _ visits: [Visit] = []) -> [String] {
        let found = Array(moments.enumerated().map { Found(id: Int64($0), capture: $1) }.reversed())
        return groupPages(found, items: Items(found, visits)).map(\.name).reversed()
    }
    let unnamed = "Instagram reel, its name was not saved"
    let boat = reel("boat.club", "a boat in the fog", plays: true)
    check(
        names([moment(1, "Instagram", address + "R1/", boat), moment(2, "Instagram", address + "R2/", boat)]) == [
            unnamed, unnamed,
        ], "two in a row with one maker and first line: one of them is late")
    check(
        names([
            moment(1, "Instagram", address + "R1/", boat),
            moment(1.1, "Instagram", address + "R1/", reel("kite.club", "kites", plays: true)),
        ]) == [unnamed], "two makers for one reel")
    let shorts = "https://www.youtube.com/shorts/"
    check(
        names([
            moment(1, "Folding a kite - YouTube", shorts + "s1", ""),
            moment(2, "Folding a kite - YouTube", shorts + "s2", ""), moment(3, "Bread - YouTube", shorts + "s3", ""),
        ])
            == ["Folding a kite", "YouTube Short, its name was not saved", "Bread"],
        "a Short that still has the title of the one before")

    // A year: 40,000 visits of 15,000 pages, and the 3,000 moments that a question looks at.
    let year = (0..<40_000).map {
        visit(Double(-$0 * 13), .page, "instagram.com", nil, "Instagram", address + "Y\($0 % 15_000)/")
    }
    let many = (0..<3000).map {
        Found(id: Int64(3000 - $0), capture: moment(Double(-$0 * 2), "Instagram", address + "Y\($0 % 1500)/", feed))
    }
    let begin = Date()
    let items = Items(many, year)
    let pages = groupPages(many, items: items)
    _ = realItems(pages.map(\.id) + items.visits.map(\.id))
    let took = Date().timeIntervalSince(begin) * 1000
    print("Telling the items of a year apart took \(Int(took)) ms.")
    check(pages.count == 1500 && took < 5000, "fast enough for a question: \(Int(took)) ms")

    let store = try Store(file: folder.appending(path: "items.db"), key: SymmetricKey(size: .bits256))
    _ = try store.save(
        ScreenDay(day: "2026-12-26"),
        visits: [
            visit(1, .page, "instagram.com", nil, "Instagram", address + "R1/"),
            visit(2, .page, "instagram.com", nil, "Instagram", address + "R2/"),
            visit(3, .page, "instagram.com", nil, "Instagram", address + "R3/"),
            visit(4, .short, "youtube.com", "s1", "Folding a kite", shorts + "s1"),
            visit(5, .page, "news.example", nil, "Ferry news", "https://news.example/ferry"),
            visit(6, .page, "instagram.com", nil, "Instagram", "https://www.instagram.com/"),
        ])
    try store.save(moment(1, "Instagram", address + "R1/", feed), image: nil)
    try store.save(
        moment(
            2, "Instagram", address + "R2/", reel("kite.club", "kites", plays: true) + reel("bread.club", "sourdough")),
        image: nil)
    while try store.organise() {}
    let memory = try store.people()
    let library = try Library(store: store, memory: memory, blocked: [], now: now)
    let reels = library.things.filter { $0.item.what == "Instagram reel" }
    check(
        reels.map(\.name).sorted()
            == ["Instagram reel by boat.club: a boat in the fog", "Instagram reel by kite.club: kites", unnamed]
            .sorted() && reels.allSatisfy { $0.visits.count == 1 && $0.seconds(.distantPast, .distantFuture) == 10 },
        "each reel is one item, with its own time: \(reels.map(\.name))")
    let found = lookUp("search", ["words": "reels"], in: library)
    let short = lookUp("search", ["words": "shorts"], in: library)
    let neighbour = lookUp("search", ["words": "sourdough"], in: library)
    check(
        found.components(separatedBy: "Instagram reel “").count == 4 && short.contains("YouTube Short “Folding a kite”")
            && !short.contains("Ferry"), "found by what they are: \(found) \(short)")
    check(
        !neighbour.contains("kite.club") && !neighbour.contains("bread.club"),
        "a neighbour's words do not find a reel: \(neighbour)")
    let results = try SearchResults.find("boat", store: store, blocked: [], from: now - 86_400, to: now)
    let none = try SearchResults.find("sourdough", store: store, blocked: [], from: now - 86_400, to: now)
    check(
        results.pages.map(\.name) == ["Instagram reel by boat.club: a boat in the fog"] && none.pages.isEmpty,
        "nor in the search: \(results.pages.map(\.name)) \(none.pages.map(\.name))")
    check(
        library.things.indices.allSatisfy { index in
            library.evidence("p\(index)").flatMap(library.name)?.hasPrefix("p\(index) ") == true
        }, "a follow-up finds each item that the last answer showed")
    // Without Claude the items are the same ones.
    let day = try SearchResults.find("instagram", store: store, blocked: [], from: now - 86_400, to: now)
    let ids = Set(day.visits.map { item($0).id })
    check(
        ids.isSubset(of: Set(library.things.map(\.id))) && ids.count == 4,
        "both ways of answering count the same items: \(ids)")
}

func testSearchGroups() {
    var number: Int64 = 0
    func found(_ title: String, _ url: String?, app: String = "com.google.Chrome") -> Found {
        number += 1
        return Found(
            id: number,
            capture: Capture(
                date: Date(), app: "App", bundleID: app, title: title, url: url, text: "words", fromPicture: false))
    }
    let video = "https://www.youtube.com/watch?v=abc123"
    let all = [
        found("Knights", "https://lichess.org/study/1"), found("Plan", nil, app: "test.notes"),
        found("Knights", "https://lichess.org/study/1"),
        found("Knights", "https://chess.com/knights"), found("Openings", video),
    ]
    let pages = groupPages(all)
    check(
        pages.map(\.moments.count) == [2, 1, 1, 1],
        "the same page is one result, and the same title on another website is not")
    check(
        groupPages(all, videos: ["abc123"]).count == 3,
        "a video already in the list of videos is not listed again as a page")
}

func testMemoryRules() {
    func category(_ key: String) -> Category { Place(key: key, name: key).category }
    check(
        ["chess.com", "en.wikipedia.org", "mail.google.com", "google.com", "unknown.example"].map(category)
            == [.games, .learning, .productivity, .web, .other], "websites and their parts")
    check(category("app com.apple.Chess") == .games && category("app test.none") == .other, "a Mac app says what it is")
    check(
        placeKey(bundleID: "com.google.Chrome", url: "https://m.youtube.com/") == "youtube.com"
            && placeKey(bundleID: "com.google.Chrome", url: "chrome://newtab/") == nil
            && placeKey(bundleID: "test.notes", url: nil) == "app test.notes", "places")

    func page(_ url: String) -> String {
        let page = describePage(place: placeKey(bundleID: "com.google.Chrome", url: url)!, url: url)
        return [page.kind.rawValue, page.detail ?? "-", page.address ?? "-"].joined(separator: " ")
    }
    for (url, expected) in [
        ("https://www.youtube.com/watch?list=x&v=abc&t=9", "video abc https://www.youtube.com/watch?v=abc"),
        ("https://www.youtube.com/shorts/s1?feature=x", "short s1 https://www.youtube.com/shorts/s1"),
        (
            "https://www.youtube.com/@GreenLanterns/videos",
            "channel @GreenLanterns https://www.youtube.com/@GreenLanterns/videos"
        ),
        (
            "https://www.youtube.com/results?search_query=chess+endgame%20tips",
            "search chess endgame tips https://www.youtube.com/results"
        ),
        (
            "https://www.google.com/search?q=%E0%B8%AB%E0%B8%A1%E0%B8%B2%E0%B8%81%E0%B8%A3%E0%B8%B8%E0%B8%81&token=1",
            "search หมากรุก https://www.google.com/search"
        ),
        ("https://www.google.com/search?q=c%2B%2B+tutorial", "search c++ tutorial https://www.google.com/search"),
        ("https://www.google.com/url?q=https://a.example", "page - https://www.google.com/url"),
        ("https://blog.example/?p=12", "page - https://blog.example/"),
        ("https://www.amazon.com/s?k=lantern", "search lantern https://www.amazon.com/s"),
        ("https://shop.example/a?token=abc", "page - https://shop.example/a"),
    ] { check(page(url) == expected, "\(url): \(page(url))") }

    let text =
        "How bridges work\nGreen Lanterns\nVerified\n1.23M subscribers\nSubscribe\n1 Minutes 4 Seconds of 1 Hour 3 Minutes 33 Seconds"
    check(
        readVideoFacts(in: text) == VideoFacts(channel: "Green Lanterns", length: 3813, reached: 64),
        "what a video's page says")
    for strange in [
        "11111111111111111 Hours 1 Seconds of 2 Seconds", "2 Seconds of 9223372036854775807 Seconds",
        "99999999999999999999 Minutes 1 Seconds of 1 Seconds",
    ] {
        check(
            readVideoFacts(in: strange) == VideoFacts() && playerClock(in: strange) == nil,
            "no video is that long, and it does not stop the app: \(strange)")
        check(readVideoFacts(in: strange + "\n" + text).reached == 64, "the real player is still found")
    }
    check(
        readVideoFacts(in: "9999 Hours 9999 Minutes 9999 Seconds of 9999 Hours 1 Seconds").length == 35_996_401,
        "the longest that counts")
    let tooLong = try! JSONDecoder().decode(
        VideoFacts.self, from: Data(#"{"channel":"Kites","length":9223372036854775807,"reached":64}"#.utf8))
    check(
        tooLong == VideoFacts(channel: "Kites", reached: 64),
        "a length that an earlier version saved is too long to show")
    check(
        try! JSONDecoder().decode(VideoFacts.self, from: JSONEncoder().encode(readVideoFacts(in: text)))
            == readVideoFacts(in: text), "the others come back as they were")
    check(readVideoFacts(in: "4 Seconds of silence\nsubscribers") == VideoFacts(), "and nothing if it says nothing")
    check(
        readVideoFacts(in: text).adding(VideoFacts(reached: 9)) == readVideoFacts(in: text),
        "the furthest point is kept")
}

@MainActor
func testMemory() async throws {
    let mac = FakeMac()
    let chrome = FakeMac.chrome
    let time = ScreenTime(recorder: mac.recorder, eyes: mac.eyes)
    let start = readTime("2026-03-02T09:00")!
    var now = start
    func pass(_ ticks: Int, _ title: String? = nil, _ url: String? = nil, ending: String = "") async {
        if let title { (mac.title, mac.pageTitle, mac.url) = (title + " - Google Chrome" + ending, title, url) }
        for _ in 0..<ticks {
            now += 5
            await time.tick(now: now)
        }
    }
    mac.recorder.start()
    await time.tick(now: now)
    mac.front = chrome
    await pass(12, "Play Chess Online", "https://www.chess.com/play?token=abc")
    await pass(2, "bishop endgame - YouTube", "https://www.youtube.com/results?search_query=bishop+endgame")
    // The title comes later than the address
    await pass(1, "bishop endgame - YouTube", "https://www.youtube.com/watch?v=one")
    mac.playing = true
    await pass(10, "Ten Endgames - YouTube", "https://www.youtube.com/watch?v=one")
    mac.playing = false
    mac.away = true
    await pass(20)
    mac.away = false
    await pass(2)
    await pass(6, "Garden bridges - YouTube", "https://www.youtube.com/watch?v=two")
    await pass(6, "Studies", "https://lichess.org/study")
    for number in 0..<30 {
        await pass(1, number % 2 == 0 ? "Your turn (\(number))" : "Lee Sam", "https://www.chess.com/game/1")
    }
    await pass(1, "Hidden", "https://private.example.com/", ending: " (Incognito)")
    await pass(1, "New Tab", "chrome://newtab/")
    mac.front = FakeMac.bank
    await pass(2)
    (mac.front, mac.title) = (FakeMac.whatsapp, "WhatsApp")
    mac.text = "Messages in chat Sam Chess\nmessage, Hi, 09:01, Received from Sam Chess"
    await pass(3)
    (mac.front, mac.title) = (FakeMac.notes, "Chess openings")
    await pass(4)
    time.save(now: now)

    let store = mac.store
    let visits = try store.visits(from: start, to: now).reversed().map {
        "\($0.placeName) \($0.kind) \($0.title ?? "-") \(Int($0.seconds)) \(Int($0.playing))"
    }
    check(
        visits == [
            "chess.com page Play Chess Online 60 0", "youtube.com search Browsing YouTube 10 0",
            "youtube.com video Ten Endgames 55 50",
            "youtube.com video Ten Endgames 10 0", "youtube.com video Garden bridges 30 0",
            "lichess.org page Studies 30 0",
            "chess.com page Your turn (28) 75 0", "chess.com page Lee Sam 75 0", "WhatsApp chat Sam Chess 15 0",
            "Notes window Chess openings 20 0",
        ],
        "one visit for each stretch, and no private windows, new tabs or blocked apps: \(visits)")
    let total = try store.visits(from: start, to: now).reduce(0) { $0 + $1.seconds }
    let counted = time.today!.apps.reduce(0) { $0 + ($1.key.isEmpty ? 0 : $1.value.seconds) }
    check(
        total == counted - 10,
        "the same time as Screen Time, except the private window and the new tab: \(total) \(counted)")

    // What the pages said. The organiser reads it from the saved moments.
    func save(_ minutes: Double, _ url: String?, _ text: String, app: String = chrome.bundleID) throws {
        try store.save(
            Capture(
                date: start + minutes * 60, app: "Chrome", bundleID: app, title: "Page - Google Chrome", url: url,
                text: text, fromPicture: false), image: nil)
    }
    try save(1, "https://www.chess.com/play", "You won! 1204 (+8)\nPassword: walrus-parade")
    try save(
        2, "https://www.youtube.com/watch?v=one",
        "Ten Endgames\nChess Harbour\n12K subscribers\n1 Minutes 0 Seconds of 9 Minutes 0 Seconds")
    try save(3, "https://www.youtube.com/watch?v=one", "3 Minutes 0 Seconds of 9 Minutes 0 Seconds")
    try save(3, "https://news.example/", "Harbour news")
    while try store.organise() {}
    try save(4, "https://lichess.org/study", "Lichess rating 1500")  // still waiting

    func topic(_ terms: [String], _ category: Category? = nil) throws -> Memories {
        try store.memories(about: terms, category: category, from: start, to: now) { _ in true }
    }
    let chess = try topic(["chess"])
    check(
        Set(chess.places.map(\.place.name)) == ["chess.com", "youtube.com", "lichess.org", "WhatsApp", "Notes"],
        "chess is found across places: \(chess.places.map(\.place.name))")
    check(
        chess.visits.filter { $0.place == "youtube.com" }.map(\.title) == ["Ten Endgames", "Ten Endgames"],
        "a chess video by its channel, and no other video")
    check(
        chess.videos["one"] == VideoFacts(channel: "Chess Harbour", length: 540, reached: 180),
        "the facts of two moments together")
    check(
        try topic(["giraffe"]).visits.isEmpty && topic(["bishop endgame"]).visits.count == 1
            && topic(["giraffe", "garden bridges"]).visits.count == 1,
        "every word of a term, but any term")
    check(try topic([], .games).places.map(\.place.name) == ["chess.com", "lichess.org"], "one category")

    func ask(_ arguments: [String: Any], blocked: Set<String> = [], chats: Bool = false) throws -> String {
        try answer(
            tool: "activity_memory", arguments: arguments.merging(["from": "2026-03-02"]) { $1 }, store: store,
            blocked: blocked, sharesChats: chats, now: now + 60)
    }

    var reply = try ask(["about": ["chess"]])
    check(
        [
            "Ten Endgames", "Chess Harbour", "3m 0s of 9m 0s", "You won! 1204 (+8)", "Lichess rating 1500",
            "Chess openings",
        ].allSatisfy(reply.contains),
        "the AI gets all of it, with moments that still wait: \(reply)")
    for word in ["walrus", "Sam Chess", "Garden bridges", "Harbour news", "token", "private.example", "Bank"] {
        check(!reply.contains(word), "but not \(word): \(reply)")
    }
    check(try ask(["about": ["chess"]], chats: true).contains("Sam Chess"), "chats only if they are shared")
    reply = try ask([:])
    check(reply.contains(#""category":"Games""#) && !reply.contains("recent_text"), "the list of places")
    reply = try ask(["about": ["chess"]], blocked: [chrome.bundleID])
    check(
        !reply.contains("chess.com") && !reply.contains("lichess") && reply.contains("Chess openings"),
        "a browser that was blocked later: \(reply)")
    for wrong in [["about": "chess"], ["category": "Sport"]] { check((try? ask(wrong)) == nil, "refused: \(wrong)") }

    let place = try store.places().first { $0.key == "chess.com" }!
    try store.choose(.learning, for: place)
    check(try topic([], .learning).places.map(\.place.name) == ["chess.com"], "your own category")
    try store.choose(nil, for: place)
    check(try topic([], .games).places.count == 2, "and back")

    // Moments and visits go when the storage is full.
    try store.keepUnder(bytes: 1)
    var left = 0
    try store.captures(in: ["chess.com", "lichess.org"]) { _ in
        left += 1
        return true
    }
    check(left == 0, "no links to moments that are gone")
    check(try topic(["chess"]).visits.isEmpty, "and no visits")

    time.forget()
    await pass(1)
    time.save(now: now)
    check(
        try store.visits(from: now - 5, to: now + 5).filter { $0.start >= now - 5 }.count == 1,
        "a new visit after forgetting")

    // The recorder adds the player's clock, which stands outside the page's main part.
    let video = FakeMac()
    (video.front, video.title, video.url) = (
        chrome, "Ten Endgames - YouTube - Google Chrome", "https://www.youtube.com/watch?v=one"
    )
    video.everything = video.text + "\n0 Minutes 4 Seconds of 9 Minutes 0 Seconds"
    video.recorder.start()
    await video.recorder.capture()
    check(
        video.saved.first?.text.hasSuffix("\n0 Minutes 4 Seconds of 9 Minutes 0 Seconds") == true,
        "how far the video got: \(video.saved)")
}
