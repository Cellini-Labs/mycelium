// Rules.swift: the small decisions the recorder makes. Nothing here touches the screen or the disk,
// so every rule can be tested with made-up text.

import Foundation

/// True inside the downloaded disk image, which can't be written to, and where macOS puts a copy of an app that was
/// opened without being moved.
func mustMoveFirst(_ app: URL) -> Bool {
    app.path.contains("/AppTranslocation/")
        || (try? app.resourceValues(forKeys: [.volumeIsReadOnlyKey]))?.volumeIsReadOnly == true
}

// MARK: - What must never be recorded

/// Always skipped, and the user cannot remove them.
let alwaysBlocked = Set(
    [
        "local.startup1.recorder",  // this app: otherwise search results would be recorded again
        "com.apple.loginwindow",  // the lock screen
        "com.apple.ScreenSaver.Engine",
        "com.apple.SecurityAgent",  // macOS password prompts
        "com.apple.LocalAuthentication.UIAgent",
        "org.torproject.torbrowser",  // every Tor window is private
    ] + [Bundle.main.bundleIdentifier].compactMap { $0 })  // this app under another identifier

/// Blocked the first time the app runs. The user can change this list.
let blockedAtFirst = [
    "com.apple.Passwords", "com.apple.keychainaccess", "com.1password.1password",
    "com.agilebits.onepassword7", "com.bitwarden.desktop", "com.dashlane.dashlanephonefinal",
    "com.lastpass.LastPass", "org.keepassxc.keepassxc", "me.proton.pass.electron",
]

let browsers: Set<String> = [
    "com.google.Chrome", "com.google.Chrome.beta", "com.google.Chrome.canary", "org.chromium.Chromium",
    "com.apple.Safari", "com.apple.SafariTechnologyPreview", "com.brave.Browser", "com.microsoft.edgemac",
    "org.mozilla.firefox", "org.mozilla.firefoxdeveloperedition", "company.thebrowser.Browser",
    "company.thebrowser.dia", "com.vivaldi.Vivaldi", "com.operasoftware.Opera", "com.duckduckgo.macos.browser",
]

/// Browsers where a normal window can be told from a private one, whatever language they are in. A normal window's
/// title ends with the browser's name, and perhaps your profile: "News - Google Chrome - Sam". A private or guest
/// window adds something in brackets: "News - Google Chrome (Navigation privée)". Checked in real windows, and in the
/// browsers' own lists of translations.
private let checkedBrowsers = ["com.google.Chrome": "(Google )?Chrome", "com.brave.Browser": "Brave"].mapValues {
    name in
    try! NSRegularExpression(pattern: "[-–—:] ?[\"'„“”«]?\(name)[\"'“”»]*( [-–—] [^()]+)?$")
}

/// Browsers, and websites that Chrome or Brave installed as an app of their own, such as WhatsApp Web. Those apps have
/// no private windows: from a private window, a website can be neither installed nor opened as an app.
func showsWebsites(_ bundleID: String) -> Bool {
    browsers.contains(bundleID) || checkedBrowsers.keys.contains { bundleID.hasPrefix($0 + ".app.") }
}

/// True unless we are sure that it is a normal window. Missing a page is better than saving a private one. So every
/// other browser counts as private, also those that are not in the list above.
func isPrivateWindow(bundleID: String, title: String?, isBrowser: (String) -> Bool = opensWebLinks) -> Bool {
    guard let normal = checkedBrowsers[bundleID] else { return browsers.contains(bundleID) || isBrowser(bundleID) }
    guard let title = title.map(clean) else { return true }
    return normal.firstMatch(in: title, range: NSRange(title.startIndex..., in: title)) == nil
}

/// A browser whose windows all count as private.
func isUncheckedBrowser(_ bundleID: String) -> Bool {
    checkedBrowsers[bundleID] == nil && isPrivateWindow(bundleID: bundleID, title: nil)
}

/// Saved moments that no tab and no AI answer may show: from apps that you blocked later, and from windows that may be
/// private by the rule above. They stay saved until you delete them.
func isHidden(_ capture: Capture, blocked: Set<String>) -> Bool {
    alwaysBlocked.contains(capture.bundleID) || blocked.contains(capture.bundleID)
        || isPrivateWindow(bundleID: capture.bundleID, title: capture.title)
}

