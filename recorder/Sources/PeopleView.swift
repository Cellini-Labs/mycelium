// PeopleView.swift: the People screen. Each person has a short page: who they are, what comes next, and their details.
// The messages behind it are one click away. Every link between accounts can be undone here.

import SwiftUI

struct PeopleView: View {
    @ObservedObject var organiser: Organiser
    let recorder: Recorder
    @Binding var selected: UUID?

    var body: some View {
        let people = organiser.memory.people
        HStack(spacing: 0) {
            VStack(spacing: 0) {
                if organiser.isSortingAgain {
                    HStack(spacing: 8) {
                        ProgressView().controlSize(.small)
                        Text("Sorting your chats again. You can keep using the app.")
                    }
                    .font(.caption).foregroundStyle(.secondary).padding([.horizontal, .bottom], 10)
                } else if let problem = organiser.problem {
                    Label(problem, systemImage: "exclamationmark.triangle").font(.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true).padding([.horizontal, .bottom], 10)
                }
                if let question = organiser.questions.first {
                    QuestionCard(question: question, organiser: organiser).padding([.horizontal, .bottom], 10)
                }
                List(selection: $selected) {
                    ForEach(people.filter { !$0.isGroup }) { PersonRow(person: $0) }
                    if people.contains(where: \.isGroup) {
                        Section {
                            ListName("Groups")
                            ForEach(people.filter(\.isGroup)) { PersonRow(person: $0) }
                        }
                    }
                }
                .scrollContentBackground(.hidden)
            }
            .frame(width: 270)
            Group {
                if let person = people.first(where: { $0.id == selected }) {
                    NavigationStack {
                        PersonPage(person: person, organiser: organiser, recorder: recorder) { selected = $0 }
                    }.id(person.id)
                } else if people.isEmpty {
                    ContentUnavailableView(
                        "No People Yet", systemImage: "person.2",
                        description: Text(
                            "Open a chat in WhatsApp or Discord, or in WhatsApp Web or Instagram in Chrome or Brave, while recording is on. They must be set to English for now."
                                + (Model.shared.savesChats
                                    ? "" : " First turn on Save chats in Settings, under Recording.")))
                } else {
                    ContentUnavailableView("Choose a Person", systemImage: "person.crop.circle")
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .navigationTitle("People")
        .task { await organiser.refresh() }
        .onChange(of: recorder.store.map(ObjectIdentifier.init)) { selected = nil }
    }
}

struct PersonRow: View {
    let person: Person

    var body: some View {
        HStack(spacing: 10) {
            Avatar(name: person.name, isGroup: person.isGroup)
            VStack(alignment: .leading, spacing: 1) {
                Text(person.name).type(14).lineLimit(1)
                Text("\(person.services), \(ago(person.lastMessage ?? person.last))").type(12).foregroundStyle(
                    Color.quiet
                ).lineLimit(1)
            }
        }
        .padding(.vertical, 3)
        .accessibilityElement(children: .combine)
    }
}

extension Person {
    var services: String {
        accounts.map(\.service).reduce(into: []) { if !$0.contains($1) { $0.append($1) } }.joined(separator: " and ")
    }
}

private struct QuestionCard: View {
    let question: SamePersonQuestion
    let organiser: Organiser

    var body: some View {
        let (a, b) = (question.a, question.b)
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: -8) {
                Avatar(name: a.visibleName, size: 28)
                Avatar(name: b.visibleName, size: 28)
                Text("Same person?").type(15, .semibold).padding(.leading, 16)
            }
            Text("\(a.visibleName) on \(a.service) and \(b.visibleName) on \(b.service)").fixedSize(
                horizontal: false, vertical: true)
            Text(
                question.clue.prefix(1).uppercased() + question.clue.dropFirst()
                    + (organiser.questions.count > 1 ? ". \(organiser.questions.count - 1) more after this." : "")
            )
            .type(12).foregroundStyle(Color.quiet).fixedSize(horizontal: false, vertical: true)
            HStack {
                Button("Yes") { organiser.change { $0.join(a.id, b.id, because: "you said so") } }
                Button("No") { organiser.change { $0.keepApart(a.id, b.id) } }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.quinary, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

// MARK: - One person

struct PersonPage: View {
    let person: Person
    @ObservedObject var organiser: Organiser
    let recorder: Recorder
    var select: (UUID) -> Void = { _ in }
    @State private var messages: [ChatMessage] = []
    @State private var details: [Detail] = []
    @State private var subjects: [String]?  // nil until they are read
    @State private var isLoaded = false
    @State private var editing: Detail?
    @State private var source: Detail?
    @State private var isCombining = false
    @State private var newName = ""
    @State private var pointed: String?
    @State private var openedAt: Int64?  // the message that a day in the strip starts with
    @State private var isWide = false  // then the details stand beside the rest

    private var ids: [Int64] { person.accounts.map(\.id) }

    var body: some View {
        let coming = details.upcoming()
        let shown = details.filter { !$0.kind.hasDate }.sorted { order($0) < order($1) }
        ScrollView {
            let sides =
                isWide
                ? AnyLayout(HStackLayout(alignment: .top, spacing: 56))
                : AnyLayout(VStackLayout(alignment: .leading, spacing: 30))
            sides {
                VStack(alignment: .leading, spacing: 30) {
                    header
                    if !person.isGroup, !messages.isEmpty || !coming.isEmpty {
                        TimeStrip(messages: messages, coming: coming, pointed: $pointed) { openedAt = $0 }
                    }
                    if !coming.isEmpty {
                        part("Coming Up") {
                            ForEach(Array(coming.enumerated()), id: \.element.id) { index, detail in
                                line { comingRow(detail) }.modifier(InTurn(index: index + 2))
                            }
                        }
                    }
                }
                .frame(maxWidth: 680, alignment: .leading)
                VStack(alignment: .leading, spacing: 30) {
                    part("Details") {
                        ForEach(Array(shown.enumerated()), id: \.element.id) { index, detail in
                            line {
                                HStack(alignment: .firstTextBaseline, spacing: 8) {
                                    Text(detail.kind.rawValue).foregroundStyle(Color.quiet).frame(
                                        width: 96, alignment: .leading)
                                    Text(value(detail)).textSelection(.enabled).fixedSize(
                                        horizontal: false, vertical: true)
                                    Spacer(minLength: 8)
                                    actions(detail)
                                }
                            }
                            .modifier(InTurn(index: index + coming.count + 2))
                        }
                        if shown.isEmpty, isLoaded {
                            Text(
                                person.isGroup
                                    ? "Nothing found yet. You can add something yourself."
                                    : "Nothing found yet. A birthday, home, work or school appears here when it comes up in a chat, or add it yourself."
                            )
                            .foregroundStyle(Color.quiet).padding(.vertical, 8)
                        }
                        if shown.contains(where: { !$0.isYours }) {
                            Text("“Possibly” means it was found in your messages. The tick keeps it.").type(12)
                                .foregroundStyle(Color.quiet).padding(.top, 8)
                        }
                        Button("Add Detail…", systemImage: "plus") { editing = Detail(kind: .birthday, isYours: true) }
                            .buttonStyle(AccentLink()).padding(.top, 8)
                    }
                    // One or two are shown at once. Only a longer list is folded.
                    if person.accounts.count <= 2 {
                        part("Accounts and Names") { names }
                    } else {
                        VStack(alignment: .leading, spacing: 8) {
                            Fold("Accounts and Names (\(person.accounts.count))", isOnPage: true) { names }
                        }.type(14, .medium)
                    }
                }
                .frame(maxWidth: isWide ? 380 : 680, alignment: .leading)
            }
            .padding(.horizontal, 32).padding(.top, 14).padding(.bottom, 32)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .onGeometryChange(for: Bool.self) {
            $0.size.width >= 1000
        } action: {
            isWide = $0
        }
        .navigationTitle("People")
        .navigationDestination(item: $openedAt) {
            ConversationView(title: person.name, messages: messages, marked: $0, isGroup: person.isGroup)
        }
        .task(id: "\(ids) \(person.last) \(organiser.changes)") { await load() }
        .task(id: "\(messages.count) \(messages.first?.id ?? 0)") {
            guard !messages.isEmpty else { return }  // not loaded yet
            let found = await Subjects.of(messages)
            if !Task.isCancelled { withAnimation(.easeOut(duration: 0.25)) { subjects = found } }
        }
        .sheet(item: $editing) { detail in DetailEditor(detail: detail) { new in change { $0.keep(new, on: $1) } } }
        .sheet(item: $source) { detail in SourceView(detail: detail, person: person.name, recorder: recorder) }
        .sheet(isPresented: $isCombining) { CombineSheet(person: person, organiser: organiser, done: select) }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 16) {
                Avatar(name: person.name, isGroup: person.isGroup, size: 58)
                VStack(alignment: .leading, spacing: 3) {
                    Text(person.name).type(34, .bold).tracking(-1).textSelection(.enabled).accessibilityAddTraits(
                        .isHeader)
                    Text(
                        (person.otherNames.isEmpty ? "" : "Also \(person.otherNames.formatted(.list(type: .and))). ")
                            + "\(person.services)\(person.isGroup ? " group" : ""). "
                            + (messages.first.map { "Last message \($0.sent == nil ? "seen " : "")\(ago($0.date))." }
                                ?? "")
                    )
                    .type(13).foregroundStyle(Color.quiet)
                }
            }
            // Its place is kept while it is written, or everything below would jump.
            if subjects.map({ !$0.isEmpty }) ?? Subjects.canRead(messages) {
                VStack(alignment: .leading, spacing: 5) {
                    Text(
                        subjects == nil
                            ? "Lately: …"
                            : "Lately: "
                                + subjects!.map { $0.prefix(1).uppercased() + $0.dropFirst() }.joined(separator: ", ")
                    )
                    .type(17).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
                    Label("Summarised on this Mac. It can be wrong.", systemImage: "apple.intelligence").type(12)
                        .foregroundStyle(Color.quiet)
                }
                .transition(.opacity)
            }
            HStack(spacing: 10) {
                NavigationLink {
                    ConversationView(title: person.name, messages: messages, isGroup: person.isGroup)
                } label: {
                    Label(
                        "Read \(messages.count == 1 ? "1 Message" : "\(messages.count.formatted()) Messages")",
                        systemImage: "bubble.left.and.bubble.right")
                }
                .disabled(messages.isEmpty)
                if !person.isGroup {
                    NavigationLink {
                        MentionsView(person: person, organiser: organiser, recorder: recorder)
                    } label: {
                        Label("Mentioned by Others", systemImage: "quote.bubble")
                    }
                }
            }
            .buttonStyle(AccentLink()).type(14, .medium)
        }
    }

    private func part(_ name: String, @ViewBuilder _ content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(name).type(15, .semibold).padding(.bottom, 6).accessibilityAddTraits(.isHeader)
            content()
        }
    }

    private func line(@ViewBuilder _ content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Divider().opacity(0.6)
            content().padding(.vertical, 9)
        }
    }

    private func comingRow(_ detail: Detail) -> some View {
        let date = detail.next(after: Date()) ?? Date()  // its time can pass while this is drawn
        return HStack(spacing: 12) {
            DayTile(date: date)
            VStack(alignment: .leading, spacing: 2) {
                Text(title(of: detail, person: person.name)).fixedSize(horizontal: false, vertical: true)
                Text(dayText(date, hasTime: detail.hasTime)).type(13).foregroundStyle(Color.quiet)
            }
            Spacer()
            actions(detail)
        }
        .contentShape(Rectangle())
        .onHover { if $0 { pointed = detail.id } else if pointed == detail.id { pointed = nil } }
    }

    @ViewBuilder
    private func actions(_ detail: Detail) -> some View {
        if !detail.isYours {
            PossiblyLabel()
            Button("Confirm", systemImage: "checkmark.circle") { change { $0.keep(detail, on: $1) } }
                .labelStyle(.iconOnly).buttonStyle(IconButton()).help("That is right").accessibilityLabel(
                    "Confirm \(detail.kind.rawValue): \(detail.text)")
        }
        Menu {
            if detail.quote != nil { Button("Show Message", systemImage: "text.bubble") { source = detail } }
            Button("Edit…", systemImage: "pencil") { editing = detail }
            Button("Remove", systemImage: "trash", role: .destructive) { change { $0.remove(detail, from: $1) } }
        } label: {
            Image(systemName: "ellipsis.circle")
        }
        .menuStyle(.button).buttonStyle(IconButton()).menuIndicator(.hidden).fixedSize().help("Edit or remove")
        .accessibilityLabel("More for \(detail.kind.rawValue): \(detail.text)")
    }

    private var names: some View {
        VStack(alignment: .leading, spacing: 0) {
            accounts
            if person.accounts.contains(where: { !($0.removedDetails ?? []).isEmpty }) {
                Button("Bring Back Removed Details") { change { $0.bringBackDetails(of: $1) } }.buttonStyle(
                    AccentLink()
                ).padding(.top, 10)
            }
        }
        .type(14)
    }

    private var accounts: some View {
        Group {
            ForEach(person.accounts) { account in
                // "Not the same" can be noted on either of the two accounts.
                let isKeptApart =
                    !account.separate.isEmpty || organiser.memory.accounts.contains { $0.separate.contains(account.id) }
                line {
                    HStack(alignment: .top) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(account.service)
                            Group {
                                Text(
                                    account.visibleName
                                        + (account.handle.map { $0 == account.visibleName ? "" : " (\($0))" } ?? ""))
                                if let link = account.link { Text("Linked \(dayAndMonth(link.date)): \(link.reason)") }
                            }
                            .type(13).foregroundStyle(Color.quiet)
                        }
                        Spacer(minLength: 8)
                        if person.accounts.count > 1 {
                            Button("Separate") { organiser.change { $0.separate(account.id) } }
                                .accessibilityLabel("Separate \(account.service) \(account.name)")
                        }
                        if isKeptApart {
                            Button("Ask Again") { organiser.change { $0.askAgain(account.id) } }
                                .help("You said this account is not the same person as another one. This forgets that.")
                        }
                    }
                }
            }
            if person.isGroup {
                Text("Groups can't be combined with a person.").foregroundStyle(Color.quiet)
            } else {
                ForEach(person.otherNames, id: \.self) { name in
                    line {
                        HStack {
                            Text("Nickname").foregroundStyle(Color.quiet).frame(width: 96, alignment: .leading)
                            Text(name)
                            Spacer(minLength: 8)
                            Button("Remove") { change { $0.removeName(name, from: $1) } }.accessibilityLabel(
                                "Remove the name \(name)")
                        }
                    }
                }
                line {
                    HStack {
                        TextField("Nickname", text: $newName, prompt: Text("Add a nickname")).labelsHidden().onSubmit(
                            addName)
                        Button("Add", action: addName).buttonStyle(AccentLink()).disabled(
                            !newName.contains(where: \.isLetter)
                        ).accessibilityLabel("Add this nickname")
                    }
                }
                Button("Combine with Another Contact…", systemImage: "person.2") { isCombining = true }.buttonStyle(
                    AccentLink()
                ).padding(.top, 4)
            }
        }
    }

