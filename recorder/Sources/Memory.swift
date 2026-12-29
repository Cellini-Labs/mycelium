// Memory.swift: a memory of every website and app, sorted into categories, and a way to ask about a topic across them.
//
// A place is one website or one app. A visit is one stretch of time on one page, video, search or window there.
// Visits come from the same look every five seconds that Screen Time uses, so they need no extra reading of the screen.
// Looks at the same page become one visit, and visits are saved together with Screen Time, at most once a minute.

import AppKit

// MARK: - Places

struct Place: Codable, Identifiable {
    var id: Int64 = 0
    var key: String  // "chess.com", or "app " and the bundle ID
    var name: String
    var chosen: Category?  // your own choice of category
}

/// Where something happened. Nil for browser pages without a website, such as a new tab.
func placeKey(bundleID: String, url: String?) -> String? {
    guard showsWebsites(bundleID) else { return "app " + bundleID }
    return siteName(url).map { $0.hasPrefix("m.") ? String($0.dropFirst(2)) : $0 }
}

enum Category: String, Codable, CaseIterable {
    case games = "Games"
    case productivity = "Productivity"
    case social = "Social media"
    case video = "Video and music"
    case learning = "Learning"
    case news = "News"
    case shopping = "Shopping"
    case web = "Search"
    case other = "Other"
}

private let knownPlaces: [String: Category] = {
    let lists: [Category: String] = [
        .games:
            "chess.com lichess.org chess24.com chesstempo.com roblox.com minecraft.net steampowered.com steamcommunity.com epicgames.com "
            + "itch.io poki.com crazygames.com friv.com coolmathgames.com playstation.com xbox.com nintendo.com ign.com",
        .productivity:
            "docs.google.com drive.google.com sheets.google.com slides.google.com calendar.google.com mail.google.com meet.google.com "
            + "notion.so notion.com github.com gitlab.com figma.com canva.com trello.com asana.com linear.app atlassian.net slack.com zoom.us "
            + "office.com outlook.com outlook.live.com outlook.office.com teams.microsoft.com claude.ai chatgpt.com gemini.google.com "
            + "stackoverflow.com vercel.com overleaf.com dropbox.com",
        .social:
            "instagram.com facebook.com messenger.com x.com twitter.com threads.net threads.com reddit.com tiktok.com snapchat.com "
            + "linkedin.com pinterest.com discord.com web.whatsapp.com web.telegram.org bsky.app tumblr.com line.me",
        .video:
            "youtube.com music.youtube.com netflix.com twitch.tv primevideo.com disneyplus.com hulu.com max.com vimeo.com crunchyroll.com "
            + "bilibili.com spotify.com soundcloud.com music.apple.com tv.apple.com",
        .learning:
            "wikipedia.org khanacademy.org coursera.org udemy.com edx.org duolingo.com quizlet.com brilliant.org scholar.google.com "
            + "arxiv.org chessable.com w3schools.com developer.apple.com developer.mozilla.org classroom.google.com managebac.com",
        .news:
            "bbc.com bbc.co.uk cnn.com nytimes.com theguardian.com reuters.com apnews.com bangkokpost.com news.google.com "
            + "news.ycombinator.com theverge.com techcrunch.com bloomberg.com",
        .shopping:
            "amazon.com amazon.co.uk ebay.com shopee.co.th shopee.com lazada.co.th lazada.com aliexpress.com etsy.com apple.com ikea.com",
        .web: "google.com bing.com duckduckgo.com search.yahoo.com ecosia.org perplexity.ai search.brave.com",
    ]
    var places: [String: Category] = [
        "app net.whatsapp.WhatsApp": .social, "app com.hnc.Discord": .social,
        "app com.anthropic.claudefordesktop": .productivity,
        "app com.openai.chat": .productivity, "app com.apple.Terminal": .productivity,
        "app com.valvesoftware.steam": .games,
    ]
    for (category, sites) in lists { for site in sites.split(separator: " ") { places[String(site)] = category } }
    return places
}()

/// Most Mac apps say what they are in their own Info file.
private let appKinds: [String: Category] = [
    "productivity": .productivity, "business": .productivity, "finance": .productivity,
    "developer-tools": .productivity,
    "graphics-design": .productivity, "social-networking": .social, "video": .video, "music": .video,
    "entertainment": .video,
    "education": .learning, "reference": .learning, "books": .learning, "news": .news, "shopping": .shopping,
]

