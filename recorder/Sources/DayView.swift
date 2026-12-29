// DayView.swift: the first screen. One day as a film: the picture you are at is large, and under it lies the strip of
// the whole day, where more time is a wider piece. Scroll, drag, click or use the arrow keys to go through it, and
// click the picture to open its page.

import ImageIO
import SwiftUI

struct DayView: View {
    @ObservedObject var recorder: Recorder
    @ObservedObject var organiser: Organiser  // it changes after every saved moment
    let openPerson: (UUID) -> Void
    @State private var day = Date()
    @State private var strip = Strip([])
    @State private var x = 0.0
    @State private var isIn = false  // the strip has come in
    @State private var isOpen = false  // the page of one block
    @State private var isLarge = false  // its picture fills the window
    @State private var isLoaded = false
    @State private var earlier: Date?  // the last day with something on it, before an empty one
    @State private var isPlaying = false
    @State private var isPicking = false
    @State private var problem: String?
    @State private var damagedNote: String?
    @State private var timesOpened = 0
    @State private var settling: Task<Void, Never>?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var isToday: Bool { Calendar.current.isDateInToday(day) }
    private var index: Int { strip.block(at: x) }
    private var position: Int { strip.moment(at: x, in: index) }

    var body: some View {
        ZStack(alignment: .top) {
            if recorder.store == nil {
                ContentUnavailableView(
                    "Your Data Could Not Be Opened", systemImage: "exclamationmark.triangle",
                    description: Text("The top of this window says why.")
                ).frame(maxHeight: .infinity)
            } else if let problem {
                ContentUnavailableView(
                    "This Day Could Not Be Read", systemImage: "exclamationmark.triangle", description: Text(problem)
                ).frame(maxHeight: .infinity)
            } else if strip.blocks.isEmpty {
                if isLoaded {
                    ContentUnavailableView {
                        Label(isToday ? "Nothing Yet Today" : "Nothing on This Day", systemImage: "film")
                    } description: {
                        Text(
                            !isToday
                                ? "Nothing was recorded on this day."
                                : recorder.isRecording
                                    ? "Your first minutes appear here soon."
                                    : "Recording is paused. Start it to fill this day.")
                    } actions: {
                        if isToday, !recorder.isRecording, recorder.store != nil {
                            Button("Start Recording") { recorder.start() }.buttonStyle(AccentLink())
                        }
                        if let earlier {
                            Button(
                                "Show \(isToday && Calendar.current.isDateInYesterday(earlier) ? "Yesterday" : earlier.formatted(.dateTime.weekday(.wide).day().month(.wide)))"
                            ) { go(to: earlier) }.buttonStyle(AccentLink()).keyboardShortcut(.leftArrow, modifiers: [])
                        }
                    }
                    .frame(maxHeight: .infinity)
                }
            } else {
                GeometryReader { room in
                    Stage(
                        size: room.size, strip: strip, store: recorder.store, people: organiser.memory.people,
                        isPlaying: $isPlaying, act: act, openPerson: openPerson,
                        x: x, comingIn: isIn ? 1 : 0, opening: isOpen ? 1 : 0, growing: isLarge ? 1 : 0
                    )
                    .background { Wheel { scroll($0, isSide: isOpen && $1.x > room.size.width - Stage.side) } }
                }
                keys
            }
            days
            header
        }
        .overlay(alignment: .bottomLeading) {
            if let damagedNote {
                Label(damagedNote, systemImage: "exclamationmark.triangle").font(.caption).foregroundStyle(.secondary)
                    .padding(10).allowsHitTesting(false)
            }
        }
        .navigationTitle("Day")
        .toolbar(removing: .title)
        .onReceive(cameBack) { _ in timesOpened += 1 }
        .onChange(of: recorder.store.map(ObjectIdentifier.init)) {
            (strip, isLoaded, isOpen, isLarge) = (Strip([]), false, false, false)
            timesOpened += 1
        }
        .task(id: "\(dayName(day)) \(timesOpened) \(organiser.changes) \(recorder.blocked.sorted())") { await load() }
        .task(id: isPlaying) {
            guard isPlaying, let count = strip.blocks[safe: index]?.moments.count else { return }
            let block = index
            if position >= count - 1 { x = strip.x(of: 0, in: block) }
            while !Task.isCancelled, isOpen, index == block, position < count - 1 {
                try? await Task.sleep(for: .milliseconds(650))
                if !Task.isCancelled { x = strip.x(of: position + 1, in: block) }
            }
            if !Task.isCancelled { isPlaying = false }
        }
    }

    private func change(_ motion: Animation = Motion.move, _ edit: () -> Void) {
        if reduceMotion { edit() } else { withAnimation(motion, edit) }
    }

    // MARK: Above the pictures