    private func addName() {
        let name = newName
        guard name.contains(where: \.isLetter) else { return }
        change { $0.addName(name, to: $1) }
        newName = ""
    }

    private func change(_ edit: @escaping @Sendable (inout [Account], [Int64]) -> Void) {
        let ids = ids
        organiser.change { edit(&$0, ids) }
    }

    private func order(_ detail: Detail) -> Int { Detail.Kind.allCases.firstIndex(of: detail.kind)! }

    private func load() async {
        guard let store = recorder.store else { return }
        let person = person
        let blocked = recorder.blocked.union(alwaysBlocked)
        let accounts = organiser.memory.accounts
        let (all, found) = await Task.detached { () -> ([ChatMessage], [Detail]) in
            var own: [Int64: [ChatMessage]] = [:]
            for account in person.accounts {
                own[account.id] = (try? store.messages(accounts: [account.id], hiding: blocked)) ?? []
            }

            var all = own.values.flatMap { $0 }
            if person.isGroup {
                // Messages of a group are saved with the person who wrote them.
                let (name, service) = (person.accounts[0].name, person.accounts[0].service)
                let writers = Dictionary(
                    uniqueKeysWithValues: accounts.filter { $0.service == service }.map { ($0.id, $0.name) })
                all = ((try? store.everyMessage(hiding: blocked)) ?? []).compactMap { account, message in
                    guard message.chat == name, let writer = writers[account] else { return nil }
                    var message = message
                    message.chat = message.isMine ? nil : message.sender ?? writer  // shown above the message
                    return message
                }
            }
            return (all.sorted { ($0.date, $0.id) > ($1.date, $1.id) }, person.details(from: own, hiding: blocked))
        }.value
        guard !Task.isCancelled else { return }
        (messages, details, isLoaded) = (all, found, true)
    }
}

