// Discord.swift: reads the open chat of Discord, in English, from its app or its website.

import AppKit

/// Discord's program is not in its app folder, and macOS gives -1 for it. Its window knows the number.
func realPID(_ app: NSRunningApplication) -> pid_t {
    guard app.processIdentifier <= 0, let id = app.bundleIdentifier,
        let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
            as? [[String: Any]]
    else { return app.processIdentifier }
    return windows.lazy.compactMap { $0[kCGWindowOwnerPID as String] as? pid_t }.first {
        NSRunningApplication(processIdentifier: $0)?.bundleIdentifier == id
    } ?? app.processIdentifier
}

/// How the members of servers are called in answers, by the name that Discord shows. Anybody can use any name there.
/// One that fits a contact is "Somebody called Sam", with those words first, because much compares only the start of a
/// name.
func memberNames(in messages: [ChatMessage], contacts: [Person]) -> [String: String] {
    let members = Set(messages.compactMap(\.sender))
    guard !members.isEmpty else { return [:] }
    func parts(_ name: String) -> Set<Substring> {
        Set(
            clean(name).folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil).split {
                !$0.isLetter && !$0.isNumber
            })
    }
    let known = contacts.filter { !$0.isGroup }.flatMap { person in
        person.accounts.flatMap(\.shownNames) + person.otherNames
    }.map(parts).filter { !$0.isEmpty }
    return Dictionary(
        uniqueKeysWithValues: members.map { member in
            let name = calledName(member)
            let own = parts(name)
            // Without a letter or number nothing can be compared.
            return (
                member,
                own.isEmpty || known.contains { $0.isSubset(of: own) || own.isSubset(of: $0) }
                    ? "Somebody called " + name : name
            )
        })
}

/// "Sam , see you there , 14:05". The first message of a few by one person has the day as well: "4/10/2568 BE, 14:05".
private let titled = try! NSRegularExpression(
    pattern: "^(.+) , ([^,]*(?:, )?\\d{1,2}:\\d\\d(?: ?[AP]M)?)$", options: .caseInsensitive)