    private var header: some View {
        HStack(spacing: 10) {
            if isOpen {
                Button("Back to the Day", systemImage: "chevron.left") { act(.back) }.labelStyle(.titleAndIcon)
                    .buttonStyle(AccentLink()).type(14, .medium)
                    .transition(Self.swap)
            } else {
                HStack(spacing: 10) {
                    Button {
                        isPicking = true
                    } label: {
                        HStack(spacing: 7) {
                            Text(isToday ? "Today" : day.formatted(.dateTime.weekday(.wide).day().month(.wide))).type(
                                26, .bold
                            ).tracking(-0.6)
                            Image(systemName: "chevron.down").type(13, .semibold).foregroundStyle(Color.quiet)
                                .accessibilityHidden(true)
                        }
                    }
                    .buttonStyle(RowButton()).help("Choose a day")
                    .popover(isPresented: $isPicking, arrowEdge: .bottom) {
                        DatePicker(
                            "Day", selection: Binding(get: { day }, set: { go(to: $0) }), in: ...Date(),
                            displayedComponents: .date
                        )
                        .datePickerStyle(.graphical).labelsHidden().padding()
                    }
                    Group {
                        Button("Previous day", systemImage: "chevron.left") { go(-1) }.help("Previous day, ⌘[")
                        Button("Next day", systemImage: "chevron.right") { go(1) }.disabled(isToday).help(
                            "Next day, ⌘]")
                    }
                    .labelStyle(.iconOnly).buttonStyle(IconButton()).type(14, .semibold)
                    let total = strip.blocks.reduce(0) { $0 + $1.seconds }
                    if total >= 60 { Text(spent(total)).type(15).foregroundStyle(Color.quiet).monospacedDigit() }
                }
                .transition(Self.swap)
            }
            Spacer(minLength: 20)
            if !isOpen {
                ComingUp(recorder: recorder, organiser: organiser, openPerson: openPerson).transition(Self.swap)
            }
        }
        .frame(height: 40).padding(.horizontal, 28).padding(.top, 8).opacity(isLarge ? 0 : 1).disabled(isLarge)
    }

    /// One goes before the other comes, so that they are never on top of each other.
    private static let swap = AnyTransition.asymmetric(
        insertion: .opacity.animation(.easeOut(duration: 0.18).delay(0.12)),
        removal: .opacity.animation(.easeOut(duration: 0.1)))

    private func go(_ days: Int) { go(to: Calendar.current.date(byAdding: .day, value: days, to: day)!) }

    private func go(to new: Date) {
        let new = min(new, Date())
        guard !Calendar.current.isDate(new, inSameDayAs: day) else { return isPicking = false }
        (day, strip, x, isIn, isOpen, isLarge, isLoaded, isPlaying, isPicking) = (
            new, Strip([]), 0, false, false, false, false, false, false
        )
    }

    // MARK: Going through the day

    enum Act {
        case show(Int)
        case at(Double)
        case slide(Double)
        case open, back
        case step(Int)
        case pick(Int)
    }

    private func act(_ act: Act) {
        settling?.cancel()
        let last = strip.blocks.count - 1
        if case .open = act {} else { isPlaying = false }
        switch act {
        case .show(let block):
            change {
                let block = min(max(block, 0), last)
                x = strip.x(of: strip.blocks[block].opening, in: block)
            }
        case .at(let place): change { x = strip.rest(near: min(max(place, 0), strip.width)) }
        case .slide(let place): x = min(max(place, strip.x(of: 0, in: 0)), strip.width - Strip.edge / 2)
        case .open:
            change {
                if isOpen {
                    isLarge = true
                } else {
                    x = strip.rest(near: x)
                    isOpen = true
                }
            }
        case .back: change { if isLarge { isLarge = false } else { isOpen = false } }
        case .step(let by):
            // In the film from one thing to the next, and on a page from one picture to the next.
            if isOpen { self.act(.pick(position + by)) } else { self.act(.show(index + by)) }
        case .pick(let moment):
            x = strip.x(of: min(max(moment, 0), max(strip.blocks[index].moments.count - 1, 0)), in: index)
        }
    }

    /// A trackpad or a mouse wheel. The strip stops at a picture when the scrolling ends.
    private func scroll(_ by: Double, isSide: Bool) -> Bool {
        guard !isSide, !isPicking, !strip.blocks.isEmpty else { return false }
        isPlaying = false
        let block = strip.blocks[index].moments.count
        let ends =
            isOpen
            ? (strip.x(of: 0, in: index), strip.x(of: max(block - 1, 0), in: index))
            : (strip.x(of: 0, in: 0), strip.width - Strip.edge / 2)
        x = min(max(x - by, ends.0), ends.1)
        settling?.cancel()
        settling = Task {
            try? await Task.sleep(for: .milliseconds(160))
            if !Task.isCancelled { change(Motion.open) { x = strip.rest(near: x) } }
        }
        return true
    }

    private var keys: some View {
        Group {
            Button("Earlier") { act(.step(-1)) }.keyboardShortcut(.leftArrow, modifiers: [])
            Button("Later") { act(.step(1)) }.keyboardShortcut(.rightArrow, modifiers: [])
            Button("Open") { act(.open) }.keyboardShortcut(.return, modifiers: [])
            if isOpen {
                Button("Back") { act(.back) }.keyboardShortcut(.cancelAction)
                Button("Play") { isPlaying.toggle() }.keyboardShortcut(.space, modifiers: [])
            }
        }
        .frame(width: 0, height: 0).opacity(0).accessibilityHidden(true)
    }

