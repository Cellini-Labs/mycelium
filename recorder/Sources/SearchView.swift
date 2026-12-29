// SearchView.swift: the results of a search, sorted by what they are: people, messages, videos, web pages and apps.
// The same page seen ten times is one result, with its ten moments inside.

import SwiftUI

/// One page or window, with every moment it was found in, newest first.
struct PageHit: Identifiable {
    var id: String
    var key: String  // the place, see placeKey
    var name: String
    var moments: [Found]
    var item: Item?
    var isWeb: Bool { !key.hasPrefix("app ") }
    var isAIChat: Bool { aiChats.contains(key) }

    /// The lists of chats and the notes beside the open chat, and not a page. See Library.
    var isBeside: Bool { moments.first.map { $0.capture.aside != nil && $0.capture.aside == $0.capture.text } ?? false }
}

/// Moments of chats whose messages are already sorted by person are left out, and so are pages of `videos`. What each
/// one is, see Items.swift.
func groupPages(_ found: [Found], videos: Set<String> = [], items: Items? = nil) -> [PageHit] {
    let items = items ?? Items(found)
    let names = items.names
    let real = realItems(items.moments.map(\.id))
    var hits: [PageHit] = []
    var places: [String: Int] = [:]
    for (one, item) in zip(found, items.moments) {
        let capture = one.capture
        if chatService(capture) != nil, let chat = conversation(in: capture), !chat.messages.isEmpty { continue }
        let key = placeKey(bundleID: capture.bundleID, url: capture.url) ?? "app " + capture.bundleID
        let page = describePage(place: key, url: capture.url)
        if page.kind == .video, videos.contains(page.detail ?? "") { continue }
        let id = real[item.id] ?? item.id
        var one = one
        if item.isInRow {
            // The rest of the page belongs to its neighbours. In doubt, none of it is used.
            var own = one.capture
            own.text = names[id] == nil ? "" : ownPart(of: item, in: capture.text)?.text ?? ""
            one = Found(id: one.id, capture: own)
        }
        let name = item.isInRow ? names[id] ?? item.unnamed : item.name ?? item.unnamed
        if let index = places[id] {
            hits[index].moments.append(one)
            if hits[index].item?.name == nil, item.name != nil { (hits[index].name, hits[index].item) = (name, item) }
        } else {
            places[id] = hits.count
            hits.append(PageHit(id: id, key: key, name: name, moments: [one], item: item))
        }
    }
    return hits
}

struct VideoHit: Identifiable {
    var id: String
    var visits: [Visit]
    var facts: VideoFacts?
    var name: String { visits[0].title ?? "Video" }
}

struct SearchResults {
    var messages: [(account: Int64, message: ChatMessage)] = []
    var videos: [VideoHit] = []
    var searches: [Visit] = []
    var pages: [PageHit] = []
    var visits: [Visit] = []  // newest first, the videos and searches among them
    var byTopic: [Int64: TopicLabel] = [:]  // visits without the words, found only because of their topic
    var names: [String: String] = [:]  // of reels and the like, see namesInRow
    var seconds = 0.0

    /// Pages and windows that no saved moment was found for, each once.
    var sortedPages: [Visit] {
        var seen: Set<String> = []
        return visits.filter {
            byTopic[$0.id] != nil && ![.video, .search, .chat].contains($0.kind) && seen.insert($0.topicKey).inserted
        }
    }

    /// The label of a thing that was found only because of its topic.
    func onlyTopic(_ visits: [Visit]) -> TopicLabel? {
        visits.allSatisfy { byTopic[$0.id] != nil } ? visits.first.flatMap { byTopic[$0.id] } : nil
    }

    var isEmpty: Bool { messages.isEmpty && visits.isEmpty && pages.isEmpty }

