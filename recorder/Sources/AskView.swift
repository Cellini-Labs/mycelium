// AskView.swift: the Ask screen. Each answer is a short line, then the evidence in groups, or as a tree of what is
// connected.

import SwiftUI

struct AskView: View {
    @ObservedObject var asker: Asker
    @ObservedObject var organiser: Organiser
    @ObservedObject var recorder: Recorder
    let openPerson: (UUID) -> Void
    let setUp: (OnlineAI) -> Void  // one that needs a key or your yes first
    @State private var text = ""
    @State private var opened: Evidence?
    @State private var showsPast = false
    @State private var isClearing = false
    @State private var isFollowing = true  // stays at the newest answer until you scroll away from it
    @State private var isAtEnd = true
    @State private var height: CGFloat = 0  // of all answers
    @FocusState private var isTyping: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private static let width = 1040.0

    var body: some View {
        let isEmpty = asker.answers.isEmpty && asker.working == nil
        VStack(spacing: 0) {
            if isEmpty { Spacer() } else { answers.transition(.opacity) }
            field(isLarge: isEmpty)
            if isEmpty {
                start.transition(.opacity)
                Spacer()
                Spacer()
            }
        }
        .animation(reduceMotion ? nil : Motion.move, value: isEmpty)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .navigationTitle("Ask")
        .toolbar(removing: .title)
        .onAppear { isTyping = true }
        .task(id: asker.answering) { if asker.answering == nil { _ = await Qwen.shared.start() } }  // so that the first answer does not have to wait for it
        .sheet(isPresented: $showsPast) {
            PastQuestions(store: asker.store, blocked: recorder.blocked) { asker.forget(saved: $0) }
        }
        .toolbar {
            ToolbarItem {
                Button {
                    showsPast = true
                } label: {
                    Image(systemName: "clock.arrow.circlepath").type(13).frame(width: 28, height: 28).background(
                        .raised, in: Circle()
                    ).contentShape(Circle())
                }
                .buttonStyle(.plain).foregroundStyle(Color.quiet).accessibilityLabel("Past questions").help(
                    "The questions you asked before, and their answers")
            }
            .sharedBackgroundVisibility(.hidden)
        }
        .sheet(item: $opened) { EvidenceSheet(evidence: $0, organiser: organiser, recorder: recorder) }
    }

    private var answers: some View {
        ScrollViewReader { scroll in
            // The start of the newest answer goes to the top, or as far up as there is something below it. So a short
            // answer is all in view, and a long one can be read from its first line.
            let showNewest = { (isAnimated: Bool) in
                withAnimation(isAnimated && !reduceMotion ? Motion.move : nil) {
                    if asker.working != nil {
                        scroll.scrollTo("working", anchor: .top)
                    } else if let id = asker.answers.last?.id {
                        scroll.scrollTo(id, anchor: .top)
                    }
                }
            }
            ScrollView {
                // Not lazy: the place of the newest answer has to be known before it is on the screen.
                VStack(alignment: .leading, spacing: 84) {
                    ForEach(asker.answers) { answer in
                        AnswerView(answer: answer, asker: asker, blocked: recorder.blocked, openPerson: openPerson) {
                            opened = $0
                        } willChange: {
                            isFollowing = false
                        }
                        .equatable().padding(.top, 14).id(answer.id)
                    }
                    if let working = asker.working {
                        VStack(alignment: .leading, spacing: 14) {
                            QuestionText(text: working)
                            HStack(spacing: 8) {
                                ProgressView().controlSize(.small)
                                Text((asker.doing ?? "Looking through what was saved") + "…").type(17).lineLimit(2)
                                    .foregroundStyle(Color.quiet)
                            }
                        }
                        .id("working")
                    }
                }
                .padding(.horizontal, 40).padding(.vertical, 20).frame(maxWidth: Self.width, alignment: .leading).frame(
                    maxWidth: .infinity)
            }
            .onAppear {
                isFollowing = true
                showNewest(false)
            }
            .onChange(of: asker.answers.last?.id) { if let new = asker.answers.last { announce(new.headline) } }
            .onChange(of: asker.working) {
                if asker.working != nil || isAtEnd { isFollowing = true }
                if isFollowing { showNewest(true) }
            }
            // Also when pictures arrive, which makes an answer longer after it is there.
            .onScrollGeometryChange(for: CGFloat.self) {
                $0.contentSize.height
            } action: { _, now in
                height = now
            }
            .task(id: height) {
                if isFollowing { showNewest(false) }
                try? await Task.sleep(for: .milliseconds(600))  // when everything that moved is in its place
                if isFollowing, !Task.isCancelled { showNewest(false) }
            }
            .onScrollGeometryChange(for: Bool.self) {
                $0.contentSize.height - $0.visibleRect.maxY < 40
            } action: { _, now in
                isAtEnd = now
            }
            .onScrollPhaseChange { _, phase in
                // The next answer is shown again
                if phase == .tracking || phase == .interacting { isFollowing = false }
            }
            .overlay(alignment: .bottom) {  // the end of an answer stands on the left
                if !isFollowing, !isAtEnd {
                    Button("Newest answer", systemImage: "arrow.down") {
                        isFollowing = true
                        showNewest(true)
                    }
                    .buttonStyle(.plain).type(13, .medium).padding(.horizontal, 14).padding(.vertical, 8)
                    .background(.raised, in: Capsule()).overlay { Capsule().strokeBorder(.primary.opacity(0.12)) }
                    .padding(.bottom, 6)
                    .padding(.horizontal, 40).frame(maxWidth: Self.width, alignment: .trailing).transition(.opacity)
                }
            }
            .animation(reduceMotion ? nil : Motion.touch, value: isFollowing || isAtEnd)
        }
    }

    private var start: some View {
        VStack(alignment: .leading, spacing: 14) {
            ForEach(Array(examples.enumerated()), id: \.element) { index, example in
                Button(example) { asker.ask(example) }.buttonStyle(AccentLink()).type(15).modifier(InTurn(index: index))
            }
            Text(
                asker.answering.map {
                    "In English. \($0.name) answers online: your question and the saved text found for it go to \($0.company)."
                }
                    ?? "In English. Works on this Mac, and nothing is sent anywhere."
            ).type(13).foregroundStyle(Color.quiet).padding(.top, 8)
        }
        .padding(.horizontal, 62).padding(.top, 14).frame(maxWidth: Self.width, alignment: .leading)
    }

    private var examples: [String] {
        // One click sends it, so it names nobody while chats stay here.
        let person =
            asker.answering.map { asker.settings(of: $0).choice?.sendsChats != true } == true
            ? nil : organiser.memory.people.first { !$0.isGroup && $0.name.contains(where: \.isLetter) }
        return (person.map { ["What did I talk about with \($0.name)?"] } ?? []) + [
            "What did I do today?", "What did I watch this week?",
        ]
    }

