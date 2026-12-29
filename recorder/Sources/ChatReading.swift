// Finds the messages in the text of a chat window.

import Foundation

// MARK: - Reading a chat

struct Conversation {
    struct Message: Equatable {
        var text: String, sender: String?, isMine: Bool, time: String, sent: Date?, reply: Reply? = nil, block = 0,
            isDayGuessed = false
    }  // the block: a new one starts at each day, and on Instagram at each time
    var name: String
    var key: String
    var handle: String?  // the user name, if the app has those
    var isGroup = false
    var isChannel = false  // of a server. Also a group, but its members are not people you know.
    var isCertain = true  // false if nothing in view says whether this is a group

    /// The name above the messages, if it is not the one on top. The page may just be changing: see Store.isOther
    var label: String?
    var isLabelOther = false  // it is a clearly different name
    var isLabelUnclear = false  // it can also be the first line of a message, such as "shopping list:"
    var messages: [Message] = []

    /// False while the page may still show the messages of another chat.
    func isOf(_ account: Account) -> Bool {
        !isLabelOther || label.map { account.labels?.contains(contactKey($0)) == true } ?? false
    }

    /// Not certain, but only the name of this chat is beside the messages, written a bit differently.
    var isLikelyPerson: Bool {
        let senders = Set(messages.compactMap(\.sender))
        return !isCertain && handle == nil && !senders.isEmpty && senders.allSatisfy { mayBeSameName($0, name) }
    }
}

/// "๑๒" is 12 as well: a pattern's \d also finds the digits of other languages, and Int does not read those.
func wholeNumber(_ digits: some StringProtocol) -> Int {
    digits.compactMap(\.wholeNumberValue).reduce(0) { $0 * 10 + $1 }
}

/// Instagram can show a small chat over any of its pages, such as the feed.
func hasSmallChat(_ capture: Capture) -> Bool {
    siteName(capture.url) == "instagram.com" && capture.text.contains("React to message from ")
}

/// Which chat service a capture belongs to. Nil means there is nothing to organise.
func chatService(_ capture: Capture) -> String? {
    if capture.bundleID == "net.whatsapp.WhatsApp" { return "WhatsApp" }
    if capture.bundleID == "com.hnc.Discord" { return "Discord" }
    // Nothing is taken from a window that may have been private.
    guard !isPrivateWindow(bundleID: capture.bundleID, title: capture.title) else { return nil }
    guard showsWebsites(capture.bundleID), isChatPage(capture.url) || hasSmallChat(capture) else { return nil }
    return ["instagram.com": "Instagram", "web.whatsapp.com": "WhatsApp", "discord.com": "Discord"][
        siteName(capture.url) ?? ""]
}

let conversationLabels = ["Messages in chat ", "Conversation information"]  // WhatsApp, and Instagram

func hasConversationLabel(_ text: String) -> Bool {
    text.split(separator: "\n").contains { line in conversationLabels.contains { line.hasPrefix($0) } }
}

/// With `all`, also one that may still show the messages of the chat before. Only the organiser can tell, see
/// Store.isOther.
func conversation(in capture: Capture, all: Bool = false) -> Conversation? {
    let chat: Conversation? =
        switch chatService(capture) {
        case "WhatsApp" where showsWebsites(capture.bundleID):
            whatsAppWebConversation(in: capture.text, seen: capture.date)
        case "WhatsApp": whatsAppConversation(in: capture.text, seen: capture.date)
        case "Instagram": instagramConversation(in: capture.text, url: capture.url, seen: capture.date)
        case "Discord":
            discordConversation(in: capture.text, url: capture.url, title: capture.title, seen: capture.date)
        default: nil
        }
    return all || chat?.isLabelOther != true ? chat : nil
}

/// Month and weekday names, in English (WhatsApp must be in English) and in the Mac's own language.
/// Today, yesterday, the weekdays and the months in the languages that WhatsApp has, in English. A word that means two
/// things is left out.
private let dayNames: (days: [String: String], months: [String: Int]) = {
    var days: [String: Set<String>] = [:]
    var months: [String: Set<Int>] = [:]
    let english = Calendar(identifier: .gregorian).with(locale: "en")
    for language in [
        "en", "th", "af", "ar", "bn", "bg", "ca", "cs", "da", "de", "el", "es", "et", "fa", "fi", "fil", "fr", "gu",
        "he", "hi", "hr", "hu", "id", "it", "ja", "kk",
        "kn", "ko", "lt", "lv", "mk", "ml", "mr", "ms", "my", "nb", "nl", "pa", "pl", "pt", "pt-PT", "ro", "ru", "sk",
        "sl", "sq", "sr", "sv", "sw", "ta", "te", "tr",
        "uk", "ur", "uz", "vi", "zh-Hans", "zh-Hant",
    ] {
        let format = DateFormatter()
        let calendar = Calendar(identifier: .gregorian).with(locale: language)
        (format.locale, format.dateStyle, format.doesRelativeDateFormatting) = (
            Locale(identifier: language), .full, true
        )
        for (name, date) in [("Today", Date()), ("Yesterday", Date() - 86_400)] {
            days[format.string(from: date).lowercased(), default: []].insert(name)
        }
        for names in [calendar.weekdaySymbols, calendar.standaloneWeekdaySymbols] {
            for (index, name) in names.enumerated() {
                days[name.lowercased(), default: []].insert(english.weekdaySymbols[index])
            }
        }
        for names in [calendar.monthSymbols, calendar.standaloneMonthSymbols] {
            for (index, name) in names.enumerated() { months[name.lowercased(), default: []].insert(index + 1) }
        }
    }
    return (
        days.compactMapValues { $0.count == 1 ? $0.first : nil },
        months.compactMapValues { $0.count == 1 ? $0.first : nil }
    )
}()

