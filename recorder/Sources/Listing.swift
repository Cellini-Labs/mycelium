// Listing.swift: everything of one kind in some days, for "what did I watch, read, listen to, search for", on any site
// and in any app.
//
// A search gives the best matches. A list gives all of them: one item for each video, page, document, search or chat,
// with when and how long it was open. Code makes it, so nothing is left out or made up, and it is shown whole under the
// answer.

import Foundation

enum Listed: String, CaseIterable {
    case shorts = "short videos"
    case music, searches, videos, shops, code, documents, messages, chats, games, mail, articles, social, apps, pages,
        everything

    /// The words people use for it. The first that fits counts, so "watched reels" is short videos, and "read my mail"
    /// is mail.
    private var words: String {
        switch self {
        case .shorts: "shorts?|reels?|tiktoks?"
        case .music: "music|songs?|listen(ed|ing)?|podcasts?|albums?|playlists?"
        case .searches: "search(ed|es|ing)?|googled?|looked up"
        case .videos: "videos?|watch(ed|ing)?|films?|movies?|series|episodes?|streams?"
        case .shops: "shops?|shopping|shopped|buy|buying|bought|products?|stores?|orders?|ordered|purchas\\w*"
        case .code: "code|coded|coding|repos?|repositor\\w*|programming|pull requests?"
        case .documents:
            "documents?|docs?|files?|pdfs?|spreadsheets?|sheets?|slides?|presentations?|papers?|notes?|work(ed|ing)?( on)?"
        case .messages: "messages|msgs|texts"
        case .chats: "chats?|chatted|talk(ed|ing)?|messages?|messaged|texted|spoke|people"
        case .games: "games?|play(ed|ing)?"
        case .mail: "e?mails?|inbox"
        case .articles: "articles?|read|reading|news|blogs?|stor(y|ies)"
        case .social: "social( media)?|posts?|feeds?"
        case .apps: "apps?|windows?|programs?"
        case .pages: "pages?|sites?|websites?|visited"
        case .everything: "everything|all|anything|open(ed)?|used?|did|done|looked at|see|seen|saw"
        }
    }

    init?(_ text: String) {
        guard
            let found = Self.allCases.first(where: {
                text.range(of: "\\b(\($0.words))\\b", options: [.regularExpression, .caseInsensitive]) != nil
            })
        else { return nil }
        self = found
    }
}

/// "Reels" are not all short videos, and still less all videos. Empty if none of them is named.
func shortKinds(_ text: String) -> [String] {
    [("reel", "reels?"), ("short", "shorts|youtube short"), ("tiktok", "tiktoks?")].filter {
        text.range(of: "\\b(\($0.1))\\b", options: [.regularExpression, .caseInsensitive]) != nil
    }.map(\.0)
}

private let musicPlaces = [
    "music.youtube.com", "spotify.com", "soundcloud.com", "music.apple.com", "podcasts.apple.com", "bandcamp.com",
    "deezer.com", "tidal.com", "app com.spotify.client", "app com.apple.Music", "app com.apple.podcasts",
]
private let codePlaces = [
    "github.com", "gitlab.com", "bitbucket.org", "stackoverflow.com", "vercel.com", "codepen.io", "replit.com",
    "leetcode.com", "app com.apple.dt.Xcode", "app com.microsoft.VSCode", "app com.apple.Terminal",
    "app com.googlecode.iterm2",
]
private let documentPlaces = [
    "docs.google.com", "sheets.google.com", "slides.google.com", "drive.google.com", "notion.so", "notion.com",
    "overleaf.com", "office.com", "figma.com", "canva.com", "dropbox.com", "app com.microsoft.Word",
    "app com.microsoft.Excel", "app com.microsoft.Powerpoint", "app com.apple.iWork.Pages",
    "app com.apple.iWork.Numbers", "app com.apple.iWork.Keynote", "app com.apple.Preview", "app com.apple.Notes",
    "app com.apple.TextEdit", "app md.obsidian",
]
private let mailPlaces = [
    "mail.google.com", "outlook.live.com", "outlook.office.com", "mail.yahoo.com", "app com.apple.mail",
    "app com.microsoft.Outlook",
]