    private var days: some View {
        Group {
            Button("Previous day") { go(-1) }.keyboardShortcut("[", modifiers: .command)
            Button("Next day") { go(1) }.keyboardShortcut("]", modifiers: .command)
        }
        .frame(width: 0, height: 0).opacity(0).accessibilityHidden(true)
    }

    // MARK: Reading the day

    private func load() async {
        guard let store = recorder.store else { return }
        let start = Calendar.current.startOfDay(for: day)
        let end = Calendar.current.date(byAdding: .day, value: 1, to: start)!
        let blocked = recorder.blocked
        let work = Task.detached { () -> (blocks: [DayBlock], earlier: Date?) in
            let hidden = blocked.union(alwaysBlocked)
            let categories = Dictionary(uniqueKeysWithValues: try store.places().map { ($0.key, $0.category) })
            let visits = try store.visits(from: start, to: end).filter {
                !hidden.contains($0.app) && !isUncheckedBrowser($0.app)
            }
            let blocks = dayBlocks(visits: visits, moments: try store.moments(from: start, to: end, hiding: blocked)) {
                categories[$0.place] ?? .other
            }
            return (blocks, blocks.isEmpty ? try store.lastThing(before: start, hiding: blocked) : nil)
        }
        do {
            let (found, before) = try await withTaskCancellationHandler {
                try await work.value
            } onCancel: {
                work.cancel()
            }
            guard !Task.isCancelled else { return }
            (problem, damagedNote, earlier) = (nil, store.damagedNote, before)
            let new = Strip(found)
            if isLoaded, !strip.blocks.isEmpty {
                // New moments come in at the end. Stay at the picture that is large now.
                let before = strip.blocks[index]
                let moment = before.moments[safe: position]?.id
                strip = new
                if let block = found.firstIndex(where: { block in
                    moment == nil ? block.id == before.id : block.moments.contains { $0.id == moment }
                }) {
                    x = new.x(of: found[block].moments.firstIndex { $0.id == moment } ?? 0, in: block)
                } else {
                    (x, isOpen, isLarge) = (new.rest(near: min(x, new.width)), false, false)
                }
            } else {
                (strip, isLoaded, isIn) = (new, true, reduceMotion)
                // Today starts at the newest picture, and another day at its first one.
                if let last = found.indices.last {
                    x = isToday ? new.x(of: max(found[last].moments.count - 1, 0), in: last) : new.x(of: 0, in: 0)
                }
                try? await Task.sleep(for: .milliseconds(40))  // so that the empty stage is drawn first
                change(.spring(duration: 0.6, bounce: 0.1)) { isIn = true }
            }
        } catch is CancellationError {} catch {
            (strip, isOpen, isLarge, problem) = (Strip([]), false, false, error.localizedDescription)
        }
    }
}

extension Collection {
    subscript(safe index: Index) -> Element? { indices.contains(index) ? self[index] : nil }
}

// MARK: - The film

/// Everything on it follows from four numbers, so each one can move while the others do and nothing ever has to wait.
private struct Stage: View, Animatable {
    let size: CGSize
    let strip: Strip
    let store: Store?
    let people: [Person]
    @Binding var isPlaying: Bool
    let act: (DayView.Act) -> Void
    let openPerson: (UUID) -> Void
    @State private var held: Double?  // where the strip was when you took hold of it
    var x: Double, comingIn: Double, opening: Double, growing: Double

    var animatableData: AnimatablePair<AnimatablePair<Double, Double>, AnimatablePair<Double, Double>> {
        get { .init(.init(x, comingIn), .init(opening, growing)) }
        set {
            (x, comingIn, opening, growing) = (
                newValue.first.first, newValue.first.second, newValue.second.first, newValue.second.second
            )
        }
    }

    static let side = 316.0
    private let top = 58.0, stripHeight = 46.0, rowHeight = 78.0
    private var stripY: Double { size.height - 88 }
    private var cardHeight: Double { max(stripY - 58 - top, 80) }
    private var cardWidth: Double { min(cardHeight * 1.6, size.width * 0.74) }

    var body: some View {
        let place = strip.place(at: x)
        let now = strip.block(at: x)
        let block = strip.blocks[now]
        let moment = strip.moment(at: x, in: now)
        ZStack(alignment: .topLeading) {
            ForEach(max(0, Int(place) - 1)...min(strip.blocks.count - 1, Int(place.rounded(.up)) + 1), id: \.self) {
                card($0, place: place, now: now)
            }
            ForEach(max(0, now - 1)...min(strip.blocks.count - 1, now + 1), id: \.self) { caption($0, place: place) }
            film(place: place, now: now)
            if opening > 0.001 {
                if block.moments.count > 1 { row(block, now: now, moment: moment) }
                BlockPage(
                    block: block, moment: moment, others: again(now, moment), people: people, isPlaying: $isPlaying,
                    act: act, openPerson: openPerson
                )
                .frame(width: Self.side - 28, height: max(size.height - top - rowHeight - 36, 0))
                .offset(x: size.width - Self.side + (1 - opening) * 44, y: top).opacity(
                    max(opening - 0.6, 0) / 0.4 * (1 - growing)
                ).allowsHitTesting(growing < 0.5)
            }
            if growing > 0.001 { card(now, place: Double(now), now: now, isAlone: true) }
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading).clipped()
    }