/// The last four weeks as a bar for each day, and on the same line the dates that are still to come.
private struct TimeStrip: View {
    let messages: [ChatMessage]
    let coming: [Detail]
    @Binding var pointed: String?
    let open: (Int64) -> Void  // the first message of a day
    @State private var day: Int?
    @FocusState private var hasFocus: Bool
    @State private var isGrown = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let before = 27, after = 35, height = 60.0

    var body: some View {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        let days = messages.reduce(into: [Int: (mine: Int, all: Int)]()) { found, message in
            guard
                let back = calendar.dateComponents([.day], from: calendar.startOfDay(for: message.date), to: today).day,
                (0...before).contains(back)
            else { return }
            found[-back, default: (0, 0)].all += 1
            if message.isMine { found[-back]!.mine += 1 }
        }
        let most = Double(max(days.values.map(\.all).max() ?? 1, 4))
        let dates = coming.compactMap { detail in
            detail.next(after: Date()).flatMap { date in
                calendar.dateComponents([.day], from: today, to: calendar.startOfDay(for: date)).day.map {
                    (detail: detail, date: date, day: $0)
                }
            }
        }
        .filter { $0.day <= after }
        VStack(alignment: .leading, spacing: 8) {
            GeometryReader { room in
                let step = room.size.width / Double(before + after + 1)
                ZStack(alignment: .topLeading) {
                    ForEach(-before...0, id: \.self) { index in
                        let one = days[index] ?? (0, 0)
                        // One message must be seen too
                        let tall = one.all == 0 ? 0 : max(Double(one.all) / most * (height - 4), 10)
                        Button {
                            read(index)
                        } label: {
                            VStack(spacing: 0) {
                                Spacer(minLength: 0)
                                Rectangle().fill(.primary.opacity(day == index ? 0.55 : 0.28)).frame(
                                    height: tall * Double(one.all - one.mine) / Double(max(one.all, 1)))
                                Rectangle().fill(.accent).frame(
                                    height: tall * Double(one.mine) / Double(max(one.all, 1)))
                            }
                            .frame(width: max(step - 2, 2), height: height)
                            .scaleEffect(y: isGrown ? 1 : 0, anchor: .bottom)
                            .animation(
                                reduceMotion
                                    ? nil : Motion.inOrder(Double(index + before) / Double(before), over: 0.45),
                                value: isGrown
                            )
                            .frame(width: step).background(.primary.opacity(day == index ? 0.1 : 0)).contentShape(
                                Rectangle())
                        }
                        .buttonStyle(.plain).focusable(false)
                        .onHover { if $0 { day = index } else if day == index { day = nil } }
                        .pointerStyle(one.all > 0 ? .link : nil)
                        .offset(x: Double(index + before) * step)
                    }
                    Rectangle().fill(.separator).frame(height: 1).offset(y: height)
                    Rectangle().fill(.accent).frame(width: 1, height: height + 5).offset(x: Double(before + 1) * step)
                    ForEach(dates, id: \.detail.id) { one in
                        let isPointed = pointed == one.detail.id
                        VStack(spacing: 0) {
                            Circle().fill(isPointed ? .accent : .page).strokeBorder(.accent, lineWidth: 1.5).frame(
                                width: 9, height: 9)
                            Rectangle().fill(.accent).frame(width: 1.5)
                        }
                        .frame(width: 24, height: isGrown ? (isPointed ? 34 : 22) : 0, alignment: .top).clipped()
                        .contentShape(Rectangle())
                        .onHover {
                            if $0 { pointed = one.detail.id } else if pointed == one.detail.id { pointed = nil }
                        }
                        .position(
                            x: (Double(one.day + before) + 0.5) * step,
                            y: height - (isGrown ? (isPointed ? 17 : 11) : 0)
                        )
                        .animation(
                            reduceMotion
                                ? nil
                                : isGrown && pointed != nil
                                    ? Motion.open
                                    : Motion.inOrder(1, over: 0.45 + Double(one.day) / Double(after) * 0.3),
                            value: isGrown
                        )
                        .animation(reduceMotion ? nil : Motion.open, value: pointed)
                    }
                    ForEach([-before, 0, after], id: \.self) { index in
                        Text(
                            index == 0
                                ? "Today"
                                : calendar.date(byAdding: .day, value: index, to: today)!.formatted(
                                    .dateTime.day().month(.abbreviated))
                        ).type(12).foregroundStyle(index == 0 ? AnyShapeStyle(.accent) : AnyShapeStyle(Color.quiet))
                            .fixedSize()
                            .frame(width: 80, alignment: index == 0 ? .center : index < 0 ? .leading : .trailing)
                            .offset(
                                x: index == 0 ? Double(before + 1) * step - 40 : index < 0 ? 0 : room.size.width - 80,
                                y: height + 7)
                    }
                }
            }
            .frame(height: height + 22)
            .overlay {
                RoundedRectangle(cornerRadius: 6).strokeBorder(.accent, lineWidth: hasFocus ? 1.5 : 0).padding(-6)
                    .allowsHitTesting(false)
            }
            Text(caption(days, dates.first { $0.detail.id == pointed }.map { $0.date })).type(13).foregroundStyle(
                Color.quiet
            ).lineLimit(1)
        }
        .onAppear { isGrown = true }
        .accessibilityElement().accessibilityLabel("Messages of the last four weeks, and dates to come")
        .accessibilityValue(day == nil ? "\(days.count) days with messages, \(dates.count) dates" : caption(days, nil))
        .accessibilityAdjustableAction { step($0 == .increment ? 1 : -1) }
        .accessibilityAction { if let day { read(day) } }
        // The arrow keys do what pointing does.
        .focusable().focusEffectDisabled().focused($hasFocus)
        .onKeyPress(.leftArrow) {
            step(-1)
            return .handled
        }.onKeyPress(.rightArrow) {
            step(1)
            return .handled
        }.onKeyPress(.return) {
            if let day { read(day) }
            return .handled
        }
        .onChange(of: hasFocus) { day = hasFocus ? day ?? 0 : nil }
    }

