// MemoryView.swift: the Websites and Apps screen. Your topics and the places by category on the left, and what happened
// there on the right.

import SwiftUI

struct MemoryView: View {
    @ObservedObject var recorder: Recorder
    @ObservedObject var organiser: Organiser
    @ObservedObject var sorter: Sorter
    @AppStorage("period") private var days = 7
    @State private var found = Memories()
    @State private var selected: Choice?
    @State private var problem: String?
    @State private var changes = 0
    @State private var talks: [(talk: Talk, label: TopicLabel?, waiting: Int64)] = []
    @State private var renamed: Topic?

    private enum Choice: Hashable {
        case topic(Int)
        case place(Int64)
        case unsorted
    }

    var body: some View {
        HStack(spacing: 0) {
            VStack(spacing: 6) {
                Picker("Period", selection: $days) {
                    Text("Today").tag(1)
                    Text("7 Days").tag(7)
                    Text("30 Days").tag(30)
                    Text("1 Year").tag(365)
                }
                .pickerStyle(.segmented).labelsHidden().padding(.horizontal, 14).padding(.top, 10)
                List(selection: $selected) {
                    let topics = sorter.topics.map { topic in (topic: topic, visits: visits(in: topic)) }.filter {
                        one in !one.visits.isEmpty || talks.contains { $0.label?.topics.contains(one.topic.id) == true }
                    }
                    let loose = unsorted.count + unsortedTalks.count
                    if !topics.isEmpty || loose > 0 {
                        Section {
                            ListName("Topics")
                            ForEach(topics, id: \.topic.id) { topic, visits in
                                HStack(spacing: 10) {
                                    TopicIcon()
                                    Text(topic.shownName).type(14).lineLimit(1)
                                    Spacer()
                                    Text(spent(visits.reduce(0) { $0 + $1.seconds })).type(13).foregroundStyle(
                                        Color.quiet
                                    ).monospacedDigit()
                                }
                                .frame(height: 34)
                                .accessibilityElement(children: .combine)
                                .tag(Choice.topic(topic.id))
                            }
                            if loose > 0 {
                                HStack(spacing: 10) {
                                    Image(systemName: "tray").font(.system(size: 14)).foregroundStyle(Color.quiet)
                                        .frame(width: 28).accessibilityHidden(true)
                                    Text("Not Sorted").type(14)
                                    Spacer()
                                    Text(loose.formatted()).type(13).foregroundStyle(Color.quiet).monospacedDigit()
                                }
                                .frame(height: 34)
                                .accessibilityElement(children: .combine)
                                .tag(Choice.unsorted)
                            }
                        }
                    }
                    ForEach(Category.allCases, id: \.self) { category in
                        let places = found.places.filter { $0.category == category }
                        if !places.isEmpty {
                            Section {
                                ListName(category.rawValue)
                                ForEach(places) { item in
                                    HStack(spacing: 10) {
                                        PlaceIcon(key: item.place.key, category: item.category)
                                        Text(item.place.name).type(14).lineLimit(1)
                                        Spacer()
                                        Text(spent(item.seconds)).type(13).foregroundStyle(Color.quiet)
                                            .monospacedDigit()
                                    }
                                    .frame(height: 34)
                                    .accessibilityElement(children: .combine)
                                    .tag(Choice.place(item.id))
                                }
                            }
                        }
                    }
                }
                .environment(\.defaultMinListRowHeight, 38)  // or macOS cuts the rows off after a reload
                .scrollContentBackground(.hidden)
            }
            .frame(width: 290)
            VStack(spacing: 0) {
                if let problem = sorter.problem {
                    Warning(problem).frame(maxWidth: 640, alignment: .leading).padding(.horizontal, 28).padding(
                        .top, 14)
                }
                details.frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .sheet(item: $renamed) { TopicEditor(topic: $0, onlyName: true, sorter: sorter) }
        .navigationTitle("Websites and Apps")
        .onReceive(cameBack) { _ in changes += 1 }
        .onChange(of: recorder.store.map(ObjectIdentifier.init)) {
            (found, talks) = (Memories(), [])
            selected = nil
            changes += 1
        }
        .task(id: "\(days) \(changes) \(organiser.changes) \(sorter.changes) \(recorder.blocked.count)") {
            await load()
        }
    }

    private func visits(in topic: Topic) -> [Visit] {
        found.visits.filter { found.labels[$0.id]?.topics.contains(topic.id) == true }
    }

    /// Why it has no topic yet. Nil if it has one, or if you said that it has none. A chat counts by its pieces.
    private func why(_ visit: Visit) -> WhyNot? { visit.kind == .chat ? nil : why(found.labels[visit.id]) }
    private func why(_ label: TopicLabel?) -> WhyNot? {
        label.map { $0.topic != nil || $0.isChosen } == true ? nil : sorter.settings.isOn ? .waiting : .unsorted
    }

    private var unsorted: [(visit: Visit, why: WhyNot)] {
        found.visits.compactMap { visit in why(visit).map { (visit, $0) } }
    }

    private var unsortedTalks: [(talk: Talk, why: WhyNot)] {
        talks.compactMap { one in why(one.label).map { (one.talk, $0) } }
    }

    @ViewBuilder private var details: some View {
        if let problem {
            ContentUnavailableView(
                "This Could Not Be Read", systemImage: "exclamationmark.triangle", description: Text(problem))
        } else if found.places.isEmpty {
            ContentUnavailableView(
                "Nothing Yet", systemImage: "square.grid.2x2",
                description: Text(
                    "Apps you use while recording is on appear here, and websites in Chrome or Brave. Other browsers are not recorded."
                ))
        } else if case .topic(let id) = selected, let topic = sorter.topics.first(where: { $0.id == id }) {
            let visits = visits(in: topic)
            let places = Set(visits.map(\.place)).count
            let talks = talks.filter { $0.label?.topics.contains(id) == true }.map(\.talk)
            Form {
                PageHeader {
                    HStack(spacing: 14) {
                        TopicIcon(size: 56)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(topic.shownName).type(22, .semibold).lineLimit(1)
                            Text(
                                "\(spent(visits.reduce(0) { $0 + $1.seconds })), \(visits.count) \(visits.count == 1 ? "visit" : "visits") in \(places) \(places == 1 ? "place" : "places")"
                            ).foregroundStyle(Color.quiet)
                        }
                    }
                    .type(14)
                }
                if topic.isMade || topic.isBroad {
                    Section {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(topic.isMade ? "Made by Mycelium" : "A broad topic, for what fits no other one")
                                Text(topic.about).type(12).foregroundStyle(Color.quiet)
                            }
                            Spacer()
                            if topic.isMade {
                                Button("Keep") { sorter.keep(topic) }.help(
                                    "Mycelium will not merge or remove it by itself")
                            }
                            Button("Rename…") { renamed = topic }
                            Button("Remove") { sorter.remove(topic) }.help(
                                topic.isBroad
                                    ? "What is in it gets the topic that fits next best. You can restore this one in Settings for 30 days"
                                    : "What is in it stays. You can restore the topic in Settings for 30 days")
                        }
                    }
                }
                if !talks.isEmpty { Section("Chats") { ForEach(talks) { talkRow($0) } } }
                days(of: visits, showsPlace: true)
                Section {
                } footer: {
                    Text(
                        "Sorted by AI, which can be wrong: Claude online if you turned that on, or a small AI on this Mac. Your own choice is kept. Change your topics in Settings."
                    )
                }
            }
            .pageStyle()
            .id(selected)
        } else if selected == .unsorted {
            let visits = unsorted
            let talks = unsortedTalks
            Form {
                PageHeader {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Not Sorted").type(22, .semibold)
                        ForEach(WhyNot.allCases, id: \.self) { why in
                            let count = visits.filter { $0.why == why }.count + talks.filter { $0.why == why }.count
                            if count > 0 {
                                Text("\(why.rawValue): \(count.formatted())").type(14).foregroundStyle(Color.quiet)
                                    .monospacedDigit()
                            }
                        }
                    }
                }
                if !talks.isEmpty { Section("Chats") { ForEach(talks, id: \.talk.id) { talkRow($0.talk, $0.why) } } }
                days(of: visits.map(\.visit), showsPlace: true)
                Section {
                } footer: {
                    Text(
                        "Everything gets a topic within a minute or so. What fits none of your topics goes into a broad one, such as News or Everyday."
                    )
                }
            }
            .pageStyle()
            .id(selected)
        } else if case .place(let id) = selected, let place = found.places.first(where: { $0.id == id }) {
            let visits = found.visits.filter { $0.place == place.place.key }
            Form {
                PageHeader {
                    HStack(spacing: 14) {
                        PlaceIcon(key: place.place.key, category: place.category, size: 56)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(place.place.name).type(22, .semibold).lineLimit(1)
                            Text("\(spent(place.seconds)), \(place.visits) \(place.visits == 1 ? "visit" : "visits")")
                                .foregroundStyle(Color.quiet)
                        }
                    }
                    .type(14)
                }
                Section {
                    Picker(
                        "Category",
                        selection: Binding(get: { place.place.chosen }, set: { choose($0, for: place.place) })
                    ) {
                        Text("Automatic").tag(Category?.none)
                        ForEach(Category.allCases, id: \.self) { Text($0.rawValue).tag(Category?.some($0)) }
                    }
                }
                days(of: visits)
                Section {
                } footer: {
                    Text(
                        "Time is how long it was in front while you were at the Mac. It can't tell if you really watched a video."
                    )
                }
            }
            .pageStyle()
            .id(place.id)
        } else {
            overview
        }
    }

    /// Before anything is chosen: where the time went, longest first.
    private var overview: some View {
        let places = found.places.sorted { $0.seconds > $1.seconds }
        let most = max(places.first?.seconds ?? 1, 1)
        return ScrollView {
            VStack(alignment: .leading, spacing: 4) {
                BigTime(seconds: places.reduce(0) { $0 + $1.seconds })
                Text("in \(places.count) \(places.count == 1 ? "place" : "places")").type(15).foregroundStyle(
                    Color.quiet
                ).padding(.bottom, 18)
                ForEach(places.prefix(10)) { place in
                    Button {
                        selected = .place(place.id)
                    } label: {
                        OverviewRow(
                            place: place.place, category: place.category, seconds: place.seconds,
                            share: place.seconds / most)
                    }.buttonStyle(.plain)
                }
            }
            .frame(maxWidth: 560, alignment: .leading).padding(28).frame(maxWidth: .infinity)
        }
    }

    private func days(of visits: [Visit], showsPlace: Bool = false) -> some View {
        let days = Dictionary(grouping: visits) { Calendar.current.startOfDay(for: $0.start) }.sorted {
            $0.key > $1.key
        }
        return ForEach(days, id: \.key) { day, visits in
            Section(day.formatted(.dateTime.weekday(.wide).day().month(.wide))) {
                ForEach(visits) { visit in
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(name(of: visit)).lineLimit(2)
                            Text(
                                (showsPlace ? visit.placeName + ", " : "") + note(on: visit)
                                    + (selected == .unsorted ? why(visit).map { ". " + $0.rawValue } ?? "" : "")
                            ).type(12).foregroundStyle(Color.quiet)
                        }
                        .accessibilityElement(children: .combine)
                        Spacer()
                        topicMenu(visit)
                        Text(spent(visit.seconds)).foregroundStyle(Color.quiet).monospacedDigit().frame(
                            minWidth: 44, alignment: .trailing)
                    }
                }
            }
        }
    }

    private func talkRow(_ talk: Talk, _ why: WhyNot? = nil) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(talk.messages.first { $0.text.count > 12 }?.text ?? talk.messages[0].text).lineLimit(2)
                Text(
                    [
                        talk.chat
                            ?? organiser.memory.people.first { $0.accounts.contains { $0.id == talk.account } }?.name,
                        dayAndTime(talk.start),
                        "\(talk.messages.count) \(talk.messages.count == 1 ? "message" : "messages")",
                    ].compactMap { $0 }.joined(separator: ", ") + (why.map { ". " + $0.rawValue } ?? "")
                ).type(12).foregroundStyle(Color.quiet)
            }
            .accessibilityElement(children: .combine)
            Spacer()
            topicMenu(talks.first { $0.talk.id == talk.id }?.label) { sorter.choose($0, $1, for: talk) }
        }
    }

    private func topicMenu(_ visit: Visit) -> some View {
        topicMenu(found.labels[visit.id]) { sorter.choose($0, $1, for: visit) }
    }

    /// An item can be in up to three topics. Each one is turned on or off by itself.
    private func topicMenu(_ label: TopicLabel?, _ choose: @escaping (Int?, Bool) -> Void) -> some View {
        let links = label?.all ?? []
        let names = links.compactMap { link in sorter.topics.first { $0.id == link.topic }?.shownName }
        let name =
            names.isEmpty
            ? (label?.isChosen == true ? "No topic" : sorter.settings.isOn ? "Sorting…" : "Not sorted")
            : names.joined(separator: ", ") + (label?.isSmall == true && sorter.claudeChoice != nil ? ", for now" : "")
        let isFull = links.filter { $0.by == TopicLink.you }.count >= mostPerItem
        return Menu {
            ForEach(links, id: \.topic) { link in
                if let topic = sorter.topics.first(where: { $0.id == link.topic }) {
                    Text("\(topic.shownName): \(Self.source(link))")
                }
            }
            Divider()
            ForEach(sorter.topics) { topic in
                let isIn = links.contains { $0.topic == topic.id }
                Toggle(topic.shownName, isOn: Binding(get: { isIn }, set: { choose(topic.id, $0) })).disabled(
                    isFull && !isIn)
            }
            Divider()
            Toggle(
                "No Topic",
                isOn: Binding(get: { label?.isChosen == true && links.isEmpty }, set: { _ in choose(nil, true) }))
        } label: {
            ChoiceName(name: name)
        }
        .choiceMenu().type(13).frame(maxWidth: 220, alignment: .trailing).fixedSize(horizontal: true, vertical: false)
        .accessibilityLabel("Topics: \(name)")
        .help(
            links.isEmpty
                ? "Choose topics" : "Change this if it is wrong. Your choice counts for the same page every time")
    }

    private static func source(_ link: TopicLink) -> String {
        link.by == TopicLink.you
            ? "chosen by you"
            : link.isFromParent ? "taken from its \(link.by!)" : "sorted by \(link.by ?? "AI"), which can be wrong"
    }

    private func name(of visit: Visit) -> String {
        if visit.kind == .search, let words = visit.detail { return "Searched: \(words)" }
        return visit.title ?? visit.detail ?? visit.placeName
    }

    private func note(on visit: Visit) -> String {
        let facts = visit.kind == .video ? visit.detail.flatMap { found.videos[$0] } : nil
        var parts = [visit.start.formatted(date: .omitted, time: .shortened)]
        if let channel = facts?.channel { parts.append(channel) }
        if visit.playing > 0 { parts.append("playing \(spent(visit.playing))") }
        if let reached = facts?.reached, let length = facts?.length {
            parts.append("reached \(duration(Double(reached))) of \(duration(Double(length)))")
        }
        return parts.joined(separator: ", ")
    }

    private func choose(_ category: Category?, for place: Place) {
        do { try recorder.store?.choose(category, for: place) } catch { problem = error.localizedDescription }
        changes += 1
    }

    private func load() async {
        guard let store = recorder.store else { return }
        let blocked = recorder.blocked.union(alwaysBlocked)
        let start = Calendar.current.date(
            byAdding: .day, value: 1 - days, to: Calendar.current.startOfDay(for: Date()))!
        let work = Task.detached {
            (
                try store.memories(from: start, to: Date()) { !blocked.contains($0.app) },
                try store.talks(from: start, to: Date(), hiding: blocked)
            )
        }
        do {
            let (result, pieces) = try await withTaskCancellationHandler {
                try await work.value
            } onCancel: {
                work.cancel()
            }
            guard !Task.isCancelled else { return }
            (found, talks, problem) = (result, pieces, nil)
        } catch {
            if !Task.isCancelled { problem = error.localizedDescription }
        }
    }
}

