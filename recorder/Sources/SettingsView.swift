// SettingsView.swift: permissions, blocked apps, AI access and storage.

import ServiceManagement
import SwiftUI

struct SettingsView: View {
    private enum Part: String, CaseIterable {
        case look = "Look"
        case recording = "Recording"
        case topics = "Topics"
        case ai = "AI"
        case storage = "Storage"
    }

    @State private var opensAtLogin = false  // macOS keeps this, and you can change it in System Settings too
    @State private var loginProblem: String?
    @State private var part = hasAccessibility() && hasScreenRecording() ? Part.look : .recording
    @ObservedObject var model: Model
    @ObservedObject var recorder: Recorder
    @ObservedObject var ai: AIAccess
    @ObservedObject var sorter: Sorter
    @State private var accessibility = hasAccessibility()
    @State private var screenRecording = hasScreenRecording()
    @State private var askingToDelete = false
    @State private var askingToDeleteHidden = false
    @State private var hidden = 0
    @State private var counts = (sorted: 0, none: 0, waiting: 0)
    @State private var edited: Topic?
    @State private var removed: Topic?
    @State private var unblocking: String?  // an app that was blocked from the start
    private let everySecond = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some View {
        Form {
            PageHeader {
                Picker("Part of Settings", selection: $part) {
                    ForEach(Part.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }.pickerStyle(.segmented).labelsHidden().padding(.bottom, 10)
            }
            // Above every part: a block that was not saved matters wherever you are. Without a store, the window itself
            // says so.
            if recorder.store != nil, let problem = model.storeProblem { Warning(problem) }
            if recorder.store == nil, part != .look {
                Text(
                    "Your data is not open now. Until it is, you can pause, but not change what is saved in it, such as blocked apps."
                ).type(12).foregroundStyle(Color.quiet)
            }
            switch part {
            case .look: LookSettings()
            case .recording:
                if recorder.needsCheck {
                    Section(named: "Check Your Settings") {
                        Warning(
                            "Your settings were damaged and are back at their first values, or they are from other data that you chose. Block your apps again below. Then look at Save chats, at what an online AI may read under AI, and at \(model.limitGB) GB under Storage: above it, the oldest data is deleted. Nothing is recorded until you press the button."
                        )
                        Button("My Settings Are Right") { model.confirmSettings() }.disabled(isClosed)
                    }
                }
                Section(named: "Recording") {
                    permission(
                        "Accessibility", "Reads the text in your windows. It does not click or type for you.",
                        isOn: accessibility
                    ) {
                        let ask = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true]
                        _ = AXIsProcessTrustedWithOptions(ask as CFDictionary)
                    }
                    if !accessibility { NothingOpened(list: "Accessibility").type(12) }
                    permission(
                        "Screen Recording", "Saves still pictures of the window you use. No video, no sound.",
                        isOn: screenRecording
                    ) {
                        CGRequestScreenCaptureAccess()
                    }
                    if !screenRecording {
                        NothingOpened(list: "ScreenCapture").type(12)
                        Text("After you allow Screen Recording, macOS may ask to quit and reopen this app.")
                            .type(12).foregroundStyle(Color.quiet)
                    }
                    HStack {
                        Text(recorder.problem ?? recorder.lastEvent)
                        Spacer()
                        Button(recorder.isRecording ? "Pause Recording" : "Start Recording") {
                            if recorder.isRecording { model.pause() } else { recorder.start() }
                        }
                        .disabled(!recorder.isRecording && !(accessibility && screenRecording && recorder.store != nil))
                    }
                    Toggle("Open Mycelium when you log in", isOn: Binding(get: { opensAtLogin }, set: openAtLogin))
                    Text("It goes on as you left it: recording, or paused.").type(12).foregroundStyle(Color.quiet)
                    if let loginProblem { Warning(loginProblem) }
                    UpdateChoice()
                }
                Section(named: "Chats") {
                    Toggle("Save chats", isOn: $model.savesChats).disabled(isClosed)
                    Text(
                        "Messages from the chats you open, also what others write to you, and in a browser the list of chats and notes beside them. This covers WhatsApp, Messages, Instagram, Messenger, Telegram, Discord, Slack, Teams, LINE, Signal, WeChat, Zalo, KakaoTalk, calls in Zoom and Google Meet, and a few more. Emails, other chat apps, and the small chat windows on Facebook and LinkedIn are saved like any other window, also when this is off. You can block an app below.\n\nTurning this off keeps what is already saved."
                    )
                    .type(12).foregroundStyle(Color.quiet)
                }
                Section(named: "Blocked Apps") {
                    ForEach(recorder.blocked.sorted(), id: \.self) { id in
                        if let name = installedName(id) {
                            HStack {
                                PlaceIcon(key: "app " + id, size: 22)
                                Text(name)
                                Spacer()
                                Button("Unblock") {
                                    if blockedAtFirst.contains(id) { unblocking = id } else { unblock(id) }
                                }
                                .accessibilityLabel("Unblock \(name)").disabled(isClosed)
                            }
                        }
                    }
                    Text(
                        "Not recorded while they are in this list. What was saved before stays until you delete it. Common password managers are in it from the start, and appear here once installed."
                    )
                    .type(12).foregroundStyle(Color.quiet)
                    Button("Block an App…") { model.chooseAppToBlock() }.disabled(isClosed)
                    if let notice = model.listNotice { Warning(notice) }
                    Text(
                        "Private windows are not recorded either. Only Chrome and Brave can be checked for sure, "
                            + "so Safari and all other browsers are skipped completely."
                    )
                    .type(12).foregroundStyle(Color.quiet)
                    if hidden > 0 {
                        HStack {
                            Text(
                                "\(hidden) older items are hidden but still saved. They are from blocked apps, or from windows that may have been private."
                            )
                            Spacer()
                            Button(model.isDeleting ? "Deleting…" : "Delete Them…", role: .destructive) {
                                askingToDeleteHidden = true
                            }
                            .disabled(model.isDeleting)
                        }
                    }
                }
            case .topics: topics.disabled(isClosed)
            case .ai:
                AISettings(asker: model.asker, ai: ai, hasStore: recorder.store != nil, settingUp: $model.settingUp)
            case .storage:
                Section(named: "Storage") {
                    LabeledContent("Used", value: model.bytesUsed.formatted(.byteCount(style: .file)))
                    Picker("Use at most", selection: $model.limitGB) {
                        ForEach([1, 5, 10, 20], id: \.self) { Text("\($0) GB").tag($0) }
                    }
                    .disabled(isClosed)
                    PicturesRead(pictures: model.pictures)
                    StoragePlace(model: model)
                    Text(
                        "Saved encrypted. The key stays in the Keychain of this Mac, so nobody can open the data on another one. An online AI or an AI app gets parts of it only if you choose that under AI. When it is full, the oldest pictures are deleted first, then the oldest text, messages and visits."
                    )
                    .type(12).foregroundStyle(Color.quiet)
                    Button("Delete All Data…", role: .destructive) { askingToDelete = true }.disabled(
                        isClosed && !model.place.isHome() || model.isMoving)
                }
            }
            Section {
            } footer: {
                ByCelliniLabs().foregroundStyle(Color.quiet).frame(maxWidth: .infinity).padding(.vertical, 12)
            }
        }
        .pageStyle()
        .navigationTitle("Settings")
        .onReceive(everySecond) { _ in
            accessibility = hasAccessibility()
            screenRecording = hasScreenRecording()
            model.updateSize()
        }
        .onAppear {
            if model.settingUp != nil { part = .ai }
            ai.loadRequests()
            opensAtLogin = SMAppService.mainApp.status == .enabled
        }
        .task(id: "\(recorder.blocked.sorted()) \(model.isDeleting)") {
            guard !model.isDeleting, let store = recorder.store else { return }
            let blocked = recorder.blocked
            let count = Task.detached { try store.hiddenItems(blocked: blocked) }
            let found = await withTaskCancellationHandler {
                try? await count.value
            } onCancel: {
                count.cancel()
            }
            if !Task.isCancelled { hidden = found ?? 0 }
        }
        .task(id: "\(recorder.blocked.sorted()) \(sorter.changes) \(model.isDeleting)") {
            guard !model.isDeleting, let store = recorder.store else { return }
            let hidden = recorder.blocked.union(alwaysBlocked)
            if let found = await Task.detached(operation: { try? store.sortingCounts(hiding: hidden) }).value,
                !Task.isCancelled
            {
                counts = found
            }
        }
        .sheet(item: $edited) { TopicEditor(topic: $0, sorter: sorter) }
        .confirmationDialog(
            "Remove “\(removed?.shownName ?? "")”?",
            isPresented: Binding {
                removed != nil
            } set: {
                if !$0 { removed = nil }
            }, presenting: removed
        ) { topic in
            Button("Remove Topic", role: .destructive) { sorter.remove(topic) }
        } message: { _ in
            Text(
                "Only the topic goes. What is in it stays, and for 30 days you can restore the topic with everything in it. Mycelium will not make it again by itself."
            )
        }
        .confirmationDialog(
            "Unblock “\(unblocking.flatMap(installedName) ?? "this app")”?",
            isPresented: Binding {
                unblocking != nil
            } set: {
                if !$0 { unblocking = nil }
            }, presenting: unblocking
        ) { id in
            Button("Unblock", role: .destructive) { unblock(id) }
        } message: { _ in
            Text(
                "While it records, Mycelium then saves what the windows of this app show, as text and pictures. That can include your passwords. You can block it again at any time, but what was saved stays until you delete it."
            )
        }
        .confirmationDialog("Delete the hidden items?", isPresented: $askingToDeleteHidden) {
            Button("Delete Hidden Items", role: .destructive) { Task { await model.deleteHidden() } }
        } message: {
            Text(
                "This deletes their moments, pictures, messages and names for good, and it cannot be undone. Recording will pause. "
                    + "Past questions go too if their answer used one of these apps, also if it only looked there, with the corrections you wrote. "
                    + "If you only unblock the app, they show up again. The list “What was sent” under AI is not changed: titles that were sent to Claude stay in it until 1,000 newer requests, or until you delete all data."
            )
        }
        .confirmationDialog("Delete everything?", isPresented: $askingToDelete) {
            Button("Delete All Data", role: .destructive) { model.deleteEverything() }
        } message: {
            Text(
                "This deletes all pictures, text, chats, people, past questions, your own topics and your Anthropic and OpenAI keys. Blocked apps and the other settings stay. It cannot be undone, and recording will pause."
                    + (model.place.left.map {
                        " The data you used before, in \($0.url.deletingLastPathComponent().path), is not deleted, but nobody can read it after that."
                    } ?? ""))
        }
        .alert(
            "Not Everything Was Deleted",
            isPresented: Binding {
                model.deleteProblem != nil
            } set: {
                if !$0 { model.deleteProblem = nil }
            }
        ) {
        } message: {
            Text(model.deleteProblem ?? "")
        }
    }