// MARK: - Chats

/// In these every new message is saved: they are looked at every few seconds, and each time they are saved whole.
private let watchedApps: Set<String> = [
    "net.whatsapp.WhatsApp", "com.apple.MobileSMS", "com.apple.FaceTime", "ru.keepcoder.Telegram",
    "com.tdesktop.Telegram",
    "org.telegram.desktop", "com.hnc.Discord", "com.tinyspeck.slackmacgap", "jp.naver.line.mac", "com.facebook.archon",
    "org.whispersystems.signal-desktop", "com.microsoft.teams2", "com.tencent.xinWeChat", "com.viber.osx",
]
private let watchedSites: Set<String> = [
    "web.whatsapp.com", "messenger.com", "web.telegram.org", "discord.com", "app.slack.com", "messages.google.com",
    "teams.microsoft.com", "teams.live.com", "chat.google.com",
]

/// Apps where a window's name or text is mostly about other people. The ones added here are saved like any other app,
/// because the captions of a call change all the time, and each change would be saved as a new message.
let chatApps = watchedApps.union([
    "com.vng.zalo", "com.kakao.KakaoTalkMac", "im.riot.app", "com.tencent.qq", "com.hnc.DiscordPTB",
    "com.hnc.DiscordCanary",
    "com.automattic.beeper.desktop", "chat.rocket", "us.zoom.xos",
])
let chatSites = watchedSites.union([
    "chat.zalo.me", "zalo.me", "app.element.io", "develop.element.io", "staging.element.io", "call.element.io",
    "riot.im", "chat.reddit.com", "meet.google.com",
    // Other and older addresses of the sites above.
    "teams.cloud.microsoft", "teams.microsoft.us", "gov.teams.microsoft.us", "dod.teams.microsoft.us",
    "ptb.discord.com", "canary.discord.com", "discordapp.com", "ptb.discordapp.com", "canary.discordapp.com",
    "webk.telegram.org", "webz.telegram.org", "t.me", "telegram.me", "wa.me", "api.whatsapp.com", "m.me", "chat.x.com",
    "messages.android.com", "hangouts.google.com", "duo.google.com",
])

/// Sites that hold chats as well as other things.
private let chatPages = [
    "instagram.com": "/direct", "facebook.com": "/messages", "x.com": "/messages", "linkedin.com": "/messaging",
]

private func isWatchedPage(_ url: String?) -> Bool {
    guard let site = siteName(url), let path = url.flatMap({ URL(string: $0)?.path }) else { return false }
    return watchedSites.contains(site) || chatPages[site].map { path.hasPrefix($0) } ?? false
        || site == "x.com" && path.hasPrefix("/i/chat")
}

/// Where chats are on sites that hold other things too, also at addresses such as "m.facebook.com".
private let chatParts = [
    "instagram.com": ["/direct"],
    "facebook.com": ["/messages", "/messenger", "/t", "/latest/inbox", "/marketplace/inbox"],
    "x.com": ["/messages", "/i/chat", "/chat"], "twitter.com": ["/messages", "/i/chat", "/chat"],
    "linkedin.com": ["/messaging", "/mwlite/messaging", "/sales/inbox", "/talent/inbox"],
    "reddit.com": ["/chat", "/message", "/messages", "/room"],
    "slack.com": ["/archives", "/messages", "/client", "/files", "/team"],
    "mail.google.com": ["/chat"],
]

/// The start of the path of such a page. Its title can be a person's name.
func chatPart(_ url: String?) -> String? {
    guard let site = siteName(url), !chatSites.contains(site), let parts = url.flatMap({ URL(string: $0) }) else {
        return nil
    }
    let path = parts.path.lowercased()
    if site == "mail.google.com", parts.fragment?.hasPrefix("chat") == true { return path }  // Google Chat inside Gmail
    return chatParts.first { site == $0.key || site.hasSuffix("." + $0.key) }?.value.first {
        path == $0 || path.hasPrefix($0 + "/")
    }
}