    private func read(_ day: Int) {
        let date = Calendar.current.date(byAdding: .day, value: day, to: Date())!
        if let first = messages.last(where: { Calendar.current.isDate($0.date, inSameDayAs: date) }) { open(first.id) }
    }

    private func step(_ days: Int) { day = min(max((day ?? 0) + days, -before), 0) }

    private func caption(_ days: [Int: (mine: Int, all: Int)], _ date: Date?) -> String {
        if let date { return dayText(date, hasTime: false) }
        guard let day else {
            return "Messages of the last four weeks, yours in colour, and the dates to come. Click a day to read it."
        }
        let name = Calendar.current.date(byAdding: .day, value: day, to: Date())!.formatted(
            .dateTime.weekday(.wide).day().month(.wide))
        let one = days[day] ?? (0, 0)
        return one.all == 0
            ? "\(name): no messages"
            : "\(name): \(one.all == 1 ? "1 message" : "\(one.all) messages"), \(one.mine) from you. Click to read"
    }
}

func title(of detail: Detail, person: String) -> String {
    switch detail.kind {
    case .birthday: "\(person)’s birthday"
    case .call: detail.quote == nil && !detail.text.isEmpty ? detail.text : "Call with \(person)"
    default: detail.text.isEmpty ? detail.kind.rawValue : detail.text
    }
}

