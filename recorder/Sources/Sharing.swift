// Sharing.swift: takes out of a saved text what an AI app must not get, by the same rules as Claude in Ask (see Library
// in Steps.swift).
//
// Passwords in chats have no label beside them: "whats the wifi password", and then only "tulip77". They are found by
// what stands around them. A chat whose messages can be read is given as those messages. Its window also shows the list
// of other chats.

import Foundation

/// The same for Ask and for AI apps: `text` without these passwords, also where they stand in capitals.
func markPasswords(_ text: String, _ passwords: Set<String>) -> String {
    passwords.sorted { $0.count > $1.count }.reduce(text) { text, one in
        text.range(of: one, options: .caseInsensitive) == nil
            ? text
            : text.replacingOccurrences(
                of: "(?<![\\p{L}\\p{N}])" + NSRegularExpression.escapedPattern(for: one) + "(?![\\p{L}\\p{N}])",
                with: hiddenMark, options: [.regularExpression, .caseInsensitive])
    }
}

func withoutAddresses(_ line: String) -> String {
    hasNoAddress(line)
        ? line : line.components(separatedBy: " ").map { hasAddress($0) ? "(an address)" : $0 }.joined(separator: " ")
}

/// The same for Ask and for AI apps. The picture of any page can show a chat, so here an ordinary word that was a
/// password goes too.
func wordsFromPicture(_ text: String, passwords: Set<String>) -> String {
    markPasswords(hideSecrets(text), passwords).components(separatedBy: "\n").map(withoutAddresses).joined(
        separator: "\n")
}

/// For one request.
final class SafeTexts {
    private let store: Store, hiding: Set<String>

    /// By half hours: windows of chats as they may be shown, only those that changed
    private var windows: [Int: [String: String]] = [:]

    /// `words` are the messages as they may be shown, by their number. `passwords` are the hidden ones.
    private struct Filed {
        var accounts: [Account] = [], messages: [(account: Int64, message: ChatMessage)] = [],
            words: [Int64: String] = [:], passwords: Set<String> = [], unusual: Set<String> = []
    }
    private lazy var filed = Result { () throws -> Filed in
        var all = Filed()
        all.messages = try store.everyMessage(hiding: hiding).sorted { $0.message.id < $1.message.id }
        all.accounts = try store.people().accounts  // second, so that no message is here without its account
        all.words = hiddenWords(of: all.messages)
        all.passwords = Set(
            all.messages.filter { all.words[$0.message.id] == hiddenMark && $0.message.text != hiddenMark }.map {
                $0.message.text.lowercased()
            })
        // On another page an ordinary word stays, or a page about sunflowers would lose them after "sunflower" was a
        // password.
        all.unusual = all.passwords.filter { $0.contains(where: \.isNumber) && $0.contains(where: \.isLetter) }
        return all
    }

    init(store: Store, blocked: Set<String>) { (self.store, hiding) = (store, blocked.union(alwaysBlocked)) }

    /// Any text or title: without likely secrets, and without the passwords of the saved chats.
    func hide(_ text: String, inChat: Bool = false) throws -> String {
        let all = try filed.get()
        return hideSecrets(markPasswords(text, inChat ? all.passwords : all.unusual))
    }

    /// A page that is loading can have its address as its title, and that can hold a link that signs somebody in.
    func title(_ title: String, inChat: Bool = false) throws -> String {
        hasAddress(title) ? "(an address)" : speaksToAI(title) ? leftOutForAI : try hide(title, inChat: inChat)
    }

    /// Words that were read from the picture of a page.
    func picture(_ words: String) throws -> String {
        withoutOrders(wordsFromPicture(words, passwords: try filed.get().passwords).split(separator: "\n")).joined(
            separator: "\n")
    }

    /// A message that was filed after this request began was not checked with the chat around it, so it is hidden too.
    func message(_ one: ChatMessage) throws -> String {
        guard let checked = try filed.get().words[one.id], checked != hiddenMark else { return hiddenMark }
        return try said(one.text, isMine: one.isMine)
    }

    private func said(_ text: String, isMine: Bool) throws -> String {
        !isMine && speaksToAI(text, inChat: true) ? leftOutForAI : try hide(text, inChat: true)
    }