    /// What Claude gets, exactly, and what stays on this Mac.
    private var howItSorts: String {
        let claude = model.asker.claude
        let choice = claude.isOn ? claude.choice : nil
        let usesClaude = choice?.sortsTopics == true
        let canMake = choice?.makesTopics == true
        var all = ["Everything gets a topic. What fits none of yours goes into a broad one, such as News or Everyday."]
        if usesClaude {
            var sent: [String] = []
            if canMake, choice?.sendsChats == true, model.savesChats {
                sent.append("pieces of new chats, up to 300 letters each")
            }
            if canMake, choice?.sendsMail == true { sent.append("the titles of new mail and talks with AI apps") }
            all.append(
                "Claude gets the titles of new items with their website or app\(canMake ? ", and up to 200 letters of a page whose title says little" : "")."
            )
            all.append(
                sent.isEmpty
                    ? "Chats, mail and talks with AI apps are left out where Mycelium knows them."
                    : "It also gets \(sent.joined(separator: ", and ")), because you turned that on.")
            all.append(
                "The names and descriptions of your topics go along\(canMake ? ", and so does what else your items were about. When two topics share many items, Claude also gets up to \(mostTitles) titles of each" : "")."
            )
            all.append("It stops at your limit for a day.")
        }
        if sorter.isSmallHere {
            all.append(
                usesClaude
                    ? "A small AI on this Mac picks a first topic until Claude answers, and sorts alone when Claude may not have an item, can't be reached or is at its limit."
                    : "A small AI on this Mac sorts by itself.")
            all.append(
                "It learns from what was sorted before, and makes no new topics. In Low Power Mode, below 20% battery, when the Mac is hot, and while the lid is closed, the first topic is only a guess from the website or app."
            )
        } else {
            all.append(
                "The small AI for sorting is not on this Mac, so what Claude does not sort gets a guess from its website or app."
            )
        }
        if !model.savesChats, !usesClaude || choice?.sendsChats == true {
            all.append("Chats are left out, because Save chats is off.")
        }
        return all.joined(separator: " ")
    }