/// The same sites, where only the site is known and not the page.
func holdsChats(_ site: String) -> Bool { chatParts.keys.contains { site == $0 || site.hasSuffix("." + $0) } }

/// Every page of Zoom: those of an account and of an invitation name the meeting too.
func isZoom(_ site: String) -> Bool {
    ["zoom.us", "zoom.com", "zoomgov.com"].contains { site == $0 || site.hasSuffix("." + $0) }
}

func isWatchedChat(_ bundleID: String, _ url: String?) -> Bool { watchedApps.contains(bundleID) || isWatchedPage(url) }

func isChatPage(_ url: String?) -> Bool {
    guard let site = siteName(url) else { return false }
    return isWatchedPage(url) || chatSites.contains(site) || isZoom(site) || chatPart(url) != nil
}

/// Is this still what was being read? A map, a video or an endless feed changes its address all the time, so another
/// page of the same site is fine. With a chat it is not: another address can be another person.
func isSamePage(_ before: String?, _ after: String?) -> Bool {
    before == after
        || siteName(before) != nil && siteName(before) == siteName(after) && !isChatPage(before) && !isChatPage(after)
}

private func isPhoneNumber(_ name: String) -> Bool {
    name.range(of: "^\\+[\\d ,()‐-]+$", options: .regularExpression) != nil
        && (7...15).contains(name.filter(\.isNumber).count)
}

/// Beside messages, WhatsApp spells a number out for screen readers: "+ 6 6,8 1,2 3 4,5 6 7 8". Above the chat it is
/// "+66 81 234 5678". This gives the second one for both. Other names stay as they are.
func tidyName(_ name: String) -> String {
    guard isPhoneNumber(name), name.range(of: "\\d\\d", options: .regularExpression) == nil else { return name }
    return name.replacingOccurrences(of: " ", with: "").replacingOccurrences(of: ",", with: " ")
}

/// Tells contacts apart. A phone number is the same one however it is written.
func contactKey(_ name: String) -> String { isPhoneNumber(name) ? "+" + name.filter(\.isNumber) : name }

/// The chat that is open in WhatsApp, and the messages you sent that are in view.
struct OpenChat: Equatable {
    var name: String
    var sent: [String: Int] = [:]  // each message with its time, and how often it is in view. Kept in memory only.
}

/// WhatsApp labels its parts, such as "Messages in chat Sam" (or "with Sam") and "Your message, Hello, 14:05, Sent to
/// Sam, Read".
/// Returns nil if the labels are missing, for example in another language.
func openChat(in text: String) -> OpenChat? {
    let label = "Messages in chat "
    let lines = text.split(separator: "\n")
    guard let top = lines.firstIndex(where: { $0.hasPrefix(label) }) else { return nil }
    var name = lines[top].dropFirst(label.count).trimmingCharacters(in: .whitespaces)
    if name.hasPrefix("with ") { name = String(name.dropFirst(5)) }
    guard !name.isEmpty else { return nil }
    var chat = OpenChat(name: tidyName(name))
    // The list of chats comes before the label, and has the same kind of lines for other chats.
    for line in lines[(top + 1)...] where !line.contains(", Received ") {
        if let end = line.range(of: ", Sent to ", options: .backwards) {
            chat.sent[String(line[..<end.lowerBound]), default: 0] += 1
        }
    }
    return chat
}

/// Was this message sent in the last two minutes? Otherwise scrolling up to an old one would count as sending it.
func isFresh(_ message: String, now: Date) -> Bool {
    (0...2).contains { minutes in
        let time = Calendar.current.dateComponents([.hour, .minute], from: now - Double(minutes) * 60)
        return [time.hour!, (time.hour! + 11) % 12 + 1].contains { hour in
            message.range(
                of: String(format: "(^|, )0?%d[:.]%02d([ \u{202F}]?[AaPp]\\.?[Mm]\\.?)?$", hour, time.minute!),
                options: .regularExpression) != nil
        }
    }
}

