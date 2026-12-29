// What all tests share: checks, a temporary folder, and made-up moments.

import AppKit
import CryptoKit

let folder = FileManager.default.temporaryDirectory.appending(path: "recorder-tests-\(UUID().uuidString)")

var checks = 0

/// Something that is wrong and not repaired yet. It does not count as passed, and says so when it is repaired.
func knownFault(_ isRepaired: Bool, _ what: String, line: Int = #line) {
    print(
        isRepaired
            ? "REPAIRED (line \(line)), so make it a check: \(what)"
            : "KNOWN FAULT (line \(line)), not repaired: \(what)")
}

func check(_ ok: Bool, _ what: String, line: Int = #line) {
    checks += 1
    if !ok {
        print("FAILED (line \(line)): \(what)")
        try? FileManager.default.removeItem(at: folder)
        exit(1)
    }
}

func newStore(_ name: String = UUID().uuidString, key: SymmetricKey = SymmetricKey(size: .bits256)) -> Store {
    try! Store(file: folder.appending(path: name + ".db"), key: key)
}

func example(_ text: String, title: String = "Made-up window") -> Capture {
    Capture(
        date: Date(), app: "Example", bundleID: "test.example", title: title, url: nil, text: text, fromPicture: false)
}

/// Draws lines of text, as an app window would.
func draw(_ lines: [String]) -> CGImage {
    let image = NSImage(size: NSSize(width: 900, height: 600), flipped: true) { area in
        NSColor.white.setFill()
        area.fill()
        for (row, line) in lines.enumerated() {
            line.draw(
                at: NSPoint(x: 40, y: 40 + row * 60),
                withAttributes: [.font: NSFont.systemFont(ofSize: 30), .foregroundColor: NSColor.black])
        }
        return true
    }
    return image.cgImage(forProposedRect: nil, context: nil, hints: nil)!
}