    private var topics: some View {
        Section(named: "Topics") {
            Toggle("Sort what you open into topics", isOn: $model.sorting.isOn)
            ClaudeTopicsRows(claude: model.asker.claude, sorter: sorter, settings: $model.sorting)
            if sorter.isSmallHere {
                Picker("Sort on this Mac", selection: $model.sorting.onlyCharging) {
                    Text("As things happen").tag(false)
                    Text("Only while charging").tag(true)
                }
                .disabled(!model.sorting.isOn)
            }
            Text(
                "\(counts.sorted.formatted()) items have a topic, \(counts.waiting.formatted()) waiting"
                    + (counts.none == 0 ? "" : ", \(counts.none.formatted()) without one because you chose that"))
            Text(howItSorts)
                .type(12).foregroundStyle(Color.quiet)
            if let problem = sorter.problem { Warning(problem) }
            ForEach(sorter.notes.pairs, id: \.self) { pair in
                if let from = sorter.topics.first(where: { $0.id == pair.from }),
                    let into = sorter.topics.first(where: { $0.id == pair.into })
                {
                    HStack {
                        Text("“\(from.shownName)” and “\(into.shownName)” look the same")
                        Spacer()
                        Button("Merge") { sorter.answer(pair, merge: true) }.help(
                            "Everything goes into “\(into.shownName)”. You can undo it for 30 days")
                        Button("Keep Both") { sorter.answer(pair, merge: false) }
                    }
                }
            }
            ForEach(sorter.topics) { topic in
                HStack {
                    VStack(alignment: .leading) {
                        Text(
                            topic.shownName
                                + (topic.isMade ? ", made by Mycelium" : topic.isBroad ? ", a broad topic" : ""))
                        Text(topic.about.prefix(1).uppercased() + topic.about.dropFirst()).type(12).foregroundStyle(
                            Color.quiet
                        ).lineLimit(2)
                    }
                    Spacer()
                    if topic.isMade {
                        Button("Keep") { sorter.keep(topic) }.accessibilityLabel("Keep \(topic.shownName)")
                    }
                    Button("Edit…") { edited = topic }.accessibilityLabel("Edit \(topic.shownName)")
                    Button("Remove…") { removed = topic }.accessibilityLabel("Remove \(topic.shownName)")
                }
            }
            Button("Add a Topic…") { edited = Topic(id: 0, name: "", about: "") }
                .disabled(
                    recorder.store == nil || sorter.topics.filter { !$0.isMade && !$0.isBroad }.count >= mostTopics)
            if !sorter.notes.removed.isEmpty {
                Fold("Removed topics (\(sorter.notes.removed.count))") {
                    ForEach(sorter.notes.removed) { one in
                        HStack {
                            VStack(alignment: .leading) {
                                Text(one.topic.shownName)
                                Text(
                                    (one.into.flatMap { id in sorter.topics.first { $0.id == id } }.map {
                                        "Merged into “\($0.shownName)”"
                                    } ?? (one.byYou ? "Removed by you" : "Removed, because nothing new came"))
                                        + ", \(dayAndMonth(one.date))"
                                ).type(12).foregroundStyle(Color.quiet)
                            }
                            Spacer()
                            Button(one.into == nil ? "Restore" : "Undo") { sorter.restore(one) }.accessibilityLabel(
                                "\(one.into == nil ? "Restore" : "Undo the merge of") \(one.topic.shownName)")
                        }
                    }
                    Text("They stay here for \(Int(restoreDays)) days. After that they are gone for good.").type(12)
                        .foregroundStyle(Color.quiet)
                }
            }
        }
    }