    /// Large while there is nothing else, and below the answers after that. It is the same field, so what you type
    /// stays.
    private func field(isLarge: Bool) -> some View {
        HStack(spacing: 10) {
            TextField(
                "Ask", text: $text, prompt: Text(isLarge ? "Ask about anything you did" : "Ask a follow-up"),
                axis: .vertical
            )
            .textFieldStyle(.plain).type(isLarge ? 30 : 17, isLarge ? .semibold : .regular).tracking(isLarge ? -0.6 : 0)
            .lineLimit(1...4).focused($isTyping).onSubmit(send)
            picker(isLarge: isLarge)
            Button("Ask", systemImage: "arrow.up.circle.fill", action: send)
                .labelStyle(.iconOnly).buttonStyle(.borderless).type(isLarge ? 30 : 24)
                .disabled(
                    text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || asker.working != nil
                        || recorder.store == nil)
            if !isLarge {
                Button("Clear answers", systemImage: "trash") { isClearing = true }.labelStyle(.iconOnly).buttonStyle(
                    .plain
                ).foregroundStyle(Color.quiet)
                    .help("Clear this conversation. The answers stay in Past questions.")
                    .confirmationDialog("Clear this conversation?", isPresented: $isClearing) {
                        Button("Clear") { asker.forget() }
                    } message: {
                        Text("The answers stay in Past questions.")
                    }
            }
        }
        .padding(.horizontal, isLarge ? 22 : 18).padding(.vertical, isLarge ? 18 : 11)
        .background(.raised, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .padding(.horizontal, 40).padding(.bottom, 18).padding(.top, isLarge ? 0 : 8).frame(maxWidth: Self.width)
    }

    /// Who answers, and the others. One without a key or your yes opens Settings, so nothing new goes online from here.
    private func picker(isLarge: Bool) -> some View {
        Menu {
            Section(asker.answers.isEmpty ? "Who answers?" : "Another AI starts a new chat") {
                Toggle(
                    "This Mac, nothing is sent",
                    isOn: Binding(get: { asker.answering == nil }, set: { _ in asker.answer(with: nil) }))
                ForEach(asker.online, id: \.ai) { one in
                    if one.isReady {
                        Toggle(
                            "\(one.ai.name), online at \(one.ai.company)",
                            isOn: Binding(get: { one.isOn }, set: { _ in asker.answer(with: one.ai) }))
                    } else {
                        Button("Set Up \(one.ai.name)…") { setUp(one.ai) }
                    }
                }
            }
            if asker.claude.choice?.sortsTopics == true { Text("Without Claude here, this Mac sorts your topics") }
            if asker.claude.isReady, asker.claude.kept?.sortsTopics == true {
                Text("With Claude here, it also sorts your topics again")
            }
        } label: {
            ChoiceName(
                name: asker.answering?.name ?? "This Mac",
                symbol: asker.answering == nil ? "lock" : "icloud.and.arrow.up")
        }
        .choiceMenu().type(isLarge ? 15 : 13, .medium).fixedSize().disabled(
            asker.working != nil || recorder.store == nil
        )
        .help(
            asker.answering.map { "\($0.name) answers, online at \($0.company)" }
                ?? "The AI on this Mac answers, and nothing is sent"
        ).accessibilityLabel("Who answers: \(asker.answering?.name ?? "the AI on this Mac")")
    }

    private func send() {
        let question = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !question.isEmpty, asker.working == nil, recorder.store != nil else { return }
        asker.ask(question)
        text = ""
    }
}

private struct QuestionText: View {
    let text: String
    var body: some View {
        Text(text).type(17, .medium).foregroundStyle(Color.quiet).textSelection(.enabled).fixedSize(
            horizontal: false, vertical: true
        ).accessibilityAddTraits(.isHeader)
    }
}

/// Drawn again only when something in it changed, and not with every key you type or everything the recorder does.
private struct AnswerView: View, Equatable {
    let answer: Answer  // only `told` and `notes` change later, see ==
    let asker: Asker
    let store: Store?
    let isWorking: Bool
    let blocked: Set<String>
    let openPerson: (UUID) -> Void
    let open: (Evidence) -> Void
    let willChange: () -> Void  // before it gets longer or shorter by a click
    @State private var showsTree: Bool
    @State private var showsAll: Bool  // everything it is based on
    @State private var didCopy = false
    @State private var showsMore = false  // the rest of the text, and where the rows are from
    @State private var aside: String?  // whose reason is shown, of those who are not clear
    @State private var showsRest = false  // the sources after the first three
    @State private var source: Evidence?  // the one whose saved words are shown
    @State private var whole: Set<String> = []
    @State private var pictures: [String: Int64] = [:]  // the evidence that has one
    @Namespace private var space
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    nonisolated static func == (a: Self, b: Self) -> Bool {
        a.answer.id == b.answer.id && a.answer.told == b.answer.told && a.answer.notes == b.answer.notes
            && a.store === b.store && a.isWorking == b.isWorking && a.blocked == b.blocked
    }

    init(
        answer: Answer, asker: Asker, blocked: Set<String>, openPerson: @escaping (UUID) -> Void,
        open: @escaping (Evidence) -> Void, willChange: @escaping () -> Void
    ) {
        (store, isWorking) = (asker.store, asker.working != nil)
        (self.answer, self.asker, self.blocked, self.openPerson, self.open, self.willChange) = (
            answer, asker, blocked, openPerson, open, willChange
        )
        _showsTree = State(initialValue: answer.read?.wantsTree == true)
        _showsAll = State(
            initialValue: answer.read?.wantsTree == true && answer.hasConnections
                || !answer.isList && answer.sources.isEmpty && !answer.groups.isEmpty)
    }

    private var parts: (first: String, below: String, more: String) {
        let parts = inParts(answer.headline)
        return isRows && !parts.below.isEmpty ? (parts.first, "", parts.below + "\n" + parts.more) : parts
    }

    private var isRows: Bool { answer.table?.form == .rows }
    private var hasMore: Bool {
        !parts.more.isEmpty || !answer.details.isEmpty || !answer.lookedAt.isEmpty || isRows && !answer.sources.isEmpty
            || isRows && answer.table!.rows.contains { $0.cells[1].count > 150 }
    }

