// The download of Qwen, with a made-up file and a made-up server on this Mac. Nothing goes online.

import CryptoKit
import Foundation
import Synchronization

/// Gives out one file on 127.0.0.1, in the way that `answers` says, one after the other. The last way stays.
private final class FileServer: Sendable {
    enum Way {
        case whole, rest
        case cut(Int)
        case page, busy, gone, slow
    }
    let port: UInt16
    let asked = Mutex<[String]>([])  // the heads of the requests
    private let ways: Mutex<[Way]>

    init(_ data: Data, _ ways: [Way]) {
        self.ways = Mutex(ways)
        let listening = socket(AF_INET, SOCK_STREAM, 0)
        var address = sockaddr_in()
        address.sin_family = sa_family_t(AF_INET)
        address.sin_addr.s_addr = inet_addr("127.0.0.1")
        var length = socklen_t(MemoryLayout<sockaddr_in>.size)
        port = withUnsafeMutablePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                check(bind(listening, $0, length) == 0 && listen(listening, 8) == 0, "the made-up server starts")
                getsockname(listening, $0, &length)
            }
            return UInt16(bigEndian: $0.pointee.sin_port)
        }
        Thread.detachNewThread { [self] in
            while true {
                let connection = accept(listening, nil, nil)
                guard connection >= 0 else { return }
                answer(connection, data)
                close(connection)
            }
        }
    }

    private func answer(_ connection: Int32, _ data: Data) {
        var head = Data()
        var buffer = [UInt8](repeating: 0, count: 4096)
        while head.range(of: Data("\r\n\r\n".utf8)) == nil {
            let count = read(connection, &buffer, buffer.count)
            guard count > 0 else { return }
            head.append(contentsOf: buffer[..<count])
        }
        let request = String(decoding: head, as: UTF8.self)
        asked.withLock { $0.append(request) }
        let way = ways.withLock { $0.count > 1 ? $0.removeFirst() : $0[0] }
        let from =
            request.split(separator: "\r\n").first { $0.lowercased().hasPrefix("range: bytes=") }
            .flatMap { Int($0.dropFirst(13).dropLast()) } ?? 0
        func say(_ status: String, _ more: String, _ body: Data) {
            var all = Data("HTTP/1.1 \(status)\r\nConnection: close\r\n\(more)\r\n".utf8) + body
            while !all.isEmpty {
                let sent = all.withUnsafeBytes { write(connection, $0.baseAddress, min(100_000, $0.count)) }
                guard sent > 0 else { return }
                all = Data(all.dropFirst(sent))
                if case .slow = way { usleep(20_000) }
            }
        }
        let range =
            from > 0
            ? ("206 Partial Content", "Content-Range: bytes \(from)-\(data.count - 1)/\(data.count)\r\n")
            : ("200 OK", "")
        let length = "Content-Length: \(data.count - from)\r\n"
        switch way {
        case .whole: say("200 OK", "Content-Length: \(data.count)\r\n", data)
        case .rest, .slow: say(range.0, range.1 + length, data[from...])
        case .cut(let count): say(range.0, range.1 + length, data[from..<min(data.count, from + count)])
        case .page: say("200 OK", "Content-Length: 12\r\n", Data("Please login".utf8))
        case .busy: say("503 Busy", "Content-Length: 0\r\n", Data())
        case .gone: say("404 Not Found", "Content-Length: 0\r\n", Data())
        }
    }
}