    /// Commas mean "or". Without words, it finds the visits of the period and no single moments.
    static func find(
        _ search: String, store: Store, blocked: Set<String>, from: Date = Date() - 366 * 86_400, to: Date = Date()
    ) throws -> SearchResults {
        var results = SearchResults()
        let terms = terms(search)
        let all = blocked.union(alwaysBlocked)
        let topics = search.components(separatedBy: ",")
        if !terms.isEmpty {
            results.messages = try store.everyMessage(hiding: all).filter {
                isAbout(terms, clean($0.message.text).lowercased())
            }
            .sorted { ($0.message.date, $0.message.id) > ($1.message.date, $1.message.id) }
        }
        let memories = try store.memories(about: topics, usesLabels: true, from: from, to: to) { !all.contains($0.app) }
        results.visits = memories.visits
        results.byTopic = memories.labels.filter { memories.byTopic.contains($0.key) }
        results.seconds = memories.places.reduce(0) { $0 + $1.seconds }
        let videos = Dictionary(grouping: memories.visits.filter { $0.kind == .video }) { $0.detail ?? "" }
        results.videos = videos.map { VideoHit(id: $0.key, visits: $0.value, facts: memories.videos[$0.key]) }.sorted {
            $0.visits[0].start > $1.visits[0].start
        }

        var asked: Set<String> = []
        results.searches = memories.visits.filter {
            $0.kind == .search && asked.insert($0.place + ($0.detail ?? "")).inserted
        }

        var pages: [Found] = []
        var seen: Set<Int64> = []
        var pictures: [PageHit] = []
        for topic in topics where !searchWords(topic).isEmpty {
            for one in try store.search(topic, from: from, to: to, hiding: blocked) where seen.insert(one.id).inserted {
                var plain = one.capture
                (plain.pictureWords, plain.pictureBeside) = (nil, nil)
                if matches(searchWords(topic), in: searchable(plain)) {
                    pages.append(one)
                    continue
                }
                let hits = pictureHits(one)
                let words = searchWords(topic)
                let whole = hits.filter { hit in matches(words, in: searchable(hit.moments[0].capture)) }
                pictures += whole.isEmpty ? hits : whole
            }
        }
        results.pages = groupPages(pages.sorted { $0.id > $1.id }, videos: Set(videos.keys))
        results.names = Items(pages, memories.visits).names
        if results.pages.contains(where: { $0.item?.isInRow == true }) {
            // Which name is whose shows only beside the others, and the words can have been a neighbour's.
            // Known limit: looks through the newest 3,000 moments. Use the encrypted search index once there is one.
            var others: [Found] = []
            var read = 0
            try store.newestFirst(from: from) { row in
                read += 1
                if row.capture.date < to, !isHidden(row.capture, blocked: all), item(row.capture).isInRow {
                    others.append(row)
                }
                return read < 3000
            }
            let visits = try store.visits(from: from, to: to).filter {
                !all.contains($0.app) && !isUncheckedBrowser($0.app)
            }
            let items = Items(others, visits)
            results.names = items.names
            let inRow = groupPages(others, items: items).filter { hit in
                isAbout(
                    terms,
                    ([hit.name, hit.key, hit.item?.searchWords ?? ""] + hit.moments.map(\.capture.text)).joined(
                        separator: "\n"
                    ).lowercased())
            }
            results.pages = results.pages.filter { $0.item?.isInRow != true } + inRow
        }
        results.pages += pictures
        return results
    }
}

struct SearchView: View {
    let search: String
    @ObservedObject var recorder: Recorder
    @ObservedObject var organiser: Organiser
    @State private var results = SearchResults()
    @State private var searched = ""
    @State private var damagedNote: String?
    @State private var selected: Hit?
    @State private var wholeSections: Set<String> = []
    @State private var problem: String?
    @State private var look: PictureLook?  // the last look in pictures for this search
    @State private var looking: Task<Void, Never>?

    private enum Hit: Hashable {
        case person(UUID)
        case message(Int64)
        case video(String)
        case page(String)
    }

    private var people: [Person] {
        organiser.memory.people.filter { person in terms(search).contains { person.isFound(by: $0) } }
    }

