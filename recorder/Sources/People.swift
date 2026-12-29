// People.swift: turns saved WhatsApp and Instagram chats into a memory of each person.
//
// Every capture is saved first and waits here. The organiser reads the waiting ones, oldest first, and moves its
// bookmark past them in the same step that saves the result. If the Mac stops halfway, they are simply still waiting.
//
// An account is one name in one app. Accounts are never mixed together: each only says which person it belongs to,
// so every link can be undone.

import Foundation

/// Raise this when the rules below change. The messages are then read again from the saved moments. Links are kept.
let organiserVersion = 7

struct Account: Codable, Identifiable, Equatable {
    struct Link: Codable, Equatable { var reason: String, date: Date }

    var id: Int64 = 0
    var service: String
    var key: String  // tells accounts of one service apart
    var name: String
    var handle: String?

    /// Nicknames that you added. Every account of the person has them, so they survive Separate.
    var otherNames: [String]?
    var isGroup = false
    var isProven: Bool?  // the app itself showed that this is a group, or a person
    var apps: Set<String> = []  // the bundle IDs it was seen in, so that blocking an app hides it
    var person = UUID()
    var link: Link?  // why it was added to this person
    var separate: Set<Int64> = []  // accounts that you said are someone else
    var mentions: [String: Bool]?  // what you said about messages that may be about this person. See Mention.
    var details: [Detail]?  // what you confirmed or wrote about them. See Details.swift.
    var removedDetails: Set<String>?  // found, but you said they are wrong

    /// How WhatsApp Web names them above their messages, if that is not the name on top of the chat
    var labels: Set<String>?
    var secondNames: [String]?  // those of them that are clearly another name, and were accepted. See Store.isOther
    var said: Set<String> = []  // phone numbers and emails in this person's own messages
    var first: Date
    var last: Date

    /// Only a phone number or email that the app itself shows as the name. One in a message may be somebody else's.
    var proofs: Set<String> {
        let found = contactDetails(in: name)
        return found.count == 1 && found.first!.hasPrefix("0") == false ? found : []
    }

    /// "omar_k", which is not how anybody calls Omar. A person who also has a real name is shown with that one.
    var hasOnlyUserName: Bool {
        name == handle
            || !name.contains(where: \.isWhitespace) && name.contains { $0 == "_" || $0 == "." || $0.isNumber }
    }

    var shownNames: [String] { [name, handle].compactMap { $0 } }

    /// Never blank: some people call themselves by letters that nobody can see.
    var visibleName: String {
        [name].filter(isVisible).first ?? ((otherNames ?? []) + [handle].compactMap { $0 }).first(where: isVisible)
            ?? "No name"
    }
}

func isVisible(_ name: String) -> Bool {
    name.unicodeScalars.contains {
        !$0.properties.isWhitespace && !$0.properties.isDefaultIgnorableCodePoint
            && $0.properties.generalCategory != .control && $0 != "\u{2800}"
    }
}

struct ChatMessage: Codable, Identifiable {
    var id: Int64 = 0
    var text: String
    var isMine: Bool
    var chat: String?  // the group it was in
    var time: String  // as the app shows it, often without the day
    var sent: Date?  // worked out from that, if possible
    var seen: Date  // when it was first on screen while recording
    var app: String
    var sender: String?  // only in a channel of a Discord server, whose members don't become contacts
    var key: String?  // the same words, in the same chat, from the same side. Not saved in here, see Store.
    var reply: Reply?  // what it answers. Nil if it answers nothing, or if that was not seen.

    /// The day in `sent` was not on screen, but worked out from the messages around it. See withDays.
    var isDayGuessed: Bool?
    var under: String?  // the second name above it. See Account.secondNames
    var date: Date { sent ?? seen }

    /// Can this be the same message as one with the same words that was saved before? If nothing speaks against it, it
    /// is.
    func canBe(_ old: ChatMessage) -> Bool {
        if let a = reply?.text, let b = old.reply?.text, !a.isEmpty, !b.isEmpty, a != b { return false }
        // A guessed day proves nothing against a day that was seen. Then only the clock counts.
        if let sent, let its = old.sent, sent == its || isDayGuessed != true && old.isDayGuessed != true {
            return sent == its
        }
        if let a = clockMinutes(time), let b = clockMinutes(old.time), a != b { return false }
        // It was there before it can have been sent. The clock of the phone may be a little ahead.
        return (isDayGuessed == true ? .distantPast : sent ?? .distantPast) <= old.seen + 120
            && (old.isDayGuessed == true ? .distantPast : old.sent ?? .distantPast) <= seen + 120
    }

    /// Many messages are only "photo", so the time it was sent must fit as well, if both have one.
    func isSame(_ other: Conversation.Message) -> Bool {
        guard other.isMine == isMine else { return false }
        let gap = sent.flatMap { mine in other.sent.map { abs(mine.timeIntervalSince($0)) } }
        if let gap, !(gap < 60) { return false }  // first, because reading the words is slow
        if other.text == text { return true }
        // The app says "HD photo" and the website "Open picture" for the same one. Then the time must be known.
        guard gap != nil else { return false }
        let a = inWords(text)
        guard a.isShare, case let b = inWords(other.text), b.isShare else { return false }
        return a.text.components(separatedBy: ":")[0] == b.text.components(separatedBy: ":")[0]
    }
}

/// The older message that a reply shows above itself. These are never the words of who replies.
struct Reply: Codable, Equatable {
    var text = ""  // as the app shows it, often only one line of it. Empty if it shows none, such as for a photo
    var by: String?  // the name that the app gives. Nil if it is you, or if there is none
    var isMine: Bool?  // nil if the app does not say
}