    /// The first sentence is the answer, so a short one is large. A longer one is for reading, like what follows.
    private var headline: some View {
        let parts = parts
        let isShort = parts.first.count <= 80
        return VStack(alignment: .leading, spacing: 14) {
            Text(parts.first).type(isShort ? 24 : 18, isShort ? .semibold : .medium).tracking(isShort ? -0.3 : 0)
                .lineSpacing(isShort ? 5 : 8)
            if !parts.below.isEmpty { Text(parts.below).type(16).foregroundStyle(Color.quiet).lineSpacing(7) }
        }
        .frame(maxWidth: 780, alignment: .leading).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
    }

    /// "Not clear: Leo. Probably not: Ana." A click on a name tells why.
    @ViewBuilder private var asides: some View {
        if let table = answer.table, !(table.unclear + table.unlikely).isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 14) {
                    asideNames("Not clear:", table.unclear)
                    asideNames("Probably not:", table.unlikely)
                }
                if let aside, let row = (table.unclear + table.unlikely).first(where: { $0.cells[0] == aside }) {
                    Button {
                        if let item = row.evidence { open(item) }
                    } label: {
                        Text("\(aside): \(row.cells[1].isEmpty ? "no reason given" : row.cells[1])")
                            .multilineTextAlignment(.leading)
                    }
                    .buttonStyle(.plain).disabled(row.evidence == nil).accessibilityHint("Shows where this comes from")
                }
            }
            .type(13).foregroundStyle(Color.quiet)
        }
    }

    @ViewBuilder private func asideNames(_ title: String, _ rows: [AnswerTable.Row]) -> some View {
        if !rows.isEmpty {
            HStack(spacing: 5) {
                Text(title)
                ForEach(Array(rows.enumerated()), id: \.offset) { place, row in
                    Button(row.cells[0] + (place < rows.count - 1 ? "," : "")) {
                        willChange()
                        aside = aside == row.cells[0] ? nil : row.cells[0]
                    }.buttonStyle(.plain).underline(pattern: aside == row.cells[0] ? .solid : .dot).pointerStyle(.link)
                        .help("Show why")
                }
            }
        }
    }

    private var isWritten: Bool { !answer.written.isEmpty && !answer.isByRules }

    /// Who wrote it, and what was sent for it, in one small line.
    @ViewBuilder private var writer: some View {
        if let sent = answer.sent {
            SentToClaude(use: sent, isWriter: isWritten && answer.model == sent.ai.name && answer.held.isEmpty)
        }
        if isWritten, answer.sent == nil || answer.model != answer.sent?.ai.name {
            aiNote("Written by \(answer.model), \(answer.isOnline ? "online" : "on this Mac"). It can be wrong.")
        }
    }

    var body: some View {
        let isTree = showsTree && answer.hasConnections
        VStack(alignment: .leading, spacing: 32) {
            VStack(alignment: .leading, spacing: 16) {
                QuestionText(text: answer.question)
                headline.modifier(InTurn(index: 0))
                if answer.isGuess {
                    Label(
                        "A guess. Nothing saved says this, and below are only hints.",
                        systemImage: "questionmark.circle"
                    ).type(13, .medium).foregroundStyle(Color.quiet)
                }
            }
            if !answer.choices.isEmpty {
                HStack {
                    ForEach(answer.choices) { person in
                        Button {
                            asker.ask(answer.question, person: person)
                        } label: {
                            HStack(spacing: 6) {
                                Avatar(name: person.name, size: 20)
                                Text("\(person.name), \(person.services)")
                            }
                        }
                        .controlSize(.large).disabled(isWorking)
                    }
                }
            }
            if !answer.held.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(answer.held) { item in
                        Text(item.text).type(17, .semibold).textSelection(.enabled).fixedSize(
                            horizontal: false, vertical: true)
                        Button("\(item.title), \(item.when)") { open(item) }.buttonStyle(AccentLink()).type(13, .medium)
                            .accessibilityHint("Shows where this comes from")
                    }
                }
                .frame(maxWidth: 780, alignment: .leading)
            }
            if let table = answer.table, !isRows || !table.rows.isEmpty {
                AnswerFormView(table: table, isWhole: showsMore, open: open)
            }
            if answer.isList { lists }
            asides
            if !answer.opinion.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("\(answer.model)'s opinion").type(13, .medium).foregroundStyle(Color.quiet)
                    Text(answer.opinion).type(15).foregroundStyle(Color.quiet).lineSpacing(6).textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: 780, alignment: .leading)
            }
            if !answer.footer.isEmpty { Text(answer.footer).type(13).foregroundStyle(Color.quiet) }
            if !answer.readings.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Or did you mean").type(13).foregroundStyle(Color.quiet)
                    ForEach(answer.readings, id: \.self) { one in
                        Button(one) { asker.ask(one) }.buttonStyle(AccentLink()).type(13, .medium).disabled(isWorking)
                    }
                }
            }
            ForEach(answer.picked.filter { $0.picture != nil }) {
                AnswerPicture(id: $0.picture!, store: store, label: "\($0.title), \($0.text)")
            }
            if showsMore, !parts.more.isEmpty {
                Text(parts.more).type(15).lineSpacing(6).textSelection(.enabled).fixedSize(
                    horizontal: false, vertical: true
                ).frame(maxWidth: 780, alignment: .leading)
            }
            if showsMore {
                ForEach(answer.details, id: \.self) {
                    Text($0).type(13).foregroundStyle(Color.quiet).lineSpacing(4).frame(
                        maxWidth: 780, alignment: .leading)
                }
                if !answer.lookedAt.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Looked at, but not sure to be where this is from").type(13).foregroundStyle(Color.quiet)
                        ForEach(answer.lookedAt) { row($0) }
                    }
                }
            }
            if hasMore {
                HStack(spacing: 12) {
                    Button(showsMore ? "Show less" : "Show more") {
                        willChange()
                        withAnimation(reduceMotion ? nil : Motion.open) {
                            showsMore.toggle()
                            if !answer.groups.isEmpty, !answer.isList { showsAll = showsMore }
                        }
                    }.buttonStyle(AccentLink()).type(13, .medium)
                    if isRows, !showsMore { copyButton }
                }
            }
            if isRows ? showsMore || !hasMore : !answer.sources.isEmpty || !answer.groups.isEmpty || answer.table != nil
            {
                proof
            }
            if answer.told != nil || !answer.notes.isEmpty || answer.sent != nil || isWritten {
                VStack(alignment: .leading, spacing: 14) {
                    if answer.told != nil {
                        HStack(spacing: 10) {
                            Text("Kept as your own words.").type(13).foregroundStyle(Color.quiet)
                            Button("Don't keep it") { asker.forgetTold(answer) }.buttonStyle(AccentLink()).type(
                                13, .medium)
                        }
                    }
                    ForEach(answer.notes, id: \.self) {
                        Text($0).type(13).foregroundStyle(Color.quiet).lineSpacing(4).frame(
                            maxWidth: 780, alignment: .leading)
                    }
                    writer
                }
            }
            if showsAll {
                if !isTree, !shown.isEmpty { film }
                if answer.hasConnections {
                    Button(
                        showsTree ? "Show as list" : "Show how it connects",
                        systemImage: showsTree ? "list.bullet" : "point.3.connected.trianglepath.dotted"
                    ) {
                        willChange()
                        withAnimation(reduceMotion ? nil : Motion.move) { showsTree.toggle() }
                    }
                    .buttonStyle(AccentLink()).type(14, .medium)
                }
                if isTree {
                    ConnectionTree(answer: answer, pictures: pictures, store: store, space: space, open: open) {
                        asker.ask($0)
                    }
                } else {
                    ForEach(Array(answer.groups.enumerated()), id: \.element.id) { place, group in
                        let items = whole.contains(group.id) ? group.items : Array(group.items.prefix(5))
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(alignment: .firstTextBaseline, spacing: 8) {
                                Text(group.name).type(19, .semibold).tracking(-0.3)
                                if group.seconds >= 60 {
                                    Text(spent(group.seconds)).type(15).foregroundStyle(Color.quiet)
                                }
                            }
                            .padding(.bottom, 4)
                            ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                                row(item).modifier(InTurn(index: place * 2 + index + 3))
                            }
                            if items.count < group.items.count {
                                Button("Show all \(group.items.count)") {
                                    willChange()
                                    whole.insert(group.id)
                                }.buttonStyle(AccentLink()).type(13, .medium).padding(.top, 4)
                            }
                        }
                    }
                }
                if !answer.listNote.isEmpty { Text(answer.listNote).type(15).foregroundStyle(Color.quiet) }
                if answer.isSorted {
                    aiNote(
                        "Sorted by \(answer.model), \(answer.isOnline ? "online" : "on this Mac"). The messages are the original ones."
                    )
                }
            }
            if answer.people.count == 1, !answer.people[0].isGroup {
                Button("Open \(answer.people[0].name)", systemImage: "person.crop.circle") {
                    openPerson(answer.people[0].id)
                }.buttonStyle(AccentLink()).type(13, .medium)
            }
        }
        .task(id: showsAll) {
            guard showsAll, pictures.isEmpty else { return }
            let found = await evidencePictures(answer.groups.flatMap(\.items), store: store, hiding: blocked)
            if !Task.isCancelled { withAnimation(reduceMotion ? nil : Motion.move) { pictures = found } }
        }
    }

    /// You asked for the list, so all of it is here. Only a very long one waits for a click, which says how many there
    /// are.
    private var lists: some View {
        let isShort = answer.groups.reduce(0) { $0 + $1.items.count } <= 100
        return VStack(alignment: .leading, spacing: 44) {
            ForEach(answer.groups) { group in
                let isWhole = isShort || whole.contains(group.id) || group.items.count <= 20
                VStack(alignment: .leading, spacing: 10) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(group.name).type(19, .semibold).tracking(-0.3)
                        Text("\(group.items.count)" + (group.seconds >= 60 ? ", \(spent(group.seconds))" : "")).type(15)
                            .foregroundStyle(Color.quiet)
                    }
                    AnswerTableView(table: group.table, count: isWhole ? nil : 20, open: open)
                    if !isWhole {
                        Button("Show all \(group.items.count)") {
                            willChange()
                            whole.insert(group.id)
                        }.buttonStyle(AccentLink()).type(13, .medium).padding(.top, 4)
                    }
                }
            }
            if !answer.listNote.isEmpty { Text(answer.listNote).type(13).foregroundStyle(Color.quiet) }
        }
    }

    /// Where the answer comes from, in one quiet line. A click shows the saved words, and the last button all the rest.
    private var proof: some View {
        VStack(alignment: .leading, spacing: 12) {
            // With large text and long names, what you can do goes below the sources.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) {
                    sourceButtons
                    proofButtons
                }
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 8) { sourceButtons }
                    HStack(spacing: 8) { proofButtons }
                }
            }
            if showsRest { ForEach(answer.sources.dropFirst(3)) { row($0) } }
            if let source {
                SavedWords(evidence: source, store: store, blocked: blocked) { open(source) }.id(source.id).transition(
                    .opacity)
            }
        }
    }

    @ViewBuilder private var sourceButtons: some View {
        ForEach(answer.sources.prefix(3)) { item in
            let isOpen = source?.id == item.id
            Button {
                willChange()
                withAnimation(reduceMotion ? nil : Motion.open) { source = isOpen ? nil : item }
            } label: {
                HStack(spacing: 7) {
                    EvidenceIcon(evidence: item, size: 18)
                    Text(item.treeText).type(13, .medium).lineLimit(1)
                }
                .padding(.leading, 6).padding(.trailing, 11).frame(height: 30).frame(maxWidth: 230, alignment: .leading)
                .fixedSize(horizontal: true, vertical: false)
                .background(.raised, in: Capsule()).overlay {
                    Capsule().strokeBorder(.accent, lineWidth: isOpen ? 1.5 : 0)
                }.contentShape(Capsule())
            }
            .buttonStyle(.plain).help("Show what was saved").accessibilityLabel(
                "Source: \(item.title)" + (item.isMessage ? ", \(item.text)" : "")
            ).accessibilityAddTraits(isOpen ? .isSelected : [])
        }
    }

    @ViewBuilder private var proofButtons: some View {
        if answer.sources.count > 3 {
            Button(showsRest ? "Show less" : "\(answer.sources.count - 3) more") {
                willChange()
                showsRest.toggle()
            }.buttonStyle(AccentLink()).type(13, .medium).fixedSize()
        }
        if !answer.groups.isEmpty, !answer.isList, !hasMore {  // one button for both
            Button(showsAll ? "Show less" : answer.sources.isEmpty ? "Show what was found" : "Show everything") {
                willChange()
                withAnimation(reduceMotion ? nil : Motion.open) { showsAll.toggle() }
            }
            .buttonStyle(AccentLink()).type(13, .medium).fixedSize()
        }
        copyButton.padding(.leading, 4)
    }

    private var copyButton: some View {
        Button("Copy answer", systemImage: didCopy ? "checkmark" : "doc.on.doc") {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(answer.toCopy, forType: .string)
            didCopy = true
            announce("Copied")
            Task {
                try? await Task.sleep(for: .seconds(1.5))
                didCopy = false
            }
        }
        .labelStyle(.iconOnly).buttonStyle(IconButton()).type(13).help("Copy the answer and where it is from")
    }

    /// Different pictures, from as many groups as there are.
    private var shown: [Evidence] {
        var seen: Set<Int64> = Set(answer.picked.compactMap(\.picture))
        let groups = answer.groups.map { $0.items.filter { pictures[$0.id] != nil } }
        let inTurns = (0..<4).flatMap { index in groups.compactMap { $0[safe: index] } }
        return Array(inTurns.filter { seen.insert(pictures[$0.id]!).inserted }.prefix(4))
    }

    /// The pictures of the answer. In the tree the same ones move to their places.
    private var film: some View {
        HStack(alignment: .top, spacing: 14) {
            ForEach(Array(shown.enumerated()), id: \.element.id) { index, item in
                Button {
                    open(item)
                } label: {
                    VStack(alignment: .leading, spacing: 7) {
                        Thumb(id: pictures[item.id]!, bundleID: "", store: store, isSharp: true).aspectRatio(
                            1.6, contentMode: .fit
                        )
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous)).overlay {
                            RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(.primary.opacity(0.1))
                        }
                        .matchedGeometryEffect(id: item.id, in: space)
                        Text(item.title).type(13, .medium).lineLimit(1)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain).frame(maxWidth: 300).modifier(Rising(index: index)).help(item.title)
            }
        }
    }

    private func aiNote(_ text: String) -> some View {
        Label(text, systemImage: "apple.intelligence").type(12).foregroundStyle(Color.quiet)
    }

    private func row(_ item: Evidence) -> some View {
        Button {
            open(item)
        } label: {
            HStack(alignment: .top, spacing: 12) {
                EvidenceIcon(evidence: item)
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.title).lineLimit(1)
                    Text(item.text).type(13).foregroundStyle(Color.quiet).lineLimit(3).multilineTextAlignment(.leading)
                }
                Spacer(minLength: 8)
                if item.isPossible { PossiblyLabel().help("Only the words are alike") }
                if item.byTopic?.isChosen == false { SortedByAILabel() }
                Text(
                    (item.seconds >= 60 ? spent(item.seconds) + ", " : "") + (item.isDayGuessed ? "probably " : "")
                        + dayAndMonth(item.date)
                ).type(13).foregroundStyle(Color.quiet)
            }
            .padding(.vertical, 8).contentShape(Rectangle())
        }
        .buttonStyle(RowButton())
        .accessibilityHint("Shows where this comes from")
    }
}