/// Going back from the newest, when is everything in a period found? Not at the first older row: that one can have been
/// saved while the clock of the Mac was wrong.
struct OlderRows {
    private var count = 0
    mutating func isOver(_ isOlder: Bool) -> Bool {
        count = isOlder ? count + 1 : 0
        return count > 20
    }
}

// MARK: - Names of what you were doing

/// "(3) How bridges work - YouTube - Google Chrome - Sam" becomes "How bridges work". Nil if there is no name.
func activityName(title: String?, url: String? = nil) -> String? {
    var name = clean(title ?? "").replacingOccurrences(of: "\n", with: " ")
    func cut(_ pattern: String) { name = name.replacingOccurrences(of: pattern, with: "", options: .regularExpression) }
    // Chrome adds what a tab is doing.
    cut(
        "( - (Audio playing|Audio muted|Camera recording|Microphone recording|Camera and microphone recording))? [-—–] (Google Chrome|Chromium|Brave|Microsoft.? Edge|Mozilla Firefox|Firefox|Vivaldi|Opera)( .*)?$"
    )
    cut("^\\(\\d+\\+?\\) ")
    if let site = siteName(url), site == "youtube.com" || site == "m.youtube.com" {
        let path = URL(string: url!)?.path ?? ""
        guard ["/watch", "/shorts/", "/live/"].contains(where: path.hasPrefix) else { return "Browsing YouTube" }
        cut(" - YouTube$")
        if name == "YouTube" { return nil }  // the video's title has not loaded yet
    } else if chatPart(url) != nil {
        return "Messages"
    }
    // WhatsApp Web as an app of its own has no title.
    return !name.isEmpty ? String(name.prefix(200)) : isWatchedPage(url) ? "Messages" : nil
}

// MARK: - When to capture

/// Works out when the next capture is allowed. An app switch waits less than a click. So does a chat: somebody who
/// scrolls back would pass whole screens of messages in ten seconds.
func nextCapture(after event: Date, last: Date, isAppSwitch: Bool, isChat: Bool = false) -> Date {
    let settled = event.addingTimeInterval(1)  // give the window a moment to finish drawing
    return max(settled, last.addingTimeInterval(isAppSwitch ? 2 : isChat ? 3 : 10))
}

/// The shortest time between two quick looks, see Recorder.touched. Reading a window keeps its app busy, so an app that
/// answers slowly is read less often, and never more than about a tenth of the time.
func quickGap(lastTook seconds: Double) -> Double { min(max(0.7, 10 * seconds), 10) }

/// Do two texts have at least half of the lines of the shorter one in common? Then they are most likely the same page.
func sharesLines(_ a: String, _ b: String) -> Bool {
    let counts = (a.split(separator: "\n").count, b.split(separator: "\n").count)
    return (counts.1 - newLines(in: b, since: a).split(separator: "\n").count) * 2 >= min(counts.0, counts.1)
}

/// The lines in which something was hidden, and what is shown instead. A password can only be told by the label near
/// it, so a look where the label is out of view needs to know them.
func hiddenLines(_ raw: String, _ shown: String) -> [String: String] {
    let (from, to) = (raw.components(separatedBy: "\n"), shown.components(separatedBy: "\n"))
    guard from.count == to.count else {
        return Dictionary(
            newLines(in: raw, since: shown).split(separator: "\n").map { (String($0), hiddenMark) },
            uniquingKeysWith: { $1 })
    }
    return Dictionary(zip(from, to).filter { $0 != $1 }, uniquingKeysWith: { $1 })
}

func hiding(_ lines: [String: String], in text: String) -> String {
    lines.isEmpty ? text : text.components(separatedBy: "\n").map { lines[$0] ?? $0 }.joined(separator: "\n")
}