/// Each message starts with a line that says it all: "Sam replying to Mina , see you there , 4/10/2568 BE, 14:05".
/// Below it are the old message if it is a reply, the sender if somebody else wrote before, the long date, and the
/// words again. The address tells a server's channel from your own chats, and the line under "Channel header" says
/// "Direct Message" or "Group DM". Only that decides: a bot, a notice or another spelling can put a second name into a
/// chat of two.
// Known limit: a server's channel was only tested with a made-up page, not with Discord itself.
func discordConversation(in text: String, url: String?, title: String, seen: Date) -> Conversation? {
    let lines = text.split(separator: "\n").map(String.init)
    let place = url.flatMap { URL(string: $0)?.pathComponents } ?? []
    guard place.count >= 4, place[1] == "channels", let panel = lines.firstIndex(of: "User status and settings"),
        case let profile = panel + 1,
        let top = lines.indices.first(where: { $0 > profile + 1 && lines[$0].hasPrefix("Messages in ") }),
        lines[profile].hasSuffix(" profile and status")
    else { return nil }
    let me = lines[profile + 1]
    let header = lines[profile..<top]
    var name = String(lines[top].dropFirst("Messages in ".count))
    if let sign = name.first, "@#".contains(sign) { name.removeFirst() }
    guard !name.isEmpty else { return nil }
    var chat = Conversation(name: name, key: "")
    if place[2] != "@me" {
        // Many servers have a channel called "general", so without the server's name it is left out.
        let parts = title.replacingOccurrences(of: " - Discord", with: "").components(separatedBy: " | ").filter {
            $0 != "Discord"
        }
        guard let channel = parts.firstIndex(where: { $0.hasSuffix(name) }), channel + 1 < parts.count else {
            return nil
        }
        (chat.name, chat.isGroup, chat.isChannel) = ("#\(name) in \(parts[channel + 1])", true, true)
    }

    func letters(_ text: String) -> String { text.filter { !$0.isWhitespace } }
    func isLongDate(_ line: String) -> Bool {
        line.range(of: "\\p{L} .*\\d{4} at \\d{1,2}:\\d\\d", options: .regularExpression) != nil
            && splitTime(line, seen: seen).text.isEmpty
    }
    let starts = lines.indices.filter {
        $0 > top && titled.firstMatch(in: lines[$0], range: NSRange(lines[$0].startIndex..., in: lines[$0])) != nil
    }

    var before: String?  // who wrote the message above
    for (number, index) in starts.enumerated() {
        let line = lines[index]
        let found = titled.firstMatch(in: line, range: NSRange(line.startIndex..., in: line))!
        let below = Array(lines[(index + 1)..<(number + 1 < starts.count ? starts[number + 1] : lines.count)])
        let pieces = String(line[Range(found.range(at: 1), in: line)!]).components(separatedBy: " , ")
        let date = below.firstIndex(where: isLongDate)
        let said = letters(date.map { below[($0 + 1)...].joined() } ?? "")
        func whole(_ count: Int) -> String { pieces.prefix(count).joined(separator: " , ") }
        func words(_ count: Int) -> String {
            pieces.dropFirst(count).joined(separator: " , ").replacingOccurrences(
                of: "(?: \\S+ \\d+)+ Add Reaction$", with: "", options: .regularExpression
            )
            .replacingOccurrences(of: " \\(edited\\)$", with: "", options: .regularExpression)
        }

        func sender(_ count: Int) -> String { whole(count).components(separatedBy: " replying to ")[0] }
        // A name can hold a comma as well. The real one stands on its own below, or is the one above, or its words
        // begin right after it.
        let counts = Array(1..<max(pieces.count, 1))
        let head = below[..<(date ?? below.count)]
        guard
            let count = counts.first(where: { head.contains(sender($0)) }) ?? counts.first(where: {
                sender($0) == before
            })
                ?? counts.first(where: { !letters(words($0)).isEmpty && said.hasPrefix(letters(words($0)).prefix(20)) })
        else {
            before = nil
            continue
        }
        before = sender(count)
        // "Sam replying to Mina", "Jump To Reply", "@Mina" and then the old words. Without the "@" it is not clear
        // which line they are.
        var reply: Reply?
        if whole(count) != sender(count) {
            let to = String(whole(count).dropFirst(sender(count).count + " replying to ".count))
            let at = head.firstIndex(of: "@" + to)
            reply = Reply(
                text: at.flatMap { $0 + 1 < head.endIndex && head[$0 + 1] != sender(count) ? head[$0 + 1] : nil } ?? "",
                by: to == me ? nil : to, isMine: to == me)
        }
        // The long date has the month in words. "4/10" can be April or October.
        let short = String(line[Range(found.range(at: 2), in: line)!])
        let (rest, _, sent) = splitTime(date.map { below[$0] } ?? short, seen: seen)
        chat.messages.append(
            .init(
                text: words(count), sender: before == me ? nil : before, isMine: before == me, time: short,
                sent: rest.isEmpty && date != nil ? sent : nil, reply: reply))
    }
    chat.messages.removeAll { $0.text.isEmpty }
    guard !chat.isChannel else {
        chat.key = chat.name
        return chat
    }
    let isPair = header.contains("Direct Message")
    chat.isGroup =
        !isPair
        && header.contains {
            $0 != name
                && ($0 == "Group DM" || $0 == "Edit Group" || $0.hasSuffix(" to Group DM")
                    || $0.hasSuffix(" Member List"))
        }
    // Two friends can have one name, so a person is known by the chat's number, or by what stands for it. It is always
    // the same one of the two.
    chat.key = chat.isGroup ? contactKey(name) : place[3].hasPrefix("chat-") ? place[3] : "chat-" + place[3]
    // Without that line the top was not read. What is not certain only goes to a chat that is known already.
    chat.isCertain = chat.isGroup || isPair && Set(chat.messages.compactMap(\.sender)).count < 2
    if chat.isCertain, !chat.isGroup {
        for index in chat.messages.indices where !chat.messages[index].isMine { chat.messages[index].sender = name }
    }
    return chat
}
