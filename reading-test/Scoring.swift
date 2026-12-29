// Scoring.swift: compares the text we read with the sentences we know are on screen.

import Foundation

/// Makes two copies of the same text comparable: same spacing, same way of storing Thai vowels,
/// and no invisible direction marks (chat apps add those).
func clean(_ text: String) -> String {
    let invisible: Set<Unicode.Scalar> = ["\u{200B}", "\u{200E}", "\u{200F}", "\u{FEFF}"]
    var scalars = String.UnicodeScalarView()
    scalars.append(contentsOf: text.unicodeScalars.filter { !invisible.contains($0) })
    return String(scalars).precomposedStringWithCompatibilityMapping
        .split(whereSeparator: \.isWhitespace).joined(separator: " ")
}

/// Returns the test sentences that appear in the text we read.
func findSentences(_ sentences: [String], in texts: [String]) -> Set<String> {
    let everything = clean(texts.joined(separator: "\n"))
    // Short words must stand alone. Otherwise "AI" would be "found" inside "MAIL" or "AI Mode".
    let pieces = Set(texts.flatMap { $0.split { $0.isNewline || $0 == "," } }.map { clean(String($0)) })

    return Set(
        sentences.filter { sentence in
            let wanted = clean(sentence)
            return wanted.count <= 3 ? pieces.contains(wanted) : everything.contains(wanted)
        })
}

/// An app passes if we captured at least 90% of the sentences.
func needsScreenshot(captured: Int, total: Int) -> Bool {
    captured * 10 < total * 9
}