/// Adds a topic (with the ID 0) or changes one. A name that can't be saved is said here, while you type.
struct TopicEditor: View {
    @State var topic: Topic
    var onlyName = false
    let sorter: Sorter
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let isEmpty = clean(topic.name).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let problem: String? = {
            do {
                _ = try tidyTopic(topic, among: sorter.topics)
                return nil
            } catch { return error.localizedDescription }
        }()
        VStack(alignment: .leading, spacing: 12) {
            Text(onlyName ? "Rename Topic" : topic.id == 0 ? "Add a Topic" : "Edit Topic").type(15, .semibold)
                .accessibilityAddTraits(.isHeader)
            TextField("Name", text: $topic.name)
            if !isEmpty, let problem { Warning(problem).type(13) }
            if !onlyName {
                TextField("What belongs to it", text: $topic.about)
                Text(
                    "Everything that AI sorted is looked at again while the Mac is charging. What you chose yourself stays."
                ).type(12).foregroundStyle(Color.quiet).fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Save") {
                    sorter.save(topic)
                    dismiss()
                }.keyboardShortcut(.defaultAction).disabled(problem != nil)
            }
        }
        .textFieldStyle(.roundedBorder).padding(20).frame(width: 380)
        .onChange(of: isEmpty ? nil : problem) { if let problem, !isEmpty { announce(problem) } }
    }
}

private struct OverviewRow: View {
    let place: Place, category: Category, seconds: Double, share: Double
    @State private var isOver = false

    var body: some View {
        HStack(spacing: 12) {
            PlaceIcon(key: place.key, category: category, size: 30)
            VStack(alignment: .leading, spacing: 5) {
                HStack {
                    Text(place.name).type(15, .medium).lineLimit(1)
                    Spacer()
                    Text(spent(seconds)).foregroundStyle(Color.quiet).monospacedDigit()
                }
                GeometryReader { space in Capsule().fill(.accent).frame(width: max(4, space.size.width * share)) }
                    .frame(height: 4)
            }
        }
        .padding(.vertical, 8).padding(.horizontal, 10)
        .background(
            isOver ? AnyShapeStyle(.raised) : AnyShapeStyle(.clear),
            in: RoundedRectangle(cornerRadius: 10, style: .continuous)
        )
        .padding(.horizontal, -10).contentShape(Rectangle())
        .onHover { isOver = $0 }
        .accessibilityElement(children: .combine)
    }
}
