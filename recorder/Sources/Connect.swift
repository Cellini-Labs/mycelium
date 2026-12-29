// Connect.swift: Settings > AI. Two buttons that add Mycelium to the Claude or ChatGPT app you already use, under your
// own plan.
//
// Mycelium never signs in there, never sees a password, key or token of theirs, and sends nothing by itself. It only
// tells the app which program to start: this one, with "--mcp" (see AIAccess.swift). What may be read stays with the
// switches there.

import AppKit
import SwiftUI

/// The program that an AI app starts.
var helperProgram: String { Bundle.main.executablePath ?? usualProgram }
private let usualProgram = "/Applications/Mycelium.app/Contents/MacOS/Recorder"

// MARK: - Claude: a desktop extension, which the Claude app installs after you press Install there

/// The files of the extension. The format: https://github.com/modelcontextprotocol/mcpb/blob/main/MANIFEST.md
func claudeExtension(program: String, version: String) throws -> Data {
    func quoted(_ path: String) -> String { "'" + path.replacingOccurrences(of: "'", with: "'\\''") + "'" }
    let numbers = version.split(separator: ".").map(String.init) + ["0", "0", "0"]
    let manifest: [String: Any] = [
        "manifest_version": "0.3", "name": "mycelium", "display_name": "Mycelium",
        "version": numbers.prefix(3).joined(separator: "."),
        "description": "Answers questions about what you did on this Mac, from what Mycelium saved.",
        "long_description":
            "Mycelium must be open, with “Let AI apps on this Mac read Mycelium” on in its Settings. It can only read. What it answers goes to Claude, and so to Anthropic.",
        "author": ["name": "Mycelium"],
        "server": [
            "type": "binary", "entry_point": "server/start.sh",
            "mcp_config": ["command": "/bin/sh", "args": ["${__dirname}/server/start.sh"]] as [String: Any],
        ] as [String: Any],
        "tools": aiTools.map { ["name": $0["name"]!, "description": $0["description"]!] },
        "compatibility": ["platforms": ["darwin"]],
    ]
    let start = """
        #!/bin/sh
        # Starts the Mycelium that made this file, or the one in Applications if that was moved.
        app=\(quoted(program))
        [ -x "$app" ] || app=\(quoted(usualProgram))
        exec "$app" --mcp

        """
    return zipFile([
        (
            "manifest.json",
            try JSONSerialization.data(
                withJSONObject: manifest, options: [.sortedKeys, .prettyPrinted, .withoutEscapingSlashes])
        ), ("server/start.sh", Data(start.utf8)),
    ])
}

/// A zip file without compression. The names must be plain English letters.
func zipFile(_ files: [(name: String, data: Data)]) -> Data {
    /// Each with how many bytes it takes, the smallest first.
    func numbers(_ all: [(value: Int, count: Int)]) -> [UInt8] {
        all.flatMap { one in (0..<one.count).map { UInt8(truncatingIfNeeded: one.value >> ($0 * 8)) } }
    }

    func check(_ data: Data) -> Int {
        Int(
            ~data.reduce(~UInt32(0)) { sum, byte in
                (0..<8).reduce(sum ^ UInt32(byte)) { sum, _ in sum >> 1 ^ (sum & 1 == 1 ? 0xEDB8_8320 : 0) }
            })
    }

    var all = Data()
    var list = Data()
    for file in files {
        // Version 2.0, no options, no compression, and the first day that a zip file knows, so that the same files give
        // the same zip.
        let size = file.data.count
        let name = Array(file.name.utf8)
        let about: [UInt8] = numbers([
            (20, 2), (0, 2), (0, 2), (0, 2), (0x21, 2), (check(file.data), 4), (size, 4), (size, 4), (name.count, 2),
            (0, 2),
        ])
        list.append(
            contentsOf: numbers([(0x0201_4B50, 4), (20, 2)]) + about
                + numbers([(0, 2), (0, 2), (0, 2), (0, 4), (all.count, 4)]) + name)
        all.append(contentsOf: numbers([(0x0403_4B50, 4)]) + about + name)
        all.append(file.data)
    }
    let end = numbers([
        (0x0605_4B50, 4), (0, 4), (files.count, 2), (files.count, 2), (list.count, 4), (all.count, 4), (0, 2),
    ])
    return all + list + Data(end)
}