/// A row opens what it is from.
struct AnswerTableView: View {
    let table: AnswerTable
    var count: Int?  // only the first ones
    let open: (Evidence) -> Void
    @Environment(\.theme) private var theme

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            line(table.columns).type(12, .medium).foregroundStyle(Color.quiet).padding(.vertical, 10)
                .accessibilityHidden(true)  // each row says them
            ForEach(Array(table.rows.prefix(count ?? table.rows.count).enumerated()), id: \.offset) { _, row in
                Divider()
                Button {
                    if let item = row.evidence { open(item) }
                } label: {
                    line(row.cells).type(14).padding(.vertical, 13).contentShape(Rectangle())
                }
                .buttonStyle(RowButton()).disabled(row.evidence == nil)
                .accessibilityLabel(
                    zip(table.columns, row.cells).map { "\($0): \($1.isEmpty ? "left out" : $1)" }.joined(
                        separator: ", ")
                ).accessibilityHint("Shows where this comes from")
            }
        }
    }

    private func line(_ cells: [String]) -> some View {
        HStack(alignment: .top, spacing: 24) {
            ForEach(Array(cells.enumerated()), id: \.offset) { place, cell in
                let text = Text(cell.isEmpty ? "–" : cell).lineSpacing(4).lineLimit(table.isList ? 2 : nil)
                    .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true).help(cell)
                // Of a list, what is short keeps its place, and the title gets the rest.
                if table.isList, place > 0 {
                    text.foregroundStyle(Color.quiet).frame(
                        width: (place == 3 ? 72 : 140) * theme.scale, alignment: .leading)
                } else {
                    text.frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }
}

/// The saved moment for each thing that was found: of a page the newest one, and otherwise one from that time with the
/// same title.
func evidencePictures(_ items: [Evidence], store: Store?, hiding blocked: Set<String>) async -> [String: Int64] {
    guard let store else { return [:] }
    let candidates = await Task.detached { () -> [(String, Int64)] in
        let items = items.prefix(60)
        let timed = items.filter {
            switch $0.source {
            case .video, .place: true
            default: false
            }
        }
        let from = timed.map(\.date).min()
        let to = timed.map { $0.date + $0.seconds }.max()
        let moments =
            from.flatMap { from in try? store.moments(from: from - 120, to: to! + 600, hiding: blocked) } ?? []
        return items.compactMap { item in
            if let picture = item.picture { return (item.id, picture) }
            switch item.source {
            case .page(let hit): return hit.moments.first.map { (item.id, $0.id) }
            case .video, .place:
                let place = if case .place(let key) = item.source { key } else { "youtube.com" }
                let range = (item.date - 120)...(item.date + item.seconds * 1.5 + 120)
                return moments.last {
                    !$0.pictureLeftOut && range.contains($0.date) && $0.place == place
                        && $0.title.localizedCaseInsensitiveContains(item.title)
                }.map { (item.id, $0.id) }
            case .message, .search: return nil
            }
        }
    }.value
    var found: [String: Int64] = [:]
    for (item, id) in candidates where !Task.isCancelled {
        if await Pictures.load(id, isSharp: false, from: store) != nil { found[item] = id }
    }
    return found
}

/// Comes up from below, one after the other, as if out of the strip.
private struct Rising: ViewModifier {
    let index: Int
    @State private var isHere = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    func body(content: Content) -> some View {
        content.opacity(isHere ? 1 : 0).offset(y: isHere || reduceMotion ? 0 : 150).scaleEffect(
            isHere || reduceMotion ? 1 : 0.6
        )
        .onAppear {
            withAnimation(reduceMotion ? nil : .spring(duration: 0.55, bounce: 0.18).delay(Double(index) * 0.06)) {
                isHere = true
            }
        }
    }
}

extension Evidence { var isMessage: Bool { if case .message = source { true } else { false } } }

extension Answer {
    var isOnline: Bool { OnlineAI.allCases.contains { $0.name == model } }

    /// The answer, a line for each source, such as "Mina Park, 24 Dec at 14:20", and who wrote it.
    var toCopy: String {
        var lines = [(isGuess ? "A guess: " : "") + headline]
        if let table { lines += ["", table.tabbed, ""] }
        if !opinion.isEmpty { lines += ["\(model)'s opinion: " + opinion, ""] }
        if !footer.isEmpty { lines.append(footer) }
        if isList {
            for group in groups { lines += ["", group.name, group.table.tabbed] }
            lines.append("")
        } else if table == nil {
            let items = sources.isEmpty ? Array(groups.flatMap(\.items).prefix(10)) : sources
            lines += items.map { "- \($0.title), \($0.when)" }
        }
        if !written.isEmpty, !isByRules { lines.append("Written by \(model), \(isOnline ? "online" : "on this Mac")") }
        return lines.joined(separator: "\n")
    }

    /// What proves it: what the model chose, or else what the answer names in quotes.
    var sources: [Evidence] {
        if !picked.isEmpty { return picked }
        return Array(
            groups.flatMap(\.items).filter { !$0.title.isEmpty && headline.contains("“\($0.title)”") }.sorted {
                $0.seconds > $1.seconds
            })
    }
}

/// The saved words behind an answer, with a small picture if there is one. The whole page or chat is one more click
/// away.
private struct SavedWords: View {
    let evidence: Evidence
    let store: Store?
    let blocked: Set<String>
    let open: () -> Void
    @State private var picture: Int64?

    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            if let picture {
                Thumb(id: picture, bundleID: "", store: store, isSharp: true).frame(width: 150, height: 94)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous)).overlay {
                        RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(.primary.opacity(0.1))
                    }
            }
            VStack(alignment: .leading, spacing: 6) {
                Text(words).type(15).lineSpacing(3).lineLimit(5).textSelection(.enabled).fixedSize(
                    horizontal: false, vertical: true)
                HStack(spacing: 8) {
                    Text((evidence.seconds >= 60 ? spent(evidence.seconds) + ", " : "") + evidence.when)
                        .foregroundStyle(Color.quiet)
                    if evidence.isPossible { PossiblyLabel().help("Only the words are alike") }
                    if evidence.byTopic?.isChosen == false { SortedByAILabel() }
                    Button(name, action: open).buttonStyle(AccentLink())
                }
                .type(13)
            }
        }
        .padding(.leading, 14).overlay(alignment: .leading) { Capsule().fill(.accent).frame(width: 3) }.frame(
            maxWidth: 720, alignment: .leading
        )
        .task {
            let found = await evidencePictures([evidence], store: store, hiding: blocked)[evidence.id]
            if !Task.isCancelled { picture = found }
        }
    }

    /// Who or what it is, and then the saved line itself.
    private var words: String {
        let line = evidence.isMessage ? evidence.text : evidence.proof
        return line.map { "\(evidence.title)\n“\($0)”" }
            ?? (evidence.text.isEmpty || evidence.text == evidence.title
                ? evidence.title : "\(evidence.title)\n\(evidence.text)")
    }

    private var name: String {
        switch evidence.source {
        case .message: "Open the chat"
        case .video: "Open the video's page"
        case .page: "Open the page"
        case .place, .search: "Details"
        }
    }
}

