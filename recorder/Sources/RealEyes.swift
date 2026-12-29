// RealEyes.swift: connects the recorder to the real Mac. The tests use made-up eyes instead.

import AppKit
import ApplicationServices
import IOKit.pwr_mgt
import Synchronization

/// Remembers which apps we asked to show their text, so we can undo it when recording stops.
@MainActor
final class TextSwitches {
    private var turnedOn: [pid_t: [String]] = [:]

    func turnOn(_ pid: pid_t) {
        if turnedOn[pid] == nil { turnedOn[pid] = turnOnText(pid: pid) }
    }

    func putBack() {
        for (pid, names) in turnedOn { turnOffText(pid: pid, names) }
        turnedOn = [:]
    }
}

/// Does this app offer to open web links? Then it is a browser, even if we have never heard of it.
func opensWebLinks(_ bundleID: String) -> Bool {
    if let known = linkOpeners.withLock({ $0[bundleID] }) { return known }
    guard let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID).flatMap(Bundle.init(url:))
    else { return false }
    let types = app.object(forInfoDictionaryKey: "CFBundleURLTypes") as? [[String: Any]] ?? []
    let opens = types.contains { ($0["CFBundleURLSchemes"] as? [String] ?? []).contains { $0.lowercased() == "https" } }
    linkOpeners.withLock { $0[bundleID] = opens }
    return opens
}
private let linkOpeners = Mutex<[String: Bool]>([:])

func hasAccessibility() -> Bool { AXIsProcessTrusted() }
func hasScreenRecording() -> Bool { CGPreflightScreenCaptureAccess() }

/// How long ago the mouse, trackpad or keyboard was last used. macOS gives only the time, not which key.
func secondsSinceUse() -> Double {
    CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0)!)
}

/// Video players ask macOS to keep the screen on while they play.
func keepsScreenOn(pid: pid_t) -> Bool {
    var answer: Unmanaged<CFDictionary>?
    guard IOPMCopyAssertionsByProcess(&answer) == kIOReturnSuccess,
        let all = answer?.takeRetainedValue() as? [NSNumber: [[String: Any]]]
    else { return false }
    let types = ["PreventUserIdleDisplaySleep", "NoDisplaySleepAssertion"]
    return all[NSNumber(value: pid)]?.contains { types.contains($0["AssertType"] as? String ?? "") } ?? false
}

/// Some apps have a reader of their own.
func readApp(_ window: AXUIElement, inBrowser: Bool) -> WindowText {
    var pid: pid_t = 0
    let app =
        AXUIElementGetPid(window, &pid) == .success
        ? NSRunningApplication(processIdentifier: pid)?.bundleIdentifier : nil
    if app == "com.apple.ActivityMonitor", let usage = readUsage(window) { return usage }
    if app == "com.apple.mail", let mail = readMail(window) { return mail }
    guard app == "com.hnc.Discord" else { return readWindow(window, inBrowser: inBrowser) }
    // Only the title names the server, so it must be the same before and after reading. Without it a channel is left
    // out.
    let title = attribute(window, kAXTitleAttribute) as? String
    var reading = readWindow(window)
    reading.title = title == attribute(window, kAXTitleAttribute) as? String ? title : ""
    return reading
}

@MainActor
func realEyes(switches: TextSwitches) -> Eyes {
    // Give up on any single question after one second, so a frozen app cannot freeze us.
    AXUIElementSetMessagingTimeout(AXUIElementCreateSystemWide(), 1)
    // Task.detached moves slow work off the main thread, so the Pause button always answers.
    return Eyes(
        hasPermission: { hasAccessibility() && hasScreenRecording() },
        frontApp: {
            NSWorkspace.shared.frontmostApplication.map {
                FrontApp(
                    pid: realPID($0), bundleID: $0.bundleIdentifier ?? $0.executableURL?.path ?? "",
                    name: $0.localizedName ?? "Unknown app")
            }
        },
        window: { app in
            await MainActor.run { switches.turnOn(app.pid) }
            return await Task.detached {
                guard let window = focusedWindow(pid: app.pid) else { return WindowInfo() }
                return WindowInfo(
                    title: attribute(window, kAXTitleAttribute) as? String,
                    frame: frame(of: window), element: window,
                    inBrowser: showsWebsites(app.bundleID))
            }.value
        },
        text: { window in
            await Task.detached {
                guard let element = window.element else { return WindowText(incomplete: true) }
                return readApp(element, inBrowser: window.inBrowser)
            }.value
        },
        lists: { lists in
            await Task.detached { lists.map(\.now) }.value
        },
        picture: { app, window in
            // No picture is not fatal: the text is still worth saving.
            try? await takePicture(pid: app.pid, title: window.title, frame: window.frame)
        },
        wordsInPicture: { image in
            await Task.detached { (try? readPicture(image)) ?? [] }.value
        },
        page: { window in
            await Task.detached { window.element.flatMap(webPage) }.value
        },
        chat: { window in
            await Task.detached { window.element.flatMap { openChat(in: readWindow($0).text) } }.value
        },
        isAway: { app in secondsSinceUse() > 120 && !keepsScreenOn(pid: app.pid) },
        isPlaying: { app in keepsScreenOn(pid: app.pid) }
    )
}