@MainActor
func testQwenDownload() async throws {
    signal(SIGPIPE, SIG_IGN)  // the made-up server writes on after a stop
    let data = Data((0..<9_000_000).map { UInt8(truncatingIfNeeded: $0 &* 31 >> 3) })
    let right = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    func model(_ server: FileServer, sha256: String? = nil) -> ModelFile {
        ModelFile(
            file: folder.appending(path: "models-\(UUID().uuidString)/qwen.gguf"),
            source: URL(string: "http://127.0.0.1:\(server.port)/qwen.gguf")!, bytes: Int64(data.count),
            sha256: sha256 ?? right)
    }
    func problem(_ model: ModelFile, _ work: () async throws -> Void) async -> String? {
        do {
            try await work()
            return nil
        } catch { return error is URLError ? "connection" : error.localizedDescription }
    }

    // All of it, with connections that end in the middle.
    var server = FileServer(data, [.cut(3_000_000), .busy, .cut(2_000_000), .rest])
    var one = model(server)
    let told = Mutex<[Int64]>([])
    try await one.fetch(pause: 0.01) { count in told.withLock { $0.append(count) } }
    check(one.arrived == Int64(data.count) && !one.isHere, "all of it arrived, and it is not used unchecked")
    try one.finish()
    check(try! Data(contentsOf: one.file) == data && one.arrived == 0, "the same file, and no half one is left")
    let counts = told.withLock { $0 }
    check(counts == counts.sorted() && counts.last == Int64(data.count), "the progress only grows: \(counts)")
    let requests = server.asked.withLock { $0 }
    check(
        requests.count == 4 && !requests[0].lowercased().contains("range:")
            && requests[1].contains("bytes=3000000-") && requests[2].contains("bytes=3000000-")
            && requests[3].contains("bytes=5000000-"), "it goes on where it was: \(requests)")
    check(
        requests.allSatisfy { $0.contains("User-Agent: Mycelium\r\n") && !$0.lowercased().contains("cookie") },
        "it says only that it is Mycelium: \(requests[0])")

    // A server that starts again from the first byte.
    server = FileServer(data, [.cut(3_000_000), .whole])
    one = model(server)
    try await one.fetch(pause: 0.01) { _ in }
    try one.finish()
    check(one.isHere, "a server that can't go on in the middle starts anew")

    // Wrong things.
    server = FileServer(data, [.cut(3_000_000), .page])
    one = model(server)
    let page = await problem(one) { try await one.fetch(pause: 0.01) { _ in } }
    check(page?.contains("Wi-Fi") == true && one.arrived == 3_000_000, "a sign-in page is not Qwen: \(page ?? "")")
    server = FileServer(data, [.gone])
    one = model(server)
    let gone = await problem(one) { try await one.fetch(pause: 0.01) { _ in } }
    check(gone?.contains("404") == true && server.asked.withLock { $0.count } == 1, "gone: \(gone ?? "")")
    server = FileServer(data, [.busy])
    one = model(server)
    let busy = await problem(one) { try await one.fetch(tries: 3, pause: 0.01) { _ in } }
    check(busy == "connection" && server.asked.withLock { $0.count } == 3, "it does not try for ever")
    server = FileServer(data, [.rest])
    one = model(server, sha256: String(repeating: "0", count: 64))
    try await one.fetch { _ in }
    let other = await problem(one) { try one.finish() }
    check(other?.contains("not the right file") == true && !one.isHere && one.arrived == 0, "another file is deleted")

    // The button.
    func wait(_ what: String, _ isTrue: () -> Bool) async throws {
        for _ in 0..<1000 where !isTrue() { try await Task.sleep(for: .milliseconds(10)) }
        check(isTrue(), what)
    }
    func button(_ model: ModelFile, memory: UInt64 = 16 << 30, free: Int64? = 50_000_000_000, canRun: Bool = true)
        -> QwenDownload
    { QwenDownload(model: model, canRun: canRun, memory: memory, free: { free }) }
    server = FileServer(data, [.slow])
    one = model(server)
    for small in [button(one, memory: 8 << 30), button(one, canRun: false)] {
        small.start()
        check(!small.isLoading, "no download that this Mac could not use")
    }
    let full = button(one, free: 1_000_000_000)
    full.start()
    check(!full.isLoading && full.problem?.contains("not enough space") == true, "no space: \(full.problem ?? "")")
    check(server.asked.withLock { $0.isEmpty }, "nothing goes online before you press the button and it can work")
    var qwen = button(one)
    qwen.start()
    qwen.start()
    try await wait("it loads") { qwen.arrived > 0 }
    qwen.stop()
    try await wait("it stops") { !qwen.isLoading }
    check(
        qwen.problem == nil && !qwen.isHere && qwen.arrived > 0 && qwen.arrived < one.bytes
            && qwen.arrived == one.arrived, "what arrived stays: \(qwen.arrived) \(qwen.problem ?? "")")
    qwen = button(one)  // Mycelium was opened again
    check(!qwen.isLoading && qwen.arrived > 0, "it waits for you")
    qwen.start()
    try await wait("Qwen is here") { qwen.isHere && !qwen.isLoading }
    check(server.asked.withLock { $0.count } == 2, "one request for each press")
    qwen.start()
    check(!qwen.isLoading, "nothing to load")
    qwen.delete()
    check(!qwen.isHere && !one.isHere && qwen.arrived == 0, "deleted")
    qwen.start()
    qwen.stop()
    try await wait("stopped at once") { !qwen.isLoading }
}
