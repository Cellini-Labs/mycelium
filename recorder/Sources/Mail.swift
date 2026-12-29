// Mail.swift: reads the open mail in Apple Mail with its sender, subject and date, and the list beside it as single
// lines.
//
// The parts are found by the names that Mail gives them for programs, which are the same in every language.
// Known limit: only tested with a mail in a window of its own. A mail beside the list, and several in one conversation,
// should have the same names.

import AppKit
import ApplicationServices

struct MailMessage {
    var from: [String] = [], to: [String] = [], copy: [String] = []
    var header = ""  // "(sender)", the subject, and "To: (names)", where each name is one sign
    var date = "", body: [String] = []

    /// It stands between the sender and the line with the names. If you hid it, or it can't be told, there is none.
    var subject: String? {
        let lines = header.components(separatedBy: "\n")
        guard let first = lines.firstIndex(where: { $0.contains("\u{FFFC}") }) else { return nil }
        let below = lines[(first + 1)...].prefix { !$0.contains("\u{FFFC}") }.map(clean).filter { !$0.isEmpty }
        return below.isEmpty ? nil : below.joined(separator: " ")
    }

    func text(seen: Date) -> String {
        let (rest, _, sent) = splitTime(clean(date), seen: seen)
        let day =
            rest.isEmpty ? sent.map { String(writeTime($0).prefix(16)).replacingOccurrences(of: "T", with: " ") } : nil
        var lines = [from.isEmpty ? "Mail, sender not known" : "Mail from: " + from.joined(separator: ", ")]
        if !to.isEmpty { lines.append("To: " + to.joined(separator: ", ")) }
        if !copy.isEmpty { lines.append("Copy to: " + copy.joined(separator: ", ")) }
        if let subject { lines.append("Subject: " + subject) }
        if !date.isEmpty { lines.append("Date: " + (day ?? clean(date))) }
        return clean((lines + body).joined(separator: "\n"))
    }
}

/// "Inbox - Sam · 977 messages, 101 unread": another number is not another page.
func mailTitle(_ title: String) -> String {
    title.replacingOccurrences(of: " · \\d.*$", with: "", options: .regularExpression)
}

/// If not all of it was read, the text says so itself, because nothing else that is saved does.
func mailText(_ parts: [String], isCut: Bool, most: Int = maxCharacters) -> (text: String, isCut: Bool) {
    let all = parts.joined(separator: "\n")
    let isCut = isCut || all.count > most
    return (isCut ? all.prefix(most) + "\n(Cut off here. This is not all of it.)" : all, isCut)
}

/// Nil if there is no mail and no list, such as in the window of a mail that you write. That one is read like any
/// window.
/// Reading a long list that way takes more than three seconds, so this only asks for the rows that are in view.
func readMail(_ window: AXUIElement, seen: Date = Date()) -> WindowText? {
    var mails: [MailMessage] = []
    var list: [String] = []
    var boxes: [String] = []
    var visited = 0
    let start = Date()
    func value(_ element: AXUIElement) -> String { attribute(element, kAXValueAttribute) as? String ?? "" }
    func children(_ element: AXUIElement) -> [AXUIElement] {
        attribute(element, kAXChildrenAttribute) as? [AXUIElement] ?? []
    }

    /// Every element below this one, with the name that Mail gives it. Not into password boxes.
    func each(_ element: AXUIElement, _ use: (AXUIElement, String) -> Bool) {
        guard visited < maxElements, Date().timeIntervalSince(start) < maxSeconds else { return }
        visited += 1
        guard attribute(element, kAXSubroleAttribute) as? String != kAXSecureTextFieldSubrole,
            use(element, attribute(element, kAXIdentifierAttribute) as? String ?? "")
        else { return }
        for child in children(element) { each(child, use) }
    }
    each(window) { element, name in
        switch name {
        case "message_header":
            var mail = MailMessage()
            each(element) { part, name in
                if name.hasPrefix("message.from.") { mail.from.append(clean(value(part))) }
                if name.hasPrefix("message.to.") { mail.to.append(clean(value(part))) }
                if name.hasPrefix("message.cc.") { mail.copy.append(clean(value(part))) }
                if name == "message.timestamp" { mail.date = value(part) }
                if name.hasPrefix("message."), name.hasSuffix("header.content") { mail.header = value(part) }
                return true
            }
            mails.append(mail)
            return false
        case "_MAIL_MESSAGE_BODY":
            guard !mails.isEmpty else { return false }
            each(element) { part, _ in
                if attribute(part, kAXRoleAttribute) as? String == kAXStaticTextRole {
                    mails[mails.count - 1].body.append(value(part))
                }
                return true
            }
            return false
        case "Mail.messageList":
            for row in attribute(element, kAXVisibleRowsAttribute) as? [AXUIElement] ?? [] {
                var parts: [String: String] = [:]
                each(row) { part, name in
                    if name.hasPrefix("Mail.messageList.cell.view."), name.hasSuffix("Label") {
                        parts[String(name.dropFirst(27))] = clean(value(part)).replacingOccurrences(of: "\n", with: " ")
                    }
                    return true
                }
                let line = ["addressLabel", "dateLabel", "subjectLabel", "summaryLabel"].compactMap { parts[$0] }.filter
                { !$0.isEmpty }
                if !line.isEmpty { list.append("In the list: " + line.joined(separator: " | ")) }
            }
            return false
        case "MailboxesOutlineView":
            each(element) { part, name in
                if name == "mailbox_title" { boxes.append(value(part)) }
                return true
            }
            return false
        default: return true
        }
    }
    guard !mails.isEmpty || !list.isEmpty else { return nil }
    let isOver = visited >= maxElements || Date().timeIntervalSince(start) >= maxSeconds
    let (text, isCut) = mailText(mails.map { $0.text(seen: seen) } + list, isCut: isOver)
    // The names of the mailboxes are not saved, and only say that the picture has nothing new in them.
    return WindowText(
        text: text, title: mails.last?.subject ?? mailTitle(attribute(window, kAXTitleAttribute) as? String ?? ""),
        everything: text + "\n" + clean(boxes.joined(separator: "\n")), incomplete: isCut)
}
