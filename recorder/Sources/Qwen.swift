// Qwen.swift: runs Qwen3.5 9B on this Mac for the Ask screen, if it is here. Without it, Apple's model answers.
//
// llama-server is a separate program inside Mycelium.app, made by llama.sh. It gets the questions through a private socket file in a
// folder that only your Mac user can open. It is started offline, saves nothing, and stops together with this app.

import Foundation

actor Qwen {
    static let shared = Qwen { isReady in
        await MainActor.run { QwenDownload.shared.didNotStart = !isReady }  // so that Settings can say it
    }

    /// QwenDownload.swift puts it here.
    static let model = URL.applicationSupportDirectory.appending(path: "Mycelium/qwen3.5-9b.gguf")
    static let program = Bundle.main.bundleURL.appending(path: "Contents/Helpers/llama-server")

    static var isHere: Bool {
        FileManager.default.fileExists(atPath: model.path) && FileManager.default.isExecutableFile(atPath: program.path)
    }

    private let model: URL, program: URL, socket: URL
    private let tell: @Sendable (Bool) async -> Void
    private var process: Process?
    private var starting: Task<Bool, Never>?

    init(
        model: URL = Qwen.model, program: URL = Qwen.program,
        socket: URL = socketFile.deletingLastPathComponent().appending(path: "qwen.sock"),
        tell: @escaping @Sendable (Bool) async -> Void = { _ in }
    ) {
        (self.model, self.program, self.socket, self.tell) = (model, program, socket, tell)
    }

    /// Stops the server when its own input closes, which happens however this app ends. It also ends when the server
    /// ends, so that `start` sees a crash and starts a new one.
    static let keeper =
        #""$0" "$@" </dev/null & server=$!; exec 3<&0; { read -r _ <&3; kill $server; } 2>/dev/null & reader=$!; wait $server; kill $reader 2>/dev/null"#

    /// All that llama-server gets of the settings around it. It would also read the options in LLAMA_ARG_ variables and in
    /// ~/.config/llama, which belong to somebody who uses llama.cpp without Mycelium. /var/empty is always empty.
    static var surroundings: [String: String] {
        [
            "HOME": NSHomeDirectory(), "TMPDIR": NSTemporaryDirectory(), "PATH": "/usr/bin:/bin",
            "XDG_CONFIG_HOME": "/var/empty",
        ]
    }

    /// True when it can answer. The first time takes some seconds, because the model has to be read from the disk.
    func start() async -> Bool {
        if process?.isRunning == true, starting == nil { return true }
        if let starting { return await starting.value }
        guard FileManager.default.fileExists(atPath: model.path),
            FileManager.default.isExecutableFile(atPath: program.path)
        else { return false }
        let task = Task { await launch() }
        starting = task
        let isReady = await task.value
        starting = nil
        if !isReady { stop() }
        await tell(isReady)
        return isReady
    }

    private func launch() async -> Bool {
        unlink(socket.path)  // left behind if the app was force quit
        let process = Process()
        let input = Pipe()
        process.executableURL = URL(filePath: "/bin/sh")
        process.arguments = [
            "-c", Self.keeper, program.path,
            "--model", model.path, "--host", socket.path, "--offline", "--no-ui", "--log-disable", "--parallel", "1",
            "--ctx-size", "16384", "--reasoning", "off", "--sleep-idle-seconds", "300",
        ]  // then it gives the memory back
        process.environment = Self.surroundings
        (process.standardInput, process.standardOutput, process.standardError) = (
            input, FileHandle.nullDevice, FileHandle.nullDevice
        )
        guard (try? process.run()) != nil else { return false }
        self.process = process
        for _ in 0..<240 where process.isRunning {
            if await send("GET /health", nil, seconds: 5) != nil { return true }
            try? await Task.sleep(for: .milliseconds(250))
        }
        return false
    }

    func stop() {
        (process?.standardInput as? Pipe)?.fileHandleForWriting.closeFile()
        process = nil
    }

    func think(_ instructions: String, _ turns: [(ask: String, reply: String)], _ text: String, seconds: Int = 120)
        async -> String?
    {
        await complete(instructions, turns, text, ["max_tokens": 450], seconds: seconds)
    }

    /// For one question of Ask. If Qwen hangs, all of its lookups end after 75 seconds and the simpler way after 100,
    /// so that nobody waits for minutes.
    nonisolated func forOneQuestion() -> (think: Think, step: Step) {
        let start = Date()
        func left(_ all: Double, _ most: Double) -> Int { Int(min(most, all - Date().timeIntervalSince(start))) }
        return (
            {
                let seconds = left(100, 45)
                return seconds > 0 ? await self.think($0, $1, $2, seconds: seconds) : nil
            },
            {
                let seconds = left(75, 45)
                return seconds > 0 ? await self.step($0, seconds: seconds) : nil
            }
        )
    }

    private func complete(
        _ instructions: String, _ turns: [(ask: String, reply: String)], _ text: String, _ limits: [String: Any],
        seconds: Int
    ) async -> String? {
        func message(_ role: String, _ text: String) -> [String: String] { ["role": role, "content": text] }
        let messages =
            [message("system", instructions)]
            + turns.flatMap { [message("user", $0.ask), message("assistant", $0.reply)] } + [message("user", text)]
        guard
            let body = try? JSONSerialization.data(
                withJSONObject: ["messages": messages, "temperature": 0].merging(limits) { $1 }),
            let reply = await send("POST /v1/chat/completions", body, seconds: seconds),
            let object = try? JSONSerialization.jsonObject(with: reply) as? [String: Any],
            let said = ((object["choices"] as? [[String: Any]])?.first?["message"] as? [String: Any])?["content"]
                as? String
        else { return nil }
        return said.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// One step of Steps.swift: its request goes to the model as it is, and the message of the model comes back.
    func step(_ request: Data, seconds: Int = 45) async -> Data? {
        guard let reply = await send("POST /v1/chat/completions", request, seconds: seconds),
            let object = try? JSONSerialization.jsonObject(with: reply) as? [String: Any],
            var message = (object["choices"] as? [[String: Any]])?.first?["message"] as? [String: Any]
        else { return nil }
        message["timings"] = object["timings"]  // for the test of Ask
        return try? JSONSerialization.data(withJSONObject: message)
    }

    /// Off the actor, because it waits for the answer.
    private nonisolated func send(_ request: String, _ body: Data?, seconds: Int) async -> Data? {
        let file = socket
        return await withCheckedContinuation { done in
            DispatchQueue.global(qos: .userInitiated).async {
                done.resume(returning: askServer(request, body, file: file, seconds: seconds))
            }
        }
    }
}

/// The body of an HTTP reply, if it says 200.
func httpBody(_ reply: Data) -> Data? {
    guard let end = reply.range(of: Data("\r\n\r\n".utf8)),
        let head = String(data: reply[..<end.lowerBound], encoding: .utf8),
        head.split(separator: " ").dropFirst().first == "200"
    else { return nil }
    return Data(reply[end.upperBound...])
}