    /// The other times of the day at the same place.
    private func again(_ now: Int, _ moment: Int) -> [(index: Int, block: DayBlock)] {
        guard let place = strip.blocks[now].shown(at: moment).place else { return [] }
        return strip.blocks.enumerated().filter { $0.offset != now && $0.element.main.first?.place == place }.map {
            ($0.offset, $0.element)
        }
    }

    private func mix(_ a: Double, _ b: Double, _ k: Double) -> Double { a + (b - a) * k }
    private func mix(_ a: CGRect, _ b: CGRect, _ k: Double) -> CGRect {
        CGRect(
            x: mix(a.minX, b.minX, k), y: mix(a.minY, b.minY, k), width: mix(a.width, b.width, k),
            height: mix(a.height, b.height, k))
    }

    // MARK: The large pictures

    /// The picture of a block that is large, or that comes next to it.
    private func picture(of index: Int) -> Int {
        let now = strip.block(at: x)
        return index == now
            ? strip.moment(at: x, in: now) : index < now ? max(strip.blocks[index].moments.count - 1, 0) : 0
    }

    private func card(_ index: Int, place: Double, now: Int, isAlone: Bool = false) -> some View {
        let block = strip.blocks[index]
        let near = 1 - min(abs(Double(index) - place), 1)
        let scale = mix(0.9, 1, near)
        let moment = picture(of: index)
        let title = block.shown(at: moment).title
        let middle = size.width / 2 + (Double(index) - place) * (cardWidth * 0.95 + 34)
        var spot = CGRect(
            x: middle - cardWidth * scale / 2, y: top + cardHeight * (1 - scale) / 2 + (1 - comingIn) * 90,
            width: cardWidth * scale, height: cardHeight * scale)
        var light = mix(0.3, 1, near) * comingIn
        if index == now {
            let width = size.width - Self.side - 56
            let height = min(width / 1.6, size.height - top - rowHeight - 36)
            spot = mix(spot, CGRect(x: 28, y: top, width: width, height: height), opening)
            spot = mix(spot, CGRect(x: 20, y: 12, width: size.width - 40, height: size.height - 32), growing)
        } else {
            spot.origin.x += (index < now ? -1 : 1) * opening * size.width * 0.4
            light *= max(1 - opening * 1.6, 0)
        }
        return Button {
            if index != now { act(.show(index)) } else { act(growing > 0.5 ? .back : .open) }
        } label: {
            Shot(
                block: block, moment: block.moments[safe: moment], shown: block.shown(at: moment), store: store,
                isSharp: near > 0.6
            )
            .frame(width: max(spot.width, 1), height: max(spot.height, 1))
        }
        .buttonStyle(.plain)
        .background {
            if isAlone {
                Rectangle().fill(.page).frame(width: size.width * 2, height: size.height * 2).opacity(growing)
            }
        }
        .offset(x: spot.minX, y: spot.minY).opacity(light)
        .accessibilityLabel(
            index == now
                ? "\(title). \(Shot.missing(block.moments[safe: moment]).map { $0 + " " } ?? "")\(growing > 0.5 ? "Make it smaller" : opening > 0.5 ? "Make it larger" : "Open")"
                : "Go to \(title)"
        )
        .accessibilityHidden(light < 0.1 || (growing > 0.5 && !isAlone))
    }