private extension Calendar {
    func with(locale: String) -> Calendar {
        var calendar = self
        calendar.locale = Locale(identifier: locale)
        return calendar
    }
}

private let dayWords: (months: [(calendar: Calendar, names: [String])], weekdays: [String]) = {
    var months: [(Calendar, [String])] = []
    var weekdays: [String] = []
    for language in ["en", Locale.current.language.languageCode?.identifier ?? "en"] {
        // The Thai, Japanese and Taiwanese calendars have the same months as the Gregorian one, and only count years
        // differently.
        for id in [
            Calendar.Identifier.gregorian, .islamicUmmAlQura, .islamicCivil, .hebrew, .persian, .indian, .coptic,
        ] {
            var calendar = Calendar(identifier: id)
            calendar.locale = Locale(identifier: language)
            for names in [calendar.monthSymbols, calendar.shortMonthSymbols] {
                months.append((calendar, names.map { $0.lowercased() }))
            }
            if id == .gregorian {
                weekdays += (calendar.weekdaySymbols + calendar.shortWeekdaySymbols).map { $0.lowercased() }
            }
        }
    }
    return (months, weekdays)
}()

private let endings: (dated: NSRegularExpression, weekday: NSRegularExpression, time: NSRegularExpression) = {
    func any(_ words: [String]) -> String {
        "(?:"
            + Set(words).sorted { ($0.count, $0) > ($1.count, $1) }.map(NSRegularExpression.escapedPattern).joined(
                separator: "|") + ")"
    }
    let time = "(\\d{1,2})[:.](\\d\\d)(?: ?([ap])\\.?m\\.?)?$"
    let month = any(dayWords.months.flatMap(\.names))
    let weekday = any(dayWords.weekdays)
    let era = "(?: (?:BE|B\\.E\\.|AD|CE|AH|AM|AP|ERA\\d|Saka|พ\\.ศ\\.))?"
    func make(_ pattern: String) -> NSRegularExpression {
        try! NSRegularExpression(pattern: pattern, options: [.caseInsensitive, .dotMatchesLineSeparators])
    }
    // "25 December BE at 20:14", "December 25, 2026 at 8:14 PM", "Friday, 25 Dec 2569 BE, 20:14"
    return (
        make(
            "^(.*?)(?:^|, )((?:\(weekday),? )?(?:(\\d{1,2})\\.? (\(month))|(\(month)) (\\d{1,2}))\(era)(?:,? (\\d{3,4}))?\(era)(,| at)? \(time))"
        ),
        make("^(.*?)(?:^|, )((?:(yesterday)|(today)|(\(weekday)))(?: at)? \(time))"), make("^(.*?)(?:^|, )(\(time))")
    )
}()

