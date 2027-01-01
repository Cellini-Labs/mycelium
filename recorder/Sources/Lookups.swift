// The lookups that Claude and Qwen may ask for, and what each one gives back.

import Foundation

// MARK: - Tools

/// Only if it may look in pictures.
let pictureTool: [String: Any] = {
    let inputs = [
        "words": "The words, with spaces between them.", "place": "The site or app, such as instagram.",
        "person": "A name.", "from": "First day, such as 2026-12-24.", "to": "Last day, such as 2026-12-24.",
    ]
    return [
        "type": "function",
        "function": [
            "name": "look_in_pictures",
            "description":
                "Reads the words in a few saved pictures of the screen. Use it if search does not find something that was on the screen beside the main text, such as a note, a menu or a side column, or if the user asks about screenshots. It takes some seconds, so give what you know: a site or app, a person or a day is needed. Calling it again reads the next ones.",
            "parameters": [
                "type": "object", "properties": inputs.mapValues { ["type": "string", "description": $0] },
                "required": ["words"],
            ] as [String: Any],
        ] as [String: Any],
    ]
}()

let lookupTools: [[String: Any]] = {
    func tool(_ name: String, _ description: String, _ inputs: [String: String], _ required: [String]) -> [String: Any]
    {
        let properties = inputs.mapValues {
            ["type": $0.hasPrefix("List") ? "array" : "string", "description": $0] as [String: Any]
        }
        .mapValues { $0["type"] as? String == "array" ? $0.merging(["items": ["type": "string"]]) { a, _ in a } : $0 }
        return [
            "type": "function",
            "function": [
                "name": name, "description": description,
                "parameters": ["type": "object", "properties": properties, "required": required],
            ],
        ]
    }
    let days = [
        "from": "First day, such as 2026-12-24. Leave out for any time.", "to": "Last day, such as 2026-12-24.",
    ]
    return [
        tool(
            "search",
            "Finds messages, pages, videos, web searches and windows that have any of the words. It only knows words and not their meaning, so give 3 to 8 single words that the text itself may use: for “who is ill” give “ill sick fever flu doctor bed”. What was opened is also found by its kind, such as “short”, “reel”, “story”, “post” or “video”. Say “opened”, and “watched” only if it was open for more than a few seconds.",
            days.merging([
                "words": "The words, with spaces between them.",
                "everybody":
                    "“yes” for “who …”: all chats and lists about it, and not only the best matches. Then give the words of the question.",
            ]) { $1 }, ["words"]),
        tool(
            "chat", "The newest messages with one person or group.",
            days.merging([
                "name": "The name of the person or group.",
                "about": "Only the talks about this person or thing, also old ones. Leave out for the newest messages.",
            ]) { $1 }, ["name"]),
        tool(
            "activity",
            "What was open and who the user wrote with in some days, the longest first. For one day, also a coming one, it gives what is written about that day.",
            days, ["from", "to"]),
        tool(
            "list",
            "Lists everything of one kind in some days, and not only the best matches, with how many there are and how long each was open. Use it for “what did I watch”, “everything I read”, “which shops”, “what did I work on” and “who did I talk to”.",
            days.merging([
                "what":
                    "One of: \(Listed.allCases.map(\.rawValue).joined(separator: ", ")). For only one kind of short video: reels, shorts or tiktoks. Also “messages sent” and “messages received”. Another word is looked for in the titles and texts.",
                "site": "Only on this website or in this app, such as youtube.com or Spotify.",
                "about": "Only what has one of these words, or this topic.",
                "with": "Only what was sent in the chat with this person or group.",
                "part": "2 for the next 60, and so on.",
            ]) { $1 }, ["what"]),
        tool(
            "open", "The whole text of a page, or the messages around a message.",
            ["id": "The id from a result, such as p3 or m12.", "about": "Words to look for in a long page."], ["id"]),
        tool(
            "add_time",
            "Adds up how long some pages or videos were open. For the time in a whole app or on a website use activity.",
            days.merging(["ids": "List of ids, such as p3."]) { $1 }, ["ids"]),
        tool(
            "count_days",
            "Counts the days between two days, or gives the day that is some days or weeks later. Never count days yourself.",
            [
                "from": "The first day, such as 2026-12-24.", "to": "The last day.",
                "plus": "Such as “10 days” or “6 weeks”, in place of “to”.",
            ], ["from"]),
    ]
}()