    private func caption(_ index: Int, place: Double) -> some View {
        let block = strip.blocks[index]
        let light = max(1 - abs(Double(index) - place) * 2.4, 0) * comingIn * max(1 - opening * 2.5, 0)
        let shown = block.caption(at: picture(of: index))
        return HStack(alignment: .firstTextBaseline, spacing: 9) {
            Text(shown.title).type(19, .semibold).tracking(-0.3)
            if let name = shown.beside, name != shown.title { Text(name).type(15).foregroundStyle(Color.quiet) }
            Spacer(minLength: 12)
            Text(
                (block.moments[safe: picture(of: index)]?.date ?? block.start).formatted(
                    date: .omitted, time: .shortened)
            ).type(15).foregroundStyle(Color.quiet)
            if shown.seconds >= 60 { Text(spent(shown.seconds)).type(19, .semibold) }
        }
        .lineLimit(1).monospacedDigit().frame(width: cardWidth, height: 30)
        .offset(x: (size.width - cardWidth) / 2, y: stripY - 46).opacity(light).allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    // MARK: The strip

    private func film(place: Double, now: Int) -> some View {
        let left = size.width / 2 - x
        return ZStack(alignment: .topLeading) {
            ForEach(
                Array(strip.spots.enumerated()).filter {
                    $0.element.x + left < size.width + 60 && $0.element.x + $0.element.width + left > -60
                }, id: \.offset
            ) { index, spot in
                let near = 1 - min(abs(Double(index) - place), 1)
                // One after the other, from the red line to both sides.
                let come = min(
                    max(comingIn * 1.7 - max(abs(spot.x + spot.width / 2 - x) - spot.width / 2, 0) / size.width, 0), 1)
                StripPiece(block: strip.blocks[index], width: spot.width, height: stripHeight, store: store).equatable()
                    .opacity(mix(0.45, 1, near))
                    .overlay(alignment: .bottomLeading) {
                        if spot.width > 60 || index == now {
                            Text(strip.blocks[index].start.formatted(date: .omitted, time: .shortened)).type(12)
                                .monospacedDigit().fixedSize()
                                .foregroundStyle(index == now ? Color.primary : .quiet).offset(y: 18)
                        }
                    }
                    .offset(x: left + spot.x, y: stripY + (1 - come) * 50).opacity(come * max(1 - opening * 2, 0))
            }
            Capsule().fill(.accent).frame(width: 3, height: (stripHeight + 14) * comingIn).offset(
                x: size.width / 2 - 1.5, y: stripY - 7
            ).opacity(max(1 - opening * 2.5, 0))
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .contentShape(
            Rectangle().path(in: CGRect(x: 0, y: stripY - 8, width: opening < 0.5 ? size.width : 0, height: 80))
        )
        .gesture(SpatialTapGesture().onEnded { act(.at(x + $0.location.x - size.width / 2)) })
        .gesture(
            DragGesture(minimumDistance: 3).onChanged { drag in
                let start = held ?? x
                held = start
                act(.slide(start - drag.translation.width))
            }.onEnded { _ in
                held = nil
                act(.at(x))
            }
        )
        .accessibilityElement().accessibilityLabel("Film strip of the day")
        .accessibilityValue(spoken(now))
        .accessibilityAdjustableAction { act(.show(now + ($0 == .increment ? 1 : -1))) }
        .accessibilityHidden(opening > 0.5)
    }

    private func spoken(_ index: Int) -> String {
        let shown = strip.blocks[index].caption(at: picture(of: index))
        let start = strip.blocks[index].start.formatted(date: .omitted, time: .shortened)
        return "\(shown.title), \(start)" + (shown.seconds >= 60 ? ", \(spent(shown.seconds))" : "")
    }

    /// On a page, the piece of the strip opens into its own pictures.
    private func row(_ block: DayBlock, now: Int, moment: Int) -> some View {
        let count = min(block.moments.count, max(Int((size.width - 56) / 118), 3))
        let spot = strip.spots[now]
        let from = size.width / 2 - x + spot.x
        let width = min((size.width - 56 - Double(count - 1) * 6) / Double(max(count, 1)), 150)
        return ZStack(alignment: .topLeading) {
            ForEach(0..<count, id: \.self) { index in
                let first = index * block.moments.count / count
                let next = (index + 1) * block.moments.count / count
                let isHere = (first..<next).contains(moment)
                let part = spot.width / Double(count)
                let place = mix(
                    CGRect(x: from + Double(index) * part, y: stripY, width: part, height: stripHeight),
                    CGRect(
                        x: 28 + Double(index) * (width + 6), y: size.height - rowHeight - 18, width: width,
                        height: rowHeight), opening)
                Button {
                    act(.pick(isHere ? moment : first))
                } label: {
                    Thumb(
                        id: block.moments[isHere ? moment : first].id, bundleID: block.moments[first].bundleID,
                        store: store
                    )
                    .frame(width: max(place.width, 1), height: max(place.height, 1)).clipShape(
                        RoundedRectangle(cornerRadius: mix(3, 8, opening), style: .continuous)
                    )
                    .overlay {
                        RoundedRectangle(cornerRadius: mix(3, 8, opening), style: .continuous).strokeBorder(
                            .primary.opacity(0.1))
                    }
                }
                .buttonStyle(.plain).offset(x: place.minX, y: place.minY).opacity(
                    (isHere ? 1 : 0.42) * min(opening * 4, 1)
                )
                .accessibilityLabel(
                    "Picture at \(block.moments[first].date.formatted(date: .omitted, time: .shortened))"
                ).accessibilityAddTraits(isHere ? .isSelected : [])
            }
        }
        .opacity(1 - growing).allowsHitTesting(growing < 0.5)
    }
}

/// One block on the strip, filled with its pictures.
private struct StripPiece: View, Equatable {
    let block: DayBlock
    let width: Double, height: Double
    let store: Store?

    var body: some View {
        let count = min(max(Int(width / 74), 1), max(block.moments.count, 1))
        HStack(spacing: 0) {
            if block.moments.isEmpty {
                Rectangle().fill(.quaternary).overlay { PlaceIcon(key: block.main.first?.place ?? "", size: 24) }
            } else {
                ForEach(0..<count, id: \.self) { index in
                    let moment = block.moments[index * block.moments.count / count]
                    Thumb(id: moment.id, bundleID: moment.bundleID, store: store).frame(
                        width: width / Double(count), height: height
                    ).clipped()
                }
            }
        }
        .frame(width: width, height: height).clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(.primary.opacity(0.1)) }
    }

    static func == (a: Self, b: Self) -> Bool { a.block == b.block && a.width == b.width && a.store === b.store }
}

// MARK: - Pictures

/// Small copies stay in memory while the app runs, so that the strip does not read them again. They are never written
/// anywhere.
@MainActor enum Pictures {
    private static let small = NSCache<NSNumber, NSImage>(), large = NSCache<NSNumber, NSImage>()