private func value(_ detail: Detail) -> String {
    guard let birthday = detail.birthday else { return detail.text }
    let date = Calendar(identifier: .gregorian).date(
        from: DateComponents(year: birthday.year ?? 2024, month: birthday.month, day: birthday.day))!
    return date.formatted(birthday.year == nil ? .dateTime.day().month(.wide) : .dateTime.day().month(.wide).year())
}

// MARK: - Editing and proof

private struct DetailEditor: View {
    @State var detail: Detail
    let save: (Detail) -> Void
    @State private var date = Date()
    // Nothing is chosen at first, so that today can't be saved as a birthday by mistake.
    @State private var month: Int?
    @State private var dayOfMonth: Int?
    @State private var year = ""  // text, because a number field passes its value on only after Return
    @State private var knowsYear = false
    @Environment(\.dismiss) private var dismiss

    init(detail: Detail, save: @escaping (Detail) -> Void) {
        _detail = State(initialValue: detail)
        self.save = save
        _date = State(initialValue: detail.date ?? Calendar.current.startOfDay(for: Date()))
        (_month, _dayOfMonth, _year) = (
            State(initialValue: detail.birthday?.month), State(initialValue: detail.birthday?.day),
            State(initialValue: detail.birthday?.year.map(String.init) ?? "")
        )
        _knowsYear = State(initialValue: detail.birthday?.year != nil)
    }

