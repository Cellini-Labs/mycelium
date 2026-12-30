// AISettings.swift: Settings > AI. Who answers in Ask, your own Claude or ChatGPT app, and what each of them may read.

import FoundationModels
import SwiftUI

extension OnlineAI: Identifiable { var id: String { rawValue } }

struct AISettings: View {
    let asker: Asker
    @ObservedObject var claude: ClaudeSettings
    @ObservedObject var gpt: ClaudeSettings
    @ObservedObject var ai: AIAccess
    let hasStore: Bool
    @Binding var settingUp: OnlineAI?  // its sheet is open, also when you come from Ask

    init(asker: Asker, ai: AIAccess, hasStore: Bool, settingUp: Binding<OnlineAI?>) {
        (self.asker, claude, gpt, self.ai, self.hasStore, _settingUp) = (
            asker, asker.claude, asker.gpt, ai, hasStore, settingUp
        )
    }

    private var online: ClaudeSettings? { claude.isOn ? claude : gpt.isOn ? gpt : nil }

    var body: some View {
        Section(named: "Who answers in Ask?") {
            Text("Pick one. You can change it at any time, here or in Ask. Then Ask starts a new conversation.").type(
                12
            ).foregroundStyle(Color.quiet)
            AIChoices(asker: asker, settingUp: $settingUp)
            if claude.kept?.sortsTopics == true {
                Text(
                    "Claude sorts topics only while it also answers in Ask, so it has stopped. New items still get a topic on this Mac, often only a broad one such as News. If you go back to Claude, it sorts again."
                ).type(12).foregroundStyle(Color.quiet)
            }
            Text(
                "A key is paid by use, and under each answer you see about what it cost. A Claude or ChatGPT plan does not include a key."
            ).type(12).foregroundStyle(Color.quiet)
        }
        .disabled(!hasStore)  // a choice that cannot be saved would turn every online AI off
        .sheet(item: $settingUp) { AISetUp(asker: asker, settings: asker.settings(of: $0), hasStore: hasStore) }
        if let choice = claude.choice { way(choice.way) }
        ConnectSection(ai: ai, hasStore: hasStore)
        permissions
    }

    // MARK: How Claude answers

    private func way(_ way: ClaudeWay) -> some View {
        func set(_ edit: (inout ClaudeWay) -> Void) {
            var new = way
            edit(&new)
            claude.answer(new)
        }
        return Section(named: "How Claude answers") {
            Picker(
                "Model",
                selection: Binding(get: { way.model }, set: { model in set { ($0.model, $0.isFast) = (model, false) } })
            ) {
                ForEach(ClaudeModel.allCases, id: \.self) {
                    Text(
                        $0 == .haiku
                            ? "\($0.name), the cheapest" : "\($0.name), \(ClaudeWay(model: $0).times) times the price"
                    ).tag($0)
                }
            }
            Picker("Effort", selection: Binding(get: { way.effort }, set: { effort in set { $0.effort = effort } })) {
                ForEach(ClaudeEffort.allCases, id: \.self) { Text($0.name).tag($0) }
            }
            Text(
                "With more effort Claude thinks longer. That is slower and costs more, because its thoughts are paid like its answer."
            ).type(12).foregroundStyle(Color.quiet)
            if way.model.hasFast {
                Toggle(
                    "Fast mode, twice the price",
                    isOn: Binding(get: { way.isFast }, set: { isFast in set { $0.isFast = isFast } }))
                Text("\(way.model.name) then writes up to 2.5 times as fast, and is just as clever.").type(12)
                    .foregroundStyle(Color.quiet)
            } else {
                Text(
                    "\(way.model.name) has no fast mode with your own key. \(ClaudeModel.allCases.filter(\.hasFast).map(\.name).joined(separator: " and ")) have it."
                ).type(12).foregroundStyle(Color.quiet)
            }
            if way.times > 1 {
                Label(
                    "\(way.model.name)\(way.isFast ? " in fast mode" : "") costs up to \(way.times) times as much as Haiku 5.5 for the same text: $\(dollars(way.model.price.read, way)) for a million tokens it reads and $\(dollars(way.model.price.written, way)) for a million it writes. Your key pays this to Anthropic.",
                    systemImage: "dollarsign.circle"
                ).fixedSize(horizontal: false, vertical: true)
            }
            Text(
                "If your key or the model does not take this, Ask goes on without fast mode or with Haiku 5.5, and the answer says so. Topics are always sorted by Haiku 5.5."
            ).type(12).foregroundStyle(Color.quiet)
        }
        .disabled(!hasStore)
    }

    private func dollars(_ price: Double, _ way: ClaudeWay) -> String { (price * (way.isFast ? 2 : 1)).formatted() }

