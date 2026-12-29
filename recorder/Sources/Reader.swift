// Reader.swift: reads the text of one window through macOS Accessibility.
// It started as ../../reading-test/Reader.swift, which explains the idea in more detail.
//
// Every app describes its window as a tree: the window contains groups, groups contain text.
// We start at the window and visit every branch, collecting the text we find.

import AppKit
import ApplicationServices

struct WindowText {
    var text = ""  // the main content, which is saved
    var aside = ""  // the menus and lists beside it. Saved only on chat pages.
    var url: String?
    var title: String?  // if the app's own reader knows a better one than the window has
    var usage: Usage?  // see ActivityMonitor.swift
    var everything: String?  // also the menus, sidebars and other tabs. Only used for comparing.
    var incomplete = false  // we stopped early, or several items would not answer
    var lists: [ListEnd] = []  // the longest ones in the main content
}

/// How long a list in a window is, and its last item. Asking only for this takes a few milliseconds, so it can be done
/// often: a new message makes the list of messages longer.
struct ListEnd: Equatable {
    var list: AXUIElement, count: Int, last: AXUIElement?

    var now: ListEnd {
        let items = attribute(list, kAXChildrenAttribute) as? [AXUIElement] ?? []  // one question is cheaper than two
        return ListEnd(list: list, count: items.count, last: items.last)
    }
}

// Stop after this much work, so that a huge or frozen app cannot trap us.
let maxElements = 20_000
let maxSeconds = 3.0
let maxCharacters = 200_000

/// Asks an element for one value, such as its title. Returns nil if there is none.
func attribute(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
    var value: CFTypeRef?
    let error = AXUIElementCopyAttributeValue(element, name as CFString, &value)
    return error == .success ? value : nil
}

/// Turns the position and size values into a rectangle.
func rectangle(_ position: CFTypeRef?, _ size: CFTypeRef?) -> CGRect? {
    guard let position, let size,
        CFGetTypeID(position) == AXValueGetTypeID(),
        CFGetTypeID(size) == AXValueGetTypeID()
    else { return nil }
    var rect = CGRect.zero
    guard AXValueGetValue(position as! AXValue, .cgPoint, &rect.origin),
        AXValueGetValue(size as! AXValue, .cgSize, &rect.size)
    else { return nil }
    return rect
}

func frame(of window: AXUIElement) -> CGRect? {
    rectangle(attribute(window, kAXPositionAttribute), attribute(window, kAXSizeAttribute))
}

func focusedWindow(pid: pid_t) -> AXUIElement? {
    guard let window = attribute(AXUIElementCreateApplication(pid), kAXFocusedWindowAttribute),
        CFGetTypeID(window) == AXUIElementGetTypeID()
    else { return nil }
    return (window as! AXUIElement)
}

/// Chrome and apps built on it hide their text until something asks for it. These switches ask.
/// Returns the ones that were off, so they can be put back when recording stops.
func turnOnText(pid: pid_t) -> [String] {
    let app = AXUIElementCreateApplication(pid)
    let wasOff = ["AXEnhancedUserInterface", "AXManualAccessibility"].filter { attribute(app, $0) as? Bool != true }
    for name in wasOff { AXUIElementSetAttributeValue(app, name as CFString, kCFBooleanTrue) }
    return wasOff
}

func turnOffText(pid: pid_t, _ names: [String]) {
    let app = AXUIElementCreateApplication(pid)
    for name in names { AXUIElementSetAttributeValue(app, name as CFString, kCFBooleanFalse) }
}

/// When we ask for several values at once, a missing one comes back as an error code.
/// "This item has no such value" is normal. Any other error means we cannot trust the answer.
private func isRealError(_ value: CFTypeRef) -> Bool {
    guard CFGetTypeID(value) == AXValueGetTypeID() else { return false }
    var error = AXError.success
    guard AXValueGetValue(value as! AXValue, .axError, &error) else { return false }
    return error != .noValue && error != .attributeUnsupported
}