/// Hour and minute of a time as an app shows it, with or without a day. Nil if there is none.
func clockMinutes(_ time: String) -> Int? {
    guard let found = time.firstMatch(of: #/(\d{1,2})[:.](\d\d)(?: ?([AaPp])\.?[Mm]\.?)?$/#) else { return nil }
    let hour = wholeNumber(found.1)
    let half = found.3?.lowercased()
    return (half == nil ? hour : hour % 12 + (half == "p" ? 12 : 0)) * 60 + wholeNumber(found.2)
}

/// Takes the time off the end of a label, and works out when the message was sent. WhatsApp adds the day only when it
/// is not today, so the same message has two labels: "Hi, 20:14", and the next day "Hi, 25 December at 20:14".
func splitTime(_ text: String, seen: Date) -> (text: String, time: String, sent: Date?) {
    let source = text as NSString
    func parts(_ pattern: NSRegularExpression) -> [String?]? {
        pattern.firstMatch(in: text, range: NSRange(location: 0, length: source.length)).map { match in
            (0..<match.numberOfRanges).map {
                match.range(at: $0).location == NSNotFound ? nil : source.substring(with: match.range(at: $0))
            }
        }
    }

    func clock(_ found: ArraySlice<String?>) -> DateComponents? {
        let found = Array(found)
        guard var hour = found[0].map({ wholeNumber($0) }), let minute = found[1].map({ wholeNumber($0) }), hour < 24,
            minute < 60
        else { return nil }
        if let half = found[2]?.lowercased() { hour = hour % 12 + (half == "p" ? 12 : 0) }
        return DateComponents(hour: hour, minute: minute, second: 0)
    }

    /// The newest moment that fits. The clock of the phone may be a little ahead.
    func before(_ wanted: DateComponents, _ calendar: Calendar, year: Int? = nil) -> Date? {
        var date = seen + 120
        for _ in 0..<(year == nil ? 1 : 30) {
            guard
                let earlier = calendar.nextDate(
                    after: date, matching: wanted, matchingPolicy: .nextTime, direction: .backward)
            else { return nil }
            date = earlier
            let found = calendar.component(.year, from: date)
            if year == nil || year == found || year == found + 543 { return date }
        }
        return nil
    }
    let here = Calendar(identifier: .gregorian)
    // "Lunch, 25 December, 20:14" is a message of today that ends in a day. With a year, the comma can be part of the
    // date.
    if let found = parts(endings.dated), found[8] != "," || found[7] != nil {
        let name = (found[4] ?? found[5]!).lowercased()
        let day = wholeNumber(found[3] ?? found[6]!)
        let match = dayWords.months.first { $0.names.contains(name) }!
        var wanted = clock(found[9...])
        wanted?.day = day
        wanted?.month = match.names.firstIndex(of: name)! + 1
        return (
            found[1]!, found[2]!, wanted.flatMap { before($0, match.calendar, year: found[7].map { wholeNumber($0) }) }
        )
    }
    if let found = parts(endings.weekday) {
        var wanted = clock(found[6...])
        var sent: Date?
        if let name = found[5]?.lowercased() { wanted?.weekday = dayWords.weekdays.firstIndex(of: name)! % 7 + 1 }
        sent = wanted.flatMap { before($0, here) }
        // "Yesterday" is one day before the time that would fit today, even if that is still to come.
        if found[3] != nil, let clock = wanted {
            sent = here.date(byAdding: .day, value: -1, to: seen).flatMap {
                here.date(bySettingHour: clock.hour!, minute: clock.minute!, second: 0, of: $0)
            }
        }
        return (found[1]!, found[2]!, sent)
    }
    guard let found = parts(endings.time) else { return (text, "", nil) }
    return (found[1]!, found[2]!, clock(found[3...]).flatMap { before($0, here) })
}

/// "Your message, Hello, 14:05, Sent to Sam, Read" and "message, Hi, 14:06, Received from Sam", which can be several
/// lines.
/// The list of chats is above the label and is not used, because it does not say which lines come from a group.
private func whatsAppConversation(in text: String, seen: Date) -> Conversation? {
    guard let name = openChat(in: text)?.name else { return nil }
    let lines = text.split(separator: "\n").map(String.init)
    var chat = Conversation(name: name, key: contactKey(name))
    var waiting: [String] = []
    var isGroup = false
    var senders: Set<String> = []
    // A message can hold the same words, so only what follows its time counts, and the last of those.
    let mark = try! NSRegularExpression(
        pattern:
            "^(.*\\d{1,2}[:.]\\d\\d(?:[ \u{202F}\u{00A0}]?[ap]\\.?m\\.?)?), (Sent to|Received from|Received in) (.*)$",
        options: .caseInsensitive)
    let start =
        "^(Your )?(HD |View once )?(message|photo|video|sticker|voice message|audio|document|GIF|link|contact|location|poll)\\b"
    for index in (lines.firstIndex { $0.hasPrefix(conversationLabels[0]) }! + 1)..<lines.count {
        // A reply is "message, Hi, 14:06, Received from Sam.", then "Quoted message." and the old message.
        let isReply =
            index + 1 < lines.count && lines[index + 1].hasPrefix("Quoted message") && lines[index].hasSuffix(".")
        let line = isReply ? String(lines[index].dropLast()) : lines[index]
        waiting.append(line)
        guard let found = mark.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)) else { continue }
        let (before, kind, rest) = (
            String(line[Range(found.range(at: 1), in: line)!]), line[Range(found.range(at: 2), in: line)!],
            String(line[Range(found.range(at: 3), in: line)!])
        )
        let first = waiting.lastIndex { $0.range(of: start, options: [.regularExpression, .caseInsensitive]) != nil }
        var reply: Reply?
        if isReply {  // "Replying to Sam." stands above it
            reply = Reply()
            if let first, first > 0, let to = waiting[first - 1].wholeMatch(of: #/Replying to (.+?)\.?/#)?.1 {
                reply!.isMine = to == "You"
                reply!.by = to == "You" ? nil : tidyName(String(to))
            }
            // Only the line below it is surely the old message, and not if the next message begins there.
            if index + 2 < lines.count, case let old = lines[index + 2], !old.hasPrefix("Replying to "),
                old.range(of: start + ",", options: [.regularExpression, .caseInsensitive]) == nil,
                mark.firstMatch(in: old, range: NSRange(old.startIndex..., in: old)) == nil
            {
                reply!.text = old
            }
        }

        var body = (waiting[(first ?? waiting.count - 1)...].dropLast() + [before]).joined(separator: "\n")
        waiting = []
        let isMine = kind == "Sent to"
        var sender: String?
        if kind == "Received from" {
            let end = rest.range(of: ", Received in " + name, options: .backwards)
            if end != nil { isGroup = true }
            // A name can hold a comma, so try the name of this chat first.
            sender =
                rest == name || rest.hasPrefix(name + ",")
                ? name
                : tidyName(end.map { String(rest[..<$0.lowerBound]) } ?? rest.components(separatedBy: ", ")[0])
            if contactKey(sender!) == chat.key { sender = name }
        }
        // "Message from Pim, Hi, 14:06, Received in Kite club": seen in the list of chats, not yet in an open group.
        if kind == "Received in", rest.hasPrefix(name) { isGroup = true }
        if kind == "Received in", let found = body.wholeMatch(of: #/(?s)(\w[\w ]*?) from (.+?), (.*)/#) {
            sender = tidyName(String(found.2))
            body = (found.1.lowercased() == "message" ? "" : found.1 + ", ") + found.3
        }
        if let sender, sender != name { senders.insert(sender) }
        for word in ["Your message, ", "Your ", "message, ", "Message, "] where body.hasPrefix(word) {
            body = String(body.dropFirst(word.count))
            break
        }
        let (words, time, sent) = splitTime(body, seen: seen)
        if !words.isEmpty {
            chat.messages.append(
                .init(text: words, sender: sender, isMine: isMine, time: time, sent: sent, reply: reply))
        }
    }
    // The name beside a message can differ from the one on top, by an emoji or "Maybe". So one other name is no group,
    // but two are.
    chat.isGroup = isGroup || senders.count > 1
    chat.isCertain = chat.isGroup || senders.isEmpty && chat.messages.contains { !$0.isMine }
    if chat.isCertain, !chat.isGroup {
        for index in chat.messages.indices where !chat.messages[index].isMine { chat.messages[index].sender = name }
    }
    return chat
}