/// Small enough to read on, and full width when you click it.
private struct AnswerPicture: View {
    let id: Int64
    let store: Store?
    let label: String
    @State private var isLarge = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button {
            withAnimation(reduceMotion ? nil : Motion.move) { isLarge.toggle() }
        } label: {
            MomentPicture(id: id, store: store, label: label).frame(
                maxWidth: isLarge ? .infinity : 420, maxHeight: isLarge ? .infinity : 280, alignment: .leading)
        }
        .buttonStyle(.plain).help(isLarge ? "Make it smaller" : "Make it larger").accessibilityHint(
            isLarge ? "Makes it smaller" : "Makes it larger")
    }
}

private struct EvidenceIcon: View {
    let evidence: Evidence
    var size: CGFloat = 28

    var body: some View {
        switch evidence.source {
        // Your own words have no initials, or they look like the other one's
        case .message: Avatar(name: evidence.title.hasPrefix("You to ") ? "" : evidence.title, size: size)
        case .video: PlaceIcon(key: "youtube.com", size: size)
        case .page(let hit): PlaceIcon(key: hit.key, size: size)
        case .place(let key), .search(let key): PlaceIcon(key: key, size: size)
        }
    }
}

// MARK: - The connection tree

/// What you asked about on the left, its groups in the middle, and what is in them on the right.
/// Click a group to close it, and an item to see it below. Dotted lines join things that share words.
struct ConnectionTree: View {
    let answer: Answer
    let pictures: [String: Int64]
    let store: Store?
    let space: Namespace.ID
    let open: (Evidence) -> Void
    let ask: (String) -> Void
    @State private var closed: Set<String> = []
    @State private var whole: Set<String> = []
    @State private var selected: String?
    @State private var hovered: String?
    @State private var isGrown = false
    @State private var width: CGFloat = 700
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let row: CGFloat = 62, gap: CGFloat = 22, most = 4
    private let rootWidth: CGFloat = 170, groupX: CGFloat = 250, groupWidth: CGFloat = 156, leafX: CGFloat = 456,
        margin: CGFloat = 30