/// Long text boxes can hold a whole document. Ask only for the part being shown, if the app can say.
private func visibleText(_ element: AXUIElement) -> String? {
    guard let range = attribute(element, kAXVisibleCharacterRangeAttribute) else { return nil }
    var text: CFTypeRef?
    let error = AXUIElementCopyParameterizedAttributeValue(
        element, kAXStringForRangeParameterizedAttribute as CFString, range, &text)
    guard error == .success, let text = text as? String, !text.isEmpty else { return nil }
    return text
}

/// Finds only the address and title of the web page, which is much quicker than reading the whole window.
func webPage(_ window: AXUIElement) -> WebPage? {
    var waiting = [window]
    var next = 0
    let start = Date()
    while next < waiting.count, next < 1000, Date().timeIntervalSince(start) < 1 {
        let element = waiting[next]
        next += 1
        if attribute(element, kAXRoleAttribute) as? String == "AXWebArea" {
            return WebPage(
                url: (attribute(element, kAXURLAttribute) as? URL)?.absoluteString,
                title: attribute(element, kAXTitleAttribute) as? String)
        }
        waiting += attribute(element, kAXChildrenAttribute) as? [AXUIElement] ?? []
    }
    return nil
}

func readWindow(_ window: AXUIElement, inBrowser: Bool = false) -> WindowText {
    var result = WindowText()
    var pieces: [(text: String, part: Part)] = []
    var lists: [ListEnd] = []
    var visited = 0
    var failed = 0
    var characters = 0
    let start = Date()
    let windowFrame = frame(of: window)

    // One request for many values is faster than many requests.
    // The contents (kAXValue) are left out on purpose: we check for a password box first.
    let names = [
        kAXSubroleAttribute, kAXTitleAttribute, kAXDescriptionAttribute, kAXPositionAttribute,
        kAXSizeAttribute, kAXChildrenAttribute, kAXRoleAttribute,
    ]

    var waiting: [(AXUIElement, Part?)] = [(window, nil)]  // items we still have to visit, and what holds them
    while let (element, parent) = waiting.popLast() {
        if visited >= maxElements || characters >= maxCharacters || Date().timeIntervalSince(start) > maxSeconds {
            result.incomplete = true
            break
        }
        visited += 1

        var answer: CFArray?
        let error = AXUIElementCopyMultipleAttributeValues(
            element, names as CFArray, AXCopyMultipleAttributeOptions(), &answer)
        // If we cannot tell what this item is, skip it. It might be a password box.
        guard error == .success, let values = answer as? [CFTypeRef],
            values.count == names.count, !isRealError(values[0])
        else {
            failed += 1
            continue
        }
        if values[0] as? String == kAXSecureTextFieldSubrole { continue }

        let part = part(
            role: values[6] as? String, subrole: values[0] as? String, label: values[2] as? String,
            parent: parent, inBrowser: inBrowser)
        // popLast takes from the end, so add children backwards to read from top to bottom.
        if let children = values[5] as? [AXUIElement] {
            waiting += children.reversed().map { ($0, part) }
            if part == .main, (3...500).contains(children.count) {
                lists.append(ListEnd(list: element, count: children.count, last: children.last))
            }
        }

        // The address of a web page is on its "web area". The first one is the page itself.
        if result.url == nil, values[6] as? String == "AXWebArea" {
            result.url = (attribute(element, kAXURLAttribute) as? URL)?.absoluteString
        }

        // Skip text the app places outside the window, because the user cannot see it.
        if let windowFrame, let place = rectangle(values[3], values[4]), !place.isEmpty,
            !place.intersects(windowFrame)
        {
            continue
        }

        for text in [
            values[1] as? String, values[2] as? String,
            visibleText(element) ?? attribute(element, kAXValueAttribute) as? String,
        ] {
            // Apps often repeat a label on the item inside it. Keep one copy.
            guard let text, !text.isEmpty, text != pieces.last?.text || part != pieces.last?.part else { continue }
            pieces.append((text, part))
            characters += text.count
        }
    }
    if failed * 10 > visited { result.incomplete = true }
    let read = windowText(pieces)
    (result.text, result.aside) = (String(read.main.prefix(maxCharacters)), String(read.side.prefix(maxCharacters)))
    result.lists = Array(lists.sorted { $0.count > $1.count }.prefix(12))
    result.everything = clean(pieces.map(\.text).joined(separator: "\n"))
    return result
}