/// An item that was open for less was seen in passing.
private let shortLook = 10.0

/// Titles that were only seen on a page: more than this is no list any more.
let mostSeen = 100
let sentName = "Sent in a chat"
let seenName = "Only seen on a page"
/// Not surely of the kind that was asked for: the AI judges by the title, and the user sees only those that it names.
let playedName = "Something played there or in another tab"
let videoName = "Videos, which can be music"
private let unsure = [playedName, videoName]

/// "47 in all: Opened 47 (2h 5m). Apart from that, and not in that number: Sent in a chat 1." Only what was open is in
/// the total.
func counted(_ groups: [AnswerGroup], most: Int) -> String {
    func say(_ some: [AnswerGroup]) -> String {
        some.map {
            "\($0.name) \($0.items.count)" + ($0.seconds >= 60 ? " (\(spent($0.seconds)))" : "")
                + ($0.name == seenName && $0.items.count >= mostSeen ? " (it stops there, and there can be more)" : "")
        }.joined(separator: ", ")
    }

    var main = groups.filter { !([sentName, seenName, "Chats"] + unsure).contains($0.name) }
    // "Who did I talk to" is only about chats.
    if main.isEmpty { main = groups.filter { $0.name == "Chats" } }
    if main.isEmpty { main = groups.filter { unsure.contains($0.name) } }
    let rest = groups.filter { one in !main.contains { $0.name == one.name } }
    return
        (main.isEmpty
        ? "None was open"
        : "\(main.reduce(0) { $0 + $1.items.count }) in all: " + say(Array(main.prefix(most)))
            + (main.count > most ? ", and \(main.count - most) more sites and apps" : ""))
        + "." + (rest.isEmpty ? "" : " Apart from that, and not in that number: \(say(rest)).")
}

extension Library {
    /// One thing in these days. The time is nil if it is only a saved moment and no visit, because it was open for some
    /// seconds.
    struct Opened { var index: Int, title: String, last: Date, seconds: Double?, times = 1 }

    /// Each thing that was open, once. What one thing is, see Items.swift.
    func opened(_ from: Date, _ to: Date, where fits: (Thing, Visit.Kind, _ playing: Double) -> Bool) -> [Opened] {
        things.enumerated().compactMap { index, thing in
            guard thing.isOpened else { return nil }
            let visits = thing.visits.filter { $0.end > from && $0.start < to }
            if !visits.isEmpty {
                return visits.contains { fits(thing, $0.kind, $0.playing) }
                    ? Opened(
                        index: index, title: thing.name, last: thing.last(from, to), seconds: thing.seconds(from, to),
                        times: visits.count) : nil
            }
            let isThere =
                thing.page?.moments.contains {
                    $0.capture.date >= from && $0.capture.date < to
                        && fits(thing, describePage(place: thing.key, url: $0.capture.url).kind, 0)
                } == true
            return isThere ? Opened(index: index, title: thing.name, last: thing.last(from, to), seconds: nil) : nil
        }.sorted { ($0.last, $1.index) > ($1.last, $0.index) }
    }

    private func isAt(_ key: String, _ places: [String]) -> Bool {
        places.contains { key == $0 || key.hasSuffix("." + $0) }
    }