    var body: some View {
        VStack(spacing: 0) {
            Form {
                Picker("Kind", selection: $detail.kind) {
                    ForEach(Detail.Kind.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
                if detail.kind == .birthday {
                    Picker("Month", selection: $month) {
                        Text("Choose").tag(Int?.none)
                        ForEach(1...12, id: \.self) { Text(months[$0 - 1]).tag(Int?.some($0)) }
                    }
                    Picker("Day", selection: $dayOfMonth) {
                        Text("Choose").tag(Int?.none)
                        ForEach(1...31, id: \.self) { Text("\($0)").tag(Int?.some($0)) }
                    }
                    Toggle("I know the year", isOn: $knowsYear)
                    if knowsYear { TextField("Year", text: $year) }
                } else {
                    TextField(detail.kind.hasDate ? "What" : detail.kind.rawValue, text: $detail.text)
                }
                if detail.kind.hasDate {
                    DatePicker(
                        "Date", selection: $date, displayedComponents: detail.hasTime ? [.date, .hourAndMinute] : .date)
                    Toggle("At a set time", isOn: $detail.hasTime)
                }
            }
            .formStyle(.grouped)
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Save") {
                    save(finished)
                    dismiss()
                }.keyboardShortcut(.defaultAction)
                    .disabled(
                        detail.kind == .birthday
                            ? birthday == nil
                            : detail.kind != .call && detail.text.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            .padding([.horizontal, .bottom], 20)
        }
        .frame(width: 400)
        .fixedSize(horizontal: false, vertical: true)
    }

    /// In the language of the Mac. A calendar made by hand has none, and says "M03".
    private var months: [String] {
        var western = Calendar(identifier: .gregorian)
        western.locale = .current
        return western.standaloneMonthSymbols
    }

    /// Nil until it is a day that exists.
    private var birthday: Detail.Birthday? {
        let year = Int(year.trimmingCharacters(in: .whitespaces))
        guard let month, let dayOfMonth, !knowsYear || year != nil else { return nil }
        let western = Calendar(identifier: .gregorian)
        let parts = DateComponents(calendar: western, year: knowsYear ? year : 2024, month: month, day: dayOfMonth)
        guard parts.isValidDate, let date = parts.date, !knowsYear || date <= Date() && year! >= 1900 else {
            return nil
        }
        return .init(day: dayOfMonth, month: month, year: knowsYear ? year : nil)
    }

    private var finished: Detail {
        var new = detail
        new.birthday = detail.kind == .birthday ? birthday : nil
        new.date = detail.kind.hasDate ? (detail.hasTime ? date : Calendar.current.startOfDay(for: date)) : nil
        if detail.kind == .birthday { new.text = "" }
        return new
    }
}

/// The message that a detail came from, and the picture of that moment.
private struct SourceView: View {
    let detail: Detail
    let person: String
    let recorder: Recorder
    @State private var moment: Found?
    @State private var isLoaded = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(detail.saidByYou == true ? "You wrote to \(person)" : "\(person) wrote").type(15, .semibold)
            Bubble(text: detail.quote ?? "", isMine: detail.saidByYou ?? false)
            Text(detail.said.map { "Sent \(dayAndTime($0))" } ?? "First seen \(dayAndTime(detail.seen!))")
                .type(13).foregroundStyle(Color.quiet)
            if let moment {
                MomentPicture(id: moment.id, store: recorder.store, label: moment.capture.app).frame(maxHeight: 340)
            } else if isLoaded {
                Text("The saved moment behind it is no longer there.").foregroundStyle(Color.quiet)
            }
            HStack {
                Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 520)
        .task {
            guard let store = recorder.store, let seen = detail.seen, let app = detail.app else { return }
            let blocked = recorder.blocked
            moment = await Task.detached { (try? store.moment(seen: seen, app: app, hiding: blocked)).flatMap { $0 } }
                .value
            isLoaded = true
        }
    }
}

// MARK: - Messages

struct Bubble: View {
    let text: String
    let isMine: Bool

