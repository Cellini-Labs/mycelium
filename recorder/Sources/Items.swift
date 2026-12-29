// Items.swift: what counts as one thing that you opened.
//
// A page is told apart by its address and its title together. Many sites give everything the same title ("Instagram"),
// and others play one song after another at the same address. It is worked out when something is read, so it also
// counts for what was saved before, and nothing that is saved changes.

import Foundation

struct Item {
    var id: String  // the place, the address and the title. An app has no address.
    var name: String?  // nil if the title says only which site it is, such as while a page loads
    var what: String  // "TikTok video", "page"
    var place: String, address: String? = nil
    var maker: String?  // only from the address
    var isInRow = false  // you go through these one after the other, and the page holds the ones around it too
    var isFeed = false

    /// What is shown without a name.
    var unnamed: String {
        if let maker { return "\(what) by \(maker)" }
        return what == "page" ? "Page on \(place), its name was not saved" : "\(what), its name was not saved"
    }

    /// What people call it, for the search: "the shorts that I watched".
    var searchWords: String {
        ["page", "window"].contains(what)
            ? ""
            : what
                + (["video", "reel", "short", "story"].contains { what.lowercased().contains($0) }
                    ? " video watched" : "")
    }
}

private struct Known { var site: String, path: String, what: String, isInRow = false }

/// Only for a nicer name. A site that is not here works by its address and title. The part in brackets of a path is who
/// made it.
private let knownItems: [Known] = [
    Known(site: "youtube.com", path: "^/shorts/[^/]+", what: "YouTube Short", isInRow: true),
    Known(site: "instagram.com", path: "^/reels?/(?!audio)[^/]+", what: "Instagram reel", isInRow: true),
    Known(site: "instagram.com", path: "^/([^/]+)/reel/[^/]+", what: "Instagram reel", isInRow: true),
    Known(site: "instagram.com", path: "^/stories/(?!highlights)([^/]+)", what: "Instagram story", isInRow: true),
    Known(site: "instagram.com", path: "^/(?:([^/]+)/)?p/[^/]+", what: "Instagram post"),
    Known(site: "tiktok.com", path: "^/(@[^/]+)/(?:video|photo)/[^/]+", what: "TikTok video", isInRow: true),
    Known(site: "facebook.com", path: "^/reel/[^/]+", what: "Facebook reel", isInRow: true),
    Known(site: "facebook.com", path: "^/watch/?\\?v=", what: "Facebook video"),
    Known(site: "facebook.com", path: "^/(?:photo|story|permalink)", what: "Facebook post"),
    Known(site: "facebook.com", path: "^/([^/]+)/(?:posts|videos)/[^/]+", what: "Facebook post"),
    Known(site: "x.com", path: "^/([^/]+)/status/[^/]+", what: "X post"),
    Known(site: "twitter.com", path: "^/([^/]+)/status/[^/]+", what: "X post"),
    Known(site: "reddit.com", path: "^/(r/[^/]+)/comments/[^/]+", what: "Reddit post"),
    Known(site: "pinterest.com", path: "^/pin/[^/]+", what: "Pinterest pin"),
    Known(site: "netflix.com", path: "^/watch/[^/]+", what: "Netflix video"),
    Known(site: "primevideo.com", path: "/detail/[^/]+", what: "Prime Video title"),
    Known(site: "open.spotify.com", path: "/(?:track|album|playlist|episode|artist)/[^/]+", what: "Spotify music"),
    Known(site: "docs.google.com", path: "^/(?:document|spreadsheets|presentation|forms)/", what: "Google document"),
]
private let feeds: [String: [String]] = [
    "instagram.com": ["", "/explore", "/reels"], "tiktok.com": ["", "/foryou", "/following", "/explore"],
    "facebook.com": ["", "/watch"], "x.com": ["", "/home"],
    "twitter.com": ["", "/home"], "reddit.com": ["", "/r/popular", "/r/all"], "pinterest.com": [""],
    "youtube.com": [""], "linkedin.com": ["/feed"], "threads.com": [""],
]