    private struct Leaf: Identifiable { var id: String, item: Evidence?, more = 0, y: CGFloat }
    private struct Branch: Identifiable {
        var group: AnswerGroup, y: CGFloat, leaves: [Leaf]
        var id: String { group.id }
    }

    private var layout: (branches: [Branch], height: CGFloat) {
        var top: CGFloat = 0
        var branches: [Branch] = []
        for group in answer.groups {
            let items = closed.contains(group.id) ? [] : Array(group.items.prefix(whole.contains(group.id) ? 12 : most))
            var leaves = items.enumerated().map { Leaf(id: $1.id, item: $1, y: top + (CGFloat($0) + 0.5) * row) }
            if !items.isEmpty, items.count < group.items.count {
                leaves.append(
                    Leaf(
                        id: "more " + group.id, item: nil, more: group.items.count - items.count,
                        y: top + (CGFloat(items.count) + 0.5) * row))
            }
            let height = CGFloat(max(leaves.count, 1)) * row
            branches.append(Branch(group: group, y: top + height / 2, leaves: leaves))
            top += height + gap
        }
        return (branches, max(top - gap, row))
    }

    private func related(to id: String?) -> Set<String> {
        guard let id else { return [] }
        return Set(answer.links.compactMap { $0.a == id ? $0.b : $0.b == id ? $0.a : nil })
    }