    var body: some View {
        Text(text).textSelection(.enabled)
            .padding(.horizontal, 12).padding(.vertical, 7)
            .foregroundStyle(isMine ? AnyShapeStyle(.onAccent) : AnyShapeStyle(.primary))
            .background(
                isMine ? AnyShapeStyle(Paint.strong) : AnyShapeStyle(.quaternary),
                in: RoundedRectangle(cornerRadius: 16))  // continuous corners get flat sides on a single line
    }
}

/// The last 500 messages, and more if the marked one is older. Oldest at the top, as in a chat app.
struct ConversationView: View {
    let title: String
    let messages: [ChatMessage]  // newest first
    var marked: Int64?
    var isGroup = false  // then each message says who wrote it, and otherwise from which group it is

    var body: some View {
        let shown = Array(messages.prefix(max(500, (messages.firstIndex { $0.id == marked } ?? 0) + 50)).reversed())
        ScrollViewReader { scroll in
            ScrollView {
                LazyVStack(spacing: 3) {
                    ForEach(Array(shown.enumerated()), id: \.element.id) { index, message in
                        let before = index > 0 ? shown[index - 1] : nil
                        if before.map({ message.date.timeIntervalSince($0.date) > 3600 }) ?? true {
                            Text(
                                (message.sent == nil ? "Seen " : "")
                                    + message.date.formatted(
                                        .dateTime.weekday(.abbreviated).day().month(.abbreviated).hour().minute())
                            )
                            .type(12).foregroundStyle(Color.quiet).padding(.top, 14).padding(.bottom, 4)
                        }
                        VStack(alignment: message.isMine ? .trailing : .leading, spacing: 2) {
                            if let place = message.chat, before?.chat != place || before?.isMine == true {
                                Group {
                                    if isGroup {
                                        Text(place)
                                    } else {
                                        Label("In the group \(place)", systemImage: "person.2.fill")
                                    }
                                }
                                .type(12).foregroundStyle(Color.quiet).padding(.horizontal, 12).padding(.top, 6)
                            } else if !isGroup, message.chat == nil, before?.chat != nil {
                                Label("Only you two", systemImage: "person.fill").type(12).foregroundStyle(Color.quiet)
                                    .padding(.horizontal, 12).padding(.top, 6)
                            }
                            Bubble(text: message.text, isMine: message.isMine)
                                .overlay {
                                    if message.id == marked {
                                        RoundedRectangle(cornerRadius: 19, style: .circular).strokeBorder(
                                            .primary, lineWidth: 2
                                        ).padding(-4)
                                    }
                                }
                        }
                        .frame(maxWidth: 440, alignment: message.isMine ? .trailing : .leading)
                        .frame(maxWidth: .infinity, alignment: message.isMine ? .trailing : .leading)
                        .accessibilityElement(children: .combine)
                        .accessibilityLabel(
                            (message.id == marked ? "Found message. " : "")
                                + "\(message.isMine ? "You" : isGroup ? message.chat ?? "Somebody" : message.chat.map { "Them, in the group \($0)" } ?? "Them"): \(message.text)"
                        )
                        .id(message.id)
                    }
                }
                .padding(20).frame(maxWidth: 760).frame(maxWidth: .infinity)  // in a wide window the two sides stay near each other
            }
            .defaultScrollAnchor(marked == nil ? .bottom : .center)
            .task(id: marked) {
                // Only after the first layout does it go there. The second time is for heights that were still a guess.
                for wait in [30, 120] {
                    try? await Task.sleep(for: .milliseconds(wait))
                    if !Task.isCancelled, let marked { scroll.scrollTo(marked, anchor: .center) }
                }
            }
        }
        .navigationTitle(title)
    }
}

private struct MentionsView: View {
    let person: Person
    @ObservedObject var organiser: Organiser
    let recorder: Recorder
    @State private var mentions: [Mention] = []
    @State private var isLoaded = false

