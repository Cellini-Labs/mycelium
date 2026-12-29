// Tables in answers, checked row by row.

import Foundation

/// The lines after "Table:", and the answer without them.
func takeTable(from said: inout String) -> (form: AnswerTable.Form, columns: [String], rows: [String])? {
    // "Topic | why" without "Rows:" above it. The first line is the answer, if it is not followed by more of them.
    if said.range(of: "(?m)^\\W*(Table|Timeline|Bars|Connections|Rows|Steps):", options: .regularExpression) == nil {
        let from = said.range(of: "Answer:", options: .backwards)?.upperBound ?? said.startIndex
        let row = "^[ \\t]*[-*•|]?[ \\t]*[^|\\n“”]{1,60} \\| [^\\n]*$"
        let all = said[from...].ranges(of: try! Regex("(?m)" + row))
        let text = said[from...].drop { $0.isWhitespace }
        if let first = all.first(where: { $0.lowerBound > text.startIndex }) ?? (all.count > 1 ? all.first : nil) {
            let begin = all.count > 1 ? all[0].lowerBound : first.lowerBound
            said.insert(contentsOf: "\nRows:\n", at: begin)
        }
    }
    guard
        let start = said.range(
            of: "(?m)^\\W*(Table|Timeline|Bars|Connections|Rows|Steps):|^\\W*(?=(Not clear|Probably not):)",
            options: .regularExpression)
    else { return nil }
    let word = said[start].filter(\.isLetter).lowercased()
    let form = word.isEmpty ? .rows : AnswerTable.Form(rawValue: word) ?? .table  // only those who are not clear
    var lines = said[start.upperBound...].split(whereSeparator: \.isNewline).map {
        $0.trimmingCharacters(in: CharacterSet(charactersIn: "| "))
    }
    .filter { $0.contains(where: \.isLetter) || $0.contains(where: \.isNumber) }
    said = String(said[..<start.lowerBound])
    // Said after it, and not a row.
    if let end = lines.firstIndex(where: {
        $0.hasPrefix("Answer:") || $0.hasPrefix("Meant:") || $0.hasPrefix("Told:") || $0.hasPrefix("Or:")
    }) {
        said += "\n" + lines[end...].joined(separator: "\n")
        lines = Array(lines[..<end])
    }
    if form == .rows { return lines.isEmpty ? nil : (form, ["Name", "Why"], lines) }
    if form == .steps {
        return lines.isEmpty
            ? nil
            : (form, ["Step"], lines.map { $0.replacing(#/^\d{1,2}[.):]? +/#, with: "").replacing("|", with: ", ") })
    }
    guard lines.count > 1 else { return nil }
    return (form, cells(lines[0]), Array(lines.dropFirst()))
}

func cells(_ line: String) -> [String] {
    line.split(separator: "|", omittingEmptySubsequences: false).map { $0.trimmingCharacters(in: .whitespaces) }
}

/// Each row has to name what it is from, and each cell may only have names and numbers that the results have. A cell
/// that has others is left empty, and so is a row without its first cell. `left` is how many of both.
// Known limit: a number from another row passes, as it does in a sentence. Hold each row against its own page if that
// turns up.
func checkedTable(
    _ written: (form: AnswerTable.Form, columns: [String], rows: [String]), _ question: Question, given: [String],
    isGuess: Bool, isWho: Bool, headline: String, _ library: Library
) -> (table: AnswerTable?, left: Int) {
    let mayCite = Set(
        given.flatMap { $0.matches(of: #/(?m)(?:^|, the last: |\(This answers )\[([mp]\d+)\]/#).map { String($0.1) } })
    let known = given.map { $0.replacingOccurrences(of: "\\[[mp]\\d+\\]", with: "[]", options: .regularExpression) }
    let all = known + known.map(thaiNumbers) + [question.text]
    let columns = written.columns.map(withoutIDs)
    let most = 60
    guard (1...6).contains(columns.count) else { return (nil, 0) }
    var table = AnswerTable(columns: columns, rows: [], form: written.form)
    var left = max(0, written.rows.count - most)
    for line in written.rows.prefix(most) {
        let cited = line.matches(of: #/\b[mp]\d+\b/#).map { String($0.0) }.filter(mayCite.contains)
        let told = cited.compactMap { library.message($0) }
        let aside = written.form == .rows ? asideOf(line) : nil
        var row = cells(withoutIDs(aside == nil ? line : String(line[line.index(after: line.firstIndex(of: ":")!)...])))
        if written.form == .rows {
            // Without ids at its end, or with a line between the words, it is still a row.
            if row.count > 2, !row.last!.contains(where: \.isLetter) { row.removeLast() }
            row = [row[0], row.dropFirst().filter { !$0.isEmpty }.joined(separator: ", ")]
            row[1] = row[1].trimmingCharacters(in: CharacterSet(charactersIn: ". "))
        }
        // The ids in a column of their own.
        if row.count == columns.count + 1,
            row.last!.allSatisfy({ !$0.isLetter }) || row.last!.wholeMatch(of: #/[mp\d,; ]+/#) != nil
        {
            row.removeLast()
        }
        let text = row.joined(separator: ", ")
        let isSure =
            [text, row.joined(separator: " ")].contains { library.proof($0, told, question.text) == .sure }
            && !mixesOwners(text, told.map(\.message))
        // The time of an app comes from all that was open in it, and has no id.
        let isAppTime = known.contains { $0.contains(appTimesTitle) } && row.dropFirst().contains(where: hasDuration)
        guard !cited.isEmpty || written.form == .rows || isAppTime, row.count == columns.count,
            isSure || library.isSending,
            !(isGuess && text.range(of: privateMatters, options: [.regularExpression, .caseInsensitive]) != nil)
        else {
            left += 1
            continue
        }
        // "Rex | yes" from "i got rejected": then the last cell has what was written.
        let claim =
            (isWho && written.form == .rows
                || row.dropFirst().contains {
                    $0.range(
                        of: "^(yes|in|got|made it|accepted|selected|true|✓|✅)",
                        options: [.regularExpression, .caseInsensitive]) != nil
                } ? "Yes: " : "") + text
        let own = library.isSending ? library.denier(claim, told, question.text)?.words : nil
        // The first word of a sentence is not looked at, and here it can be the name.
        let isKnown = row.map {
            claudeKnows("The " + $0.prefix(1).lowercased() + $0.dropFirst(), in: all)
                && claudeKnows("The " + (isPlain($0) ? "" : $0), in: all)
        }
        // Only a nickname, in brackets.
        if let only = row[0].wholeMatch(of: #/\((.+)\)/#) { row[0] = String(only.1) }
        guard isKnown[0], !row[0].isEmpty else {
            left += 1
            continue
        }
        if written.form == .rows, aside == nil, library.isSending,
            cited.isEmpty || row[1].lowercased().hasPrefix("you told me"), let told = library.wasTold(row[0])
        {
            table.rows.append(.init(cells: [row[0], told], evidence: nil))
            continue
        }
        // A point in time without what happened, or a line to nothing, says nothing.
        guard [.table, .rows].contains(written.form) || !isKnown.contains(false) else {
            left += 1
            continue
        }
        left += isKnown.filter { !$0 }.count
        var item = cited.first.flatMap(library.evidence)
        if item?.isMessage == false { item!.proof = library.proof(of: text, in: cited[0])?.line }
        if let aside {
            let one = AnswerTable.Row(cells: zip(row, isKnown).map { $1 ? $0 : "" }, evidence: item)
            if aside == "not clear" { table.unclear.append(one) } else { table.unlikely.append(one) }
            continue
        }
        // Their own words say no: then it is not one of them.
        if let own, isWho, written.form == .rows {
            table.unclear.append(
                .init(
                    cells: [
                        row[0],
                        "\(own.message.isMine ? "you" : own.name) wrote “\(clean(own.message.text).prefix(80))”",
                    ], evidence: messageEvidence(own)))
            continue
        }
        if written.form == .rows, own == nil, !row[1].isEmpty, !isOpinion(text),
            case let agreed = agree(cited, on: row[0], in: text, library), agreed != true
        {
            let proof = [text, row.joined(separator: " ")].map { library.proof($0, told, question.text) }
            let doubt =
                agreed == false || cited.isEmpty || mixesOwners(text, told.map(\.message))
                    || library.saysNotWhat(claim, told, question.text) != nil || !proof.contains { $0 != .no }
                ? " (maybe)" : proof.contains(.sure) ? "" : " (probably)"
            row[1] += doubt
        } else if written.form == .rows {
            if let own { row[1] = "“\(clean(own.message.text).prefix(80))”" }
        } else if let own {
            row[row.count - 1] = "“\(clean(own.message.text).prefix(80))”"
        } else if !isSure || library.isSending && library.saysNotWhat(claim, told, question.text) != nil,
            !isOpinion(text), !row.last!.isEmpty
        {
            row[row.count - 1] += " (maybe)"
        }
        // What was read from a picture can be wrong, and does not say who wrote it.
        if isWho, written.form == .rows, isOnlyInPicture(row[0], cited, library) {
            row[1] =
                inPicture
                + (row[1].isEmpty || !isKnown[1]
                    ? ""
                    : ": "
                        + row[1].replacingOccurrences(
                            of: " \\((maybe|probably)\\)$|^(?i:(seen )?in a saved picture)[:,]? ?", with: "",
                            options: .regularExpression)) + " (maybe)"
            table.rows.append(.init(cells: row, evidence: item))
            continue
        }
        table.rows.append(.init(cells: zip(row, isKnown).map { $1 ? $0 : "" }, evidence: item))
    }
    // Nobody stands in two places.
    var seen = Set(table.rows.map { $0.cells[0].lowercased() })
    table.unclear.removeAll { !seen.insert($0.cells[0].lowercased()).inserted }
    table.unlikely.removeAll { !seen.insert($0.cells[0].lowercased()).inserted }
    if table.form == .connections { table = table.connected(to: question.text + "\n" + headline) }
    return (table.rows.isEmpty && table.unclear.isEmpty && table.unlikely.isEmpty ? nil : table, left)
}

/// The first number of a line changed from `old` to `new`, if it is that one. Not in a quote or a time.
func withCount(_ line: String, _ old: Int, _ new: Int) -> String? {
    let words = [
        "zero", "one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten", "eleven", "twelve",
    ]
    let any = "(?i)(?<![\\p{L}\\d:.,“])(\\d+|" + words.dropFirst(2).joined(separator: "|") + ")(?![\\p{L}\\d:.])"
    guard let found = line.range(of: any, options: .regularExpression), case let text = line[found].lowercased(),
        Int(text) ?? words.firstIndex(of: text) == old, new > 1 || !line[found.upperBound...].hasPrefix(" ")
    else { return nil }
    let word = Int(text) == nil && words.indices.contains(new) ? words[new] : "\(new)"
    return line.replacingCharacters(
        in: found, with: line[found].first!.isUppercase ? word.prefix(1).uppercased() + word.dropFirst() : word)
}