/// What a moment holds after another look at the same page: also the lines that came into view since the look before.
/// `shown` is the text of a look with its secrets hidden, and only that is ever added, because a password alone on a
/// line looks like any other word.
/// If one line only became longer or shorter, somebody was writing it, and the new one takes its place. So half a card
/// number does not stay either. Only with one line: in a list that is scrolled, "Item 1" and "Item 12" are two.
func mergeLooks(_ moment: String, from old: (raw: String, shown: String), to new: (raw: String, shown: String))
    -> String
{
    var lines = moment.split(separator: "\n").map(String.init)
    let gone = newLines(in: old.raw, since: new.raw)
    let came = newLines(in: new.raw, since: old.raw)
    if !came.isEmpty, !came.contains("\n"), let index = lines.lastIndex(of: gone) {
        let (short, long) = gone.count < came.count ? (gone, came) : (came, gone)
        let start = short.commonPrefix(with: long).count
        let end = zip(short.dropFirst(start).reversed(), long.dropFirst(start).reversed()).prefix { $0 == $1 }.count
        if start + end == short.count { lines.remove(at: index) }
    }
    let kept = lines.joined(separator: "\n")
    return [kept, newLines(in: newLines(in: new.shown, since: old.shown), since: kept)].filter { !$0.isEmpty }.joined(
        separator: "\n")
}

// MARK: - Text

/// Makes two copies of the same text comparable: same spacing, same way of storing Thai vowels,
/// and no invisible direction marks. Lines are kept.
func clean(_ text: String) -> String {
    let invisible: Set<Unicode.Scalar> = [
        "\u{200B}", "\u{200E}", "\u{200F}", "\u{FEFF}", "\u{202A}", "\u{202C}",
        "\u{2068}", "\u{2069}",
    ]
    var scalars = String.UnicodeScalarView()
    scalars.append(contentsOf: text.unicodeScalars.filter { !invisible.contains($0) })
    return String(scalars).precomposedStringWithCompatibilityMapping
        .split(whereSeparator: \.isNewline)
        .map { $0.split(whereSeparator: \.isWhitespace).joined(separator: " ") }
        .filter { !$0.isEmpty }
        .joined(separator: "\n")
}

/// Groups of three letters, ignoring spaces. This works for Thai, which has no spaces between words.
private func triples(_ text: String) -> Set<String> {
    let letters = clean(text).lowercased().unicodeScalars.filter { !$0.properties.isWhitespace }.map(String.init)
    guard letters.count >= 3 else { return letters.isEmpty ? [] : [letters.joined()] }
    return Set((0...(letters.count - 3)).map { letters[$0..<($0 + 3)].joined() })
}

/// How much of the text seen in the picture did the app also give us? 1 means all of it.
func coverage(ofImageText imageText: String, byAppText appText: String) -> Double {
    let seen = triples(imageText)
    guard !seen.isEmpty else { return 1 }
    return Double(seen.intersection(triples(appText)).count) / Double(seen.count)
}

/// Below this, the app is hiding text from us. The number is a guess, to be tuned with real apps.
let enoughCoverage = 0.6

/// Adds the lines that only the picture had. `known` is everything the app gave, including the menus and other tabs
/// that are left out of `appText`, so that the picture does not bring those back.
func combine(appText: String, known: String, imageLines: [String]) -> String {
    let missing = imageLines.filter { coverage(ofImageText: $0, byAppText: known) < enoughCoverage }
    return clean(([appText] + missing).joined(separator: "\n"))
}

/// The lines that were not there before. A line that is now there twice counts as new once.
func newLines(in text: String, since old: String) -> String {
    var before = Dictionary(old.split(separator: "\n").map { ($0, 1) }, uniquingKeysWith: +)
    return text.split(separator: "\n").filter { line in
        guard let count = before[line], count > 0 else { return true }
        before[line] = count - 1
        return false
    }.joined(separator: "\n")
}

/// Where a piece of a window's text comes from.
enum Part: Int {
    case never  // a browser's own tabs, bookmarks and buttons: never saved
    case clutter  // menus, toolbars and sidebars: saved only if there is almost nothing else
    case main
}

/// `parent` is the part that holds this item, and nil for the window itself.
func part(role: String?, subrole: String?, label: String?, parent: Part?, inBrowser: Bool) -> Part {
    let parent = parent ?? (inBrowser ? .never : .main)
    if parent == .never { return role == "AXWebArea" ? .main : .never }
    let clutter: Set<String> = [
        "AXMenuBar", "AXMenu", "AXToolbar", "AXTabButton", "AXLandmarkNavigation", "AXLandmarkBanner",
        "AXLandmarkContentInfo", "AXLandmarkComplementary",
    ]
    if clutter.contains(role ?? "") || clutter.contains(subrole ?? "") || label?.lowercased() == "sidebar" {
        return .clutter
    }
    return parent
}