    // MARK: What they may read

    @ViewBuilder private var permissions: some View {
        Section(named: "What may they read?") {
            if online == nil, !ai.isOn {
                Label(
                    "Nothing. Everything stays on this Mac until you choose an online AI or let an app read.",
                    systemImage: "lock"
                ).foregroundStyle(Color.quiet)
            } else {
                Text("Each needs its own yes. Every switch starts off.").type(12).foregroundStyle(Color.quiet)
                HStack(spacing: 0) {
                    Spacer()
                    if let online { Text("\(online.ai.name) in Ask").aiColumn() }
                    if ai.isOn { Text("AI apps").aiColumn() }
                }
                .type(12, .semibold).accessibilityHidden(true)
                row("Pages, documents, titles and times", ask: .always, apps: .always)
                row(
                    "Chats", "Also what other people wrote to you", ask: .choice(included(\.sendsChats)),
                    apps: .choice($ai.sharesChats))
                // Its own switch: a yes to the chats you opened does not cover the ones you did not.
                row(
                    "The list of your other chats", "Names, notes and first words, also of chats you never opened",
                    ask: .choice(
                        Binding(
                            get: { online?.choice?.sendsLists == true },
                            set: { isOn in change { $0.sendsLists = isOn } }), online?.choice?.sendsChats == true),
                    apps: .never)
                row("Mail and talks with AI apps", ask: .choice(included(\.sendsMail)), apps: .choice($ai.sharesMail))
                row(
                    "Pictures of your screen",
                    online?.choice?.sendsChats == true
                        ? "With chats on, \(online!.ai.name) gets words that this Mac read from pictures" : nil,
                    ask: .never, apps: .choice($ai.sharesPictures))
                Text(
                    "Blocked apps are never shared. Likely passwords and card numbers are hidden, but some can be missed."
                ).type(12).foregroundStyle(Color.quiet)
                if claude.choice?.sortsTopics == true {
                    Text(
                        claude.choice?.makesTopics == true
                            ? "What you turn on for Claude also goes to it in the background, for sorting into topics."
                            : "With mail on, Claude also gets the titles of new mail and AI talks, for sorting topics."
                    ).type(12).foregroundStyle(Color.quiet)
                }
                Fold("Everything that can be sent") { AIDetails(online: online?.ai, hasApps: ai.isOn) }
            }
            if let problem = ai.problem { Warning(problem) }
            Fold("What was sent (last 1,000)") {
                if ai.requests.isEmpty { Text("Nothing yet").foregroundStyle(Color.quiet) }
                ForEach(ai.requests) { request in
                    VStack(alignment: .leading) {
                        Text("\(dayAndTime(request.date)), \(request.client)")
                        Text(
                            "\(request.tool) (\(request.details)): \(request.sentPicture == true ? "1 picture" : "\(request.charactersSent) characters") sent"
                        )
                        .type(12).foregroundStyle(Color.quiet).textSelection(.enabled)
                        if let sent = request.sent {
                            Fold("The text") { Text(sent).textSelection(.enabled) }.type(12).foregroundStyle(
                                Color.quiet)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }

    private enum Cell {
        case always, never
        case choice(Binding<Bool>, Bool = true)
    }

    private func row(_ name: String, _ about: String? = nil, ask: Cell, apps: Cell) -> some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 2) {
                Text(name)
                if let about { Text(about).type(12).foregroundStyle(Color.quiet) }
            }
            Spacer(minLength: 12)
            if let online { cell(ask, "\(name), for \(online.ai.name) in Ask").disabled(!hasStore) }
            if ai.isOn { cell(apps, "\(name), for AI apps") }
        }
    }

    @ViewBuilder private func cell(_ cell: Cell, _ name: String) -> some View {
        switch cell {
        case .always:
            Text("Always").type(12).foregroundStyle(Color.quiet).aiColumn().accessibilityLabel("\(name): always")
        case .never: Text("Never").type(12).foregroundStyle(Color.quiet).aiColumn().accessibilityLabel("\(name): never")
        case .choice(let isOn, let isPossible): Toggle(name, isOn: isOn).labelsHidden().disabled(!isPossible).aiColumn()
        }
    }

    private func change(_ edit: (inout ClaudeChoice) -> Void) {
        guard let online, var choice = online.choice else { return }
        edit(&choice)
        online.choose(choice)
    }

    private func included(_ part: WritableKeyPath<ClaudeChoice, Bool>) -> Binding<Bool> {
        Binding(get: { online?.choice?[keyPath: part] == true }, set: { isOn in change { $0[keyPath: part] = isOn } })
    }
}

private extension View {
    func aiColumn() -> some View { frame(width: 104).multilineTextAlignment(.center) }
}

/// The three to choose from, as rows. Settings and the first start show the same.
private struct AIChoices: View {
    @ObservedObject var asker: Asker
    @ObservedObject var claude: ClaudeSettings
    @ObservedObject var gpt: ClaudeSettings
    @Binding var settingUp: OnlineAI?
    @ObservedObject private var qwen = QwenDownload.shared
    @State private var hasAppleAI = SystemLanguageModel.default.isAvailable

    init(asker: Asker, settingUp: Binding<OnlineAI?>) {
        (self.asker, claude, gpt, _settingUp) = (asker, asker.claude, asker.gpt, settingUp)
    }

    private var hasQwen: Bool { qwen.isHere && qwen.canRun && !qwen.didNotStart }

    var body: some View {
        AIChoiceRow(
            isOn: !claude.isOn && !gpt.isOn, name: "On this Mac",
            model: hasQwen ? "Qwen" : hasAppleAI ? "Apple's AI" : "No AI yet",
            needs: hasQwen
                ? "Works without internet."
                : "Works without internet. "
                    + (hasAppleAI
                        ? "Its answers are simpler than Qwen's."
                        : "Apple's AI is off or not ready. Ask still finds things, but its answers are very simple."),
            goes: "Nothing leaves this Mac", isPrivate: true, costs: "Free"
        ) { asker.answer(with: nil) }
        QwenRow(isBusy: asker.working != nil, isChosen: !claude.isOn && !gpt.isOn)
        choice(claude)
        choice(gpt)
    }

    @ViewBuilder private func choice(_ one: ClaudeSettings) -> some View {
        AIChoiceRow(
            isOn: one.isOn, name: one.ai.name,
            model: one.choice.map { one.ai == .claude ? $0.way.name : one.ai.modelName } ?? one.ai.modelName,
            needs: one.hasKey ? "Your \(one.ai.company) key is saved." : "Needs a key from \(one.ai.company).",
            goes: "Goes to \(one.ai.company)", isPrivate: false, costs: "You pay for each question",
            remove: one.hasKey ? { one.removeKey() } : nil
        ) {
            if one.isReady { asker.answer(with: one.ai) } else { settingUp = one.ai }
        }
        if settingUp == nil, let problem = one.problem { Warning(problem) }
    }
}

/// The same choice for the first start. This Mac is chosen already, so nobody has to press anything here.
/// It needs the open saved data, because a choice that cannot be saved is not on. The page around it has the title and
/// the button to go on.
struct WhoAnswers: View {
    let asker: Asker, hasStore: Bool
    @State private var settingUp: OnlineAI?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) { AIChoices(asker: asker, settingUp: $settingUp) }
            .disabled(!hasStore)
            .sheet(item: $settingUp) { AISetUp(asker: asker, settings: asker.settings(of: $0), hasStore: hasStore) }
    }
}