extension Place {
    var isApp: Bool { key.hasPrefix("app ") }

    /// Worked out each time, so that better rules count for old places too.
    var category: Category {
        if let known = chosen ?? knownPlaces[key] { return known }
        if isApp {
            let kind =
                NSWorkspace.shared.urlForApplication(withBundleIdentifier: String(key.dropFirst(4)))
                .flatMap { Bundle(url: $0)?.object(forInfoDictionaryKey: "LSApplicationCategoryType") as? String }?
                .replacingOccurrences(of: "public.app-category.", with: "") ?? ""
            return kind.hasSuffix("games") ? .games : appKinds[kind] ?? .other
        }
        // "en.wikipedia.org" is part of "wikipedia.org".
        var parts = key.split(separator: ".").dropFirst()
        while parts.count >= 2 {
            if let known = knownPlaces[parts.joined(separator: ".")] { return known }
            parts = parts.dropFirst()
        }
        return .other
    }
}

// MARK: - Visits

struct Visit: Codable, Identifiable {
    enum Kind: String, Codable { case video, short, live, channel, search, chat, page, window }

    var id: Int64 = 0
    var app: String  // the bundle ID, so that blocking the app hides the visit
    var place: String  // the key of its place
    var placeName: String
    var kind: Kind
    var detail: String?  // the video's ID, the words searched for, or the channel
    var title: String?
    var address: String?  // without the parts that can hold sign-in tokens
    var start: Date
    var end: Date
    var seconds = 0.0  // in front, with somebody at the Mac
    var playing = 0.0  // of those, how long a video kept the screen on

    /// The same page, and one of the two looks came before its title.
    fileprivate func isUnnamed(_ look: Visit) -> Bool {
        (title == nil) != (look.title == nil) && address != nil && look.app == app && look.place == place
            && look.kind == kind && look.address == address && look.detail == detail
    }

    /// Counters, clocks and moving symbols in a title do not make it another page.
    fileprivate var page: [String?] {
        [app, place, kind.rawValue] + (detail.map { [$0] } ?? [address, title?.filter(\.isLetter)])
    }
}

extension Visit {
    /// Nil if there is no website. The time given is the end of the first look.
    init?(app: FrontApp, title: String?, url: String?, seconds: Double, playing: Bool, now: Date) {
        guard let place = placeKey(bundleID: app.bundleID, url: url) else { return nil }
        let page = describePage(place: place, url: url)
        self.init(
            app: app.bundleID, place: place, placeName: showsWebsites(app.bundleID) ? place : clean(app.name),
            kind: isWatchedChat(app.bundleID, url) ? .chat : page.kind,
            detail: page.detail.map { hideSecrets($0, codes: false) }, title: title,
            address: page.address, start: now - seconds, end: now, seconds: seconds, playing: playing ? seconds : 0)
    }
}

/// What the address alone says about a page. Searches are read from here, so no typing is watched.
func describePage(place: String, url: String?) -> (kind: Visit.Kind, detail: String?, address: String?) {
    guard let url, !place.hasPrefix("app "), var parts = URLComponents(string: url) else { return (.window, nil, nil) }
    parts.percentEncodedQuery = parts.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%20")  // a real plus is "%2B"
    let items = parts.queryItems
    let path = parts.path
    func value(_ names: String...) -> String? {
        names.lazy.compactMap { name in items?.first { $0.name == name }?.value }
            .map(clean).first { !$0.isEmpty }.map { String($0.prefix(200)) }
    }
    let steps = path.split(separator: "/").map(String.init)
    if place == "youtube.com", let first = steps.first {
        if first == "watch", let id = value("v") { return (.video, id, "https://www.youtube.com/watch?v=" + id) }
        if first == "shorts" || first == "live", steps.count > 1 {
            return (first == "live" ? .live : .short, steps[1], shortAddress(url))
        }
        if first.hasPrefix("@") { return (.channel, first, shortAddress(url)) }
    }
    // Only these say which video or post it is after the "?". Only numbers, and never for other pages: sign-in and
    // reset codes stand there too.
    let ids = [
        ("facebook.com", ["watch"], "v"), ("facebook.com", ["photo", "photo.php"], "fbid"),
        ("facebook.com", ["story.php", "permalink.php"], "story_fbid"), ("news.ycombinator.com", ["item"], "id"),
    ]
    if let known = ids.first(where: {
        (place == $0.0 || place.hasSuffix("." + $0.0)) && steps.count == 1 && $0.1.contains(steps[0])
    }), let id = value(known.2),
        id.range(of: "^[0-9]{1,20}$", options: .regularExpression) != nil, let address = shortAddress(url)
    {
        return (.page, nil, address + "?\(known.2)=\(id)")
    }
    let isSearch =
        steps.isEmpty || ["search", "results", "find", "s"].contains { path.lowercased().hasSuffix("/" + $0) }
        || path.contains("/search/")
    let words =
        value("search_query", "q", "query")
        ?? (place.hasPrefix("amazon.") ? value("k") : place.hasSuffix("yahoo.com") ? value("p") : nil)
    if isSearch, let words { return (.search, words, shortAddress(url)) }
    return (.page, nil, shortAddress(url))
}