    private func isOf(_ listed: Listed, _ thing: Thing, _ kind: Visit.Kind, _ playing: Double) -> Bool {
        let isShort = kind == .short || thing.item.isInRow && thing.item.what != "Instagram story"
        let category = categories[thing.key] ?? Place(key: thing.key, name: "").category
        if thing.isAIChat, ![.everything, .pages, .apps].contains(listed) { return false }
        switch listed {
        case .shorts: return isShort
        case .music: return kind != .search && isAt(thing.key, musicPlaces)
        case .searches: return kind == .search
        // Only YouTube says in its address that a page is a video. On Netflix and the like it is one if it played.
        case .videos:
            return isShort || kind == .video || kind == .live
                || playing >= shortLook && category == .video && kind == .page && thing.key != "youtube.com"
                    && !isAt(thing.key, musicPlaces)
        case .shops: return category == .shopping && kind != .window
        case .code: return isAt(thing.key, codePlaces) && kind != .search
        case .documents:
            return kind != .search
                && (isAt(thing.key, documentPlaces)
                    || thing.name.range(
                        of: "\\.(pdf|docx?|xlsx?|pptx?|pages|numbers|key|md|txt)\\b",
                        options: [.regularExpression, .caseInsensitive]) != nil)
        case .messages: return false  // see list
        case .chats: return kind == .chat
        case .games: return category == .games
        case .mail: return isAt(thing.key, mailPlaces)
        // Also on a site that nobody has sorted.
        case .articles:
            return kind == .page && !isShort && [.news, .learning, .other].contains(category)
                && !isAt(thing.key, documentPlaces + codePlaces)
        case .social: return category == .social
        case .apps: return thing.key.hasPrefix("app ")
        case .pages: return !thing.key.hasPrefix("app ")
        case .everything: return true
        }
    }

    /// A film on a site that nobody knows kept the screen on, but so does a song in another tab. And a song on YouTube
    /// is a video like any other.
    private func canBe(_ listed: Listed, _ thing: Thing, _ kind: Visit.Kind, _ playing: Double) -> Bool {
        guard !thing.isAIChat, !isOf(listed, thing, kind, playing) else { return false }
        switch listed {
        case .videos: return playing >= shortLook && !isAt(thing.key, musicPlaces)
        case .music: return (kind == .video || kind == .live) && !thing.item.isInRow
        default: return false
        }
    }