    private var isEmpty: Bool {
        people.isEmpty && results.messages.isEmpty && results.videos.isEmpty && results.searches.isEmpty
            && results.pages.isEmpty && results.sortedPages.isEmpty
    }

    var body: some View {
        let words = terms(search).flatMap { $0 }
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 2) {
                if results.seconds > 0 {
                    Text("\(spent(results.seconds)) in pages and apps with this name").type(13).foregroundStyle(
                        Color.quiet
                    ).padding(.horizontal, 18).padding(.top, 12)
                        .help(
                            "The time of pages, videos and apps with these words in their name, or in your topic of that name. A page that only mentions them is not counted."
                        )
                }
                if let damagedNote {
                    Label(damagedNote, systemImage: "exclamationmark.triangle").font(.caption).foregroundStyle(
                        .secondary
                    ).padding(.horizontal, 18).padding(.top, 8)
                }
                List(selection: $selected) {
                    section("People", people) { person in PersonRow(person: person).tag(Hit.person(person.id)) }
                    section("Messages", results.messages.map { MessageHit(account: $0.account, message: $0.message) }) {
                        hit in
                        let name = organiser.memory.accounts.first { $0.id == hit.account }?.visibleName ?? "Unknown"
                        row(
                            icon: Avatar(name: name, size: 28),
                            title: hit.message.isMine
                                ? "You to \(name)" : hit.message.sender.map { "\($0), \(name)" } ?? name, words: words,
                            text: hit.message.text, note: ago(hit.message.date)
                        ).tag(Hit.message(hit.id))
                    }
                    section("Videos", results.videos) { video in
                        row(
                            icon: PlaceIcon(key: "youtube.com"), title: video.name, words: words,
                            text: video.facts?.channel ?? "YouTube",
                            note: ago(video.visits[0].start) + sortedNote(video.visits)
                        )
                        .tag(Hit.video(video.id))
                    }
                    section("Web Pages", results.pages.filter(\.isWeb)) { page(row: $0, words) }
                    section("Web Searches", results.searches) { visit in
                        row(
                            icon: PlaceIcon(key: visit.place), title: visit.detail ?? "", words: words,
                            text: visit.placeName, note: ago(visit.start) + sortedNote([visit])
                        )
                        .selectionDisabled()
                    }
                    section("Also in This Topic", results.sortedPages) { visit in
                        row(
                            icon: PlaceIcon(key: visit.place), title: visit.title ?? visit.placeName, words: [],
                            text: visit.placeName, note: ago(visit.start) + sortedNote([visit])
                        )
                        .selectionDisabled()
                    }
                    section("Apps and Documents", results.pages.filter { !$0.isWeb }) { page(row: $0, words) }
                }
                .scrollContentBackground(.hidden)
                .overlay {
                    if let problem {
                        ContentUnavailableView(
                            "Search Did Not Work", systemImage: "exclamationmark.triangle", description: Text(problem))
                    } else if isEmpty {
                        if searched == search { ContentUnavailableView.search(text: search) } else { ProgressView() }
                    }
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if searched == search, problem == nil, !terms(search).isEmpty,
                    look != nil || looking != nil || !Model.shared.pictures.isDone
                {
                    pictureButton
                }
            }
            .frame(width: 320)
            detail.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .navigationTitle("“\(search)”")
        // Runs again when the search changes, and stops the search before it.
        .task(id: "\(recorder.blocked.sorted()) \(organiser.changes) \(search)") { await load() }
        .onChange(of: search) {
            (selected, wholeSections) = (nil, [])
            stopLooking()
        }
        .onDisappear { stopLooking() }
        .onChange(of: recorder.store.map(ObjectIdentifier.init)) { (results, selected) = (SearchResults(), nil) }
    }