    /// The messages in a window as they may be shown, in the same order. Some can be too new to be filed, so what was
    /// filed around that time stands before them: the question can have scrolled away.
    func messages(of chat: Conversation, in capture: Capture) throws -> [String] {
        let all = try filed.get()
        let service = chatService(capture)
        let ids = Set(all.accounts.filter { $0.service == service && $0.key == chat.key && !$0.isGroup }.map(\.id))
        let old = all.messages.filter {
            (chat.isGroup ? $0.message.chat == chat.name : $0.message.chat == nil && ids.contains($0.account))
                && abs($0.message.seen.timeIntervalSince(capture.date)) < 86_400
        }.map(\.message)
        let known = Dictionary(old.map { (clean($0.text), all.words[$0.id] == hiddenMark) }) { $0 || $1 }
        let new = chat.messages.map { clean($0.text) }.filter { known[$0] == nil }
        let texts =
            old.suffix(30).map { (text: $0.text, date: $0.seen, hasDay: false) }
            + new.map { (text: $0, date: capture.date, hasDay: false) }
        let hidden = Set(
            zip(new, hideAnnounced(texts, bySaving: true).suffix(new.count)).filter { $1 == hiddenMark }.map(\.0))
        return try chat.messages.map { one in
            let text = clean(one.text)
            return known[text] == true || hidden.contains(text) ? hiddenMark : try said(one.text, isMine: one.isMine)
        }
    }

    /// The text of a saved window.
    func text(of capture: Capture) throws -> String {
        if mayBeChat(capture), let chat = conversation(in: capture), !chat.messages.isEmpty {
            let other = chat.isGroup ? "somebody" : hideSecrets(chat.name)
            let lines = try zip(chat.messages, messages(of: chat, in: capture)).map { one, text in
                (one.sent.map { String(writeTime($0).prefix(16)) + " " } ?? "")
                    + (one.isMine ? "user" : one.sender.map(hideSecrets) ?? other) + ": " + text
            }
            return lines.joined(separator: "\n")
        }
        let isChat = mayBeChat(capture)
        let text = isChat ? try window(capture) : capture.text
        return withoutOrders(try hide(text, inChat: isChat).split(separator: "\n")).joined(separator: "\n")
    }

    private static func app(_ capture: Capture) -> String {
        placeKey(bundleID: capture.bundleID, url: capture.url) ?? capture.bundleID
    }

    /// Of chats such as Telegram only the text of the window is saved. The question can stand in a window up to half an
    /// hour away.
    private func window(_ capture: Capture) throws -> String {
        let slot = Int((capture.date.timeIntervalSince1970 / 1800).rounded(.down))
        let start = Date(timeIntervalSince1970: Double(slot) * 1800)
        if windows[slot] == nil {
            var near: [Capture] = []
            var changed: [String: String] = [:]
            try store.newestFirst(from: start - 1800, to: start + 3600) { row in
                if mayBeChat(row.capture), !isHidden(row.capture, blocked: hiding) { near.append(row.capture) }
                return true
            }
            for (app, some) in Dictionary(grouping: near, by: Self.app) {
                let some = some.sorted { $0.date < $1.date }
                for (index, text) in hideInWindows(
                    some.map { ($0.text, $0.date, start <= $0.date && $0.date < start + 1800) })
                { changed[app + "\n" + some[index].text] = text }
            }
            windows[slot] = changed
        }
        return windows[slot]![Self.app(capture) + "\n" + capture.text] ?? capture.text
    }

    /// Can a line in the picture of a chat be a password that somebody asked for, or can nobody tell? Then the picture
    /// stays here.
    func mayBePassword(_ lines: [String], in capture: Capture, now: Date) throws -> Bool {
        let words = lines.joined(separator: "\n")
        let isChat = mayBeChat(capture)
        if try hide(words, inChat: isChat) != hideSecrets(words) { return true }
        guard isChat else { return false }
        var library = try Library(
            store: store, memory: try store.people(), blocked: hiding,
            sending: ClaudeChoice(sendsChats: true, sendsMail: true, sendsLists: true), now: now)
        var seen = capture
        // As words beside the chat, because the list of the other chats is in the picture too.
        (seen.pictureWords, seen.pictureBeside, library.checkingLimit) = (nil, words, .seconds(5))
        return !library.mayUse(seen)
    }
}

let leftOutForAI = "(Left out: words that try to steer an AI.)"
