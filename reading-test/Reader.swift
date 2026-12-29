// Reader.swift: reads the text of one window through macOS Accessibility.
//
// Accessibility was made for screen readers. Every app describes its window as a
// tree: the window contains groups, groups contain buttons and text, and so on.
// We start at the window and visit every branch, collecting the text we find.

import AppKit
import ApplicationServices

struct ReadResult {
    var onScreen: [String] = []  // text whose position is inside the window
    var offScreen: [String] = []  // text the app says is outside the window
    var elements = 0  // how many tree items we visited
    var skippedPasswords = 0
    var failedElements = 0  // items that gave an error instead of an answer
    var hitLimit = false  // true if we stopped early
    var milliseconds = 0.0
}

// Stop after this much work, so that a huge or frozen app cannot trap us.
let maxElements = 20_000
let maxSeconds = 10.0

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

/// When we ask for several values at once, a missing one comes back as an error code.
/// "This item has no such value" is normal. Any other error means we cannot trust the answer.
func isRealError(_ value: CFTypeRef) -> Bool {
    guard CFGetTypeID(value) == AXValueGetTypeID() else { return false }
    var error = AXError.success
    guard AXValueGetValue(value as! AXValue, .axError, &error) else { return false }
    return error != .noValue && error != .attributeUnsupported
}

/// Long text boxes can hold a whole document. Ask only for the part being shown, if the app can say.
func visibleText(_ element: AXUIElement) -> String? {
    guard let range = attribute(element, kAXVisibleCharacterRangeAttribute) else { return nil }
    var text: CFTypeRef?
    let error = AXUIElementCopyParameterizedAttributeValue(
        element, kAXStringForRangeParameterizedAttribute as CFString, range, &text)
    guard error == .success, let text = text as? String, !text.isEmpty else { return nil }
    return text
}

func readWindow(_ window: AXUIElement) -> ReadResult {
    var result = ReadResult()
    let start = Date()
    let windowFrame = rectangle(
        attribute(window, kAXPositionAttribute),
        attribute(window, kAXSizeAttribute))

    // One request for six values is faster than six requests.
    // The contents (kAXValue) are left out on purpose: we check for a password box first.
    let names = [
        kAXSubroleAttribute, kAXTitleAttribute, kAXDescriptionAttribute,
        kAXPositionAttribute, kAXSizeAttribute, kAXChildrenAttribute,
    ]

    var waiting = [window]  // items we still have to visit
    while let element = waiting.popLast() {
        if result.elements >= maxElements || Date().timeIntervalSince(start) > maxSeconds {
            result.hitLimit = true
            break
        }
        result.elements += 1

        var answer: CFArray?
        let error = AXUIElementCopyMultipleAttributeValues(
            element, names as CFArray, AXCopyMultipleAttributeOptions(), &answer)
        // If we cannot tell what this item is, skip it. It might be a password box.
        guard error == .success, let values = answer as? [CFTypeRef],
            values.count == names.count, !isRealError(values[0])
        else {
            result.failedElements += 1
            continue
        }
        if values[0] as? String == kAXSecureTextFieldSubrole {
            result.skippedPasswords += 1
            continue
        }

        var texts = [values[1] as? String, values[2] as? String]
        texts.append(visibleText(element) ?? attribute(element, kAXValueAttribute) as? String)
        let found = texts.compactMap { $0 }.filter { !$0.isEmpty }

        // Text only counts as off screen if the app gives it a real size and place outside the window.
        var isOffScreen = false
        if let windowFrame, let frame = rectangle(values[3], values[4]), !frame.isEmpty {
            isOffScreen = !frame.intersects(windowFrame)
        }
        if isOffScreen { result.offScreen += found } else { result.onScreen += found }

        // popLast takes from the end, so add children backwards to read from top to bottom.
        if let children = values[5] as? [AXUIElement] {
            waiting += children.reversed()
        }
    }
    result.milliseconds = Date().timeIntervalSince(start) * 1000
    return result
}
