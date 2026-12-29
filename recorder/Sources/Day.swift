// Day.swift: turns the visits and saved moments of one day into blocks, such as an hour of chess, and finds a place for
// each one on the film strip.

import Foundation

struct DayBlock: Identifiable, Equatable {
    struct Item: Identifiable, Equatable {
        var place: String  // see placeKey
        var placeName: String
        var title: String?
        var isChat = false
        var seconds = 0.0
        var id: String { place + "\n" + (title ?? "") }
        var name: String { title ?? placeName }
    }

    var category: Category
    var start: Date  // stays the same while the block grows, so it is also its name
    var end: Date
    var seconds = 0.0  // in front, with somebody at the Mac
    var items: [Item] = []  // the longest first
    var moments: [Moment] = []  // oldest first
    var shows: [Int64: String] = [:]  // which item the picture of a moment shows, as far as it is known
    var id: Date { start }

    /// The website or app with the most time, which can be many short videos. The longest first, as in `items`.
    var main: [Item] {
        let places = Dictionary(grouping: items, by: \.place).mapValues { $0.reduce(0) { $0 + $1.seconds } }
        let most = places.max { ($0.value, $1.key) < ($1.value, $0.key) }?.key
        return items.filter { $0.place == most }
    }

    /// The one thing there that it is named after, if it took most of the time.
    private var named: Item? {
        let all = main
        return all.first.flatMap { $0.seconds * 2 > all.reduce(0) { $0 + $1.seconds } ? $0 : nil }
    }

    /// Chats took most of the time there. Instagram has reels in the same place.
    private var isTalk: Bool {
        let all = main
        return all.reduce(0) { $0 + ($1.isChat ? $1.seconds : 0) } * 2 > all.reduce(0) { $0 + $1.seconds }
    }

    var title: String {
        let all = main
        guard let top = all.first else {
            return moments.first.map { activityName(title: $0.title) ?? $0.app } ?? category.rawValue
        }
        let people = all.filter { $0.isChat && $0.title != nil }.compactMap(\.title)
        if isTalk, !people.isEmpty { return "Chat with " + people.prefix(2).formatted(.list(type: .and)) }
        return named?.name ?? top.placeName
    }

    /// What one of its pictures shows, which is not always what took the most time.
    func shown(at index: Int) -> (title: String, placeName: String?, place: String?, seconds: Double) {
        guard let moment = moments[safe: index] else {
            return (title, main.first?.placeName, main.first?.place, seconds)
        }
        guard let item = items.first(where: { $0.id == shows[moment.id] }) else {
            return (
                activityName(title: moment.title) ?? moment.app, moment.app, moment.place, items.isEmpty ? seconds : 0
            )
        }
        return (
            item.isChat && item.title != nil ? "Chat with \(item.name)" : item.name, item.placeName, item.place,
            item.seconds
        )
    }

    /// The line under a picture on the film: what the block is named after, if the picture shows it. Otherwise only
    /// what it shows.
    func caption(at index: Int) -> (title: String, beside: String?, seconds: Double) {
        let one = shown(at: index)
        let all = main
        guard moments.indices.contains(index), let item = all.first(where: { $0.id == shows[moments[index].id] }),
            !isTalk, named == nil
        else { return (one.title, one.placeName, one.seconds) }
        return (title, item.title == nil ? nil : one.title, all.reduce(0) { $0 + $1.seconds })
    }

    /// The first picture of what it is named after.
    var opening: Int {
        let all = main.filter { $0.isChat == isTalk }
        let one = isTalk ? all.first { $0.title != nil } : named
        let ids = Set((one.map { [$0] } ?? all).map(\.id))
        return moments.firstIndex { ids.contains(shows[$0.id] ?? "") } ?? 0
    }
}

