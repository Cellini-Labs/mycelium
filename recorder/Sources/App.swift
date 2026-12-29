// App.swift: the program starts here. It draws the menu bar icon and the window.

import AppKit
import SwiftUI
import UniformTypeIdentifiers

@main
enum Start {
    /// AI apps start this same program with "--mcp". It then only passes messages, and shows no window.
    static func main() {
        if CommandLine.arguments.contains("--mcp") { return MCPHelper.run() }
        if mustMoveFirst(Bundle.main.bundleURL) { return MainActor.assumeIsolated { askToMove() } }
        guard isOnlyOne(in: DataPlace().home) else {
            return MainActor.assumeIsolated {
                stop(
                    "Mycelium is open already.",
                    "Another copy of it is running. Quit that one with its icon in the menu bar, then open this one again. If there is no icon, restart the Mac."
                )
            }
        }
        RecorderApp.main()
    }

    /// Before anything is opened or saved. From here, macOS would not keep the permissions.
    @MainActor private static func askToMove() {
        stop(
            "Move Mycelium to Applications first.",
            "Drag it onto the Applications folder, and open it from there. Opened from here, it could not keep the permissions it needs."
        )
    }

    @MainActor private static func stop(_ title: String, _ text: String) {
        NSApplication.shared.setActivationPolicy(.regular)
        NSApplication.shared.activate()
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = text
        alert.addButton(withTitle: "Quit")
        alert.runModal()
    }
}

struct RecorderApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var model = Model.shared
    @StateObject private var recorder = Model.shared.recorder
    @StateObject private var ai = Model.shared.ai

    var body: some Scene {
        Window("Mycelium", id: "main") {
            if model.welcome != nil {
                Welcome(model: model, recorder: recorder).frame(minWidth: 640, minHeight: 480)
            } else {
                MainWindow(model: model, recorder: recorder, ai: ai)
            }
        }
        .defaultLaunchBehavior(.presented)
        .defaultSize(width: 1180, height: 780)
        .commands {
            CommandGroup(replacing: .appSettings) {
                Button("Settings…") { model.screen = .settings }.keyboardShortcut(",")
            }
            CommandGroup(replacing: .appInfo) {
                Button("About Mycelium") { showAbout() }
                UpdateButton()
            }
            CommandGroup(replacing: .help) { HelpButton() }
        }

        Window("Mycelium Help", id: "help") { Guide() }
            .defaultLaunchBehavior(.suppressed).restorationBehavior(.disabled).defaultSize(width: 620, height: 720)
            .commandsRemoved()

        MenuBarExtra {
            MenuItems(model: model, recorder: recorder, ai: ai)
        } label: {
            Image(nsImage: recorder.isRecording ? recordingIcon : pausedIcon)
            // A forgotten pause saves nothing for days. A pause with an end needs no reminder.
            if !recorder.isRecording, recorder.pausedUntil == nil { Text("Paused") }
        }
    }
}

/// A red dot while recording. Other menu bar icons are black or white, so it stands out.
private let recordingIcon: NSImage = {
    let red = NSImage.SymbolConfiguration(paletteColors: [.white, .systemRed])
    let icon = NSImage(systemSymbolName: "record.circle.fill", accessibilityDescription: "Recording")!
        .withSymbolConfiguration(red)!
    icon.isTemplate = false
    icon.accessibilityDescription = "Recording"
    return icon
}()
private let pausedIcon = NSImage(systemSymbolName: "pause.circle", accessibilityDescription: "Recording paused")!

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        Model.shared.watchForChanges()
        NSApp.activate()
        startUpdates()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationWillTerminate(_ notification: Notification) {
        Model.shared.pause(isQuitting: true)
        Model.shared.ai.turnOff()
    }
}

// MARK: - Menu

struct MenuItems: View {
    @ObservedObject var model: Model
    @ObservedObject var recorder: Recorder
    @ObservedObject var ai: AIAccess
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Text(
            recorder.isRecording
                ? "Recording"
                : recorder.pausedUntil.map { "Paused until \($0.formatted(date: .omitted, time: .shortened))" }
                    ?? "Paused")
        Text(recorder.problem ?? recorder.lastEvent)
        Divider()
        if recorder.isRecording {
            Button("Pause Recording") { model.pause() }
            Button("Pause for 15 Minutes") { model.pause(for: 15) }
            Button("Pause for 1 Hour") { model.pause(for: 60) }
        } else {
            Button("Start Recording") { recorder.start() }.disabled(recorder.store == nil)
            // Or it goes on later, or when it is opened again
            if model.canStayPaused { Button("Stay Paused") { model.stayPaused() } }
        }
        if ai.isOn { Button("Stop AI Apps From Reading") { ai.turnOff() } }
        Button("Open Mycelium") {
            openWindow(id: "main")
            NSApp.activate()
        }
        Divider()
        UpdateButton()
        HelpButton()
        Divider()
        Button("Quit Mycelium") { NSApp.terminate(nil) }
    }
}

// MARK: - Window

struct MainWindow: View {
    @ObservedObject var model: Model
    @ObservedObject var recorder: Recorder
    let ai: AIAccess
    @State private var person: UUID?
    @State private var search = ""
    @FocusState private var isSearching: Bool

    @AppStorage("theme") private var theme = Theme()