    /// For words that only a picture shows. All of it stays on this Mac.
    private var pictureButton: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let look { Text(look.shortly).type(12).foregroundStyle(Color.quiet) }
            if looking != nil {
                Text("Reading saved pictures").type(12).foregroundStyle(Color.quiet)
            } else if look?.left != 0 {
                Button(look == nil ? "Look in Pictures Too" : "Look in More Pictures") { lookInPictures() }.buttonStyle(
                    AccentLink()
                ).help(
                    "Reads the words in a few saved pictures on this Mac. Add the site, app or person to your search to look there."
                )
            }
        }
        .type(13).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 18).padding(.vertical, 10)
        .background(.page)  // or the last results show through
    }

    private func stopLooking() {
        looking?.cancel()
        (looking, look) = (nil, nil)
    }

    private func lookInPictures() {
        guard let store = recorder.store, looking == nil else { return }
        let words = terms(search)
        var reader = recorder.pictureReader(of: store)
        looking = Task {
            do {
                let found = try await reader.look(terms: words)
                guard !Task.isCancelled else { return }
                look = found
                await load()
                announce(found.shortly)
            } catch { if !Task.isCancelled { problem = error.localizedDescription } }
            if !Task.isCancelled { looking = nil }
        }
    }

    private struct MessageHit: Identifiable {
        var account: Int64, message: ChatMessage
        var id: Int64 { message.id }
    }

    /// Five of each kind, so that one kind does not push the others off the screen.
    @ViewBuilder
    private func section<Item: Identifiable>(
        _ name: String, _ items: [Item], @ViewBuilder row: @escaping (Item) -> some View
    ) -> some View {
        if !items.isEmpty {
            Section {
                ListName(name)
                ForEach(wholeSections.contains(name) ? items : Array(items.prefix(5))) { row($0) }
                if items.count > 5, !wholeSections.contains(name) {
                    Button("Show All \(items.count)") { wholeSections.insert(name) }.buttonStyle(AccentLink())
                        .accessibilityLabel("Show all \(items.count) in \(name)")
                }
            }
        }
    }

    private func sortedNote(_ visits: [Visit]) -> String {
        results.onlyTopic(visits)?.isChosen == false ? ", sorted by AI" : ""
    }

    private func page(row hit: PageHit, _ words: [String]) -> some View {
        let newest = hit.moments[0].capture
        return row(
            icon: PlaceIcon(key: hit.key), title: hit.name, words: words,
            text: extract(newest.text, around: words, length: 110),
            note: (hit.isWeb ? hit.key : newest.app) + ", " + ago(newest.date)
                + (hit.moments.count > 1 ? ", \(hit.moments.count) moments" : "")
        )
        .tag(Hit.page(hit.id))
    }

    private func row(icon: some View, title: String, words: [String], text: String, note: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            icon.frame(width: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).type(14).lineLimit(1)
                Text(highlighted(text.replacingOccurrences(of: "\n", with: " "), words)).type(13).foregroundStyle(
                    Color.quiet
                ).lineLimit(2)
                Text(note).type(12).foregroundStyle(Color.quiet).lineLimit(1)
            }
        }
        .padding(.vertical, 3)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private var detail: some View {
        switch selected {
        case .person(let id):
            if let person = organiser.memory.people.first(where: { $0.id == id }) {
                NavigationStack {
                    PersonPage(person: person, organiser: organiser, recorder: recorder) { selected = .person($0) }
                }.id(id)
            }
        case .message(let id):
            if let hit = results.messages.first(where: { $0.message.id == id }),
                let account = organiser.memory.accounts.first(where: { $0.id == hit.account })
            {
                FoundMessage(account: account, marked: id, recorder: recorder).id(account.id)
            }
        case .video(let id):
            if let video = results.videos.first(where: { $0.id == id }) { VideoPage(video: video) }
        case .page(let id):
            if let hit = results.pages.first(where: { $0.id == id }) {
                PageView(hit: hit, words: terms(search).flatMap { $0 }, store: recorder.store).id(id)
            }
        case nil:
            if searched == search, !isEmpty {
                ContentUnavailableView("Choose a Result", systemImage: "doc.text.magnifyingglass")
            }
        }
    }

    /// The one at the top of the list.
    private var first: Hit? {
        if let person = people.first { return .person(person.id) }
        return results.messages.first.map { .message($0.message.id) } ?? results.videos.first.map { .video($0.id) }
            ?? (results.pages.first(where: \.isWeb) ?? results.pages.first).map { .page($0.id) }
    }

    private func load() async {
        try? await Task.sleep(for: .milliseconds(250))
        guard !Task.isCancelled, let store = recorder.store else { return }
        let search = search
        let blocked = recorder.blocked
        guard !terms(search).isEmpty else { return (results, selected, searched) = (SearchResults(), nil, search) }
        let work = Task.detached {
            try SearchResults.find(search, store: store, blocked: blocked)
        }
        do {
            let found = try await withTaskCancellationHandler {
                try await work.value
            } onCancel: {
                work.cancel()
            }
            guard !Task.isCancelled else { return }
            (results, searched, problem, damagedNote) = (found, search, nil, store.damagedNote)
            announce(isEmpty ? "Nothing found" : "Results for \(search)")
            if selected == nil { selected = first }  // the best find is already open
        } catch {
            if !Task.isCancelled { (results, problem) = (SearchResults(), error.localizedDescription) }
        }
    }
}

