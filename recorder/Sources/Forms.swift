// Forms.swift: draws the answer as a timeline, bars or a diagram. The model only gives the rows, and each was checked
// and opens what it is from.

import SwiftUI

/// "2h 10m", "45 min", "1,250" or "$12.50" as one number, and what it counts. Nil if it has none, or if it is not
/// clear.
func amount(_ text: String) -> (value: Double, unit: String)? {
    let text = text.lowercased().replacing(#/(\d),(\d{3})/#) { "\($0.1)\($0.2)" }.trimmingCharacters(in: .whitespaces)
    let time = text.matches(of: #/(\d+(?:\.\d+)?) ?(d|days?|h|hrs?|hours?|m|mins?|minutes?|s|secs?|seconds?)\b/#)
    if !time.isEmpty,
        text.replacing(
            #/(\d+(?:\.\d+)?) ?(d|days?|h|hrs?|hours?|m|mins?|minutes?|s|secs?|seconds?)\b|and|about|[ ,~]/#, with: ""
        ).isEmpty
    {
        return (
            time.reduce(0) {
                $0 + (Double($1.1) ?? 0)
                    * ($1.2.hasPrefix("d") ? 86_400 : $1.2.hasPrefix("h") ? 3600 : $1.2.hasPrefix("m") ? 60 : 1)
            }, "a length of time"
        )  // "3 times" counts something else
    }
    let numbers = text.matches(of: #/\d+(?:\.\d+)?/#)
    guard numbers.count == 1, let value = Double(numbers[0].0) else { return nil }
    let unit = text.replacing(#/\d+(?:\.\d+)?/#, with: "").replacing(#/^about |^~/#, with: "").trimmingCharacters(
        in: .whitespaces)
    return (value, unit.count > 3 && unit.hasSuffix("s") ? String(unit.dropLast()) : unit)
}

/// The people and things of a diagram, in columns: the one with the most connections, then what is connected to it, and
/// so on.
struct Diagram {
    struct Node: Identifiable {
        var name: String, how: String, evidence: Evidence?
        var id: String { name.lowercased() }
    }

    var columns: [[Node]] = [], lines: [(from: String, to: String)] = []
}

extension AnswerTable {
    /// The form it can be drawn in. What does not fit one is a table, so that nothing is lost.
    var drawn: Form {
        switch form {
        case .table: .table
        case .timeline:
            columns.count == 2 && rows.count > 1 && rows.allSatisfy { !$0.cells[1].isEmpty } ? .timeline : .table
        case .bars: amounts == nil ? .table : .bars
        case .connections: diagram == nil ? .table : .connections
        case .rows: .rows
        case .steps: .steps
        }
    }

    /// Said under a table that was to be a drawing.
    var whyTable: String? {
        guard form != .table, drawn == .table else { return nil }
        return switch form {
        case .bars: "This is a table and not bars, because not every row has one amount of the same kind."
        case .timeline:
            "This is a table and not a timeline, because that needs at least two rows, each with only a time and what happened."
        default:
            "This is a table and not a diagram, because not everything in it is connected, or it is too much to draw clearly."
        }
    }

    /// Only what has to do with the question: each line is at most one step away from somebody or something named in
    /// it. If none is named, all stay.
    func connected(to text: String) -> AnswerTable {
        let text = text.lowercased()
        func isNamed(_ name: String) -> Bool {
            name.split { !$0.isLetter && !$0.isNumber }.contains {
                ($0.count > 2 || $0.count == 2 && $0.first!.isUppercase) && !smallWords.contains($0.lowercased())
                    && text.range(
                        of: "(?<![\\p{L}\\p{N}])\($0.lowercased())(?![\\p{L}\\p{N}])", options: .regularExpression)
                        != nil
            }
        }

        func ends(_ row: Row) -> [String] { [row.cells[0], row.cells[2]] }
        func low(_ row: Row) -> [String] { ends(row).map { $0.lowercased() } }
        guard columns.count == 3 else { return self }
        let named = Set(rows.flatMap(ends).filter(isNamed).map { $0.lowercased() })
        let near = named.union(rows.map(low).filter { !named.isDisjoint(with: $0) }.joined())
        var kept = self
        if !named.isEmpty { kept.rows.removeAll { near.isDisjoint(with: low($0)) } }
        return kept
    }

    /// Nil if one has no number, or if they count different things.
    var amounts: [Double]? {
        let found = rows.compactMap { $0.cells.count == 2 ? amount($0.cells[1]) : nil }
        guard columns.count == 2, rows.count > 1, found.count == rows.count, Set(found.map(\.unit)).count == 1,
            found.contains(where: { $0.value > 0 })
        else { return nil }
        return found.map(\.value)
    }

    /// Nil if a cell is missing, if there are too many to read, or if it does not hang together.
    var diagram: Diagram? {
        guard columns.count == 3, !rows.isEmpty,
            rows.allSatisfy({
                !$0.cells[0].isEmpty && !$0.cells[2].isEmpty && $0.cells[0].lowercased() != $0.cells[2].lowercased()
            })
        else { return nil }
        var names: [String: String] = [:]
        var order: [String] = []
        for name in rows.flatMap({ [$0.cells[0], $0.cells[2]] }) where names[name.lowercased()] == nil {
            names[name.lowercased()] = name
            order.append(name.lowercased())
        }

        func touching(_ id: String) -> [Row] {
            rows.filter { $0.cells[0].lowercased() == id || $0.cells[2].lowercased() == id }
        }
        guard order.count <= 24, var middle = order.first else { return nil }
        for id in order where touching(id).count > touching(middle).count { middle = id }
        var found = Diagram(columns: [[.init(name: names[middle]!, how: "", evidence: touching(middle)[0].evidence)]])
        var seen: Set = [middle]
        var next = [middle]
        while !next.isEmpty {
            var column: [Diagram.Node] = []
            for id in next {
                for row in touching(id) {
                    let isFrom = row.cells[0].lowercased() == id
                    let other = (isFrom ? row.cells[2] : row.cells[0]).lowercased()
                    let how =
                        row.cells[1].isEmpty
                        ? "" : isFrom ? row.cells.joined(separator: " ") : "\(row.cells[1]) \(row.cells[2])"
                    if let place = column.firstIndex(where: { $0.id == other }) {
                        if !how.isEmpty, !column[place].how.contains(how) {
                            column[place].how += (column[place].how.isEmpty ? "" : ", ") + how
                        }
                    } else if seen.insert(other).inserted {
                        column.append(.init(name: names[other]!, how: how, evidence: row.evidence))
                    }
                }
            }
            if !column.isEmpty { found.columns.append(column) }
            next = column.map(\.id)
        }
        guard seen.count == order.count, found.columns.count <= 4 else { return nil }
        // Two in the same column are said in words only by a table.
        let places = Dictionary(
            uniqueKeysWithValues: found.columns.enumerated().flatMap { index, column in column.map { ($0.id, index) } })
        for row in rows {
            let a = row.cells[0].lowercased()
            let b = row.cells[2].lowercased()
            guard places[a] != places[b] else { return nil }
            found.lines.append(places[a]! < places[b]! ? (a, b) : (b, a))
        }
        return found
    }
}

/// The answer in one large line, at most two short sentences below it, and what waits behind "Show more".
func inParts(_ text: String) -> (first: String, below: String, more: String) {
    var parts = text.replacingOccurrences(
        of: "(?<=[.!?])\\s+(?=[\\p{Lu}\\d“])", with: "\n", options: .regularExpression
    ).split(separator: "\n").map(String.init)
    guard !parts.isEmpty else { return ("", "", "") }
    let first = parts.removeFirst()
    let room = 180
    var count = 0
    while count < min(2, parts.count), parts.prefix(count + 1).reduce(0, { $0 + $1.count }) <= room { count += 1 }
    return (first, parts.prefix(count).joined(separator: " "), parts.dropFirst(count).joined(separator: "\n"))
}

struct AnswerFormView: View {
    let table: AnswerTable
    var isWhole = true  // long reasons too
    let open: (Evidence) -> Void

    var body: some View {
        switch table.drawn {
        case .table: AnswerTableView(table: table, open: open)
        case .timeline: timeline
        case .bars: bars(table.amounts ?? [])
        case .connections: DiagramView(diagram: table.diagram ?? Diagram(), open: open)
        case .rows: rows
        case .steps: steps
        }
    }

    private func button(_ row: AnswerTable.Row, @ViewBuilder _ label: () -> some View) -> some View {
        Button {
            if let item = row.evidence { open(item) }
        } label: {
            label().contentShape(Rectangle())
        }.buttonStyle(RowButton()).disabled(row.evidence == nil)
            .accessibilityLabel(row.cells.filter { !$0.isEmpty }.joined(separator: ", ")).accessibilityHint(
                "Shows where this comes from")
    }

    private var rows: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(table.rows.enumerated()), id: \.offset) { place, row in
                if place > 0 { Divider() }
                button(row) {
                    if row.cells[1].isEmpty {
                        name(row).frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 14)
                    } else {
                        ViewThatFits(in: .horizontal) {
                            HStack(alignment: .firstTextBaseline, spacing: 24) {
                                name(row).frame(width: 190, alignment: .leading)
                                why(row).frame(minWidth: 260, maxWidth: .infinity, alignment: .leading)
                            }
                            VStack(alignment: .leading, spacing: 6) {
                                name(row)
                                why(row)
                            }.frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .padding(.vertical, 14)
                    }
                }
            }
        }
        .frame(maxWidth: 780, alignment: .leading)
    }

    private func name(_ row: AnswerTable.Row) -> some View {
        Text(row.cells[0]).type(16, .semibold).multilineTextAlignment(.leading)
    }

    private func why(_ row: AnswerTable.Row) -> some View {
        Text(row.cells[1]).type(15).foregroundStyle(Color.quiet).lineSpacing(5).lineLimit(isWhole ? nil : 2)
            .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
    }

    private var steps: some View {
        VStack(alignment: .leading, spacing: 18) {
            ForEach(Array(table.rows.enumerated()), id: \.offset) { place, row in
                button(row) {
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        Text("\(place + 1)").type(15, .semibold).foregroundStyle(.accent).monospacedDigit().frame(
                            width: 24, alignment: .trailing)
                        Text(row.cells[0]).type(15).lineSpacing(5).multilineTextAlignment(.leading).fixedSize(
                            horizontal: false, vertical: true
                        ).frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
        }
        .frame(maxWidth: 780, alignment: .leading)
    }

    private var timeline: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(table.rows.enumerated()), id: \.offset) { place, row in
                button(row) {
                    HStack(alignment: .top, spacing: 14) {
                        Text(row.cells[0].isEmpty ? "not known" : row.cells[0]).type(13).foregroundStyle(Color.quiet)
                            .multilineTextAlignment(.trailing).frame(width: 170, alignment: .trailing).padding(.top, 1)
                        Circle().fill(.accent).frame(width: 9, height: 9).padding(.top, 5)
                        Text(row.cells[1]).type(15).lineSpacing(5).multilineTextAlignment(.leading).fixedSize(
                            horizontal: false, vertical: true
                        ).frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(.bottom, 24)
                    .background(alignment: .topLeading) {
                        if place < table.rows.count - 1 {
                            Rectangle().fill(.accent.opacity(0.35)).frame(width: 1.5).padding(.leading, 187.75).padding(
                                .top, 9
                            ).padding(.bottom, -9)
                        }
                    }
                }
            }
        }
    }

    private func bars(_ amounts: [Double]) -> some View {
        let most = amounts.max() ?? 1
        return VStack(alignment: .leading, spacing: 16) {
            Text(table.columns.joined(separator: ", ")).type(12, .medium).foregroundStyle(Color.quiet)
                .accessibilityHidden(true)
            ForEach(Array(zip(table.rows, amounts).enumerated()), id: \.offset) { _, one in
                button(one.0) {
                    HStack(spacing: 14) {
                        Text(one.0.cells[0]).type(14).lineLimit(2).multilineTextAlignment(.leading).frame(
                            width: 170, alignment: .leading
                        ).help(one.0.cells[0])
                        GeometryReader { space in
                            RoundedRectangle(cornerRadius: 4, style: .continuous).fill(.accent).frame(
                                width: max(2, space.size.width * one.1 / most))
                        }
                        .frame(height: 16)
                        Text(one.0.cells[1]).type(14).foregroundStyle(Color.quiet).monospacedDigit().lineLimit(1).frame(
                            width: 90, alignment: .trailing)
                    }
                }
            }
        }
    }
}