/// One of the AIs: what it needs, where your question goes, and what it costs.
private struct AIChoiceRow: View {
    let isOn: Bool, name: String, model: String, needs: String, goes: String, isPrivate: Bool, costs: String
    var remove: (() -> Void)?
    let choose: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Button(action: choose) {
                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: isOn ? "inset.filled.circle" : "circle").type(17).foregroundStyle(
                        isOn ? AnyShapeStyle(Paint.strong) : AnyShapeStyle(Color.quiet)
                    ).frame(width: 18)
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Text(name).type(15, .semibold)
                            Text(model).type(13).foregroundStyle(Color.quiet)
                        }
                        Text(needs).type(12).foregroundStyle(Color.quiet).fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 8)
                    VStack(alignment: .leading, spacing: 3) {
                        fact(isPrivate ? "lock" : "icloud.and.arrow.up", goes)
                        fact("dollarsign.circle", costs)
                    }
                    .type(12).frame(width: 220, alignment: .leading)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain).accessibilityElement(children: .combine).accessibilityAddTraits(
                isOn ? [.isButton, .isSelected] : .isButton)
            if let remove {
                Button("Remove key", action: remove).buttonStyle(AccentLink()).type(12).padding(.leading, 30)
                    .accessibilityLabel("Remove the key of \(name)")
            }
        }
        .padding(.vertical, 3)
    }

    /// The symbols differ in width, and the words still begin at one line.
    private func fact(_ symbol: String, _ text: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: symbol).frame(width: 18).accessibilityHidden(true)
            Text(text)
        }
    }
}