/// Visits one after the other in the same category are one block. Something shorter than two minutes in between, such
/// as a look at a chat, does not cut it in two: it is listed inside.
func dayBlocks(visits: [Visit], moments: [Moment], category: (Visit) -> Category) -> [DayBlock] {
    let pause = 10 * 60.0
    let short = 2 * 60.0
    var blocks: [DayBlock] = []
    func item(_ visit: Visit) -> DayBlock.Item {
        let title = visit.kind == .search ? visit.detail.map { "Searched for “\($0)”" } : visit.title
        return DayBlock.Item(
            place: visit.place, placeName: visit.placeName,
            title: title == visit.placeName || visit.kind == .chat && title == "Messages" ? nil : title,
            isChat: visit.kind == .chat)
    }

    func add(_ visit: Visit, to block: inout DayBlock) {
        let item = item(visit)
        let index =
            block.items.firstIndex { $0.id == item.id }
            ?? {
                block.items.append(item)
                return block.items.count - 1
            }()
        block.items[index].seconds += visit.seconds
        block.seconds += visit.seconds
        block.end = max(block.end, visit.end)
    }
    for visit in visits.sorted(by: { ($0.start, $0.id) < ($1.start, $1.id) }) {
        let kind = category(visit)
        if let last = blocks.last, visit.start.timeIntervalSince(last.end) <= pause,
            last.category == kind || visit.seconds < short
        {
            add(visit, to: &blocks[blocks.count - 1])
            continue
        }
        // Going back and forth between two pages makes their times overlap. A block starts where the one before it
        // ends.
        var block = DayBlock(category: kind, start: max(visit.start, blocks.last?.end ?? visit.start), end: visit.end)
        block.end = max(block.start, block.end)
        // The one before was only a short look, so this is what it belongs to.
        if let last = blocks.last, last.seconds < short, visit.start.timeIntervalSince(last.end) <= pause {
            block = last
            block.category = kind
            blocks.removeLast()
        }
        add(visit, to: &block)
        blocks.append(block)
    }
    // A moment is saved up to a minute before its visit is, and older days have no visits at all. No moment may get
    // lost.
    for moment in moments {
        if let index = blocks.lastIndex(where: { $0.start - 120 <= moment.date && moment.date <= $0.end + 120 }) {
            blocks[index].moments.append(moment)
        } else {
            let place = "app " + moment.bundleID
            let kind = Place(key: place, name: moment.app).category
            let after = blocks.firstIndex { $0.start > moment.date } ?? blocks.count
            if after > 0, blocks[after - 1].seconds == 0, blocks[after - 1].category == kind,
                moment.date.timeIntervalSince(blocks[after - 1].end) <= pause
            {
                blocks[after - 1].moments.append(moment)
                blocks[after - 1].end = moment.date
            } else {
                blocks.insert(
                    DayBlock(category: kind, start: moment.date, end: moment.date, moments: [moment]), at: after)
            }
        }
    }

    var names: [String: String?] = [:]  // many pictures have the same title
    for index in blocks.indices {
        blocks[index].items.sort { ($0.seconds, $1.id) > ($1.seconds, $0.id) }
        for moment in blocks[index].moments {
            // Visits can overlap, so the name in the window decides, and then the one that began last.
            let then = visits.filter {
                $0.start - 5 <= moment.date && moment.date <= $0.end + 5 && $0.app == moment.bundleID
                    && (moment.place == nil || $0.place == moment.place)
            }
            let name = names[moment.title] ?? activityName(title: moment.title)
            names[moment.title] = .some(name)
            // Without its place, a page of a browser could be anything that was open then.
            let isKnown = moment.place != nil || !showsWebsites(moment.bundleID)
            let found =
                then.last { $0.title != nil && $0.title == name }
                ?? (isKnown ? then.filter { $0.kind != .page || $0.title == nil }.max { $0.start < $1.start } : nil)
            blocks[index].shows[moment.id] = found.map { item($0).id }
        }
    }
    return blocks
}

/// Where each block lies on the film strip. More time is a wider piece, and a short one is still wide enough to click.
/// "x" is a point on the strip. The one under the red line decides which picture is large.
struct Strip: Equatable {
    var blocks: [DayBlock]
    private(set) var spots: [(x: Double, width: Double)] = []
    static let gap = 5.0, least = 54.0, pointsPerMinute = 5.0, edge = 20.0

    init(_ blocks: [DayBlock]) {
        self.blocks = blocks
        var x = 0.0
        for block in blocks {
            let width = max(
                max(block.seconds, block.end.timeIntervalSince(block.start)) / 60 * Self.pointsPerMinute, Self.least)
            spots.append((x, width))
            x += width + Self.gap
        }
    }

    var width: Double { spots.last.map { $0.x + $0.width } ?? 0 }

    /// The pictures of a block stand next to each other at equal distances, so that each one can be reached.
    func x(of moment: Int, in block: Int) -> Double {
        let spot = spots[block]
        let count = Double(max(blocks[block].moments.count, 1))
        return spot.x + Self.edge / 2 + (Double(moment) + 0.5) / count * (spot.width - Self.edge)
    }

    func block(at x: Double) -> Int { spots.lastIndex { $0.x - Self.gap / 2 <= x } ?? 0 }

    func moment(at x: Double, in block: Int) -> Int {
        let spot = spots[block]
        let count = blocks[block].moments.count
        return min(
            max(Int((x - spot.x - Self.edge / 2) / (spot.width - Self.edge) * Double(count)), 0), max(count - 1, 0))
    }

    /// The nearest place where a picture stands still.
    func rest(near x: Double) -> Double {
        guard !blocks.isEmpty else { return 0 }
        let block = block(at: x)
        return self.x(of: moment(at: x, in: block), in: block)
    }

    /// 2.0 is the third block, and 2.5 is halfway to the fourth. It only moves near the end of a block, so that a
    /// picture stays still while you go through the moments of one block.
    func place(at x: Double) -> Double {
        guard !blocks.isEmpty else { return 0 }
        let block = block(at: x)
        let reach = Self.edge / 2 + Self.gap / 2
        func step(_ border: Double) -> Double {
            let k = min(max((x - border + reach) / (2 * reach), 0), 1)
            return k * k * (3 - 2 * k)
        }
        if block > 0, x < spots[block].x - Self.gap / 2 + reach {
            return Double(block - 1) + step(spots[block].x - Self.gap / 2)
        }
        if block < blocks.count - 1 { return Double(block) + step(spots[block + 1].x - Self.gap / 2) }
        return Double(block)
    }

    static func == (a: Strip, b: Strip) -> Bool { a.blocks == b.blocks }
}