/// Where the open chat starts in WhatsApp Web: "Contact info Sam Lee", and then "Sam Lee". In a group it is "Group
/// info".
func webChatTop(_ lines: [String]) -> Int? {
    lines.indices.dropLast().first { index in
        lines[index].range(of: "^\\p{L}+ info ", options: .regularExpression).map {
            lines[index][$0.upperBound...].hasPrefix(lines[index + 1])
        } ?? false
    }
}

/// The main content. If that is almost nothing, or the open chat's label is not in it, menus and sidebars are kept too.
/// `side` is what the main content leaves out, such as the list of chats and the short notes above it on Instagram.
func windowText(_ pieces: [(text: String, part: Part)]) -> (main: String, side: String) {
    let main = clean(pieces.filter { $0.part == .main }.map(\.text).joined(separator: "\n"))
    let more = clean(pieces.filter { $0.part != .never }.map(\.text).joined(separator: "\n"))
    // In WhatsApp Web the name is in a toolbar. What is above it, such as the list of chats, is still left out.
    let lines = more.split(separator: "\n").map(String.init)
    if let top = webChatTop(lines) {
        return (lines[top...].joined(separator: "\n"), lines[..<top].joined(separator: "\n"))
    }
    if main.count < 20 || hasConversationLabel(more) && !hasConversationLabel(main) { return (more, "") }
    return (main, clean(pieces.filter { $0.part == .clutter }.map(\.text).joined(separator: "\n")))
}

// MARK: - Search

/// True if every word of the search is somewhere in the text. Both must already be lowercase and clean.
func matches(_ words: [String], in text: String) -> Bool {
    words.allSatisfy { find($0, in: text) != nil }
}

/// Everything in a capture that a search looks at.
func searchable(_ capture: Capture) -> String {
    [
        capture.app, capture.title, capture.url ?? "", capture.text, capture.pictureBeside ?? "",
        capture.pictureWords ?? "",
    ].joined(separator: "\n").lowercased()
}

func searchWords(_ search: String) -> [String] {
    clean(search).lowercased().split(whereSeparator: \.isWhitespace).map(String.init)
}

/// Finds a word. One or two English letters must stand alone, or "AI" would also find "mail".
func find(_ word: String, in text: String) -> Range<String.Index>? {
    // Most lines don't have the bytes at all, and to see that is much faster.
    if text.utf8.withContiguousStorageIfAvailable({ all in
        word.utf8.withContiguousStorageIfAvailable {
            memmem(all.baseAddress, all.count, $0.baseAddress, $0.count) == nil
        }
    }) == .some(true) {
        return nil
    }
    let mustStandAlone = word.utf8.count <= 2 && word.utf8.allSatisfy(isEnglishLetterOrDigit)
    var from = text.startIndex
    while let range = text.range(of: word, options: .literal, range: from..<text.endIndex) {
        guard mustStandAlone else { return range }
        let before = text.utf8[..<range.lowerBound].last
        let after = text.utf8[range.upperBound...].first
        if !(before.map(isEnglishLetterOrDigit) ?? false), !(after.map(isEnglishLetterOrDigit) ?? false) {
            return range
        }
        from = range.upperBound
    }
    return nil
}

private func isEnglishLetterOrDigit(_ byte: UInt8) -> Bool {
    (48...57).contains(byte) || (65...90).contains(byte) || (97...122).contains(byte)
}

// MARK: - Pictures

/// Compares two tiny grey copies of a window. A blinking cursor is not a change; a new picture is.
func looksTheSame(_ a: [UInt8], _ b: [UInt8]) -> Bool {
    guard a.count == b.count else { return false }
    let changed = zip(a, b).filter { abs(Int($0) - Int($1)) > 12 }.count
    return changed * 200 <= a.count  // at most 0.5% of the dots changed
}