    private var searchField: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass").foregroundStyle(Color.quiet).accessibilityHidden(true)
            TextField("Search", text: $search, prompt: Text("Search")).textFieldStyle(.plain).focused($isSearching)
                .onExitCommand {
                    search = ""
                    isSearching = false
                }
            if !search.isEmpty {
                Button("Clear search", systemImage: "xmark.circle.fill") { search = "" }.labelStyle(.iconOnly)
                    .buttonStyle(IconButton()).padding(.trailing, -8)
            }
        }
        .type(13).padding(.horizontal, 10).frame(width: model.screen == .ask && theme.isWide ? 110 : 170, height: 28)  // Ask has one more button there, and what does not fit is hidden
        .background(.raised, in: Capsule()).help("Search everything, ⌘F")
    }

    /// The screens, by name. ⌘1 and up open them too.
    private var places: some View {
        HStack(spacing: 2) {
            ForEach(Array(theme.screens.enumerated()), id: \.element) { index, place in
                let isHere = search.isEmpty && (model.screen ?? .home) == place
                Button {
                    model.screen = place
                    search = ""
                } label: {
                    Text(place.name).type(13, isHere ? .semibold : .medium).foregroundStyle(
                        isHere ? Color.primary : .quiet
                    )
                    .padding(.horizontal, 9).padding(.vertical, 6).contentShape(Rectangle())
                }
                .buttonStyle(RowButton(wider: 0)).keyboardShortcut(
                    KeyEquivalent(Character("\(index + 1)")), modifiers: .command
                )
                .help("\(place.name), ⌘\(index + 1)").accessibilityAddTraits(isHere ? .isSelected : [])
            }
        }
        .fixedSize()
    }

    var body: some View {
        Group {
            if !search.trimmingCharacters(in: .whitespaces).isEmpty {
                SearchView(search: search, recorder: recorder, organiser: model.organiser)
            } else {
                switch model.screen ?? .home {
                case .home:
                    DayView(recorder: recorder, organiser: model.organiser) { id in
                        person = id
                        model.screen = .people
                    }
                case .ask:
                    AskView(asker: model.asker, organiser: model.organiser, recorder: recorder) { id in
                        person = id
                        model.screen = .people
                    } setUp: { new in
                        model.settingUp = new
                        model.screen = .settings
                    }
                case .people: PeopleView(organiser: model.organiser, recorder: recorder, selected: $person)
                case .places: MemoryView(recorder: recorder, organiser: model.organiser, sorter: model.sorter)
                case .time: ScreenTimeView(screenTime: model.screenTime, recorder: recorder)
                case .settings:
                    SettingsView(model: model, recorder: recorder, ai: ai, sorter: model.sorter).toggleStyle(
                        AccentSwitch()
                    ).tint(.primary)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .safeAreaInset(edge: .top, spacing: 0) {
            if recorder.store == nil, let problem = model.storeProblem {
                Label(problem, systemImage: "exclamationmark.triangle.fill").frame(
                    maxWidth: .infinity, alignment: .leading
                )
                .type(13).padding(10).background(Color.orange.opacity(0.2), in: RoundedRectangle(cornerRadius: 10))
                .padding(.horizontal, 20).padding(.vertical, 6)
                .background(.page)  // orange lets what scrolls behind it through
            }
        }
        // What scrolls away goes behind the names of the screens, not through them.
        .overlay(alignment: .top) { Color.clear.frame(height: 0).background(.page, ignoresSafeAreaEdges: .top) }
        .background {
            Rectangle().fill(.page).ignoresSafeArea()
            ClearTitleBar()
        }
        .toolbar {
            ToolbarItem(placement: .navigation) { RecordingButton(model: model, recorder: recorder) }
                .sharedBackgroundVisibility(.hidden)
            ToolbarItem(placement: .principal) { places }.sharedBackgroundVisibility(.hidden)
            ToolbarItem(placement: .primaryAction) { searchField }.sharedBackgroundVisibility(.hidden)
        }
        .toolbar(removing: .title)
        .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
        .themed(theme)
        .background { Button("Search") { isSearching = true }.keyboardShortcut("f").hidden() }
        .frame(minWidth: theme.isWide ? 1040 : 940, minHeight: 520)  // with wide letters, or Search does not fit beside the names
        .onChange(of: model.screen) { search = "" }
        // In the Dock and with a menu bar only while the window is open. Otherwise it lives in the menu bar's right
        // side.
        .onAppear { NSApp.setActivationPolicy(.regular) }
        .onDisappear { NSApp.setActivationPolicy(.accessory) }
    }
}

/// Always in view, so that it is never a question whether the screen is being saved.
private struct RecordingButton: View {
    let model: Model
    @ObservedObject var recorder: Recorder
    @Environment(\.theme) private var theme

    var body: some View {
        Button {
            if recorder.isRecording { model.pause() } else { recorder.start() }
        } label: {
            HStack(spacing: 7) {
                Circle().fill(recorder.isRecording ? Color.red : .secondary).frame(width: 8, height: 8)
                Text(recorder.problem ?? (recorder.isRecording ? "Recording" : "Paused")).type(13).foregroundStyle(
                    Color.quiet
                ).lineLimit(1)
                    // Large names of the screens need the room.
                    .frame(maxWidth: theme.isWide ? 96 : 190, alignment: .leading).fixedSize()
            }
            .padding(.horizontal, 10).frame(height: 28).background(.raised, in: Capsule())
        }
        .buttonStyle(RowButton(wider: 0, radius: 14)).disabled(!recorder.isRecording && recorder.store == nil)
        .help(
            (recorder.problem ?? recorder.lastEvent)
                + (recorder.isRecording ? "\nClick to pause" : "\nClick to start recording")
        )
        .accessibilityLabel(
            recorder.isRecording ? "Recording. Pause" : "\(recorder.problem ?? "Paused.") Start recording")
    }
}