/// Turns looks into visits. Going back to a page within a minute continues its visit, so flipping between two pages,
/// or a title that blinks, does not fill the database.
struct VisitLog {
    private(set) var recent: [Visit] = []
    private var unsaved: Set<Int> = []
    private var late: Visit?  // the last look, if its title was left out

    mutating func add(_ look: Visit) {
        // The address changes before the title does. So if a new page has the title of the one just before, it may
        // still be that one's.
        // It stays without a name until the next look, five seconds later.
        var look = look
        if let old = recent.max(by: { $0.end < $1.end }), look.address != nil, old.app == look.app,
            old.place == look.place, look.title != nil
        {
            let isOther = old.address != look.address || old.detail != look.detail
            if isOther, (late?.title ?? old.title) == look.title {
                (look.title, late) = (nil, look)
            } else {
                late = nil
            }
        } else {
            late = nil
        }
        guard
            let index = recent.lastIndex(where: {
                ($0.page == look.page || $0.isUnnamed(look)) && look.start.timeIntervalSince($0.end) <= 60
            })
        else {
            unsaved.insert(recent.count)
            return recent.append(look)
        }
        recent[index].end = look.end
        recent[index].seconds += look.seconds
        recent[index].playing += look.playing
        // The address of a video changes before its title does, so the last title is the right one.
        recent[index].title = look.title ?? recent[index].title
        unsaved.insert(index)
    }

    var toSave: [Visit] { unsaved.sorted().map { recent[$0] } }

    /// Takes back the visits with the numbers they got in the database, and forgets those that are over.
    mutating func saved(_ visits: [Visit], now: Date) {
        for (index, visit) in zip(unsaved.sorted(), visits) { recent[index].id = visit.id }
        unsaved = []
        recent.removeAll { now.timeIntervalSince($0.end) > 60 }
    }
}

// MARK: - What a video's page says

/// Kept apart from visits, because it is read from the saved text, which can be ready earlier or later.
struct VideoFacts: Codable, Equatable {
    var channel: String?
    var length: Int?  // seconds
    var reached: Int?  // the furthest point the player showed

    func adding(_ new: VideoFacts) -> VideoFacts {
        VideoFacts(
            channel: new.channel ?? channel, length: new.length ?? length,
            reached: [reached, new.reached].compactMap { $0 }.max())
    }
}

extension VideoFacts {
    /// An earlier version could save a time that is too long to show, which would stop the app. No player gives that
    /// many seconds.
    init(from decoder: Decoder) throws {
        let saved = try decoder.container(keyedBy: CodingKeys.self)
        func seconds(_ key: CodingKeys) throws -> Int? {
            try saved.decodeIfPresent(Int.self, forKey: key).flatMap { $0 < 40_000_000 ? $0 : nil }
        }
        self.init(
            channel: try saved.decodeIfPresent(String.self, forKey: .channel), length: try seconds(.length),
            reached: try seconds(.reached))
    }
}

/// The player's own label, such as "1 Minutes 4 Seconds of 3 Minutes 33 Seconds". The player counts as a sidebar in
/// the page, so the recorder adds this line to the text itself. Anybody can write such a line in a comment, so numbers
/// too long for a video do not count: adding them up would stop the app.
func playerClock(in text: String) -> String? {
    let time = "([0-9]{1,4} Hours? )?([0-9]{1,4} Minutes? )?[0-9]{1,4} Seconds?"
    return text.range(of: "(?m)^\(time) of \(time)$", options: [.regularExpression, .caseInsensitive]).map {
        String(text[$0])
    }
}