// MARK: - ChatGPT: a few lines in the settings file that its app shares with Codex

/// The settings of ChatGPT and Codex. Only the lines of Mycelium are ever added or removed, everything else stays
/// letter by letter.
struct ChatGPTSettings {
    enum State: Equatable { case notConnected, connected, byHand, unclear }

    static let file = FileManager.default.homeDirectoryForCurrentUser.appending(path: ".codex/config.toml")
    private static let first = "# Added by Mycelium, and taken out again in its Settings > AI.",
        last = "# End of the lines from Mycelium."

    static func lines(program: String) -> String {
        // In TOML, the same letters are special as in JSON.
        let path = program.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
        return "[mcp_servers.mycelium]\ncommand = \"\(path)\"\nargs = [\"--mcp\"]\n"
    }

    static func state(of text: String) -> State {
        func has(_ pattern: String) -> Bool {
            text.range(of: "(?m)^[ \\t]*" + pattern, options: .regularExpression) != nil
        }
        let servers = "[\"']?mcp_servers[\"']?[ \\t]*"
        let mine = "[\"']?mycelium[\"']?[ \\t]*"
        if has("\\[[ \\t]*\(servers)\\.[ \\t]*\(mine)[\\].]") { return text.contains(first) ? .connected : .byHand }
        if has("(\(servers)\\.[ \\t]*)?\(mine)[.=]") { return .byHand }
        // All servers on one line: a table added below would make the whole file wrong.
        return has(servers + "=") || has("\\[\\[[ \\t]*" + servers) ? .unclear : .notConnected
    }

    static func adding(program: String, to text: String) -> String {
        text + (text.isEmpty ? "" : text.hasSuffix("\n") ? "\n" : "\n\n") + first + "\n" + lines(program: program)
            + last + "\n"
    }

    /// Also what ChatGPT added about it, such as which lookups you always allow. Without the command, that would be a
    /// broken entry.
    static func removing(from text: String) -> String {
        var kept: [Substring] = []
        var isMine = false
        for line in text.split(separator: "\n", omittingEmptySubsequences: false) {
            let plain = line.trimmingCharacters(in: .whitespaces)
            if plain == first || plain == last {
                if plain == first, kept.last?.isEmpty == true { kept.removeLast() }
                continue
            }
            if plain.range(of: "^\\[\\[?[^\\[\\]]+\\]\\]?[ \\t]*(#.*)?$", options: .regularExpression) != nil {
                isMine =
                    plain.range(
                        of: "^\\[[ \\t]*[\"']?mcp_servers[\"']?[ \\t]*\\.[ \\t]*[\"']?mycelium[\"']?[ \\t]*[\\].]",
                        options: .regularExpression) != nil
            }
            if !isMine || plain.isEmpty || plain.hasPrefix("#") { kept.append(line) }
        }
        return kept.joined(separator: "\n")
    }

    /// Reads the file again first, because ChatGPT can have changed it since.
    static func change(_ file: URL = file, connect program: String?) throws {
        let file = file.resolvingSymlinksInPath()
        let files = FileManager.default  // some people keep the real file somewhere else
        guard files.fileExists(atPath: file.deletingLastPathComponent().path) else {
            throw StoreError("ChatGPT has no settings on this Mac yet. Open its app once, then try again.")
        }
        let isThere = files.fileExists(atPath: file.path)
        guard let text = isThere ? try String(data: Data(contentsOf: file), encoding: .utf8) : "" else {
            throw StoreError("The settings of ChatGPT could not be read. Nothing was changed.")
        }
        let state = state(of: text)
        let new: String
        if let program {
            guard state != .connected else { return }
            guard state == .notConnected else {
                throw StoreError(
                    "ChatGPT's settings already say something about Mycelium, or are written in another way. Nothing was changed. Add it by hand, as below."
                )
            }
            new = adding(program: program, to: text)
        } else {
            guard state == .connected else { return }
            new = removing(from: text)
        }
        // It can hold keys of other services
        let rights = isThere ? try files.attributesOfItem(atPath: file.path)[.posixPermissions] : 0o600
        try Data(new.utf8).write(to: file, options: .atomic)
        try files.setAttributes([.posixPermissions: rights ?? 0o600], ofItemAtPath: file.path)
    }