/// `title` is what `activityName` made of it. `words` are those of a web search, whose saved address does not have
/// them.
func item(place: String, url: String?, title: String?, words: String? = nil) -> Item {
    let page = describePage(place: place, url: url)
    guard !place.hasPrefix("app ") else {
        return Item(id: place + "\n" + (title ?? ""), name: title, what: "window", place: place)
    }
    if let words = words ?? (page.kind == .search ? page.detail : nil) {
        // The title of a search can be just "YouTube".
        let name = title.flatMap { $0.lowercased().contains(words.lowercased()) ? $0 : nil } ?? words
        return Item(id: "\(place)\n?\n\(words.lowercased())", name: name, what: "web search", place: place)
    }

    var address = page.address ?? ""
    while address.hasSuffix("/") { address.removeLast() }
    var one = Item(
        id: "", name: title, what: page.kind == .video || page.kind == .live ? "video" : "page", place: place,
        address: address)
    let parts = URLComponents(string: address)
    let path = (parts?.path ?? "") + (parts?.query.map { "?" + $0 } ?? "")  // only the ids that describePage keeps
    func isOn(_ site: String) -> Bool { place == site || place.hasSuffix("." + site) }
    one.isFeed = feeds.contains { isOn($0.key) && $0.value.contains(path) }
    if !path.isEmpty, !one.isFeed, saysOnlySite(title, place: place, address: address) { one.name = nil }
    if let known = knownItems.first(where: {
        isOn($0.site) && path.range(of: $0.path, options: .regularExpression) != nil
    }) {
        (one.what, one.isInRow) = (known.what, known.isInRow)
        // "TikTok - Make Your Day" is on every video.
        if let title, let start = title.range(of: " [-–—|] ", options: .regularExpression),
            saysOnlySite(String(title[..<start.lowerBound]), place: place, address: address)
        {
            one.name = nil
        }
        if let match = try? NSRegularExpression(pattern: known.path).firstMatch(
            in: path, range: NSRange(path.startIndex..., in: path)), match.numberOfRanges > 1,
            let range = Range(match.range(at: 1), in: path)
        {
            one.maker = String(path[range])
        }
    }
    // Mail, chats and talks with an AI stay as they were. A map has another address for each look at it.
    let isByTitle =
        url == nil || isChatPage(url) || isMailOrAITalk(app: "", url: url) || path.contains("/maps")
        || path.range(of: "/@-?[0-9.]+,-?[0-9.]+", options: .regularExpression) != nil
    if isByTitle { one.name = title }
    // A video keeps its address, and only its title can come late.
    let isByAddress = one.isInRow || page.detail != nil && one.what == "video"
    one.id = "\(place)\n\(isByTitle ? "" : address)\n\(isByAddress ? "" : one.name ?? "")"
    return one
}

/// "TikTok", or the address, which a browser shows until the title has come.
private func saysOnlySite(_ title: String?, place: String, address: String) -> Bool {
    func letters(_ text: String) -> String { text.lowercased().filter { $0.isLetter || $0.isNumber } }
    guard let title, !letters(title).isEmpty else { return true }
    // Also "Stories • Instagram", which every story has.
    let kinds = ["", "stories", "story", "reels", "reel", "shorts", "videos", "video"]
    let sites = [letters(place)] + place.split(separator: ".").dropLast().map { letters(String($0)) }
    if sites.contains(where: { site in kinds.contains { letters(title) == site + $0 || letters(title) == $0 + site } })
    {
        return true
    }
    let bare = title.replacingOccurrences(of: "^(https?://)?(www\\.)?", with: "", options: .regularExpression)
        .trimmingCharacters(in: ["/"])
    return bare.contains(".") && !bare.contains(" ") && bare.hasPrefix(place) && address.contains(bare)
}

/// Which item each unnamed one belongs to: the only one with a name at the same address. With several, such as songs,
/// nobody can tell.
func realItems(_ ids: some Sequence<String>) -> [String: String] {
    var named: [Substring: [String]] = [:]
    var bare: [String] = []
    // Each once: a page is often saved several times, while it loads and after.
    for id in Set(ids) where !id.hasPrefix("app ") {
        guard let end = id.lastIndex(of: "\n") else { continue }
        if id.index(after: end) == id.endIndex {
            bare.append(id)
        } else if !id[..<end].hasSuffix("\n") {
            named[id[..<end], default: []].append(id)
        }
    }
    return Dictionary(
        uniqueKeysWithValues: bare.compactMap { id in named[id.dropLast()].flatMap { $0.count == 1 ? (id, $0[0]) : nil }
        })
}

// MARK: - Items that you go through one after the other

