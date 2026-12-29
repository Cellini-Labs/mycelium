// ActivityMonitor.swift: a short record of what used the most, instead of a new copy of the whole table each time a
// number changes.

import AppKit
import ApplicationServices

/// What one tab of Activity Monitor shows at the top, with the processes of one app added up.
struct Usage {
    var tab: String
    var most: [(name: String, value: Double, count: Int)]

    private static let gigabyte = 1e9

    /// The tabs from left to right, the column that each is about, and from which number on an app is heavy.
    static let tabs: [(name: String, column: String, heavy: Double)] = [
        ("CPU", "CPUUsage", 50), ("Memory", "anonymousMemory", 4 * gigabyte), ("Energy", "PowerScore", 50),
        ("Disk", "bytesWritten", .infinity), ("Network", "txBytes", .infinity),
    ]

    init(tab: String, rows: [(name: String, value: String)]) {
        self.tab = tab
        // "Google Chrome Helper (Renderer)" is a part of Google Chrome.
        let parts = rows.compactMap { row in
            usageNumber(row.value).map {
                (
                    clean(row.name).replacingOccurrences(
                        of: " Helper( \\(.*\\))?$", with: "", options: .regularExpression), $0
                )
            }
        }
        most = Dictionary(grouping: parts, by: \.0).map { ($0.key, $0.value.reduce(0) { $0 + $1.1 }, $0.value.count) }
            .filter { !$0.0.isEmpty && $0.1 > 0 }
            .sorted { ($0.1, $1.0) > ($1.1, $0.0) }.prefix(5).map { ($0.0, $0.1, $0.2) }
    }

    var text: String {
        func say(_ value: Double) -> String {
            switch tab {
            case "CPU": String(format: "%.1f%%", value)
            case "Energy": String(format: "energy impact %.1f", value)
            default:
                (value >= 1e9 ? String(format: "%.1f GB", value / 1e9) : String(format: "%.0f MB", value / 1e6))
                    + (tab == "Disk" ? " written" : tab == "Network" ? " sent" : "")
            }
        }
        return
            (["Used the most, \(tab):"]
            + most.map { "\($0.name): \(say($0.value))" + ($0.count > 1 ? " in \($0.count) processes" : "") }).joined(
                separator: "\n")
    }

    var heavy: Set<String> {
        Set(most.filter { $0.value >= Self.tabs.first { $0.name == tab }?.heavy ?? .infinity }.map(\.name))
    }
}

/// "85.3", "1,234.5", "1,24 GB" or "512 KB". Nil if it is no number.
func usageNumber(_ text: String) -> Double? {
    guard let found = clean(text).wholeMatch(of: #/([\d.,]+) ?(bytes|[KMGT]B)?( .*)?/#) else { return nil }
    var digits = String(found.1).replacingOccurrences(of: ",", with: ".")
    // Three digits after the last mark are thousands, as in "9,104".
    if let mark = digits.lastIndex(of: ".") {
        let end = digits[digits.index(after: mark)...]
        digits = digits[..<mark].replacingOccurrences(of: ".", with: "") + (end.count == 3 ? "" : ".") + end
    }
    return Double(digits).map { $0 * (["KB": 1e3, "MB": 1e6, "GB": 1e9, "TB": 1e12][String(found.2 ?? "")] ?? 1) }
}

/// Each tab is saved once in 10 minutes, and in between only when an app gets heavy that was not in it yet.
struct UsageLog {
    private var last: [String: (date: Date, heavy: Set<String>)] = [:]

    func isNew(_ use: Usage, now: Date = Date()) -> Bool {
        guard let old = last[use.tab], (0..<600).contains(now.timeIntervalSince(old.date)) else { return true }
        return !use.heavy.isSubset(of: old.heavy)
    }

    mutating func saved(_ use: Usage, now: Date = Date()) {
        let old = last[use.tab].flatMap { (0..<600).contains(now.timeIntervalSince($0.date)) ? $0 : nil }
        last[use.tab] = (old?.date ?? now, use.heavy.union(old?.heavy ?? []))
    }
}

/// Nil if this is another window, such as the one about a single process. That one is read like any window.
func readUsage(_ window: AXUIElement) -> WindowText? {
    var table: AXUIElement?
    var chosen: Int?
    var waiting = [window]
    var visited = 0
    while let element = waiting.popLast(), visited < 200, table == nil || chosen == nil {
        visited += 1
        let children = attribute(element, kAXChildrenAttribute) as? [AXUIElement] ?? []
        switch attribute(element, kAXRoleAttribute) as? String {
        case kAXOutlineRole: table = element
        case kAXRadioGroupRole where children.count == Usage.tabs.count:
            chosen = children.firstIndex { (attribute($0, kAXValueAttribute) as? NSNumber)?.intValue == 1 }
        default: waiting += children
        }
    }
    guard let table, let chosen, let columns = attribute(table, kAXColumnsAttribute) as? [AXUIElement],
        let rows = attribute(table, kAXRowsAttribute) as? [AXUIElement]
    else { return nil }
    let names = columns.map { attribute($0, kAXIdentifierAttribute) as? String ?? "" }
    let tab = Usage.tabs[chosen]
    guard let name = names.firstIndex(where: { ["Command", "Name"].contains($0) }),
        let value = names.firstIndex(of: tab.column)
    else { return nil }
    let buttons =
        attribute(table, kAXHeaderAttribute).flatMap {
            CFGetTypeID($0) == AXUIElementGetTypeID()
                ? attribute($0 as! AXUIElement, kAXChildrenAttribute) as? [AXUIElement] : nil
        } ?? []
    let isSorted =
        value < buttons.count
        && attribute(buttons[value], kAXSortDirectionAttribute) as? String == kAXDescendingSortDirectionValue
    // Reading all of the 900 rows takes half a second, and the first 60 hold all that counts if they are sorted by it.
    // Known limit: with more than 60 processes of one app, its smallest ones are not added.
    let start = Date()
    let found = rows.prefix(isSorted ? 60 : rows.count).compactMap { row -> (name: String, value: String)? in
        guard Date().timeIntervalSince(start) < maxSeconds,
            let cells = attribute(row, kAXChildrenAttribute) as? [AXUIElement], cells.count > max(name, value)
        else { return nil }
        // In Energy the processes of an app stand below it, and are in its number already.
        if tab.name == "Energy", (attribute(row, kAXDisclosureLevelAttribute) as? NSNumber)?.intValue ?? 0 > 0 {
            return nil
        }
        return (attribute(cells[name], kAXValueAttribute) as? String).flatMap { name in
            (attribute(cells[value], kAXValueAttribute) as? String).map { (name, $0) }
        }
    }
    let use = Usage(tab: tab.name, rows: found)
    return use.most.isEmpty ? nil : WindowText(text: use.text, usage: use)
}