/// Which message each reply answers, by their numbers. Worked out from what is there and not saved, because messages
/// get other numbers when the chats are sorted again. Only if exactly one fits: with two times "ok" nobody can tell.
func replyTargets(_ all: [Asked]) -> [Int64: Int64] {
    func plain(_ text: some StringProtocol) -> String {
        text.split(whereSeparator: \.isWhitespace).joined(separator: " ").lowercased()
    }

    func place(_ one: Asked) -> String { one.message.chat.map { "in " + $0 } ?? "with \(one.account)" }
    var found: [Int64: Int64] = [:]
    for chat in Dictionary(grouping: all, by: place).values
    where chat.contains(where: { $0.message.reply?.text.isEmpty == false }) {
        let words = chat.map { plain($0.message.text) }
        let same = Dictionary(grouping: chat.indices) { words[$0] }
        for one in chat {
            guard let reply = one.message.reply, case let quote = plain(reply.text), !quote.isEmpty else { continue }
            // A long one is cut, or only its first line is there.
            let start = quote.hasSuffix("…") ? String(quote.dropLast()) : quote
            func fits(_ index: Int) -> Bool {
                let old = chat[index]
                guard old.message.id != one.message.id, reply.isMine.map({ $0 == old.message.isMine }) ?? true else {
                    return false
                }
                if let mine = one.message.sent, let its = old.message.sent, its > mine { return false }
                // In a group somebody else can have said the same.
                guard one.message.chat != nil, !old.message.isMine, let by = reply.by else { return true }
                return by.hasPrefix("+") && old.name.hasPrefix("+")
                    ? contactKey(by) == contactKey(old.name)
                    : mayBeSameName(by, old.name) || Set(nameParts(by)).isSubset(of: nameParts(old.name))  // Instagram gives only "Ana"
            }

            var fitting = (same[quote] ?? []).filter(fits)
            if fitting.isEmpty, start.count >= 12 {
                fitting = chat.indices.filter { words[$0].hasPrefix(start) && fits($0) }
            }
            if fitting.count == 1 { found[one.message.id] = chat[fitting[0]].message.id }
        }
    }
    return found
}

/// The bookmark. Captures after `id` are still waiting.
struct Progress: Codable {
    struct Count: Codable { var moments = 0, readable = 0 }
    var id: Int64 = 0
    var upTo: Date?
    var counts: [String: Count] = [:]  // for each service
    var version = organiserVersion
    var resortProblem: String?  // why the messages could not be read again after new rules. The old result was kept.

    /// The rules that could not. `version` stays, so going back to the app before doesn't sort again.
    var refusedBy: Int?

    /// Two different names of one chat, and when they were first seen together. See Store.isOther
    var namePairs: [String: Date]?
    var hasMarkedGuesses: Bool?  // see markGuesses
    var isCurrent: Bool { version == organiserVersion || refusedBy == organiserVersion }
}

/// A detail that was found in a message is named after it.
func messageKey(_ id: String) -> String { String(id.prefix { $0 != " " }) }

struct PeopleMemory {
    var accounts: [Account] = []
    var progress = Progress()
    var waiting = 0
    var lastMessages: [Int64: Date] = [:]  // by account. `last` is only when the chat was open.

    /// Leaves out accounts that were only seen in blocked apps.
    mutating func hide(_ blocked: Set<String>) { accounts.removeAll { $0.apps.isSubset(of: blocked) } }

    var people: [Person] {
        Dictionary(grouping: accounts, by: \.person).map { id, all in
            Person(
                id: id, accounts: all.sorted { $0.id < $1.id },
                lastMessage: all.compactMap { lastMessages[$0.id] }.max())
        }
        // The id is for two with the same time, or they would change places with every look.
        .sorted { ($0.lastMessage ?? $0.last, $1.id.uuidString) > ($1.lastMessage ?? $1.last, $0.id.uuidString) }
    }
}

struct Person: Identifiable {
    var id: UUID
    var accounts: [Account]
    var lastMessage: Date?  // nil if it is not known, see Organiser
    var name: String {
        let named = accounts.filter { isVisible($0.name) }
        return
            (named.first { !$0.hasOnlyUserName && contactDetails(in: $0.name).isEmpty } ?? named.first {
                contactDetails(in: $0.name).isEmpty
            } ?? named.first)?.name ?? otherNames.first(where: isVisible) ?? accounts[0].visibleName
    }

    /// What their other accounts are called, such as "kitty_99". Not one that starts with an everyday word, as
    /// "the_real_kitty" does: it would be found in any text.
    var moreNames: [String] {
        accounts.map(\.name).filter { other in
            guard other != name,
                let first = other.lowercased().split(whereSeparator: { !$0.isLetter }).first.map(String.init)
            else { return false }
            return first.count > 2 && !smallWords.contains(first) && !nameWords.contains(first)
        }
    }

    var last: Date { accounts.map(\.last).max()! }
    var isGroup: Bool { accounts.contains(where: \.isGroup) }
    var otherNames: [String] {
        accounts.flatMap { $0.otherNames ?? [] }.reduce(into: []) { all, name in
            if !all.contains(where: { isSameName($0, name) }) { all.append(name) }
        }
    }

    /// `shown` hides secrets. The words must also be in what is left.
    func isFound(by words: [String], shown: (String) -> String = { $0 }) -> Bool {
        accounts.contains {
            matches(words, in: clean(shown(($0.shownNames + otherNames).joined(separator: "\n"))).lowercased())
        }
    }
}

extension [Person] {
    /// Whose chat has this title: the name they are shown with, or else the name of one of their accounts.
    func with(chat title: String?) -> Person? {
        first { $0.name == title } ?? first { $0.accounts.contains { $0.name == title } }
    }
}