/// The name and the text of the reel that plays, without its neighbours: Instagram loads those before and after it as
/// well. Only one with the player's buttons counts, and its "Share post by" comes next. With two players, or none,
/// nobody can tell.
// Known limit: made for Instagram in English. Other sites of this kind have only their title, because their pages have
// not been looked at.
func ownPart(of item: Item, in text: String) -> (name: String, text: String)? {
    guard item.what == "Instagram reel" else { return nil }
    let lines = text.split(separator: "\n").map(String.init)
    let share = "Share post by "
    let players = lines.indices.filter { lines[$0] == "Pause reel" || lines[$0] == "Play reel" }
    guard players.count == 1, let player = players.first,
        let end = lines[player...].firstIndex(where: { $0.hasPrefix(share) || $0.hasSuffix(" reels") }),
        lines[end].hasPrefix(share)
    else { return nil }
    let maker = String(lines[end].dropFirst(share.count))
    guard !maker.isEmpty, maker.count <= 60, item.maker == nil || item.maker == maker else { return nil }
    // Lines that were saved a moment before are left out, so the reel's own top can be missing.
    guard let top = lines[..<player].lastIndex(where: { $0.hasSuffix(" reels") }), lines[top] == maker + " reels" else {
        return ("Instagram reel by \(maker)", lines[player...end].joined(separator: "\n"))
    }
    let labels = [
        maker, maker + "'s profile picture", "Follow", "Following", "Verified", "Repost", "Video player",
        "Original audio", "Unable to play media.",
    ]
    let words = lines[(top + 1)..<player].enumerated().first { place, line in
        !labels.contains(line) && !line.hasPrefix("Audio image") && lines[top + place] != "Audio image"  // the line after it is the song
    }
    return (
        "Instagram reel by \(maker)" + (words.map { ": " + $0.element.prefix(100) } ?? ""),
        lines[top...end].joined(separator: "\n")
    )
}

/// The names of the items of that kind. The address changes before the page does, so a name can be that of the one
/// before. It is left out if the moments of one item disagree, or if the one just before has the same.
private func namesInRow(_ found: [Found], _ items: [Item], _ visits: [Visit], _ opened: [Item]) -> [String: String] {
    var seen: [(id: String, name: String, isRead: Bool, date: Date, place: String)] = []
    for (one, item) in zip(found, items) where item.isInRow {
        if let own = ownPart(of: item, in: one.capture.text) {
            seen.append((item.id, own.name, true, one.capture.date, item.place))
        } else if let name = item.name {
            seen.append((item.id, name, false, one.capture.date, item.place))
        }
    }
    for (visit, item) in zip(visits, opened) {
        if item.isInRow, let name = item.name { seen.append((item.id, name, false, visit.start, item.place)) }
    }

    var names: [String: String] = [:]
    var wrong: Set<String> = []
    var last: [String: (id: String, name: String)] = [:]
    for one in seen.sorted(by: { $0.date < $1.date }) {
        if let before = last[one.place], before.id != one.id, before.name == one.name {
            // A title comes late. What is read from the page can also be early, so then both are in doubt.
            if one.isRead { wrong.formUnion([before.id, one.id]) }
            continue
        }
        if one.isRead, let name = names[one.id], name != one.name { wrong.insert(one.id) }
        names[one.id] = one.name
        last[one.place] = (one.id, one.name)
    }
    return names.filter { !wrong.contains($0.key) }
}

/// The items of some moments and visits, worked out once: there can be thousands.
struct Items {
    let moments: [Item], visits: [Item]
    let names: [String: String]  // of those in a row

    init(_ found: [Found], _ visits: [Visit] = []) {
        // The same page is there many times, and a year has tens of thousands of visits.
        var known: [String: Item] = [:]
        func once(_ key: [String?], _ make: () -> Item) -> Item {
            let key = key.map { $0 ?? "\u{0}" }.joined(separator: "\n")
            if let item = known[key] { return item }
            let item = make()
            known[key] = item
            return item
        }
        moments = found.map { one in
            once(["m", one.capture.bundleID, one.capture.app, one.capture.url, one.capture.title]) { item(one.capture) }
        }
        self.visits = visits.map { visit in
            once(["v", visit.place, visit.placeName, visit.kind.rawValue, visit.detail, visit.address, visit.title]) {
                item(visit)
            }
        }
        names = namesInRow(found, moments, visits, self.visits)
    }
}

func item(_ capture: Capture) -> Item {
    let place = placeKey(bundleID: capture.bundleID, url: capture.url) ?? "app " + capture.bundleID
    return item(
        place: place, url: capture.url,
        title: activityName(title: capture.title, url: capture.url) ?? (place.hasPrefix("app ") ? capture.app : nil))
}

func item(_ visit: Visit) -> Item {
    item(
        place: visit.place, url: visit.address,
        title: visit.title ?? (visit.place.hasPrefix("app ") ? visit.placeName : nil),
        words: visit.kind == .search ? visit.detail : nil)
}

/// Said beside the picture of one reel or the like, because the page can change while the picture is taken.
let rowNote = "The picture can show the one before or after it. Only the text that belongs to this one is used."
let feedNote = "Posts you scrolled past in a feed can't be listed one by one. Only the feed itself is saved."