    static func known(_ id: Int64, isSharp: Bool) -> NSImage? {
        (isSharp ? large : small).object(forKey: id as NSNumber)
    }

    static func load(_ id: Int64, isSharp: Bool, from store: Store?) async -> NSImage? {
        if let known = known(id, isSharp: isSharp) { return known }
        guard let store else { return nil }
        let picture = await Task.detached(priority: isSharp ? .userInitiated : .utility) { () -> CGImage? in
            guard let data = try? store.image(id: id), let source = CGImageSourceCreateWithData(data as CFData, nil)
            else { return nil }
            let options: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceShouldCacheImmediately: true, kCGImageSourceThumbnailMaxPixelSize: isSharp ? 1600 : 320,
            ]
            return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
        }.value
        guard let picture else { return nil }
        let image = NSImage(cgImage: picture, size: .zero)
        (small.countLimit, large.countLimit) = (400, 8)
        (isSharp ? large : small).setObject(image, forKey: id as NSNumber)
        return image
    }

    /// Deleted recordings must not stay visible.
    static func forget() {
        small.removeAllObjects()
        large.removeAllObjects()
    }
}

struct Thumb: View {
    let id: Int64
    let bundleID: String
    let store: Store?
    var isSharp = false
    @State private var picture: NSImage?

    var body: some View {
        Rectangle().fill(.quaternary)
            .overlay {
                if let picture = picture ?? Pictures.known(id, isSharp: false) {
                    Image(nsImage: picture).resizable().scaledToFill()
                } else {
                    PlaceIcon(key: "app " + bundleID, size: 22).opacity(0.7)
                }
            }
            .clipped().contentShape(Rectangle()).accessibilityHidden(true)  // the words beside it say what it is
            .task(id: id) {
                let found = await Pictures.load(id, isSharp: false, from: store)
                if !Task.isCancelled { picture = found }
                if isSharp, let sharp = await Pictures.load(id, isSharp: true, from: store), !Task.isCancelled {
                    picture = sharp
                }
            }
    }
}

/// One large picture. The small copy comes first, so that there is something to see at once.
private struct Shot: View {
    /// Why there is no picture, as far as it is known before it is opened.
    static func missing(_ moment: Moment?) -> String? {
        guard let moment else { return "No picture was saved." }
        return moment.pictureLeftOut
            ? "Something in this window looked like a password, key or card number, so only the text was saved, without it."
            : nil
    }
    let block: DayBlock
    let moment: Moment?
    let shown: (title: String, placeName: String?, place: String?, seconds: Double)
    let store: Store?
    let isSharp: Bool
    @State private var picture: NSImage?
    @State private var isMissing = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        ZStack {
            if let picture {
                Image(nsImage: picture).resizable().scaledToFit().clipShape(shape).overlay {
                    shape.strokeBorder(.primary.opacity(0.1))
                }
                .shadow(color: .black.opacity(0.28), radius: 22, y: 12).accessibilityHidden(true)
            } else {
                shape.fill(.raised)
                if moment == nil || isMissing {
                    VStack(spacing: 12) {
                        PlaceIcon(
                            key: shown.place ?? "app " + (moment?.bundleID ?? ""), category: block.category, size: 56)
                        Text(shown.title).type(22, .semibold).lineLimit(2)
                        Text(Self.missing(moment) ?? "Only the text of this moment was saved.")
                            .foregroundStyle(Color.quiet).frame(maxWidth: 380)
                    }
                    .multilineTextAlignment(.center).padding(24)
                }
            }
        }
        .contentShape(Rectangle())
        .task(id: "\(moment?.id ?? -1) \(isSharp)") {
            guard let id = moment?.id else {
                picture = nil
                return
            }
            if let known = Pictures.known(id, isSharp: true) {
                (picture, isMissing) = (known, false)
                return
            }
            let small = await Pictures.load(id, isSharp: false, from: store)
            guard !Task.isCancelled else { return }
            (picture, isMissing) = (small, small == nil)
            guard isSharp, small != nil else { return }
            try? await Task.sleep(for: .milliseconds(70))  // not while you slide past it
            guard !Task.isCancelled else { return }
            if let sharp = await Pictures.load(id, isSharp: true, from: store), !Task.isCancelled { picture = sharp }
        }
    }
}

/// Lets the page go on behind the buttons at the top of the window.
struct ClearTitleBar: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView { Finder() }
    func updateNSView(_ view: NSView, context: Context) {}
    final class Finder: NSView {
        override func viewDidMoveToWindow() {
            window?.titlebarAppearsTransparent = true
            window?.titlebarSeparatorStyle = .none
        }
    }
}

/// Two fingers on a trackpad, or a mouse wheel, anywhere over the film.
private struct Wheel: NSViewRepresentable {
    let scroll: (Double, CGPoint) -> Bool  // false: it was not for the film

    func makeNSView(context: Context) -> Catcher { Catcher() }
    func updateNSView(_ view: Catcher, context: Context) { view.scroll = scroll }