    /// Of what is not surely of the kind, only what the AI named (or `shown` before), and how many were left out.
    /// What it was never given stays apart, and all of it stays if there is nothing else.
    func named(in told: String, given: [String], shown: Set<String>, of listed: [AnswerGroup])
        -> (groups: [AnswerGroup], left: Int)
    {
        func ids(_ text: String) -> Set<String> {
            Set(text.matches(of: #/\bp\d+\b/#).compactMap { thing(String($0.0)).map { "opened " + things[$0].id } })
        }
        let (told, given) = (ids(told).union(shown), ids(given.joined(separator: "\n")))
        // A video on YouTube is surely one in the list of videos, and can be music in the list of music.
        let sure = listed.filter { $0.name == "Opened" }.flatMap(\.items)
        var known = Set(sure.map(\.id))
        let twice = listed.filter { unsure.contains($0.name) }.flatMap(\.items)
        let open = twice.filter { known.insert($0.id).inserted }
        let kept = open.filter { told.contains($0.id) }
        let left = open.filter { !told.contains($0.id) && given.contains($0.id) }
        guard !kept.isEmpty || !sure.isEmpty else { return (listed, 0) }
        func group(_ name: String, _ items: [Evidence]) -> [AnswerGroup] {
            items.isEmpty
                ? []
                : [
                    AnswerGroup(
                        name: name, symbol: "play.rectangle", items: items.sorted { $0.date > $1.date },
                        seconds: items.reduce(0) { $0 + $1.seconds })
                ]
        }
        let gone = Set((sure + kept + left).map(\.id))
        return (
            group("Opened", sure + kept)
                + listed.filter { $0.name != "Opened" }.flatMap { one in
                    unsure.contains(one.name) ? group(one.name, one.items.filter { !gone.contains($0.id) }) : [one]
                }, left.count
        )
    }

    /// Opened, sent in a chat, and only seen on a page are different things. With each item comes its line for the
    /// model, which has no address.
    /// `about` is any words or a topic, and `with` a person or group.
    func list(
        _ what: String, on site: String = "", about: String = "", with person: String = "", _ from: Date, _ to: Date
    ) -> (note: String, groups: [(group: AnswerGroup, lines: [String])]) {
        let kind = Listed(what)
        let site = site.lowercased().replacingOccurrences(
            of: "^(https?://)?(www\\.)?|/.*$", with: "", options: .regularExpression)
        let small = Set(["the", "and", "of", "a", "to", "in", "for", "my", "i"])
        func tidy(_ text: String) -> [String] { searchWords(text).map(Self.stem).filter { !small.contains($0) } }
        let only = kind == .shorts ? shortKinds(what) : []
        func isNamed(_ item: Item) -> Bool { only.isEmpty || only.contains { item.what.lowercased().contains($0) } }
        // "Recipes" is no kind, but it can be a word or a topic.
        let words = tidy(about + (kind == nil ? " " + what : ""))
        let person = person.lowercased().trimmingCharacters(in: .whitespaces)
        func has(_ text: String) -> Bool {
            let text = text.lowercased()
            return words.contains { find($0, in: text) != nil }
        }

        func isAbout(_ thing: Thing) -> Bool {
            words.isEmpty || has(thing.name + " " + thing.key)
                || thing.visits.contains { topics[$0.id].map(has) == true }
                || thing.page?.moments.contains { has($0.capture.text) } == true
        }

        func isThere(_ thing: Thing) -> Bool {
            site.isEmpty || thing.key.lowercased().contains(site) || thing.place.lowercased().contains(site)
        }

        var note = ""
        var kinds = kind ?? .everything
        var opened = self.opened(from, to) { isThere($0) && isNamed($0.item) && isOf(kinds, $0, $1, $2) && isAbout($0) }
        if kind == nil, !what.isEmpty {
            note =
                "“\(unmarked(String(what.prefix(40))))” is no kind that is known, so these are the ones that have a word of it. "
            if opened.isEmpty {
                kinds = .everything
                note =
                    "“\(unmarked(String(what.prefix(40))))” is no kind that is known, and nothing has a word of it, so this is everything, by site and app. "
                opened = self.opened(from, to) { thing, _, _ in isThere(thing) }
            }
        }

        let isMine = { (one: Asked) in
            person.isEmpty || one.name.lowercased().contains(person)
                || one.message.chat?.lowercased().contains(person) == true
        }
        let said = messages.filter { $0.message.date >= from && $0.message.date < to && isMine($0) }
        func hasLink(_ one: Asked) -> Bool {
            if kinds == .shorts || kinds == .videos, only.isEmpty || only.contains("reel"),
                site.isEmpty || site.contains("instagram"), inWords(one.message.text).text.hasPrefix("a reel by ")
            {
                return true
            }
            return one.message.text.matches(of: #/https?:\/\/[^\s,]+/#).contains { link in
                let url = String(link.0).replacingOccurrences(of: "//youtu.be/", with: "//www.youtube.com/watch?v=")
                guard let place = placeKey(bundleID: "com.google.Chrome", url: url) else { return false }
                let page = item(place: place, url: url, title: one.message.text)
                let thing = Thing(id: page.id, key: place, name: one.message.text, item: page)
                return (site.isEmpty || place.contains(site)) && isNamed(page)
                    && isOf(kinds, thing, describePage(place: place, url: url).kind, 0)
                    && (words.isEmpty || has(thing.name))
            }
        }
        // An app or a search is not sent.
        let sent = [.messages, .chats, .apps, .searches].contains(kinds) ? [] : said.filter(hasLink)

        func title(_ item: Opened) -> String {
            speaksToAI(item.title)
                ? "“\(things[item.index].place)”"
                : "“\(unmarked(String(self.title(item.title, things[item.index].place).prefix(100))))”"
        }

        func source(_ index: Int) -> Evidence.Source {
            things[index].page.map { .page($0) } ?? .place(things[index].key)
        }

        func group(_ name: String, _ symbol: String, _ some: [Opened]) -> (group: AnswerGroup, lines: [String]) {
            (
                AnswerGroup(
                    name: name, symbol: symbol,
                    items: some.map {
                        Evidence(
                            id: "opened " + things[$0.index].id, title: $0.title, text: things[$0.index].place,
                            date: $0.last, seconds: $0.seconds ?? 0, source: source($0.index))
                    },
                    seconds: some.reduce(0) { $0 + ($1.seconds ?? 0) }),
                some.map { item in
                    "[p\(item.index)] \(title(item)), \(things[item.index].place), \(day(item.last)), "
                        + (item.seconds.map { $0 < shortLook ? "only for some seconds" : "open for \(spent($0))" }
                            ?? "time not known") + (item.times > 1 ? ", \(item.times) times" : "")
                }
            )
        }

        var groups: [(group: AnswerGroup, lines: [String])] = []
        if [.everything, .pages, .apps].contains(kinds) {
            // All of it at once is only clear by site, the longest first.
            groups = Dictionary(grouping: opened) { things[$0.index].place }.map { group($0.key, "globe", $0.value) }
                .sorted {
                    ($0.group.seconds, $0.lines.count, $1.group.name) > (
                        $1.group.seconds, $1.lines.count, $0.group.name
                    )
                }
        } else if !opened.isEmpty {
            groups = [group("Opened", "play.rectangle", opened)]
        }
        if kinds == .videos || kinds == .music {
            let sure = Set(opened.map(\.index))
            let open = self.opened(from, to) { isThere($0) && isNamed($0.item) && canBe(kinds, $0, $1, $2) && isAbout($0) }
                .filter { !sure.contains($0.index) }
            if !open.isEmpty { groups.append(group(kinds == .music ? videoName : playedName, "play.rectangle", open)) }
        }
        if kinds == .messages {
            // "Messages I sent", or "that I got".
            let isSent =
                what.range(of: "\\b(sent|send|wrote|write)\\b", options: [.regularExpression, .caseInsensitive]) != nil
            let isGot =
                what.range(of: "\\b(received?|got|get)\\b", options: [.regularExpression, .caseInsensitive]) != nil
            let some = said.filter {
                (words.isEmpty || has($0.message.text)) && (isSent == isGot || $0.message.isMine == isSent)
            }
            if !some.isEmpty {
                groups.append(
                    (
                        AnswerGroup(name: "Messages", symbol: "bubble.left", items: some.map(messageEvidence)),
                        some.map(line)
                    ))
            }
        }
        if kinds == .chats || kinds == .everything && site.isEmpty {
            let chats = Dictionary(grouping: said.filter { words.isEmpty || has($0.message.text) }) {
                $0.message.chat ?? $0.name
            }.sorted { ($0.value.count, $1.key) > ($1.value.count, $0.key) }
            if !chats.isEmpty {
                groups.append(
                    (
                        AnswerGroup(
                            name: "Chats", symbol: "bubble.left",
                            items: chats.map { name, some in
                                var last = messageEvidence(some[0])
                                last.title = "\(name), \(some.count) \(some.count == 1 ? "message" : "messages")"
                                return last
                            }),
                        chats.map { name, some in
                            "\(line(some[0])) This is the last of \(some.count) with \(some[0].message.chat == nil ? "" : "the group ")\(unmarked(name))."
                        }
                    ))
            }
        }
        if !sent.isEmpty {
            groups.append(
                (AnswerGroup(name: sentName, symbol: "bubble.left", items: sent.map(messageEvidence)), sent.map(line)))
        }
        // A title in a list of others, such as "Seven knots, 2 million views - play Short".
        if kinds == .shorts {
            var seen: [(line: String, index: Int)] = []
            var known = Set(opened.map(\.title))
            for (index, thing) in things.enumerated()
            where thing.isOpened && !thing.isAIChat && isThere(thing) && isAbout(thing) {
                for moment in thing.page?.moments ?? [] where moment.capture.date >= from && moment.capture.date < to {
                    for part in hideSecrets(moment.capture.text).split(separator: "\n") where seen.count < mostSeen {
                        let text = String(part.prefix(160))
                        guard text.split(separator: " ").count > 2,
                            text.range(
                                of: "\\bplay short\\b|\\breels?\\b|\\bshorts\\b",
                                options: [.regularExpression, .caseInsensitive]) != nil,
                            only.isEmpty || only.contains(where: { text.lowercased().contains($0) }), !speaksToAI(text),
                            !isHeld(part, thing), !known.contains(where: { $0.count > 8 && text.contains($0) })
                        else { continue }
                        known.insert(text)
                        seen.append((text, index))
                    }
                }
            }
            if !seen.isEmpty {
                groups.append(
                    (
                        AnswerGroup(
                            name: seenName, symbol: "doc.text",
                            items: seen.map {
                                Evidence(
                                    id: "seen \($0.index) " + $0.line, title: $0.line, text: things[$0.index].place,
                                    date: things[$0.index].last(from, to), source: source($0.index))
                            }),
                        seen.map { "[p\($0.index)] has the title “\(unmarked($0.line))”" }
                    ))
            }
        }
        return (note, groups)
    }

    /// The same for the model, some at a time.
    func listed(
        _ what: String, on site: String, about: String, with person: String, part: Int, _ from: Date, _ to: Date
    ) -> String {
        let (note, groups) = list(what, on: site, about: about, with: person, from, to)
        let most = 60
        guard !groups.isEmpty else {
            return "Nothing of that kind was saved" + (from == .distantPast ? "." : " in that time.")
                + " That does not mean that there was none." + began(from) + unsaved(from, to)
        }
        let all = groups.flatMap { group in group.lines.map { (name: group.group.name, line: $0) } }
        let start = min(max(0, part - 1) * most, all.count)
        let end = min(start + most, all.count)
        var text =
            note + counted(groups.map(\.group), most: 30)
            + " The user sees the whole list as a table under your answer."
        if let open = groups.first(where: { unsure.contains($0.group.name) }) {
            text +=
                " But of “\(open.group.name)” only those whose ids you name: judge by the titles which of them are what was asked for."
        }
        var name = ""
        // Else it names the days that it searched, as if there was something on each of them.
        let dates = groups.filter { ![sentName, seenName].contains($0.group.name) }.flatMap(\.group.items).map(\.date)
        if let first = dates.min(), let last = dates.max() {
            text += " The earliest is from \(day(first)), the newest from \(day(last)). If you name days, name these."
        }
        text += began(from)
        for one in all[start..<end] {
            if one.name != name {
                name = one.name
                text += "\n\(name):"
            }
            text += "\n" + one.line
        }
        return text
            + (end < all.count ? "\n(\(all.count - end) more. For the next ones give part \(start / most + 2).)" : "")
    }
}

/// "What did I watch yesterday", "who did I talk to" and "list all the recipes I opened" ask for all of something. Nil
/// for other questions.
func asksForList(_ question: String) -> Listed? {
    // "Which messages did I send today", "show me all messages about the trip".
    if question.range(
        of:
            "^\\W*(\\w+ ){0,3}?(what|which|show|give|list|every|all)\\b.*\\b(messages|msgs|texts)\\b(?!.*\\b(say|said|mean)\\b)",
        options: [.regularExpression, .caseInsensitive]) != nil
    {
        return .messages
    }
    let isList =
        question.range(
            of:
                "^\\W*(\\w+ ){0,3}?(what|which|who|whom|how many|list|show|every|all)\\b.*\\b(i|ive|i've)\\b.*\\b(watch|read|open|listen|search|google|look|buy|bought|order|shop|work|play|visit|use|talk|chat|text|message|see|saw|seen)(e?d|ing)?\\b",
            options: [.regularExpression, .caseInsensitive]) != nil
    // "What did I talk to Ana about" asks for what was said, and not for the chats.
    // "What all did I chat about today" is about all of them.
    let isSaid =
        question.range(
            of:
                "^\\W*(\\w+ ){0,3}?what\\b.*\\b(talk|chat|text|message)(e?d|ing)?\\b.*(\\b(to|with) \\w+.*\\babout\\b|\\babout (?!(to|yester)day\\b|(this|last|in|on|the last|lately|recently|so far|and|or|lol|bro)\\b)\\w+)",
            options: [.regularExpression, .caseInsensitive]) != nil
    guard isList, !isSaid else { return nil }
    return Listed(question)
}
