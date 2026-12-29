// main.swift: the program starts here. README.md explains how to run it.

import AppKit
import ApplicationServices

let tests = ["browser", "editor", "chat", "docs"]
// The apps each test accepts. To test another app, add its name here and build again.
let browsers = ["Google Chrome", "Safari", "Brave Browser"]
let expectedApps = [
    "browser": browsers,
    "docs": browsers,
    "editor": ["Code", "Visual Studio Code", "PyCharm"],
    "chat": ["WhatsApp", "WhatsApp Web", "Telegram", "Discord"],
]
let folder = Bundle.main.bundleURL  // the folder this program is in
let resultsFile = folder.appendingPathComponent("results.csv")

func stop(_ message: String) -> Never {
    print(message)
    exit(1)
}

func loadSentences(_ test: String) -> [String] {
    let file = folder.appendingPathComponent("sentences/\(test).txt")
    guard let text = try? String(contentsOf: file, encoding: .utf8) else {
        stop("Cannot open \(file.path)")
    }
    return text.split(whereSeparator: \.isNewline).map(String.init)
}

func runTest(_ test: String) {
    let sentences = loadSentences(test)

    // Without this permission macOS will not let us read other apps. Only you can grant it.
    let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true]
    guard AXIsProcessTrustedWithOptions(options as CFDictionary) else {
        stop(
            """
            Permission needed. Open System Settings > Privacy & Security > Accessibility,
            turn on the app you ran this from (Terminal), then quit and reopen it and try again.
            """)
    }

    let terminal = NSWorkspace.shared.frontmostApplication?.processIdentifier
    print("Click the \(test) window now, with all \(sentences.count) lines visible.")
    for second in (1...5).reversed() {
        print("  reading in \(second)...")
        // This waits one second and also lets macOS tell us which app is in front.
        RunLoop.current.run(until: Date().addingTimeInterval(1))
    }
    guard let app = NSWorkspace.shared.frontmostApplication, app.processIdentifier != terminal else {
        stop("The Terminal was still in front, so nothing was read. Try again.")
    }
    let appName = app.localizedName ?? "unknown app"
    let expected = expectedApps[test] ?? []
    guard expected.contains(appName) else {
        stop(
            "\(appName) was in front, but the \(test) test needs one of: "
                + expected.joined(separator: ", ") + ". Nothing was read. Try again.")
    }
    print("Reading \(appName). Stay on it for a few seconds.")

    // Give up on any single question after one second, so a frozen app cannot freeze us.
    AXUIElementSetMessagingTimeout(AXUIElementCreateSystemWide(), 1)
    let appElement = AXUIElementCreateApplication(app.processIdentifier)

    // Chrome and apps built on it (such as VS Code) hide their text until something asks for it.
    // These two switches ask. We remember which were off, to put them back afterwards.
    let switches = ["AXEnhancedUserInterface", "AXManualAccessibility"]
    let wasOff = switches.filter { attribute(appElement, $0) as? Bool != true }
    for name in wasOff { AXUIElementSetAttributeValue(appElement, name as CFString, kCFBooleanTrue) }
    func switchBack() {
        for name in wasOff { AXUIElementSetAttributeValue(appElement, name as CFString, kCFBooleanFalse) }
    }
    if !wasOff.isEmpty { RunLoop.current.run(until: Date().addingTimeInterval(3)) }

    var windowValue: CFTypeRef?
    let error = AXUIElementCopyAttributeValue(appElement, kAXFocusedWindowAttribute as CFString, &windowValue)
    guard error == .success, let windowValue else {
        switchBack()
        stop("\(appName) did not give us its window (error \(error.rawValue)). Nothing was read.")
    }

    // Read three times and keep the middle time, because one reading can be unusually slow.
    let readings = (1...3).map { _ in readWindow(windowValue as! AXUIElement) }
        .sorted { $0.milliseconds < $1.milliseconds }
    let result = readings[1]
    switchBack()

    RunLoop.current.run(until: Date().addingTimeInterval(0.1))
    guard NSWorkspace.shared.frontmostApplication?.processIdentifier == app.processIdentifier else {
        stop("You changed app during the reading, so the result was thrown away. Try again.")
    }

    let found = findSentences(sentences, in: result.onScreen)
    let missed = sentences.filter { !found.contains($0) }
    let foundOffScreen = findSentences(missed, in: result.offScreen)
    let screenshot = needsScreenshot(captured: found.count, total: sentences.count)

    // Only the test sentences are ever printed. Other text we read is forgotten when the program ends.
    print(
        """

        \(test) (\(appName))
          Captured:           \(found.count) of \(sentences.count)
          Reading time:       \(Int(result.milliseconds.rounded())) ms (slowest of three: \(Int(readings[2].milliseconds.rounded())) ms)
          Screenshot needed:  \(screenshot ? "yes" : "no")
          Items visited:      \(result.elements), errors: \(result.failedElements), password boxes skipped: \(result.skippedPasswords)
        """)
    if result.hitLimit { print("  Stopped early: the window was too big or too slow.") }
    for sentence in missed {
        print("  Missed: \(sentence)\(foundOffScreen.contains(sentence) ? "  (the app says it is off screen)" : "")")
    }

    // Save numbers only, no text.
    let safeName = appName.replacingOccurrences(of: ",", with: " ")
    let row =
        "\(ISO8601DateFormatter().string(from: Date())),\(test),\(safeName),\(found.count),\(sentences.count),"
        + "\(foundOffScreen.count),\(Int(result.milliseconds.rounded())),\(result.elements),\(result.hitLimit),\(screenshot ? "yes" : "no")\n"
    let header = "time,test,app,captured,total,found_off_screen,milliseconds,items,stopped_early,screenshot_needed\n"
    do {
        let old =
            FileManager.default.fileExists(atPath: resultsFile.path)
            ? try String(contentsOf: resultsFile, encoding: .utf8) : header
        try (old + row).write(to: resultsFile, atomically: true, encoding: .utf8)
    } catch {
        stop("Could not save results.csv: \(error.localizedDescription)")
    }
}