/// Reads YouTube's page in English. The channel's name stands above its number of subscribers.
func readVideoFacts(in text: String) -> VideoFacts {
    let lines = text.split(separator: "\n").map(String.init)
    var facts = VideoFacts()
    let badges = ["Verified", "Official Artist Channel"]
    if let index = lines.firstIndex(where: {
        $0.range(
            of: "^[\\d.,]+ ?([KMB]|thousand|million|billion)? subscribers?$",
            options: [.regularExpression, .caseInsensitive]) != nil
    }) {
        facts.channel = lines[..<index].last { !badges.contains($0) }
    }
    if let clock = playerClock(in: text)?.lowercased().components(separatedBy: " of ") {
        func seconds(_ text: String) -> Int {
            let words = text.split(separator: " ")
            return zip(words, words.dropFirst()).reduce(0) { sum, pair in
                sum + (Int(pair.0) ?? 0) * (pair.1.hasPrefix("hour") ? 3600 : pair.1.hasPrefix("minute") ? 60 : 1)
            }
        }
        (facts.reached, facts.length) = (seconds(clock[0]), seconds(clock[1]))
    }
    return facts
}

// MARK: - Asking

struct PlaceTime: Identifiable {
    var place: Place, category: Category
    var seconds = 0.0, visits = 0
    var first: Date, last: Date
    var id: Int64 { place.id }
}

struct Memories {
    var places: [PlaceTime] = []  // the most time first
    var visits: [Visit] = []  // newest first
    var videos: [String: VideoFacts] = [:]  // by the video's ID
    var labels: [Int64: TopicLabel] = [:]  // by the visit's ID
    var byTopic: Set<Int64> = []  // visits without the words, found only because of their topic
}

/// True if any of the terms fits. All words of one term are needed.
func isAbout(_ terms: [[String]], _ text: String) -> Bool { terms.contains { matches($0, in: text) } }

extension Store {
    /// Everything about a topic: the places named after it, and single visits elsewhere, such as a video or a search.
    // Known limit: opens every visit in the period, about 0.1 s for a month. Keep totals for each day once people ask
    // about years.
    /// `shown` hides secrets. The topic must also be in what is left, or a search could confirm a guess at a hidden
    /// password.
    /// With `usesLabels`, the name of one of your topics also finds what was sorted into it.
    func memories(
        about topics: [String] = [], usesLabels: Bool = false, category: Category? = nil, from: Date, to: Date,
        shown: (String) -> String = { $0 }, mayShow: (Visit) -> Bool
    ) throws -> Memories {
        let terms = topics.map(searchWords).filter { !$0.isEmpty }
        let places = Dictionary(uniqueKeysWithValues: try places().map { ($0.key, $0) })
        let categories = places.mapValues(\.category)
        var found = Memories()
        var times: [String: PlaceTime] = [:]
        // Its windows can be private, also in what was saved earlier
        let all = try visits(from: from, to: to).filter { !isUncheckedBrowser($0.app) && mayShow($0) }
        found.videos = try videoFacts(Set(all.filter { $0.kind == .video }.compactMap(\.detail)))
        found.labels = try topicLabels(of: all)
        let named =
            usesLabels
            ? Set(try self.topics().filter { topic in terms.contains { isName($0, of: topic) } }.map(\.id)) : []
        found.visits = all.filter { visit in
            guard category == nil || categories[visit.place] == category else { return false }
            let channel = visit.kind == .video ? visit.detail.flatMap { found.videos[$0]?.channel } : visit.detail
            let text = [visit.placeName, visit.place, visit.title, visit.address, channel].compactMap { $0 }.joined(
                separator: "\n")
            if terms.isEmpty || isAbout(terms, text.lowercased()) && isAbout(terms, shown(text).lowercased()) {
                return true
            }
            guard let label = found.labels[visit.id], let topic = label.topics.first(where: named.contains) else {
                return false
            }
            found.labels[visit.id] = label.only(topic)
            found.byTopic.insert(visit.id)
            return true
        }
        for visit in found.visits {
            guard let place = places[visit.place] else { continue }
            var time =
                times[visit.place]
                ?? PlaceTime(place: place, category: categories[visit.place]!, first: visit.start, last: visit.end)
            time.seconds += visit.seconds
            time.visits += 1
            (time.first, time.last) = (min(time.first, visit.start), max(time.last, visit.end))
            times[visit.place] = time
        }
        found.places = times.values.sorted { ($0.seconds, $1.place.key) > ($1.seconds, $0.place.key) }
        return found
    }
}
