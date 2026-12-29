// Welcome.swift: the first start. A short film, what is saved, the two permissions, where it is saved, chats or not,
// which AI answers, and the first saved moment.
// Someone who already has data never sees it.

import SwiftUI

struct Welcome: View {
    @ObservedObject var model: Model
    @ObservedObject var recorder: Recorder
    @AppStorage("theme") private var theme = Theme()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var began = Date()
    @State private var first: Capture?
    @State private var picture: Int64?
    @State private var isLate = false
    @State private var grown = 0.0

    /// From macOS 27.3 on, an app gets access to chosen apps instead of to all.
    private var choosesApps: Bool { if #available(macOS 27.3, *) { true } else { false } }
    private var step: Int { model.welcome ?? 0 }
    private let last = 6

    var body: some View {
        ZStack {
            if step < 0 { Introduction { model.welcome = 0 }.transition(.opacity) } else { pages.transition(.opacity) }
        }
        .animation(reduceMotion ? nil : Motion.move, value: step < 0)
        .background { ClearTitleBar() }
    }

    private var pages: some View {
        VStack(alignment: .leading, spacing: 0) {
            // It scrolls only if the window is too low for the text.
            GeometryReader { box in
                ScrollView {
                    VStack(alignment: .leading, spacing: 22) { page }
                        .frame(width: 560, alignment: .leading).id(step).transition(.opacity)
                        .padding(.vertical, 40).frame(maxWidth: .infinity, minHeight: box.size.height)
                }
                .scrollBounceBehavior(.basedOnSize)
            }
            HStack(spacing: 6) {
                ForEach(0...last, id: \.self) {
                    Capsule().fill($0 == step ? AnyShapeStyle(.accent) : AnyShapeStyle(.quaternary)).frame(
                        width: $0 == step ? 22 : 6, height: 6)
                }
            }
            .accessibilityElement().accessibilityLabel("Step \(step + 1) of \(last + 1)").frame(
                width: 560, alignment: .leading
            ).frame(maxWidth: .infinity).padding(.bottom, 36)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .animation(reduceMotion ? nil : Motion.move, value: step)
        .background(alignment: .trailing) { root }
        .background { Rectangle().fill(.page).ignoresSafeArea() }
        .themed(theme)
        .task(id: step) { await wait() }
    }

    /// It grows to the next point with every step, and gets its ends when something is saved. In a narrow window there
    /// is no room for it.
    private var root: some View {
        GeometryReader { box in
            let free = (box.size.width - 560) / 2
            let middle = box.size.width - free / 2
            if free > 150 {
                let points = (0..<6).map {
                    (
                        at: CGPoint(
                            x: middle + [0, 26, -18, 20, -26, 6][$0], y: box.size.height * (0.1 + 0.15 * Double($0))),
                        isPossible: false
                    )
                }
                Root(points: points, isWide: true, drawn: grown).onAppear { grow() }.onChange(of: step) { grow() }
                    .onChange(of: first == nil) { grow() }
            }
        }
        .accessibilityHidden(true).allowsHitTesting(false)
    }

    private func grow() {
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 1.4)) {
            grown = first == nil ? (Double(step) + 0.5) / Double(last + 1) : 1
        }
    }