/// Prints the newest result for each test, and the total.
func printReport() {
    guard let text = try? String(contentsOf: resultsFile, encoding: .utf8) else { stop("No results yet.") }
    let rows = text.split(separator: "\n").dropFirst().map { $0.split(separator: ",").map(String.init) }
    var captured = 0
    var total = 0
    for test in tests {
        guard let row = rows.last(where: { $0.count == 10 && $0[1] == test }) else {
            print("\(test): not tested yet")
            continue
        }
        captured += Int(row[3]) ?? 0
        total += Int(row[4]) ?? 0
        print("\(test) (\(row[2])): \(row[3]) of \(row[4]), \(row[6]) ms, screenshot needed: \(row[9])")
    }
    print("Total: \(captured) of \(total)")
}

/// Checks the scoring and the test files without reading any app.
func selfCheck() {
    precondition(findSentences(["AI"], in: ["MAIL", "AI Mode"]).isEmpty)
    precondition(findSentences(["AI"], in: ["one\nAI\ntwo"]) == ["AI"])
    precondition(findSentences(["AI"], in: ["\u{200E}message, AI, 22:30"]) == ["AI"])
    precondition(findSentences(["red fox"], in: ["a red", "fox ran"]) == ["red fox"])
    precondition(findSentences(["น้ำ ตลาด"], in: ["น\u{0E49}\u{0E4D}\u{0E32}\u{00A0}ตลาด"]).count == 1)
    precondition(needsScreenshot(captured: 11, total: 13) && !needsScreenshot(captured: 12, total: 13))

    precondition(tests.allSatisfy { expectedApps[$0]?.isEmpty == false })
    let lists = tests.map(loadSentences)
    precondition(lists.map(\.count).reduce(0, +) == 50)
    for list in lists { precondition(Set(list).count == list.count) }
    let page = try! String(contentsOf: folder.appendingPathComponent("browser.html"), encoding: .utf8)
    for line in lists[0] { precondition(page.contains("<p>\(line)</p>"), line) }
    print("All checks passed.")
}

let command = CommandLine.arguments.dropFirst().first ?? ""
if tests.contains(command) {
    runTest(command)
} else if command == "report" {
    printReport()
} else if command == "check" {
    selfCheck()
} else {
    print("Usage: ./reading-test browser | editor | chat | docs | report | check")
}
