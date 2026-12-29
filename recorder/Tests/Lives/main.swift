// Tests/Lives/main.swift: runs the lives from one number to another, and counts what went wrong. "x" at the end tells
// each one step by step.

import Foundation

let from = UInt64(CommandLine.arguments[1])!
let to = UInt64(CommandLine.arguments[2])!
let tell = CommandLine.arguments.count > 3
let folder = FileManager.default.temporaryDirectory.appending(path: "lives-\(UUID().uuidString)")
try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
let began = Date()
var kinds: [String: [UInt64]] = [:]
for seed in from...to {
    if let bad = live(seed, in: folder) {
        // Names and words out, to count the kinds.
        let kind = bad.what.replacing(#/“[^”]*”/#, with: "“…”").replacing(#/Nick\w+/#, with: "N").replacing(
            #/note \d+/#, with: "note"
        ).replacing(
            #/(Mina Park|Tariq Aziz|Lea Moroz|Omar Lind|Pim|Joao Silva|Kaito Mori|Zuri Adeyemi|Bjorn Dahl|Ines Rocha|Kite club|Film night|Flat 12|Chess friends)/#,
            with: "X"
        ).replacing(#/\w+\.\w+7|pim7/#, with: "x7")
        kinds[kind, default: []].append(seed)
        if tell {
            print("life \(seed): \(bad.what)")
            bad.steps.forEach { print("   \($0)") }
        }
    }
}
for (kind, seeds) in kinds.sorted(by: { $0.value.count > $1.value.count }) {
    print("\(seeds.count)x \(kind)   e.g. \(seeds.prefix(4))")
}
print(
    "\(to - from + 1) lives, \(kinds.values.map(\.count).reduce(0, +)) went wrong, \(String(format: "%.1f", Date().timeIntervalSince(began))) s"
)
try? FileManager.default.removeItem(at: folder)