/// Everything the model sends is checked here, and a mistake is told in words, so that it can try again.
extension Library {
    /// "On 30 December" is the coming one, and not one of last year, before anything was saved.
    func days(_ first: String, _ last: String) -> (from: Date, to: Date) {
        let from = nearYear(first.trimmingCharacters(in: .whitespaces))
        let to = nearYear(last.trimmingCharacters(in: .whitespaces))
        return (readTime(from) ?? .distantPast, readTime(to, endOfDay: true) ?? .distantFuture)
    }
}

func lookUp(_ name: String, _ arguments: [String: Any], in library: Library) -> String {
    func text(_ key: String) -> String { (arguments[key] as? String ?? "").trimmingCharacters(in: .whitespaces) }
    for key in ["from", "to"] where !text(key).isEmpty && readTime(text(key)) == nil {
        return "“\(text(key))” is not a day. Write it like 2026-12-24."
    }

    var first = text("from")
    var last = text("to")
    if !first.isEmpty, !last.isEmpty, let a = readTime(first), let b = readTime(last, endOfDay: true), a >= b {
        swap(&first, &last)
    }
    let (from, to) = library.days(first, last)
    switch name {
    // What is planned for a coming day was written before it.
    case "search" where from > library.newest, "chat" where from > library.newest:
        return "Nothing was saved in that time. This is from before it:\n"
            + lookUp(name, arguments.filter { $0.key != "from" && $0.key != "to" }, in: library)
    case "search":
        if !text("everybody").isEmpty, let all = library.everyone(text("words"), from, to) { return all.text }
        return library.search(text("words"), from, to) + library.alike(text("words"), from, to)
    case "chat" where !text("toward").isEmpty:
        guard let one = library.people.first(where: { $0.name == text("name") }),
            let other = library.people.first(where: { $0.name == text("toward") })
        else { return "No such chat." }
        return library.viewText(of: one, about: other)
    case "chat": return library.chat(text("name"), about: text("about"), from, to)
    case "activity":
        return text("from").isEmpty
            ? "Give the first and the last day." : library.activity(from, text("to").isEmpty ? from + 86_400 : to)
    case "list":
        return library.listed(
            text("what"), on: text("site"), about: text("about"), with: text("with"), part: Int(text("part")) ?? 1,
            from, to)
    case "open": return library.open(text("id"), about: text("about"))
    case "add_time": return library.time(arguments["ids"] as? [String] ?? [], from, to)
    case "count_days":
        guard !text("from").isEmpty else { return "Give the first day." }
        func full(_ date: Date) -> String { date.formatted(english.weekday(.wide).day().month(.wide).year()) }
        let calendar = Calendar.current
        let first = calendar.startOfDay(for: readTime(text("from"))!)
        if let found = text("plus").firstMatch(of: #/^(-?\d{1,4}) ?(day|week)s?$/#), let count = Int(found.1),
            let day = calendar.date(byAdding: .day, value: count * (found.2 == "week" ? 7 : 1), to: first)
        {
            return "\(found.0) after \(full(first)) is \(full(day))."
        }
        guard let last = readTime(text("to")).map(calendar.startOfDay) else {
            return "Give “to”, or “plus” such as “6 weeks”."
        }
        let count = calendar.dateComponents([.day], from: first, to: last).day!
        return "From \(full(first)) to \(full(last)) is \(abs(count)) days\(count < 0 ? " back" : "")."
    default: return "There is no tool called \(name)."
    }
}