    final class Catcher: NSView {
        var scroll: ((Double, CGPoint) -> Bool)?
        private var monitor: Any?
        override var isFlipped: Bool { true }
        override func viewDidMoveToWindow() {
            if let monitor {
                NSEvent.removeMonitor(monitor)
                self.monitor = nil
            }
            guard window != nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
                guard let self, let window, event.window === window else { return event }
                let place = convert(event.locationInWindow, from: nil)
                guard bounds.contains(place) else { return event }
                let by =
                    abs(event.scrollingDeltaX) > abs(event.scrollingDeltaY)
                    ? event.scrollingDeltaX : event.scrollingDeltaY
                return by == 0 || scroll?(by * (event.hasPreciseScrollingDeltas ? 1 : 14), place) == true ? nil : event
            }
        }
    }
}

// MARK: - The page of one block

private struct BlockPage: View {
    let block: DayBlock
    let moment: Int
    let others: [(index: Int, block: DayBlock)]
    let people: [Person]
    @Binding var isPlaying: Bool
    let act: (DayView.Act) -> Void
    let openPerson: (UUID) -> Void

    var body: some View {
        let page = block.shown(at: moment)
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                VStack(alignment: .leading, spacing: 8) {
                    Text(page.title).type(26, .bold).tracking(-0.6).lineLimit(3).textSelection(.enabled).fixedSize(
                        horizontal: false, vertical: true
                    ).accessibilityAddTraits(.isHeader)
                    if page.seconds >= 60 { BigTime(seconds: page.seconds) }
                    Text(
                        "\(block.start.formatted(date: .omitted, time: .shortened)) to \(block.end.formatted(date: .omitted, time: .shortened))"
                            + (block.items.count > 1 ? ", \(spent(block.seconds)) in all" : "")
                    ).foregroundStyle(Color.quiet).monospacedDigit()
                }
                if let shown = block.moments[safe: moment] {
                    HStack(spacing: 10) {
                        Button(isPlaying ? "Pause" : "Play", systemImage: isPlaying ? "pause.fill" : "play.fill") {
                            isPlaying.toggle()
                        }
                        .contentTransition(.symbolEffect(.replace)).labelStyle(.iconOnly).buttonStyle(IconButton())
                        .type(15).disabled(block.moments.count < 2)
                        .help("Play the pictures, Space")
                        VStack(alignment: .leading, spacing: 1) {
                            Text(
                                "\(shown.date.formatted(date: .omitted, time: .shortened)), picture \(moment + 1) of \(block.moments.count)"
                            ).monospacedDigit()
                            Text(page.placeName ?? shown.app).foregroundStyle(Color.quiet).lineLimit(1)
                        }
                        .type(13)
                    }
                }
                if !block.items.isEmpty {
                    VStack(alignment: .leading, spacing: 14) {
                        ForEach(block.items.prefix(8)) { item in
                            let person = item.isChat ? people.with(chat: item.title) : nil
                            HStack(alignment: .firstTextBaseline, spacing: 8) {
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(item.name).type(14, .medium).lineLimit(2)
                                    if let person {
                                        Button("Open \(person.name)") { openPerson(person.id) }.buttonStyle(
                                            AccentLink()
                                        ).type(13).padding(.top, 4)
                                    } else if item.title != nil {
                                        Text(item.placeName).type(13).foregroundStyle(Color.quiet).lineLimit(1)
                                    }
                                }
                                Spacer(minLength: 6)
                                Text(spent(item.seconds)).foregroundStyle(Color.quiet).monospacedDigit()
                            }
                        }
                        if block.items.count > 8 {
                            Text("And \(block.items.count - 8) more").type(13).foregroundStyle(Color.quiet)
                        }
                    }
                }
                if !others.isEmpty {
                    VStack(alignment: .leading, spacing: 9) {
                        Text("Also that day").type(13).foregroundStyle(Color.quiet).accessibilityAddTraits(.isHeader)
                        ForEach(others.prefix(4), id: \.index) { other in
                            Button {
                                act(.show(other.index))
                            } label: {
                                HStack {
                                    Text(other.block.title).lineLimit(1)
                                    Spacer()
                                    Text(other.block.start.formatted(date: .omitted, time: .shortened)).foregroundStyle(
                                        Color.quiet
                                    ).monospacedDigit()
                                }.contentShape(Rectangle())
                            }
                            .buttonStyle(RowButton())
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading).padding(.bottom, 12)
        }
        .scrollIndicators(.never)
    }
}

/// "47 min" in the largest letters of the page.
struct BigTime: View {
    let seconds: Double
    @Environment(\.theme) private var theme
    var body: some View {
        let minutes = Int(seconds / 60)
        let hours = minutes / 60
        func big(_ number: Int) -> Text {
            Text("\(number)").font(.system(size: 68 * theme.scale, weight: .bold)).tracking(-3)
        }

        func unit(_ name: String) -> Text { Text(" \(name) ").font(.system(size: 22 * theme.scale, weight: .semibold)) }
        return
            (hours > 0
            ? minutes % 60 > 0
                ? Text("\(big(hours))\(unit("h"))\(big(minutes % 60))\(unit("m"))") : Text("\(big(hours))\(unit("h"))")
            : minutes > 0 ? Text("\(big(minutes))\(unit("min"))") : Text("\(big(Int(seconds)))\(unit("s"))"))
            .foregroundStyle(.accent).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6).accessibilityLabel(
                spent(seconds))
    }
}