/// The sheet before an online AI answers for the first time. Nothing is on until you press the button.
private struct AISetUp: View {
    let asker: Asker
    @ObservedObject var settings: ClaudeSettings
    let hasStore: Bool  // the disk can go while this is open
    @State private var typed = ""
    @State private var work: Task<Void, Never>?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let ai = settings.ai
        let name = ai.name
        let company = ai.company
        let other = OnlineAI.allCases.first { $0 != ai }!.name
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 3) {
                Text("Use \(name) in Ask?").type(19, .bold).accessibilityAddTraits(.isHeader)
                Text(
                    "\(ai.modelName) by \(company) answers instead of \(asker.answering.map(\.name) ?? "the AI on this Mac")."
                ).foregroundStyle(Color.quiet)
            }
            fact(
                "icloud.and.arrow.up", "What goes to \(company)",
                "Your question, up to seven before it with their answers, and the saved pages, documents and titles that fit."
            )
            fact(
                "bubble.left", "What stays here",
                "Chats, mail and talks with AI apps, until you turn them on. What you allowed for \(other) does not count for \(name)."
            )
            fact(
                "lock", "What \(company) does with it",
                ai == .claude
                    ? "It says it deletes this within 30 days, but keeps it up to 2 years if its safety checks flag it, and longer if the law requires it."
                    : "It says it keeps this up to 30 days, longer if the law or safety needs it, and does not train on it unless you agree."
            )
            Fold("Everything that can be sent", isOnPage: true) { AIDetails(online: ai, hasApps: false) }
            if !settings.hasKey {
                VStack(alignment: .leading, spacing: 5) {
                    Text("Your \(company) key").type(13, .semibold)
                    SecureField("Your \(company) key", text: $typed, prompt: Text("Paste it here")).textFieldStyle(
                        .roundedBorder
                    ).labelsHidden().onSubmit(use)
                    HStack(spacing: 4) {
                        Text("Kept in the Keychain of this Mac.").foregroundStyle(Color.quiet)
                        Link("Make a key", destination: URL(string: ai.keyPage)!).foregroundStyle(.accent)
                    }
                    .type(12)
                }
            }
            if let problem = settings.problem { Warning(problem).type(13) }
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(settings.isChecking ? "Checking…" : "Use \(name)", action: use).keyboardShortcut(.defaultAction)
                    .disabled(
                        !hasStore || settings.isChecking
                            || !settings.hasKey && typed.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .type(13).padding(24).frame(width: 500)
        .onDisappear {
            work?.cancel()
            typed = ""
        }  // closed while the key was being checked: that is no yes
    }

    private func fact(_ symbol: String, _ name: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 11) {
            Image(systemName: symbol).frame(width: 18).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(name).type(13, .semibold)
                Text(text).foregroundStyle(Color.quiet).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func use() {
        guard hasStore, !settings.isChecking else { return }
        work = Task {
            if !settings.hasKey { await settings.save(typed) }
            guard settings.hasKey, !Task.isCancelled else { return }
            asker.answer(with: settings.ai, first: settings.ai.firstYes)
            if settings.isOn { dismiss() }
        }
    }
}

/// The long answer, for who wants to know exactly.
private struct AIDetails: View {
    let online: OnlineAI?, hasApps: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(
                "Mycelium knows only the common chat, mail and AI apps and sites, and only those wait for their switch. Any other app or site is sent like any page, and a page can quote a chat."
            )
            Text(
                "Pages and titles include who made a video, reel, story or post, such as on TikTok, X, Instagram or Facebook, the first line of a reel, and the names of Reddit communities."
            )
            if let online {
                Text(
                    "**\(online.name) in Ask:** with chats on, a question such as “who got in” looks through all of them, and sends what fits."
                )
                Text(
                    "With chats on, these can go along too: the names of people you know who share a first name with somebody on a saved page, also if they turn out not to be meant; nicknames that you gave somebody; and what you told Ask before about the same thing."
                )
                Text(
                    "With chats on, words that this Mac read from saved pictures are sent, but never a picture. Pictures of chats also need the switch for the list of your other chats."
                )
                Text(
                    "Under each answer you can read what was sent. Changing these switches clears the conversation in Ask."
                )
            }
            if hasApps {
                Text(
                    "**AI apps:** any program you run on this Mac can ask while the switch above is on. With an online AI, the answers go to the company that runs it."
                )
                Text(
                    "A picture shows everything that was in the window, which can include other people's messages and the names of other tabs. Pictures of chat apps also need the switch for chats, and so do words that were read from pictures."
                )
                Text(
                    "With chats on, a word that seems to answer a question for a password is hidden, and a picture that could show one is not sent. Pictures where Mycelium sees a likely password, key or card number are left out. It can miss some."
                )
            }
        }
        .type(12).foregroundStyle(Color.quiet).fixedSize(horizontal: false, vertical: true).frame(
            maxWidth: .infinity, alignment: .leading)
    }
}