    var body: some View {
        let (branches, height) = layout
        let active = hovered ?? selected
        let others = related(to: active)
        func isLit(_ leaf: String, _ group: String) -> Bool {
            active == nil || active == leaf || active == group || others.contains(leaf)
        }

        func isLit(_ branch: Branch) -> Bool {
            active == nil || active == branch.id
                || branch.group.items.contains { $0.id == active || others.contains($0.id) }
        }
        let ys = Dictionary(branches.flatMap { $0.leaves.map { ($0.id, $0.y) } }) { a, _ in a }
        return VStack(alignment: .leading, spacing: 12) {
            ZStack(alignment: .topLeading) {
                ForEach(branches) { branch in
                    curve(rootWidth, height / 2, groupX, branch.y, isLit(branch), width: lineWidth(branch.group))
                    ForEach(branch.leaves) { leaf in
                        curve(groupX + groupWidth, branch.y, leafX - 8, leaf.y, isLit(leaf.id, branch.id), width: 1.5)
                    }
                }
                ForEach(answer.links) { link in
                    if let a = ys[link.a], let b = ys[link.b] {
                        let isOn = active == link.a || active == link.b
                        Arc(x: width - margin, a: a, b: b, bulge: margin - 6)
                            .trim(from: 0, to: isGrown ? 1 : 0)
                            .stroke(
                                isOn ? AnyShapeStyle(Paint.strong) : AnyShapeStyle(Color.quiet),
                                style: StrokeStyle(lineWidth: isOn ? 2 : 1.2, lineCap: .round, dash: [2, 5])
                            )
                            .opacity(isOn ? 1 : active == nil ? 0.6 : 0.15)
                            .accessibilityHidden(true)
                    }
                }
                Text(answer.about).type(34, .bold).tracking(-0.8).lineLimit(3).minimumScaleFactor(0.5)
                    .frame(width: rootWidth - 14, alignment: .leading)
                    .position(x: (rootWidth - 14) / 2, y: height / 2)
                ForEach(branches) { branch in
                    node(branch).opacity(isLit(branch) ? 1 : 0.7)
                        .position(
                            x: isGrown ? groupX + groupWidth / 2 : rootWidth / 2, y: isGrown ? branch.y : height / 2)
                    ForEach(branch.leaves) { leaf in
                        self.leaf(
                            leaf, in: branch, isRelated: others.contains(leaf.id), isLit: isLit(leaf.id, branch.id)
                        )
                        .position(
                            x: isGrown ? leafX + leafWidth / 2 : groupX + groupWidth / 2, y: isGrown ? leaf.y : branch.y
                        )
                        .transition(.opacity.combined(with: .offset(x: -30)))
                    }
                }
                .opacity(isGrown ? 1 : 0)
            }
            .frame(height: height)
            .onGeometryChange(for: CGFloat.self) {
                $0.size.width
            } action: {
                width = $0
            }
            if let item = answer.groups.flatMap(\.items).first(where: { $0.id == selected }) {
                card(item)
            } else {
                Text(
                    "Click a group to close or open it, and an item to see it. A thicker line means more \(answer.groups.contains { $0.seconds > 0 } ? "time" : "items")."
                        + (answer.links.isEmpty ? "" : " Dotted lines join things that share words.")
                )
                .type(12).foregroundStyle(Color.quiet)
            }
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: hovered)
        .onAppear { change { isGrown = true } }
    }

    private var leafWidth: CGFloat { max(width - leafX - margin, 80) }

    private func change(_ edit: () -> Void) {
        if reduceMotion { edit() } else { withAnimation(.spring(duration: 0.45, bounce: 0.2), edit) }
    }

    /// More time, or more items if there is no time, is a thicker branch.
    private func lineWidth(_ group: AnswerGroup) -> CGFloat {
        let most = answer.groups.map(\.seconds).max() ?? 0
        let items = answer.groups.map(\.items.count).max() ?? 1
        let share =
            most > 0 && group.seconds > 0
            ? group.seconds / most : most > 0 ? 0 : Double(group.items.count) / Double(items)
        return 1.5 + 3.5 * share
    }

    private func curve(_ x1: CGFloat, _ y1: CGFloat, _ x2: CGFloat, _ y2: CGFloat, _ isLit: Bool, width: CGFloat)
        -> some View
    {
        Curve(x1: x1, x2: x2, y1: y1, y2: y2).trim(from: 0, to: isGrown ? 1 : 0)
            .stroke(.accent, style: StrokeStyle(lineWidth: width, lineCap: .round)).opacity(isLit ? 1 : 0.18)
            .accessibilityHidden(true)
    }

