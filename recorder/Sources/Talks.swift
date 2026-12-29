// Talks.swift: cuts chats into pieces, so that a talk about a trip can be in the topic of that trip.
//
// A single short message says too little. A piece is what was written in one chat without a break of an hour, at most
// 30 messages.
// An AI reads it without the names of who wrote, and only while Save chats is on. Claude gets it only while you include
// chats.

import Foundation

struct Talk: Identifiable, Sendable {
    var id: Int64  // of its first message
    var account: Int64
    var chat: String?  // the group
    var app: String
    var start: Date, end: Date
    var messages: [ChatMessage]
    var hidden: [String]  // their words, after passwords were looked for in the whole chat

    /// When all of it was written, at the earliest. A day that is not known for sure can be any day.
    var begin: Date {
        messages.map { one in one.sent != nil && one.isDayGuessed != true ? min(one.date, one.seen) : .distantPast }
            .min()!
    }

    /// What an AI reads. Nil if that is too little to tell what it is about.
    var sortingText: String? {
        // Each is checked whole, before it is cut.
        let texts = hidden.map { hideSecrets($0).split(whereSeparator: \.isNewline).joined(separator: " ").prefix(200) }
        let text = String(hideSecrets(texts.joined(separator: "\n")).prefix(1500))
        return text.filter(\.isLetter).count < 15 ? nil : text + "\n" + (appNames[app] ?? "Chat") + " chat"
    }
}

private let appNames = ["net.whatsapp.WhatsApp": "WhatsApp", "com.hnc.Discord": "Discord"]
let mostInTalk = 30
let talkBreak = 3600.0

/// After so many seconds of silence a piece is sorted as it stands. When it is over, it is sorted once more, if it grew
/// by half since then.
let shortBreak = 300.0
func hasGrown(_ count: Int, since read: Int?) -> Bool { read.map { count * 2 >= $0 * 3 } ?? true }

/// The words of one chat, without likely passwords. The question can be in another piece than its answer, so this comes
/// before cutting.
/// Both ways as for Ask: by date, and by when they were saved.
private func hidePasswords(_ all: [ChatMessage]) -> [String] {
    func hasDay(_ one: ChatMessage) -> Bool { one.sent != nil && one.isDayGuessed != true }
    var texts = all.map { clean($0.text) }
    let old = all.indices.filter { hasDay(all[$0]) }
    let saved = all.indices.sorted { all[$0].id < all[$1].id }
    let byDate = hideAnnounced(old.map { (texts[$0], all[$0].date, true) })
    let bySaving = hideAnnounced(saved.map { (texts[$0], all[$0].seen, hasDay(all[$0])) }, bySaving: true)
    for (place, text) in Array(zip(old, byDate)) + Array(zip(saved, bySaving)) where text == hiddenMark {
        texts[place] = text
    }
    return texts
}

/// In a group, every writer has an account of their own.
private func byChat(_ messages: [(account: Int64, message: ChatMessage)]) -> [[(account: Int64, message: ChatMessage)]]
{
    Dictionary(grouping: messages) {
        $0.message.app + "\n" + ($0.message.chat.map { "group " + $0 } ?? "\($0.account)")
    }.values
        .map { $0.sorted { ($0.message.date, $0.message.id) < ($1.message.date, $1.message.id) } }
}

/// The words of each message by its number, without likely passwords. It needs all messages of a chat.
func hiddenWords(of messages: [(account: Int64, message: ChatMessage)]) -> [Int64: String] {
    byChat(messages).reduce(into: [:]) { found, all in
        for (one, text) in zip(all, hidePasswords(all.map(\.message))) { found[one.message.id] = text }
    }
}

/// The pieces of every chat, the newest first. `messages` can be in any order.
func cutTalks(_ messages: [(account: Int64, message: ChatMessage)]) -> [Talk] {
    byChat(messages).flatMap { all in
        var talks: [Talk] = []
        for ((account, message), text) in zip(all, hidePasswords(all.map(\.message))) {
            if let last = talks.last, last.messages.count < mostInTalk,
                message.date.timeIntervalSince(last.end) < talkBreak
            {
                talks[talks.count - 1].messages.append(message)
                talks[talks.count - 1].hidden.append(text)
                talks[talks.count - 1].end = message.date
            } else {
                talks.append(
                    Talk(
                        id: message.id, account: account, chat: message.chat, app: message.app, start: message.date,
                        end: message.date, messages: [message], hidden: [text]))
            }
        }
        return talks
    }.sorted { ($0.end, $0.id) > ($1.end, $1.id) }
}

/// A piece that no AI has read yet, or that has to be sorted again.
struct WaitingTalk: Sendable {
    var item: SortItem, isOld: Bool
    var isUnsorted = true  // it has no topic at all, also not from the small AI
    var isGuess = false, isWeak = false  // see Homeless
}