/// Comes in a moment after the one before it, so that the eye goes down the list.
struct InTurn: ViewModifier {
    let index: Int
    @State private var isHere = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    func body(content: Content) -> some View {
        content.opacity(isHere ? 1 : 0).offset(y: isHere || reduceMotion ? 0 : 7)
            .onAppear {
                withAnimation(reduceMotion ? nil : Motion.open.delay(0.05 + Double(min(index, 10)) * 0.035)) {
                    isHere = true
                }
            }
    }
}

// MARK: - What comes next

/// One line on the Day screen: the next deadline, call or birthday. Click it for the others.
private struct ComingUp: View {
    @ObservedObject var recorder: Recorder
    @ObservedObject var organiser: Organiser
    let openPerson: (UUID) -> Void
    @State private var coming: [(person: Person, detail: Detail)] = []
    @State private var isOpen = false
    /// Without what has passed since it was read.
    private var soon: [(person: Person, detail: Detail, date: Date)] {
        let now = Date()
        return coming.compactMap { one in one.detail.next(after: now).map { (one.person, one.detail, $0) } }
    }

    var body: some View {
        Button {
            isOpen.toggle()
        } label: {
            HStack(spacing: 6) {
                if let next = soon.first {
                    Text(title(of: next.detail, person: next.person.name)).foregroundStyle(.primary)
                    Text(dayText(next.date, hasTime: next.detail.hasTime) + (next.detail.isYours ? "" : ", possibly"))
                        .foregroundStyle(Color.quiet)
                } else {
                    Text("Coming up").foregroundStyle(Color.quiet)
                }
                Image(systemName: "chevron.down").type(12, .semibold).foregroundStyle(Color.quiet)
            }
            .lineLimit(1).padding(.horizontal, 12).frame(height: 28).background(.raised, in: Capsule())
        }
        .buttonStyle(RowButton(wider: 0, radius: 14)).help("What is coming up, and recent people")
        .popover(isPresented: $isOpen, arrowEdge: .bottom) { list.frame(width: 360, height: 430) }
        // Reading every message takes seconds after a year of chats, so not after each saved moment.
        .task(id: "\(organiser.peopleChanges) \(dayName(Date())) \(recorder.blocked.sorted())") { await load() }
    }

    private var list: some View {
        let people = organiser.memory.people.filter { !$0.isGroup }
        let coming = soon
        return ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Coming Up").type(15, .semibold).accessibilityAddTraits(.isHeader)
                    if coming.isEmpty {
                        Text("Nothing that I know of. Deadlines, calls and birthdays from your chats appear here.")
                            .foregroundStyle(Color.quiet)
                    }
                    ForEach(Array(coming.prefix(6).enumerated()), id: \.element.detail.id) { index, one in
                        let date = one.date
                        Button {
                            isOpen = false
                            openPerson(one.person.id)
                        } label: {
                            HStack(alignment: .top, spacing: 12) {
                                DayTile(date: date)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(title(of: one.detail, person: one.person.name)).lineLimit(2)
                                        .multilineTextAlignment(.leading)
                                    Text(
                                        dayText(date, hasTime: one.detail.hasTime)
                                            + (one.detail.kind == .birthday || one.detail.kind == .call
                                                ? "" : ", from \(one.person.name)")
                                            + (one.detail.isYours ? "" : ", possibly")
                                    )
                                    .type(13).foregroundStyle(Color.quiet)
                                }
                                Spacer(minLength: 0)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(RowButton()).modifier(InTurn(index: index))
                    }
                }
                if !people.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Recent People").type(15, .semibold).accessibilityAddTraits(.isHeader)
                        ForEach(Array(people.prefix(6).enumerated()), id: \.element.id) { index, person in
                            Button {
                                isOpen = false
                                openPerson(person.id)
                            } label: {
                                HStack(spacing: 10) {
                                    Avatar(name: person.name, isGroup: person.isGroup, size: 26)
                                    Text(person.name).lineLimit(1)
                                    Spacer()
                                    Text(ago(person.lastMessage ?? person.last)).type(13).foregroundStyle(Color.quiet)
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(RowButton()).modifier(InTurn(index: index + min(coming.count, 6)))
                        }
                    }
                }
            }
            .padding(20).padding(.top, 4)
        }
    }

    private func load() async {
        guard let store = recorder.store else { return coming = [] }
        let people = organiser.memory.people
        let blocked = recorder.blocked.union(alwaysBlocked)
        let found = await Task.detached { () -> [(person: Person, detail: Detail)] in
            let messages = Dictionary(grouping: (try? store.everyMessage(hiding: blocked)) ?? [], by: \.account)
                .mapValues { $0.map(\.message) }
            let all = people.flatMap { person in
                person.details(from: messages, hiding: blocked).upcoming().map { (person: person, detail: $0) }
            }
            let now = Date()
            return all.sorted {
                $0.detail.next(after: now) ?? .distantFuture < $1.detail.next(after: now) ?? .distantFuture
            }
        }.value
        if !Task.isCancelled { coming = found }
    }
}