struct VideoPage: View {
    let video: VideoHit

    var body: some View {
        Form {
            PageHeader {
                VStack(alignment: .leading, spacing: 4) {
                    Text(video.name).type(22, .semibold).textSelection(.enabled)
                    if let channel = video.facts?.channel { Text(channel).foregroundStyle(Color.quiet) }
                }
                .type(14)
            }
            Section {
                LabeledContent("Open for", value: spent(video.visits.reduce(0) { $0 + $1.seconds }))
                let playing = video.visits.reduce(0) { $0 + $1.playing }
                if playing > 0 { LabeledContent("Playing for", value: spent(playing)) }
                if let reached = video.facts?.reached, let length = video.facts?.length {
                    LabeledContent("Got to", value: "\(duration(Double(reached))) of \(duration(Double(length)))")
                }
                if let address = video.visits[0].address.flatMap(URL.init(string:)) {
                    Button("Open in Browser", systemImage: "safari") { NSWorkspace.shared.open(address) }.buttonStyle(
                        AccentLink())
                }
            } footer: {
                Text("This can't tell if you really watched it.")
            }
            Section("Opened") { ForEach(video.visits) { Text(dayAndTime($0.start)) } }
        }
        .pageStyle()
    }
}

/// Commas mean "or", for a topic such as "chess, lichess".
private func terms(_ search: String) -> [[String]] {
    search.components(separatedBy: ",").map(searchWords).filter { !$0.isEmpty }
}

/// The words you searched for, in bold.
private func highlighted(_ text: String, _ words: [String]) -> AttributedString {
    var shown = AttributedString(text)
    for word in words {
        var rest = shown.startIndex..<shown.endIndex
        while let range = shown[rest].range(of: word, options: .caseInsensitive), !range.isEmpty {
            shown[range].inlinePresentationIntent = .stronglyEmphasized
            shown[range].foregroundColor = .primary
            rest = range.upperBound..<shown.endIndex
        }
    }
    return shown
}

/// The chat around a message that was found.
struct FoundMessage: View {
    let account: Account
    let marked: Int64
    let recorder: Recorder
    @State private var messages: [ChatMessage] = []

    var body: some View {
        Group {
            // Enough before and after it to understand it.
            if let index = messages.firstIndex(where: { $0.id == marked }) {
                ConversationView(
                    title: account.name,
                    messages: Array(messages[max(0, index - 100)..<min(messages.count, index + 100)]), marked: marked,
                    isGroup: account.isGroup)
            } else {
                Color.clear
            }
        }
        .task {
            let store = recorder.store
            let id = account.id
            let blocked = recorder.blocked
            messages = await Task.detached { (try? store?.messages(accounts: [id], hiding: blocked)) ?? [] }.value
        }
    }
}