private struct DiagramView: View {
    let diagram: Diagram
    let open: (Evidence) -> Void

    private struct Places: PreferenceKey {
        static let defaultValue: [String: Anchor<CGRect>] = [:]
        static func reduce(value: inout [String: Anchor<CGRect>], nextValue: () -> [String: Anchor<CGRect>]) {
            value.merge(nextValue()) { $1 }
        }
    }

    var body: some View {
        HStack(alignment: .center, spacing: 44) {
            ForEach(Array(diagram.columns.enumerated()), id: \.offset) { index, column in
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(column) { node in
                        Button {
                            if let item = node.evidence { open(item) }
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(node.name).type(index == 0 ? 17 : 14, .semibold).multilineTextAlignment(.leading)
                                if !node.how.isEmpty {
                                    Text(node.how).type(12).foregroundStyle(Color.quiet).multilineTextAlignment(
                                        .leading)
                                }
                            }
                            .padding(.horizontal, 12).padding(.vertical, 8).background(
                                .raised, in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                            ).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain).disabled(node.evidence == nil).accessibilityHint(
                            "Shows where this comes from"
                        )
                        .anchorPreference(key: Places.self, value: .bounds) { [node.id: $0] }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .backgroundPreferenceValue(Places.self) { places in
            GeometryReader { space in
                Path { path in
                    for line in diagram.lines {
                        guard let from = places[line.from].map({ space[$0] }),
                            let to = places[line.to].map({ space[$0] })
                        else { continue }
                        let start = CGPoint(x: from.maxX, y: from.midY)
                        let end = CGPoint(x: to.minX, y: to.midY)
                        let middle = (start.x + end.x) / 2
                        path.move(to: start)
                        path.addCurve(
                            to: end, control1: CGPoint(x: middle, y: start.y), control2: CGPoint(x: middle, y: end.y))
                    }
                }
                .stroke(.accent, lineWidth: 1.5)
            }
            .accessibilityHidden(true)
        }
    }
}