    static func current(_ file: URL = file) -> State {
        (try? String(contentsOf: file, encoding: .utf8)).map(state) ?? .notConnected
    }
}

// MARK: - In Settings

struct ConnectSection: View {
    @ObservedObject var ai: AIAccess
    let hasStore: Bool
    @State private var chatGPT = ChatGPTSettings.State.notConnected
    @State private var asksForClaude = false
    @State private var asksForChatGPT = false
    @State private var wasOpened = false
    @State private var problem: String?

    private static let claudeApps = ["com.anthropic.claudefordesktop"],
        chatGPTApps = ["com.openai.codex", "com.openai.chat"]
    private func place(of apps: [String]) -> URL? {
        apps.lazy.compactMap { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) }.first
    }

    private func app(_ name: String, _ apps: [String], _ about: String, @ViewBuilder button: () -> some View)
        -> some View
    {
        HStack(spacing: 12) {
            PlaceIcon(
                key: "app "
                    + (apps.first { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) != nil } ?? apps[0]),
                size: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text(name).type(15, .semibold)
                Text(about).type(12).foregroundStyle(Color.quiet).fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            button()
        }
    }

    var body: some View {
        Section(named: "Already have a Claude or ChatGPT plan?") {
            Text(
                "Ask about your day in that app, with no key. It counts towards your plan, and the answers appear there, not in Ask."
            )
            .type(12).foregroundStyle(Color.quiet)
            // Mycelium can't see whether Claude has it, so it never says that.
            app(
                "Claude app", Self.claudeApps,
                wasOpened
                    ? "Now press Install in Claude, and confirm. Choose Haiku 5.5 there." : "Choose Haiku 5.5 there."
            ) {
                Button("Connect…") { asksForClaude = true }.accessibilityLabel("Connect the Claude app")
            }
            app(
                "ChatGPT app", Self.chatGPTApps,
                chatGPT == .connected
                    ? "Added. Quit ChatGPT, open it again, and choose GPT-6 Luna there." : "Choose GPT-6 Luna there."
            ) {
                if chatGPT == .connected {
                    Button("Disconnect") { change(connect: false) }.accessibilityLabel("Disconnect the ChatGPT app")
                } else {
                    Button("Connect…") { asksForChatGPT = true }.accessibilityLabel("Connect the ChatGPT app")
                }
            }
            if chatGPT == .byHand {
                Text(
                    "ChatGPT's settings have Mycelium, but without the lines that show it was added here, so Mycelium doesn't touch it. How to remove it is below."
                ).type(12).foregroundStyle(Color.quiet)
            }
            if let problem { Warning(problem) }
            Toggle(isOn: Binding(get: { ai.isOn }, set: { $0 ? ai.turnOn() : ai.turnOff() })) {
                Text("Let AI apps on this Mac read Mycelium")
                Text("Any program on this Mac can then ask. Turns off when you quit Mycelium.").type(12)
                    .foregroundStyle(Color.quiet)
            }
            .disabled(!hasStore)
            Fold("How to use it") {
                VStack(alignment: .leading, spacing: 8) {
                    Text(
                        "Once: press Connect. Each time: turn on the switch above, choose the model in that app, and ask something like “Use Mycelium: what did I do today?” Mycelium can't choose the model for you."
                    )
                    Text(
                        "What Mycelium answers goes to Anthropic or OpenAI, under your own account and its privacy settings. Look there whether your chats may be used to train models."
                    )
                    Text(
                        "Anthropic lists Haiku 5.5 for its free and paid plans, and OpenAI lists GPT-6 Luna for its own. If you don't see it, your plan or organization may not have it there."
                    )
                    Text("Mycelium doesn't sign in there, and never sees your password or account.")
                    Text(
                        "**By hand, in ChatGPT:** Settings > MCP servers > Add server. Name: mycelium. Type: STDIO. Command and argument:"
                    )
                    Text(helperProgram + "\n--mcp").textSelection(.enabled).monospaced()
                    Text("Save, then restart ChatGPT.")
                }
                .type(12).foregroundStyle(Color.quiet).frame(maxWidth: .infinity, alignment: .leading)
            }
            Fold("Remove it again") {
                VStack(alignment: .leading, spacing: 8) {
                    Text("While the switch above is off, neither app gets anything from Mycelium.")
                    Text(
                        "**Claude:** in the Claude app, open Settings > Desktop app and choose Manage next to Extensions, or open Settings > Extensions if it is there. Choose Mycelium and remove it."
                    )
                    Text(
                        "**ChatGPT:** press Disconnect above, then quit ChatGPT and open it again. If that button isn't there, open the file config.toml in a text editor. Delete the line [mcp_servers.mycelium] and the lines under it, up to the next line that starts with “[”. Do the same with every line that starts with [mcp_servers.mycelium. and a name. Save, then restart ChatGPT."
                    )
                    if FileManager.default.fileExists(atPath: ChatGPTSettings.file.path) {
                        Button("Show config.toml in Finder") {
                            NSWorkspace.shared.activateFileViewerSelecting([ChatGPTSettings.file])
                        }
                    }
                }
                .type(12).foregroundStyle(Color.quiet).frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .onAppear { chatGPT = ChatGPTSettings.current() }
        .confirmationDialog("Add Mycelium to Claude?", isPresented: $asksForClaude) {
            Button("Open Claude") { openClaude() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(
                "Claude opens and shows what it will add. Nothing is added until you press Install there. While “Let AI apps on this Mac read Mycelium” is on, Claude can then read what the switches allow, and that goes to Anthropic."
            )
        }
        .confirmationDialog("Add Mycelium to ChatGPT?", isPresented: $asksForChatGPT) {
            Button("Add to ChatGPT") { change(connect: true) }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(
                "Mycelium adds five lines to ChatGPT's settings file, .codex/config.toml in your home folder. Codex uses the same file. Nothing else in it changes, and you can take them out here. While “Let AI apps on this Mac read Mycelium” is on, ChatGPT can then read what the switches allow, and that goes to OpenAI."
            )
        }
    }

    private func change(connect: Bool) {
        problem = nil
        if connect, place(of: Self.chatGPTApps) == nil, ChatGPTSettings.current() == .notConnected,
            !FileManager.default.fileExists(atPath: ChatGPTSettings.file.path)
        {
            problem =
                "The ChatGPT app was not found on this Mac. Get it at chatgpt.com/download, open it once, then try again."
            return
        }
        do { try ChatGPTSettings.change(connect: connect ? helperProgram : nil) } catch {
            problem = error.localizedDescription
        }
        chatGPT = ChatGPTSettings.current()
    }

    private func openClaude() {
        (problem, wasOpened) = (nil, false)
        guard let app = place(of: Self.claudeApps) else {
            return problem =
                "The Claude app was not found on this Mac. Get it at claude.com/download, sign in, then try again."
        }
        do {
            let folder = FileManager.default.temporaryDirectory.appending(path: "Connect Claude")
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let file = folder.appending(path: "Mycelium.mcpb")
            try claudeExtension(
                program: helperProgram,
                version: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
            ).write(to: file, options: .atomic)
            Task {
                do {
                    _ = try await NSWorkspace.shared.open(
                        [file], withApplicationAt: app, configuration: NSWorkspace.OpenConfiguration())
                    wasOpened = true
                } catch {
                    problem =
                        "Claude did not open the file. It is shown in Finder: drag it into Claude's Settings, under Extensions."
                    NSWorkspace.shared.activateFileViewerSelecting([file])
                }
            }
        } catch { problem = "The file for Claude could not be made. \(error.localizedDescription)" }
    }
}