    private func node(_ branch: Branch) -> some View {
        let group = branch.group
        let isClosed = closed.contains(group.id)
        return Button {
            change { if isClosed { closed.remove(group.id) } else { closed.insert(group.id) } }
        } label: {
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 5) {
                    Text(group.name.replacingOccurrences(of: "^Chat with ", with: "", options: .regularExpression))
                        .type(17, .semibold).lineLimit(1).minimumScaleFactor(0.8)
                    if isClosed || hovered == branch.id {
                        Image(systemName: "chevron.right").type(12, .semibold).foregroundStyle(Color.quiet)
                            .rotationEffect(.degrees(isClosed ? 0 : 90))
                    }
                }
                Text(
                    group.seconds >= 60
                        ? spent(group.seconds) : group.items.count == 1 ? "1 item" : "\(group.items.count) items"
                ).type(13).foregroundStyle(Color.quiet)
            }
            .padding(.leading, 12).frame(width: groupWidth, height: row - 14, alignment: .leading).background(.page)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover(branch.id, $0) }
        .help(group.name)
        .accessibilityLabel("\(group.name), \(group.items.count) items").accessibilityValue(
            isClosed ? "Closed" : "Open")
    }

    @ViewBuilder
    private func leaf(_ leaf: Leaf, in branch: Branch, isRelated: Bool, isLit: Bool) -> some View {
        if let item = leaf.item {
            let isSelected = selected == item.id
            Button {
                change { selected = isSelected ? nil : item.id }
            } label: {
                HStack(spacing: 12) {
                    // Only the pictures step back. The words stay easy to read.
                    Group {
                        if let picture = pictures[item.id] {
                            Thumb(id: picture, bundleID: "", store: store).frame(width: 83, height: row - 10).clipShape(
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                            )
                            .matchedGeometryEffect(id: item.id, in: space)
                        } else {
                            EvidenceIcon(evidence: item, size: 30)
                        }
                    }
                    .opacity(isLit ? 1 : 0.3)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(item.treeText).type(14, .medium).lineLimit(1)
                        Text((item.seconds >= 60 ? spent(item.seconds) + ", " : "") + item.when).type(13)
                            .foregroundStyle(Color.quiet).lineLimit(1)
                    }
                    // Two do not fit
                    if item.isPossible { PossiblyLabel() } else if item.byTopic?.isChosen == false { SortedByAILabel() }
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 4).frame(width: leafWidth, height: row - 2)
                .background(
                    isSelected
                        ? AnyShapeStyle(Paint.strong.opacity(0.2))
                        : isRelated
                            ? AnyShapeStyle(Paint.strong.opacity(0.1))
                            : hovered == item.id ? AnyShapeStyle(.quaternary) : AnyShapeStyle(.clear),
                    in: RoundedRectangle(cornerRadius: 9, style: .continuous)
                )
                .overlay {
                    RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(
                        .accent, lineWidth: isSelected ? 1.5 : 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain).accessibilityAddTraits(isSelected ? .isSelected : [])
            .onHover { hover(item.id, $0) }
            .help(item.title + "\n" + item.text)
        } else {
            Button {
                change { _ = whole.insert(branch.id) }
            } label: {
                Text(whole.contains(branch.id) ? "\(leaf.more) more in the list" : "Show \(leaf.more) more").type(13)
                    .foregroundStyle(
                        whole.contains(branch.id) ? AnyShapeStyle(Color.quiet) : AnyShapeStyle(Paint.strong)
                    )
                    .padding(.horizontal, 4).frame(width: leafWidth, height: row - 6, alignment: .leading).contentShape(
                        Rectangle())
            }
            .buttonStyle(.plain).disabled(whole.contains(branch.id))
        }
    }

    private func hover(_ id: String, _ isInside: Bool) {
        if isInside { hovered = id } else if hovered == id { hovered = nil }
    }

    /// The item you clicked, what else shares its words, and where to go from there.
    private func card(_ item: Evidence) -> some View {
        let others = related(to: item.id)
        let items = answer.groups.flatMap(\.items).filter { others.contains($0.id) }
        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 10) {
                EvidenceIcon(evidence: item, size: 32)
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.title).type(15, .semibold)
                    Text(item.text).foregroundStyle(Color.quiet).textSelection(.enabled).lineLimit(6)
                    Text(item.when + (item.seconds >= 60 ? ", \(spent(item.seconds)) in front" : "")).type(12)
                        .foregroundStyle(Color.quiet)
                }
                Spacer(minLength: 0)
                Button("Close", systemImage: "xmark") { change { selected = nil } }.labelStyle(.iconOnly).buttonStyle(
                    IconButton())
            }
            if !items.isEmpty {
                HStack(spacing: 8) {
                    Text("Possibly related").type(12).foregroundStyle(Color.quiet)
                    ForEach(items.prefix(3)) { other in
                        Button(other.treeText) { change { selected = other.id } }.controlSize(.small).lineLimit(1)
                            .frame(maxWidth: 220).fixedSize()
                    }
                }
            }
            HStack {
                Button("Show Where It Comes From") { open(item) }
                if case .message = item.source, answer.people.isEmpty {
                    let name = item.title.replacingOccurrences(of: "^You to ", with: "", options: .regularExpression)
                    Button("Ask About \(name)") { ask("What did I talk about with \(name)?") }
                }
            }
        }
        .padding(.vertical, 12)
        .overlay(alignment: .top) { Divider() }
        .transition(.opacity.combined(with: .move(edge: .top)))
    }
}

private extension Evidence {
    var treeText: String {
        if case .message = source { (title.hasPrefix("You to ") ? "You: " : "") + text } else { title }
    }
}

/// Both ends can move, so that a branch follows when another one opens or closes.
private struct Curve: Shape {
    let x1: CGFloat, x2: CGFloat
    var y1: CGFloat, y2: CGFloat
    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { .init(y1, y2) }
        set { (y1, y2) = (newValue.first, newValue.second) }
    }

    func path(in rect: CGRect) -> Path {
        let middle = (x1 + x2) / 2
        var path = Path()
        path.move(to: CGPoint(x: x1, y: y1))
        path.addCurve(
            to: CGPoint(x: x2, y: y2), control1: CGPoint(x: middle, y: y1), control2: CGPoint(x: middle, y: y2))
        return path
    }
}

private struct Arc: Shape {
    var x: CGFloat, a: CGFloat, b: CGFloat
    let bulge: CGFloat
    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { .init(a, b) }
        set { (a, b) = (newValue.first, newValue.second) }
    }

    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: x, y: a))
        path.addCurve(
            to: CGPoint(x: x, y: b), control1: CGPoint(x: x + bulge * 1.3, y: a),
            control2: CGPoint(x: x + bulge * 1.3, y: b))
        return path
    }
}

// MARK: - Where it comes from

private struct EvidenceSheet: View {
    let evidence: Evidence
    let organiser: Organiser
    let recorder: Recorder
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            Group {
                switch evidence.source {
                case .message(let id, let message):
                    if let account = organiser.memory.accounts.first(where: { $0.id == id }) {
                        FoundMessage(account: account, marked: message, recorder: recorder)
                    }
                case .video(let video): VideoPage(video: video)
                case .page(let hit): PageView(hit: hit, words: [], store: recorder.store, line: evidence.proof)
                case .place, .search:
                    Form {
                        LabeledContent(isSearch ? "Searched for" : "Title", value: evidence.title)
                        LabeledContent("Where", value: evidence.text)
                        LabeledContent("Last opened", value: dayAndTime(evidence.date))
                        if evidence.seconds >= 1 { LabeledContent("In front for", value: spent(evidence.seconds)) }
                    }
                    .formStyle(.grouped)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            Divider()
            HStack {
                Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.defaultAction)
            }.padding(14)
        }
        .frame(width: 720, height: isSmall ? 280 : 560)
    }

    private var isSearch: Bool { if case .search = evidence.source { true } else { false } }
    private var isSmall: Bool { if case .place = evidence.source { true } else { isSearch } }
}

/// What left the Mac for one answer.
private struct SentToClaude: View {
    let use: ClaudeUse
    var isWriter = false

    var body: some View {
        Fold(
            (isWriter
                ? "Written by \(use.ai.name)\(use.ai == .claude ? " " + use.way.name : ""), online. It can be wrong. "
                : "")
                + "Sent to \(use.ai.company): \(use.sent.count.formatted()) characters, about $\(use.dollars.formatted(.number.precision(.significantDigits(1...2))))",
            isOnPage: true
        ) {
            VStack(alignment: .leading, spacing: 4) {
                Text(
                    "Mycelium's own rules for \(use.ai.name) and the list of its lookups were sent too. They hold nothing that was saved."
                )
                if use.total > 0 {
                    Text(
                        "It took \(Int(use.total.rounded())) seconds, of which \(use.ai.name) took \(Int(use.seconds.rounded())), in \(use.requests) \(use.requests == 1 ? "step" : "steps")."
                    )
                }
                ScrollView {
                    Text(use.sent).type(12).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
                        .padding(10)
                }.frame(maxHeight: 320)
            }
            .padding(.top, 4)
        }
        .type(12).foregroundStyle(Color.quiet)
    }
}
