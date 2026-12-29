// Answers that are pictures: photos, reels and screenshots.

import Foundation

// MARK: - Photos and reels

/// "As bars", "how long" and "a timeline of" ask for numbers or a drawing, not for a picture that was saved.
private let asksForForm =
    "\\bhow (long|much|many|often)\\b|\\b(as|in|into|with) (an? )?((bar|pie|line) )?(bars|charts?|graphs?|diagrams?|timelines?|tables?)\\b|\\b(bars|charts?|graphs?|diagrams?|timelines?|tables?) (of|for|with|about)\\b|\\b(show|give|make|draw)( me)? (an? |the )?((bar|pie|line) )?(bars|charts?|graphs?|diagrams?|timelines?|tables?)\\b"

/// "Show me the reel I sent Mina" asks for a picture and not for words. `isMine` is nil if it does not say who sent it.
func wantsToSee(_ text: String) -> (kind: String, isMine: Bool?, isMany: Bool, isInChat: Bool)? {
    let text = text.lowercased().replacingOccurrences(of: "’", with: "'")
    guard !has(asksForForm, text) else { return nil }
    let kinds = "(reel|clip|photo|pic|picture|image|video|vid|sticker|gif|post|cover|thumbnail|screenshot)(s?)"
    let start =
        "^\\W*((and|but|so|then|ok|also|yo|hey|bro|pls|please|now|can you|could you|can i|let me|i want to|i wanna) )*"
    // "What was the picture I sent" too, but not "what was the video I watched" or "what is the video call about".
    let asksWhich =
        has(
            start + "(what|which)( (was|is|were|are)|'?s)? ((the|that|this|those|these) )?([\\p{L}]+ )?\(kinds)\\b",
            text)
        && !has("\\b(watch\\w*|search\\w*)\\b|\\b\(kinds) (call|quality|editor|frame|office)s?\\b", text)
    guard
        asksWhich
            || has(
                start
                    + "(show|see|open|find|view|pull up|look at|what (was|is) (in|on)|what'?s (in|on))\\b.*\\b\(kinds)\\b",
                text)
    else { return nil }
    let kind =
        has("\\b(reel|clip)s?\\b", text)
        ? "reel"
        : has("\\b(video|vid)s?\\b", text)
            ? "video"
            : has("\\bstickers?\\b", text)
                ? "sticker"
                : has("\\bgifs?\\b", text) ? "GIF" : has("\\bposts?\\b", text) ? "post" : "photo"
    // Qwen writes the question out as "the picture you sent to Mina", or "the photo sent to Mina".
    let mine = has(
        "\\b(i|you)('ve)? (just |have |had |also )?(sent|send|shared?)\\b|\\b\(kinds) (sent|shared) (to|with) (?!(me|us)\\b)",
        text)
    let sent = has("\\b(sent|sends?|shared?)\\b", text)
    return (
        kind, mine ? true : sent ? false : nil,
        has("\\b(reel|clip|photo|pic|picture|image|video|vid|sticker|gif|post)s\\b", text),
        sent || has("\\bchats?\\b", text)
    )
}

/// The newest ones that fit, each with the saved picture that shows it best. `last` is the answer before: "the picture"
/// is the one it was about. If nothing like it was sent, `showsClosest` gives the chat itself, and else the answer is
/// nil.
func showPictures(
    _ question: Question, from all: [Asked], last: Answer? = nil, showsClosest: Bool = false,
    accounts: [Int64: Account], store: Store, hiding hidden: Set<String>, now: Date
) throws -> Answer? {
    guard let wanted = wantsToSee(question.text) else { return nil }
    let told = Set((last?.picked ?? []).compactMap { if case .message(_, let id) = $0.source { id } else { nil } })
    let before = all.filter { told.contains($0.message.id) }
    if let shown = try showPictures(
        question, wanted, of: before, accounts: accounts, store: store, hiding: hidden, now: now)
        ?? showPictures(question, wanted, of: all, accounts: accounts, store: store, hiding: hidden, now: now)
    {
        return shown
    }
    guard showsClosest, let one = before.first ?? all.first, let account = accounts[one.account] else { return nil }
    let (id, isLeftOut) = try store.closestPicture(to: one.message, account: account, hiding: hidden)
    var answer = Answer(question: question.text, isByRules: true, people: question.people, read: question)
    var item = messageEvidence(one)
    item.picture = id
    answer.picked = [item]
    answer.headline =
        "I found no \(wanted.kind) like that with \(one.name)."
        + (id == nil ? "" : " This is the closest picture of that chat, so it may not be the right one.")
    if id == nil { answer.notes = [noPicture(isLeftOut)] }
    return answer
}

private func noPicture(_ isLeftOut: Bool) -> String {
    "No picture of that chat is saved, so I can't show it."
        + (isLeftOut
            ? " Something in the window looked like a password, key or card number, so only the text was saved." : "")
}