    var body: some View {
        let ids = person.accounts.map(\.id)
        let removed = Set(person.accounts.flatMap { ($0.mentions ?? [:]).filter { !$0.value }.keys })
        Form {
            PageHeader {
                Text("\(person.name), Mentioned by Others").type(22, .semibold).accessibilityAddTraits(.isHeader)
            }
            Section {
                ForEach(mentions.prefix(500)) { mention in
                    HStack(alignment: .top) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(mention.message.text).textSelection(.enabled)
                            Text(
                                "\(mention.speaker ?? "You"), in \(mention.chat.isGroup ? "the group" : "your chat with") \(mention.chat.name), \(ago(mention.message.date))"
                            )
                            .type(12).foregroundStyle(Color.quiet)
                        }
                        Spacer()
                        if mention.certainty == .possible {
                            PossiblyLabel()
                            Button("Yes") { organiser.change { $0.decide(mention.key, about: ids, true) } }
                                .accessibilityLabel("Yes, this is about \(person.name): \(mention.message.text)")
                        }
                        Button("Remove") { organiser.change { $0.decide(mention.key, about: ids, false) } }
                            .accessibilityLabel("Remove: \(mention.message.text)")
                    }
                }
                if mentions.isEmpty, isLoaded { Text("Nothing found").foregroundStyle(Color.quiet) }
            } footer: {
                Text(
                    "From your chats with other people. A name can fit two people, so each one says Possibly until you press Yes."
                )
            }
            if !removed.isEmpty {
                Button("Bring Back \(removed.count) Removed") {
                    organiser.change { accounts in for key in removed { accounts.decide(key, about: ids, nil) } }
                }
            }
        }
        .pageStyle()
        .navigationTitle("Mentions of \(person.name)")
        // New names or messages anywhere can change them.
        .task(id: "\(person.id) \(organiser.changes)") {
            guard let store = recorder.store else { return mentions = [] }
            let accounts = organiser.memory.accounts
            let blocked = recorder.blocked
            let found = await Task.detached {
                (try? store.mentions(of: person, accounts: accounts, hiding: blocked)) ?? []
            }.value
            if !Task.isCancelled { (mentions, isLoaded) = (found, true) }
        }
    }
}

/// Puts two contacts together because you say they are one person. "Separate" undoes it.
private struct CombineSheet: View {
    let person: Person
    let organiser: Organiser
    let done: (UUID) -> Void
    @State private var search = ""
    @State private var chosen: UUID?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let words = searchWords(search)
        let people = organiser.memory.people.filter {
            $0.id != person.id && !$0.isGroup && (words.isEmpty || $0.isFound(by: words))
        }
        VStack(alignment: .leading, spacing: 12) {
            Text("Who is the same person as \(person.name)?").type(15, .semibold)
            TextField("Find a contact", text: $search).textFieldStyle(.roundedBorder)
            List(people, selection: $chosen) { PersonRow(person: $0) }
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            Text("You can undo this with Separate. Groups are not listed.").type(12).foregroundStyle(Color.quiet)
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Combine") {
                    guard let other = people.first(where: { $0.id == chosen }) else { return }
                    let (a, b) = (person.accounts[0].id, other.accounts[0].id)
                    organiser.change { $0.combine(a, b) }
                    dismiss()
                    done(person.id)
                }
                .keyboardShortcut(.defaultAction).disabled(!people.contains { $0.id == chosen })
            }
        }
        .padding(20).frame(width: 380, height: 440)
    }
}