/// A page or window: its picture, the words around what you searched, and all of the text if you want it.
struct PageView: View {
    let hit: PageHit
    let words: [String]
    let store: Store?
    @State private var index: Int

    /// `line` is what an answer rests on: it opens at the moment that has it. The newest one can be empty, because the
    /// page was still loading.
    init(hit: PageHit, words: [String], store: Store?, line: String? = nil) {
        let parts = line.map { searchWords($0).filter { $0.count > 3 } } ?? []
        let texts = hit.moments.map { $0.capture.text.lowercased() }
        let counts = texts.map { text in parts.filter { find($0, in: text) != nil }.count }
        let most = counts.max() ?? 0
        let best =
            most > 0
            ? counts.firstIndex(of: most) : words.isEmpty ? texts.firstIndex { $0.contains(where: \.isLetter) } : 0
        // The rarest word of the line, so that the words around it are shown.
        let rare = best.flatMap { at in
            parts.filter { find($0, in: texts[at]) != nil }.min { a, b in
                texts[at].components(separatedBy: a).count < texts[at].components(separatedBy: b).count
            }
        }
        (self.hit, self.words, self.store) = (hit, words.isEmpty ? rare.map { [$0] } ?? [] : words, store)
        _index = State(initialValue: best ?? 0)
    }

    var body: some View {
        let found = hit.moments[min(index, hit.moments.count - 1)]
        let capture = found.capture
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 12) {
                    PlaceIcon(key: hit.key, size: 44)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(hit.name).type(22, .semibold).lineLimit(2).textSelection(.enabled)
                        Text((hit.isWeb ? hit.key + ", " : "") + "\(capture.app), \(dayAndTime(capture.date))")
                            .foregroundStyle(Color.quiet)
                    }
                    Spacer()
                    if hit.moments.count > 1 {
                        ControlGroup {
                            Button("Earlier", systemImage: "chevron.left") { index += 1 }.disabled(
                                index >= hit.moments.count - 1)
                            Button("Later", systemImage: "chevron.right") { index -= 1 }.disabled(index == 0)
                        }
                        .fixedSize()
                        .help("\(hit.moments.count) moments")
                    }
                }
                MomentPicture(id: found.id, store: store, label: capture.app)
                if hit.item?.isInRow == true { note(rowNote) }
                GroupBox {
                    Text(highlighted(extract(capture.text, around: words), words)).textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading).padding(6)
                }
                Fold("All Text", isOnPage: true) {
                    VStack(alignment: .leading, spacing: 8) {
                        if capture.fromPicture == true { note("Some of this text was read from the picture.") }
                        if capture.onlyNew == true { note("Only the text that was new at this moment.") }
                        Text(capture.text).textSelection(.enabled)
                        if let url = capture.url { note(url) }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.top, 6)
                }
            }
            .padding(24).frame(maxWidth: 760).frame(maxWidth: .infinity)
        }
    }

    private func note(_ text: String) -> some View {
        Text(text).type(12).foregroundStyle(Color.quiet).textSelection(.enabled)
    }
}

/// The picture of a saved moment. Shows nothing if there is none.
struct MomentPicture: View {
    let id: Int64
    let store: Store?
    let label: String
    @State private var picture: NSImage?

    var body: some View {
        ZStack {  // not a Group: an empty one would never start loading
            if let picture {
                Image(nsImage: picture).resizable().scaledToFit()
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay { RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(.separator) }
                    .accessibilityLabel("Picture of \(label)")
            }
        }
        .task(id: id) {
            let found = await loadPicture(store, id)
            if !Task.isCancelled { picture = found }
        }
    }
}

func loadPicture(_ store: Store?, _ id: Int64?) async -> NSImage? {
    guard let store, let id else { return nil }
    return await Task.detached { (try? store.image(id: id)).flatMap { $0 } }.value.flatMap(NSImage.init(data:))
}