func showPictures(
    _ question: Question, _ wanted: (kind: String, isMine: Bool?, isMany: Bool, isInChat: Bool), of all: [Asked],
    accounts: [Int64: Account], store: Store, hiding hidden: Set<String>, now: Date
) throws -> Answer? {
    let shares = all.filter {
        (wanted.isMine == nil || $0.message.isMine == wanted.isMine) && inWords($0.message.text).isShare
    }
    let kinds = [
        "reel": ["a reel"], "video": ["a video", "a reel"], "photo": ["a photo", "an image"],
        "post": ["a post", "a link"], "sticker": ["a sticker"], "GIF": ["a GIF"],
    ][wanted.kind]!
    var fits = shares.filter { one in kinds.contains { inWords(one.message.text).text.hasPrefix($0) } }
    // "The photo" can be a reel or a video, but never a place or a contact.
    if fits.isEmpty {
        fits = shares.filter { one in
            !["a location", "a contact", "a poll", "a document", "a voice", "an audio"].contains {
                inWords(one.message.text).text.hasPrefix($0)
            }
        }
    }
    let named = fits.filter { one in
        question.topic.contains {
            $0.count > 3 && !"reels clips photos pictures images videos stickers posts covers".contains($0)
                && inWords(one.message.text).text.lowercased().contains($0)
        }
    }
    if !named.isEmpty { fits = named }
    guard !fits.isEmpty else { return nil }

    var answer = Answer(question: question.text, isByRules: true, people: question.people, read: question)
    var isSure = true
    var isClose = false
    var missing = 0
    var isLeftOut = false
    let chosen = fits.prefix(wanted.isMany ? 3 : 1)
    for one in chosen {
        var item = messageEvidence(one)
        if let account = accounts[one.account] {
            // The text of a chat also has what is scrolled away, so the words in each picture tell which one shows it:
            // the name on a reel, or else the messages just above and below.
            var best = -1.0
            // The newest one that shows it. If none surely does, the first one, because the message was on screen when
            // it came.
            // Known limit: reads at most 20 pictures, about 5 seconds. Read more if a chat that is open all day hides
            // the right one.
            let all = try store.pictures(of: one.message, account: account, hiding: hidden)
            let some = all.count <= 20 ? all.reversed() : all.suffix(12).reversed() + all.prefix(8).reversed()
            for (id, chat) in some where best < 1 {
                func letters(_ text: String) -> String { text.lowercased().filter { $0.isLetter || $0.isNumber } }
                var clues: [String] = []
                if let author = inWords(one.message.text).text.firstMatch(of: #/^a (?:reel|post on X) by ([^:]+)/#) {
                    clues = [String(author.1)]
                } else if let place = chat.messages.lastIndex(where: one.message.isSame) {
                    clues = [place - 1, place + 1].filter(chat.messages.indices.contains).map { chat.messages[$0].text }
                        .filter { !inWords($0).isShare }
                }
                // With only photos around it, the time beside it is left.
                if clues.isEmpty, let time = one.message.time.matches(of: #/\d{1,2}[:.]\d\d/#).last {
                    clues = [String(time.0)]
                }
                clues = clues.map { String(letters($0).prefix(14)) }.filter { $0.count >= 3 }
                let words = letters(try store.image(id: id).map(readPicture)?.joined() ?? "")
                let score = clues.isEmpty ? 0 : Double(clues.filter(words.contains).count) / Double(clues.count)
                if score > best { (best, item.picture) = (score, id) }
            }
            if best <= 0 { item.picture = all.first?.id }
            if best < 1 { isSure = false }
            if item.picture == nil {
                (item.picture, isLeftOut) = try store.closestPicture(to: one.message, account: account, hiding: hidden)
                isClose = item.picture != nil
            }
        }
        if item.picture == nil { missing += 1 }
        answer.picked.append(item)
        answer.written.append(
            Written(
                text: String(whatWasSent(one, one.name).dropLast()) + " on \(dayAndMonth(one.message.date, now: now)).",
                messages: [one.message.id]))
    }
    answer.headline = answer.written.map(\.text).joined(separator: " ")
    if missing < chosen.count {
        answer.notes.append(
            isSure
                ? "This is how the chat looked on your screen."
                : isClose
                    ? "No saved picture surely shows it. This is the closest one of that chat, so it may not be the right one."
                    : "This is the chat window from that time. What you asked for may be scrolled out of view.")
    }
    if missing > 0 {
        answer.notes.append(chosen.count == 1 ? noPicture(isLeftOut) : "For \(missing) of these no picture is saved.")
    }
    if fits.count > chosen.count {
        answer.notes.append(
            "There \(fits.count - chosen.count == 1 ? "is 1 older one" : "are \(fits.count - chosen.count) older ones"). Add a day to see one of those."
        )
    }
    return answer
}