/// WhatsApp Web, in English. "Today", then "Sam Lee:" or "You:" above the first of a few messages by one person, and
/// after each message its time: "14:05", or "14:05 Read" if it is yours. In a group it is "Open chat details for Sam
/// Lee" instead of "Sam Lee:", and somebody who is not a contact is "Maybe Sam +66 81 234 5678".
/// A group message is left out if it is not certain who wrote it. A wrong guess would give words to the wrong person.
private func whatsAppWebConversation(in text: String, seen: Date) -> Conversation? {
    let lines = text.split(separator: "\n").map(String.init)
    guard let top = webChatTop(lines), ["Contact ", "Business ", "Group "].contains(where: lines[top].hasPrefix) else {
        return nil
    }
    let isGroup = lines[top].hasPrefix("Group ")
    let label = "Open chat details for "
    let name = tidyName(lines[top + 1])
    var chat = Conversation(name: name, key: contactKey(name), isGroup: isGroup)
    func clock(_ index: Int) -> (text: String, isMine: Bool)? {
        guard index < lines.count, let found = lines[index].wholeMatch(of: webTime) else { return nil }
        return (String(found.1), found.2 != nil)
    }
    let dates = lines[top...].compactMap(numericDate)
    let isDayFirst = isDayFirst(dates, seen: seen)

    /// "Today" and "Monday" stay, and 25/12/2026 becomes "25 December 2026". Nil if this is not a day.
    func dayName(_ line: String) -> String? {
        if dayWords.weekdays.contains(line.lowercased()) { return line }
        if let name = dayNames.days[line.lowercased()] { return name }
        // "1 March 2026", "1 มีนาคม 2569", "March 1, 2026" and "1 de marzo de 2026"
        if let found = line.wholeMatch(of: #/(\d{1,2})\.? (?:de )?([\p{L}\p{M}.]+) (?:de )?(\d{4})/#),
            let month = dayNames.months[found.2.lowercased()]
        {
            return "\(wholeNumber(found.1)) \(dayWords.months[0].names[month - 1]) \(wholeNumber(found.3))"
        }
        if let found = line.wholeMatch(of: #/([\p{L}\p{M}.]+) (\d{1,2}), (\d{4})/#),
            let month = dayNames.months[found.1.lowercased()]
        {
            return "\(wholeNumber(found.2)) \(dayWords.months[0].names[month - 1]) \(wholeNumber(found.3))"
        }
        guard let date = numericDate(line), let isDayFirst else { return nil }
        let (day, month) = isDayFirst ? (date.0, date.1) : (date.1, date.0)
        return (1...12).contains(month) ? "\(day) \(dayWords.months[0].names[month - 1]) \(date.2)" : nil
    }

    /// ❤ is written in two ways
    func plain(_ line: String) -> String { line.replacingOccurrences(of: "\u{FE0F}", with: "") }
    var waiting: [String] = []
    var day: String?
    var sender: String?
    var heading = ""
    var reactions = ""
    var block = 0
    // The buttons above the messages end with "Menu".
    let start = lines[(top + 2)...].prefix(8).firstIndex(of: "Menu").map { $0 + 1 } ?? top + 2
    // Below the box where you type can be words that were read from the picture. Those do not say who wrote them.
    let end = lines.lastIndex { $0.hasPrefix("Type a message to ") } ?? lines.count

    /// A line of the page
    func isUnread(_ line: String) -> Bool { line.wholeMatch(of: #/\d+ unread messages?/#) != nil }
    // Is the name on top also above a message? Then these are the messages of this chat. If not, WhatsApp may write the
    // name in another way, or the page is just changing from one chat to another. Right below a day or your own message
    // there is always a name.
    // A line that ends with ":" anywhere else can also be what somebody wrote.
    if !isGroup, start < end {
        let names = (start..<end - 1).compactMap { index -> (name: String, isSure: Bool)? in
            let line = lines[index]
            let before = index > start ? lines[index - 1] : ""
            guard line.count > 1, line.hasSuffix(":"), line != "You:", clock(index + 1) == nil else { return nil }
            // The first line of your own message, such as "Shopping list:", is no name.
            if let next = lines[index...].firstIndex(where: { $0 == "You:" || $0.wholeMatch(of: webTime) != nil }),
                clock(next)?.isMine == true
            {
                return nil
            }
            let own = index > start ? clock(index - 1)?.isMine == true : false
            return (
                tidyName(String(line.dropLast())),
                own || isUnread(before) || numericDate(before) != nil || dayName(before) != nil
            )
        }

        /// The same name, written longer or shorter, or a guess for a number that is not a contact.
        func fits(_ other: String) -> Bool {
            let isGuess = other.hasPrefix("Maybe ")
            let (a, b) = (
                nameParts(plainLetters(isGuess ? String(other.dropFirst(6)) : other)), nameParts(plainLetters(name))
            )
            return isGuess && chat.key.hasPrefix("+")
                || !a.isEmpty && !b.isEmpty && (a.starts(with: b) || b.starts(with: a))
        }
        if !names.contains(where: { contactKey($0.name) == chat.key }) {
            let sure = names.filter(\.isSure).map(\.name)
            if Set(sure).count > 1, !sure.allSatisfy(fits) { return nil }
            chat.isLabelOther = sure.contains { !fits($0) && !chat.key.hasPrefix("+") }
            chat.label = sure.first ?? names.first { fits($0.name) }?.name ?? names.first?.name
            chat.isLabelUnclear = sure.isEmpty && chat.label.map { !fits($0) } ?? false
        }
    }

    /// Is this the name above the messages of the other person?
    func isTheirName(_ who: String) -> Bool {
        !isGroup && (contactKey(who) == chat.key || !chat.isLabelUnclear && who == chat.label)
    }
    for index in start..<max(start, end) {
        let line = lines[index]
        if isGroup, line.hasPrefix(label) {
            if let last = waiting.last, numericDate(last) != nil || dayName(last) != nil {
                (day, block) = (dayName(last), block + 1)
            }
            heading = String(line.dropFirst(label.count))
            // WhatsApp only guesses the name of somebody who is not a contact. The number is certain.
            sender = tidyName(heading.wholeMatch(of: #/Maybe .*?(\+[\d ()-]{6,})/#).map { String($0.1) } ?? heading)
            waiting = []
            continue
        }
        // Two times in a row: the first one is what somebody wrote.
        if let time = clock(index), clock(index + 1) == nil {
            defer { (waiting, reactions) = ([], "") }
            waiting = withoutWhatsAppButtons(waiting, time: time.text, name: heading)
            if isGroup {  // the name above the message, which can be on two lines
                if waiting.first == heading {
                    waiting.removeFirst()
                } else if waiting.count > 1, waiting.prefix(2).joined(separator: " ") == heading {
                    waiting.removeFirst(2)
                }
            }
            // Or somebody wrote that
            if waiting.count > 1, dayName(waiting[0]) != nil || numericDate(waiting[0]) != nil { block += 1 }
            if waiting.count > 1, isUnread(waiting[0]) { waiting.removeFirst() }
            var reply: Reply?
            if waiting.first == "Quoted message" { (waiting, reply) = withoutQuote(waiting) }
            if waiting.contains("Play voice message") { waiting = ["Voice message"] }
            // A mention comes as "@Sam", "@" and "Sam".
            for index in waiting.indices.reversed()
            where index + 2 < waiting.count && waiting[index + 1] == "@" && waiting[index] == "@" + waiting[index + 2] {
                waiting.removeSubrange(index + 1...index + 2)
            }
            waiting.removeAll { $0 == "Forward media" || $0 == "Scroll to bottom" }
            // Only now: a message can say just that
            if waiting.count > 1, waiting.last == "Edited" { waiting.removeLast() }
            // At the top of the window the name can be scrolled away.
            let who = time.isMine ? "You" : sender ?? name
            guard !waiting.isEmpty, !isGroup || time.isMine || sender != nil && sender != "You" else { continue }
            // Without its day, a message can be from any day.
            let full = day.map { "\($0) at \(time.text)" } ?? time.text
            chat.messages.append(
                .init(
                    text: waiting.joined(separator: "\n"), sender: who == "You" ? nil : who, isMine: who == "You",
                    time: full, sent: day == nil ? nil : splitTime(full, seen: seen).sent, reply: reply, block: block))
        } else if line.hasSuffix(":"), case let who = tidyName(String(line.dropLast())),
            who == "You" || isTheirName(who)
        {
            if let last = waiting.last, numericDate(last) != nil || dayName(last) != nil {
                (day, block) = (dayName(last), block + 1)
            }  // 3/4/2026 can be two days: then the day is not known
            sender = isTheirName(who) ? name : who
            waiting = []
        } else if line.lowercased().hasPrefix("reaction"), line.hasSuffix("View reactions") {  // "reaction 👍. " or "Reactions ❤ 2 in total. "
            reactions = plain(line)
        } else if !line.contains(where: \.isLetter), let again = reactions.range(of: plain(line)) {  // the same emoji and their number, once more
            reactions.removeSubrange(again)
        } else if !line.contains(" Click to call back ") {  // a missed call is not a message
            waiting.append(line)
        }
    }
    return chat
}

/// "Quoted message", whose, the old message, and then the new one. "Maybe Sam" is followed by "~", "Sam" and the
/// number.
private func withoutQuote(_ lines: [String]) -> ([String], Reply?) {
    let old = lines.count > 2 && lines[2] == "~" ? 6 : 3
    guard lines.count > old else { return ([], nil) }  // it is not clear which words are whose
    let by = old == 6 ? lines[4] : lines[1]  // the number is certain, "Maybe Sam" is not
    return (
        Array(lines[old...]), Reply(text: lines[old - 1], by: by == "You" ? nil : tidyName(by), isMine: by == "You")
    )
}

/// While the mouse is over a message, WhatsApp Web names the buttons that appear, and gives the whole message once more
/// in one line:
/// "Sam Quoted message see you there 14:05 Context menu for message from Sam React". `name` is what stands above the
/// message.
/// A message that only says "React" or "Edited" stays.
func withoutWhatsAppButtons(_ lines: [String], time: String, name: String) -> [String] {
    var lines = lines
    if lines.count > 1,
        let row = lines[0].wholeMatch(
            of:
                #/(.+?) (\d{1,2}[:.]\d\d(?: ?[AaPp]\.?[Mm]\.?)?)(?: (?:Pending|Sent|Delivered|Read|Played))?((?: Context menu for message from .+?| React| ?[Rr]eactions? .+? View reactions)*)/#
        ), String(row.2) == time
    {
        func plain(_ text: some StringProtocol) -> String {
            text.replacingOccurrences(of: "\u{FE0F}", with: "").filter { !$0.isWhitespace }
        }
        let all = plain(lines.dropFirst().joined())
        let quote = "Quoted message "
        let words = [String(row.1), row.1.range(of: quote).map { String(row.1[$0.upperBound...]) }].compactMap { $0 }
        if !row.3.isEmpty || words.contains(where: { all.hasSuffix(plain($0)) }) { lines.removeFirst() }
    }
    while let index = lines.firstIndex(where: { $0.hasPrefix("Context menu for message from ") }) {
        lines.remove(at: index)
        if index < lines.count, lines[index] == "React" { lines.remove(at: index) }
    }
    if lines.count > 1, lines[0] == "React",
        lines[1] == "Quoted message" || withoutName(Array(lines.dropFirst()), name).count < lines.count - 1
    {
        lines.removeFirst()
    }
    return lines
}

/// Without the name above a message, which can be on two lines: "Maybe Sam" and the number.
private func withoutName(_ lines: [String], _ name: String) -> [String] {
    if lines.first == name { return Array(lines.dropFirst()) }
    guard lines.count > 1 else { return lines }
    let two = lines[0] + " " + lines[1]
    return two == name || two.wholeMatch(of: #/Maybe .*?\+[\d ()-]{6,}/#) != nil ? Array(lines.dropFirst(2)) : lines
}

/// "Close", the name and a time, or a heart that belongs to the message above, and then the next message. The time
/// stands above that one.
/// Only with a day or AM/PM: "👍", "8:30" and "see you" is what somebody wrote.
private func isInstagramRest(_ lines: [String], above time: (text: String, time: String, sent: Date?)) -> Bool {
    guard !time.time.isEmpty,
        time.text.isEmpty && time.time.contains(where: \.isLetter) || numericDate(time.text) != nil
    else { return false }
    let lines = lines.filter { $0 != "New messages" }
    let isEmoji = lines.count == 1 && lines[0].allSatisfy { $0.unicodeScalars.first!.properties.isEmoji && !$0.isASCII }
    return lines.isEmpty || lines.count == 2 && lines[0] == "Close" || isEmoji
}

/// Something shared comes twice: "cooking.club Verified Clip", and then "cooking.club", "Verified" and "Clip".
/// A message that only says "New messages", "Close" or "Verified" stays.
private func withoutInstagramButtons(_ lines: [String]) -> [String] {
    var lines = lines
    if lines.count > 1, lines[0] == "New messages" { lines.removeFirst() }
    for start in lines.indices {  // there can be words above it
        guard
            let end = lines.indices.dropFirst(start + 2).first(where: {
                lines[(start + 1)...$0].joined(separator: " ") == lines[start]
            })
        else { continue }
        if lines[end] == "Clip" {
            lines.replaceSubrange(start...end, with: ["Reel by \(lines[start + 1])"])
        } else {
            if lines[start + 2] == "Verified" { lines.remove(at: start + 2) }
            lines.remove(at: start)
        }
        break
    }
    return lines
}

/// A saved message without the buttons of its app, which older versions took for words. What is saved is not changed.
/// Nil if nothing is left.
func withoutAppButtons(_ message: ChatMessage, of account: Account) -> ChatMessage? {
    let lines = message.text.components(separatedBy: "\n")
    var new = message
    var left = lines
    guard showsWebsites(message.app) else { return message }  // the WhatsApp app has no such lines
    if account.service == "WhatsApp" {
        left = withoutWhatsAppButtons(
            lines, time: message.time.components(separatedBy: " at ").last!, name: account.name)
        if left != lines { left = withoutName(left, account.name) }
        if left.count > 1, left[0] == "Quoted message" {
            let (words, reply) = withoutQuote(left)
            (left, new.reply) = (words, message.reply ?? reply)
        }
        if left.count > 1, left.last == "Edited" { left.removeLast() }
    } else {
        if let index = lines.indices.dropFirst().first(where: { index in
            isInstagramRest(Array(lines[..<index]), above: splitTime(lines[index], seen: message.seen))
        }), index + 1 < lines.count {
            let found = splitTime(lines[index], seen: message.seen)
            left = Array(lines[(index + 1)...])
            if found.text.isEmpty { (new.time, new.sent, new.isDayGuessed) = (found.time, found.sent, nil) }
        }
        left = withoutInstagramButtons(left)
        // Of a post saved by an older version only its owner, "Verified" and its words are left. "done" and "Verified"
        // can be a message.
        if left.count > 1, left[1] == "Verified", left[0].wholeMatch(of: #/[a-z0-9._]+/#) != nil,
            left[0].contains(where: { !$0.isLetter })
                || left.dropFirst(2).contains(where: { $0.contains("#") || $0.hasPrefix(left[0] + " ") })
        {
            left.remove(at: 1)
        }
    }
    guard left != lines else { return message }
    new.text = left.joined(separator: "\n")
    return left.isEmpty ? nil : new
}

private let webTime =
    #/(?:Edited ?)?(\d{1,2}[:.]\d\d(?: ?[AaPp]\.?[Mm]\.?)?)( (?:Pending|Sent|Delivered|Read|Played))?/#

/// Is it 25/12 or 12/25? One of the dates can tell, or that nothing was sent in the future. Nil if both are possible.
private func isDayFirst(_ dates: [(Int, Int, Int)], seen: Date) -> Bool? {
    if dates.contains(where: { $0.0 > 12 }) { return true }
    if dates.contains(where: { $0.1 > 12 }) { return false }
    func isPast(_ day: Int, _ month: Int, _ year: Int) -> Bool {
        Calendar(identifier: .gregorian).date(
            from: DateComponents(year: year > 2400 ? year - 543 : year, month: month, day: day)
        ).map { $0 <= seen } ?? true
    }
    let fits = (dates.allSatisfy { isPast($0.0, $0.1, $0.2) }, dates.allSatisfy { isPast($0.1, $0.0, $0.2) })
    return fits.0 == fits.1 ? nil : fits.0
}

private func numericDate(_ line: String) -> (Int, Int, Int)? {
    line.wholeMatch(of: #/(\d{1,2})[/.-](\d{1,2})[/.-](\d{4})/#).map {
        (wholeNumber($0.1), wholeNumber($0.2), wholeNumber($0.3))
    }
}

let instagramGroupButton = "Open the details pane of the chat"

/// Instagram puts "Message actions, React to message from sam.lee, Reply…" after every message, so a message is what
/// comes between two of those. It needs Instagram in English.
private func instagramConversation(in text: String, url: String?, seen: Date) -> Conversation? {
    let lines = text.split(separator: "\n").map(String.init)
    let profile = "Open the profile page of "
    // A small chat over another page starts with "Go back", the link, the name and "Expand".
    let small = lines.indices.dropLast(3).first {
        lines[$0] == "Go back" && lines[$0 + 1].hasPrefix(profile) && lines[$0 + 3] == "Expand"
    }
    guard let top = lines.firstIndex(of: conversationLabels[1]) ?? small.map({ $0 + 3 }) else { return nil }
    // Above it: your own picture in the menu, then the name and user name of the other person, then two call buttons.
    // On another page the first picture can be somebody else's, and then the messages say enough: who is not the other
    // person is you.
    let me =
        lines[top] == "Expand"
        ? nil
        : lines[..<top].lazy.compactMap { line in
            ["'s profile picture", "’s profile picture"].first(where: line.hasSuffix).map {
                String(line.dropLast($0.count))
            }
        }.first
    let link = lines[..<top].lastIndex { $0.hasPrefix(profile) }
    let other = link.map { String(lines[$0].dropFirst(profile.count)) }
    let head = lines[((link ?? -1) + 1)..<top].filter { !["Audio call", "Video call"].contains($0) }
    guard var name = link == nil ? head.last : head.first(where: { $0 != other }) ?? other else { return nil }
    var key = other ?? name
    var isCertain = true
    // A group whose name the page does not give. Its address tells it apart.
    if other == nil, name == instagramGroupButton {
        guard let id = url?.firstMatch(of: #/\/direct\/t\/(\d+)/#)?.1 else { return nil }
        (name, key) = ("Instagram group \(id.suffix(4))", String(id))
    } else if other == nil {
        // A page that is still loading has no link either. So this is surely a group only if three people wrote: you
        // and two others, or if the first picture was somebody else's, at least two others.
        let button = "React to message from "
        let senders = Set(lines[top...].filter { $0.hasPrefix(button) }.map { String($0.dropFirst(button.count)) })
        guard let me else { return nil }
        isCertain = senders.count > 2
        // Without your own messages, one of two writers may be you.
        guard isCertain || senders.contains(me) || senders.count == 1 else { return nil }
    }

    // In a chat of two only you and the other person write. With somebody else, the page is just changing from one chat
    // to another, and those words would be given to the wrong person.
    if let other {
        let button = "React to message from "
        let senders = Set(
            lines[(top + 1)...].filter { $0.hasPrefix(button) }.map { String($0.dropFirst(button.count)) })
        let strangers = senders.subtracting([other, name, me].compactMap { $0 })
        if strangers.count > 1
            || !strangers.isEmpty && me != nil && (senders.contains(me!) || senders.isDisjoint(with: [other, name]))
        {
            return nil
        }
    }
    // "12/25/2025, 9:16 PM"
    let numbered = lines[(top + 1)...].compactMap { line in
        line.wholeMatch(of: #/(\d{1,2}[/.-]\d{1,2}[/.-]\d{4}),? (\d{1,2}[:.]\d\d.*)/#).map { ($0.1, $0.2) }
    }
    let isDayFirst = isDayFirst(numbered.compactMap { numericDate(String($0.0)) }, seen: seen)

    var chat = Conversation(
        name: name, key: key, handle: other, isGroup: other == nil && isCertain, isCertain: isCertain)
    var waiting: [String] = []
    var sent: Date?
    var time = ""
    var block = 0
    var isToolbar = false
    let buttons = ["React to message from ", "Reply to message from ", "See more options for message from "]
    for line in lines[(top + 1)...] where !line.hasPrefix("Pinned message icon ") {
        if line == "Message actions" {
            isToolbar = true
            continue
        }
        let button = isToolbar ? buttons.first(where: line.hasPrefix) : nil
        guard let button else {
            isToolbar = false
            // A time stands above the messages that follow it.
            let found = splitTime(line, seen: seen)
            if !waiting.isEmpty, isInstagramRest(waiting, above: found) { waiting = [] }
            if waiting.isEmpty, found.text.isEmpty, !found.time.isEmpty {
                (time, sent, block) = (found.time, found.sent, block + 1)
            } else if waiting.isEmpty, !found.time.isEmpty, let date = numericDate(found.text) {
                let (day, month) = isDayFirst == true ? (date.0, date.1) : (date.1, date.0)
                (time, block) = (line, block + 1)
                sent =
                    isDayFirst == nil || !(1...12).contains(month)
                    ? nil
                    : splitTime("\(day) \(dayWords.months[0].names[month - 1]) \(date.2) at \(found.time)", seen: seen)
                        .sent
            } else {
                waiting.append(line)
            }
            continue
        }
        guard !waiting.isEmpty else { continue }  // the second and third button of the same message
        let who = String(line.dropFirst(button.count))
        // Some pages give the name instead of the user name
        let isMine = other.map { who != $0 && (who != name || who == me) } ?? (who == me)
        // "Sam replied to you", the old message, and then the new one, which starts with a link if it is not yours.
        // What stands above that has no buttons, so it does not say who wrote it.
        // "Sam replied to Ana" can also be what somebody wrote, so there the link must follow.
        let end = waiting.lastIndex { $0.hasPrefix(profile) } ?? 0
        var reply: Reply?
        if let head = waiting.firstIndex(where: {
            $0.hasPrefix("You replied to ") || $0.hasSuffix(" replied to you") || $0.hasSuffix(" replied to themself")
        })
            ?? waiting[..<end].lastIndex(where: { $0.contains(" replied to ") })
        {
            let to = waiting[head].components(separatedBy: " replied to ").last!
            let isSelf = ["themself", "yourself"].contains(to)
            waiting.removeFirst(head + 1)
            // The link comes after the old message. Without one, the old message is the first line, if there are two.
            let link = waiting.firstIndex { $0.hasPrefix(profile) }
            let old = link ?? min(1, max(0, waiting.count - 1))
            reply = Reply(
                text: withoutInstagramButtons(Array(waiting[..<old])).joined(separator: "\n"),
                by: to == "you" || isSelf && isMine ? nil : isSelf ? who : to, isMine: to == "you" || isSelf && isMine)
            waiting.removeFirst(old)
        }
        waiting.removeAll { $0.hasPrefix(profile) }
        waiting = withoutInstagramButtons(waiting)
        if !waiting.isEmpty {
            chat.messages.append(
                .init(
                    text: waiting.joined(separator: "\n"), sender: isMine ? nil : who, isMine: isMine, time: time,
                    sent: sent, reply: reply, block: block))
        }
        waiting = []
    }
    return chat
}