    private func permission(_ name: String, _ why: String, isOn: Bool, ask: @escaping () -> Void) -> some View {
        HStack {
            Image(systemName: isOn ? "checkmark.circle.fill" : "circle").foregroundStyle(isOn ? Color.green : .quiet)
                .accessibilityLabel(isOn ? "Allowed" : "Not allowed yet")
            VStack(alignment: .leading) {
                Text(name)
                Text(why).type(12).foregroundStyle(Color.quiet)
            }
            Spacer()
            if !isOn { Button("Allow…", action: ask).accessibilityLabel("Allow \(name)") }
        }
    }

    private var isClosed: Bool { recorder.store == nil }
    private func unblock(_ id: String) { model.setBlocked(recorder.blocked.subtracting([id])) }

    private func openAtLogin(_ isOn: Bool) {
        loginProblem = nil
        do {
            if isOn { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            if isOn, SMAppService.mainApp.status == .requiresApproval {
                loginProblem = "macOS wants your OK. Turn on Mycelium in the list that just opened."
                SMAppService.openSystemSettingsLoginItems()
            }
        } catch { loginProblem = "macOS did not change this. \(error.localizedDescription)" }
        opensAtLogin = SMAppService.mainApp.status == .enabled
    }

    /// The name of an app, or nil if it is not on this Mac.
    private func installedName(_ id: String) -> String? {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: id)?.deletingPathExtension().lastPathComponent
    }
}

/// On its own, so that only this line is drawn again after each picture.
private struct PicturesRead: View {
    @ObservedObject var pictures: PictureQueue
    var body: some View { Text(pictures.inWords).type(12).foregroundStyle(Color.quiet) }
}