    @ViewBuilder private var page: some View {
        switch step {
        case 0:
            title("Your screen, remembered.")
            line(
                "Mycelium saves the words and small pictures of the windows you use, so you can find them again or ask about them."
            )
            VStack(alignment: .leading, spacing: 14) {
                fact(
                    "lock",
                    "Saved encrypted on this Mac. Claude, GPT and other online AIs get nothing unless you choose that.")
                fact(
                    "eye.slash",
                    "Private windows, common password managers and browsers it can't check, such as Safari, are not read. Only the time in the app is counted."
                )
                fact("keyboard", "No video and no sound. What you type is saved only if the window shows it.")
                fact("pause.circle", "Pause at any time from the menu bar.")
            }
            next("Continue") { model.welcome = 1 }
        case 1:
            title("Let it read windows.")
            line(
                "Mycelium reads the text in the window in front. macOS will say that it wants to control this computer. It only reads."
                    + (choosesApps ? "" : " Press Open System Settings, then turn on Mycelium."))
            // Known limit: these words come from descriptions of macOS 27.3 and were not compared with the real window.
            if choosesApps {
                line(
                    "Pick “Choose Apps”, add the apps you want to remember, and set each to “At Any Time”. Mycelium does not need “Bypass System Protections”."
                )
            }
            next("Continue") {
                _ = AXIsProcessTrustedWithOptions(
                    [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary)
            }
            NothingOpened(list: "Accessibility").type(14)
            notNow
        case 2:
            title("Let it take pictures.")
            line(
                "Mycelium keeps a small still picture of the window in front. macOS may mention audio, but Mycelium records no sound. If macOS asks, quit and reopen it. You come back here."
            )
            next("Continue") { CGRequestScreenCaptureAccess() }
            NothingOpened(list: "ScreenCapture").type(14)
            notNow
        case 3:
            title("Keep it here?")
            line(
                "Everything you save goes in one place. This is the usual one. You can choose another now, or later in Settings."
            )
            StoragePlace(model: model).type(15)
            next("Continue") { model.welcome = 4 }.disabled(model.isMoving)
        case 4:
            title("Save chats too?")
            line(
                "Mycelium can save messages from chats you open, including what other people write to you. They can't see that it does. This is off until you turn it on."
            )
            Text(
                "Emails, and chats in apps Mycelium doesn't know, are saved like any other window. Settings lists the ones it knows. People works with WhatsApp and Instagram, in English, for now."
            ).type(14).foregroundStyle(Color.quiet).fixedSize(horizontal: false, vertical: true)
            Toggle("Save chats", isOn: $model.savesChats).disabled(recorder.store == nil).toggleStyle(AccentSwitch())
                .type(17, .medium).fixedSize()
            next("Continue") { model.welcome = 5 }
            notNow
        case 5:
            title("Which AI should answer?")
            line("When you ask about what you saw, an AI writes the answer. You can change this at any time.")
            WhoAnswers(asker: model.asker, hasStore: recorder.store != nil)
            next("Start Recording") {
                recorder.start()
                if recorder.isRecording { model.welcome = last }
            }
            .disabled(recorder.store == nil)
            if let problem = recorder.problem ?? model.storeProblem { Warning(problem).type(14) }
            notNow
        default: moment
        }
    }

    @ViewBuilder private var moment: some View {
        if let first {
            let name = activityName(title: first.title, url: first.url) ?? first.app
            title("Saved your first moment.")
            HStack(alignment: .top, spacing: 18) {
                if let picture {
                    Thumb(id: picture, bundleID: first.bundleID, store: recorder.store, isSharp: true).frame(
                        width: 224, height: 140
                    )
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous)).overlay {
                        RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(.primary.opacity(0.1))
                    }
                }
                VStack(alignment: .leading, spacing: 6) {
                    Text(name).type(17, .semibold).lineLimit(3)
                    Text(
                        "\(siteName(first.url) ?? first.app), \(first.date.formatted(date: .omitted, time: .shortened))"
                    ).type(14).foregroundStyle(Color.quiet)
                }
            }
            HStack(alignment: .firstTextBaseline, spacing: 18) {
                // Every Mac can answer this one. What a page is about needs Claude or Qwen.
                next("Ask About Today") {
                    model.asker.ask("What did I do today?")
                    model.screen = .ask
                    model.welcome = nil
                }
                Button("Open Mycelium") { leave() }.buttonStyle(AccentLink()).type(15, .medium)
            }
        } else {
            title("Now open any page.")
            line("Open a page in Chrome or Brave, look at it for a few seconds, and come back here.")
            HStack(spacing: 10) {
                if recorder.isRecording { ProgressView().controlSize(.small) }
                Text(
                    isLate || !recorder.isRecording
                        ? "Nothing is saved yet. " + (recorder.problem ?? "\(recorder.lastEvent).")
                        : "Waiting for your first moment"
                ).type(14).foregroundStyle(Color.quiet)
            }
            HStack(spacing: 18) {
                // Paused, or it stopped because of a problem.
                if !recorder.isRecording {
                    Button("Start Recording") { recorder.start() }.disabled(recorder.store == nil)
                }
                Button("Skip") { leave() }
            }
            .buttonStyle(AccentLink()).type(15, .medium)
        }
    }

    /// Nobody has to allow anything to see the app. Settings has the permissions, and nothing is recorded until then.
    private var notNow: some View { Button("Not Now") { leave() }.buttonStyle(AccentLink()).type(15, .medium) }
    private func leave() {
        model.screen = .home
        model.welcome = nil
    }

    private func title(_ text: String) -> some View {
        Text(text).type(48, .bold).tracking(-1.3).fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(
            .isHeader)
    }

    private func line(_ text: String) -> some View {
        Text(text).type(19).lineSpacing(5).foregroundStyle(Color.quiet).fixedSize(horizontal: false, vertical: true)
    }

    private func fact(_ symbol: String, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Image(systemName: symbol).foregroundStyle(.accent).frame(width: 22).accessibilityHidden(true)
            Text(text).fixedSize(horizontal: false, vertical: true)
        }.type(15)
    }

    private func next(_ name: String, _ act: @escaping () -> Void) -> some View {
        Button(action: act) {
            Text(name).type(15, .semibold).foregroundStyle(.onAccent).padding(.horizontal, 20).frame(height: 38)
                .background(.accent, in: Capsule()).contentShape(Capsule())
        }
        .buttonStyle(.plain).keyboardShortcut(.defaultAction).padding(.top, 6)
    }

    /// Goes on by itself when macOS has the permission, or when something is saved.
    private func wait() async {
        began = Date()
        while !Task.isCancelled {
            if step == 1, hasAccessibility() {
                model.welcome = 2
                return
            }
            if step == 2, hasScreenRecording() {
                model.welcome = 3
                return
            }
            if step == last, let store = recorder.store {
                if let found = try? store.search("", limit: 1, from: began, to: Date(), hiding: recorder.blocked).first
                {
                    (first, picture) = (found.capture, found.id)
                    announce("Saved your first moment")
                    return
                }
                isLate = Date().timeIntervalSince(began) > 60
            }
            try? await Task.sleep(for: .seconds(1))
        }
    }
}

/// macOS asks only once. After a Deny there is only this way.
struct NothingOpened: View {
    let list: String
    var body: some View {
        HStack(spacing: 5) {
            Text("Nothing opened?").foregroundStyle(Color.quiet)
            Button("Open Privacy & Security") {
                NSWorkspace.shared.open(
                    URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_\(list)")!)
            }.buttonStyle(AccentLink())
        }
    }
}
