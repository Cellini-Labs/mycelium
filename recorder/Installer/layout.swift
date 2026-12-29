// Gives the disk image its window: the picture behind it, and where the two icons are. dmg.sh runs it.
//   layout <mounted disk image> <name of the app> [signed]
// Finder keeps this in a file called .DS_Store. It is written here directly, because asking Finder to do it needs a
// permission and an unlocked screen. The format: https://github.com/dmgbuild/ds_store and
// https://github.com/dmgbuild/mac_alias (no code from there).

import AppKit
import SwiftUI

let width = 680.0
let height = 480.0
let places = (app: CGPoint(x: 180, y: 190), applications: CGPoint(x: 500, y: 190))

// MARK: - The picture

/// Without a paid Apple account, macOS blocks the first start. The window then says how to allow it.
private struct Picture: View {
    let name: String, isSigned: Bool
    private let pale = Color(red: 0.93, green: 0.86, blue: 0.77)

    private var steps: [String] {
        isSigned
            ? [
                "Drag \(name) onto Applications.", "Open it from Applications.",
                "Follow the welcome. Nothing is recorded until you press Start.",
            ]
            : [
                "Drag \(name) onto Applications, then open it there. macOS blocks it the first time: press Done.",
                "Open System Settings, Privacy & Security. Scroll down and press Open Anyway.",
                "Enter your Mac password. After that it opens with a double-click.",
            ]
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.black
            Canvas { context, size in
                var chance: UInt64 = 5
                func between(_ low: Double, _ high: Double) -> Double {
                    chance = chance &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
                    return low + (high - low) * Double(chance >> 33 & 0xFFFFF) / 0xFFFFF
                }

                /// Fine threads from the edge, as at the end of the introduction. Always the same.
                func grow(_ start: CGPoint, _ start2: Double, _ steps: Int, _ wide: Double) {
                    var at = start
                    var turn = start2
                    var path = Path()
                    var sides: [(CGPoint, Double)] = []
                    let bend = between(-0.025, 0.025)
                    path.move(to: at)
                    for step in 0..<steps {
                        turn += bend + between(-0.08, 0.08)
                        at = .init(x: at.x + cos(turn) * 5, y: at.y + sin(turn) * 5)
                        path.addLine(to: at)
                        if step > 3, step < steps - 3, between(0, 1) < 0.16 {
                            sides.append((at, turn + (between(0, 1) < 0.5 ? -1 : 1) * between(0.45, 0.95)))
                        }
                    }
                    context.stroke(
                        path, with: .color(pale.opacity(0.5)),
                        style: .init(lineWidth: wide, lineCap: .round, lineJoin: .round))
                    if wide > 0.6 {
                        for side in sides { grow(side.0, side.1, Int(Double(steps) * between(0.4, 0.6)), wide * 0.62) }
                    }
                }
                grow(.init(x: -4, y: 74), -0.1, 19, 1.4)
                grow(.init(x: size.width + 4, y: 74), .pi + 0.1, 17, 1.4)
                func line(
                    _ from: CGPoint, _ bend1: CGPoint, _ bend2: CGPoint, _ to: CGPoint, _ wide: CGFloat,
                    _ strength: Double
                ) {
                    var path = Path()
                    path.move(to: from)
                    path.addCurve(to: to, control1: bend1, control2: bend2)
                    context.stroke(
                        path, with: .color(pale.opacity(strength)),
                        style: .init(lineWidth: wide, lineCap: .round, lineJoin: .round))
                }
                // A thread that grows from the app to the folder, with a few side threads.
                line(.init(x: 272, y: 192), .init(x: 312, y: 160), .init(x: 356, y: 222), .init(x: 404, y: 190), 3.5, 1)
                line(
                    .init(x: 306, y: 182), .init(x: 318, y: 166), .init(x: 322, y: 160), .init(x: 324, y: 146), 1.3, 0.6
                )
                line(
                    .init(x: 336, y: 192), .init(x: 344, y: 208), .init(x: 344, y: 218), .init(x: 340, y: 232), 1.3, 0.6
                )
                line(
                    .init(x: 364, y: 201), .init(x: 374, y: 188), .init(x: 376, y: 176), .init(x: 374, y: 164), 1.3, 0.6
                )
                context.fill(Path(ellipseIn: .init(x: 267, y: 187, width: 10, height: 10)), with: .color(pale))
                var head = Path()
                head.move(to: .init(x: 393, y: 179))
                head.addLine(to: .init(x: 407, y: 188))
                head.addLine(to: .init(x: 396, y: 202))
                context.stroke(
                    head, with: .color(pale), style: .init(lineWidth: 3.5, lineCap: .round, lineJoin: .round))
                // Finder writes the names in black on every picture, also in dark mode.
                for place in [places.app, places.applications] {
                    context.fill(
                        Path(
                            roundedRect: .init(x: place.x - 58, y: place.y + 70, width: 116, height: 26),
                            cornerRadius: 13), with: .color(pale))
                }
            }
            Text("Drag \(name) onto Applications").font(.system(size: 28, weight: .bold)).tracking(-0.8)
                .foregroundStyle(Color(white: 0.96))
                .frame(width: width).padding(.top, 40)
            HStack(alignment: .top, spacing: 24) {
                ForEach(Array(steps.enumerated()), id: \.offset) { number, step in
                    VStack(alignment: .leading, spacing: 5) {
                        Text("\(number + 1)").font(.system(size: 15, weight: .bold)).foregroundStyle(pale)
                        Text(step).font(.system(size: 12)).lineSpacing(2).foregroundStyle(Color(white: 0.72)).fixedSize(
                            horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(.horizontal, 44).padding(.top, 336)
            HStack(spacing: 6) {
                Text("by")
                if let axolotl = NSImage(contentsOfFile: "Icon/CelliniLabs.svg") {
                    Image(nsImage: axolotl).renderingMode(.template).resizable().scaledToFit().frame(height: 34)
                }
                Text("Cellini Labs").fontWeight(.semibold)
            }
            .font(.system(size: 12)).foregroundStyle(Color(white: 0.6)).frame(
                width: width, height: height - 6, alignment: .bottom)
        }
        .frame(width: width, height: height)
    }
}

/// One file with a normal and a sharp version, for both kinds of screen.
@MainActor private func draw(_ view: some View, to file: URL) throws {
    let image = NSImage(size: .init(width: width, height: height))
    for scale in [1.0, 2.0] {
        let renderer = ImageRenderer(content: view)
        renderer.scale = scale
        let sharp = NSBitmapImageRep(cgImage: renderer.cgImage!)
        sharp.size = image.size
        image.addRepresentation(sharp)
    }
    try image.tiffRepresentation(using: .lzw, factor: 0)!.write(to: file)
}

// MARK: - The format

private extension Data {
    mutating func add(_ number: UInt32) { Swift.withUnsafeBytes(of: number.bigEndian) { append(contentsOf: $0) } }
    mutating func add(_ number: Int16) { Swift.withUnsafeBytes(of: number.bigEndian) { append(contentsOf: $0) } }
    mutating func add(_ text: String) { append(contentsOf: text.utf8) }

    /// A length and the text, in a box of a fixed size.
    mutating func add(_ text: String, box: Int) {
        let bytes = Array(text.utf8.prefix(box - 1))
        append(UInt8(bytes.count))
        append(contentsOf: bytes)
        append(Data(count: box - 1 - bytes.count))
    }

    func padded(to size: Int) -> Data {
        precondition(count <= size, "Too much for one block")
        return self + Data(count: size - count)
    }
}

/// The old kind of link to a file, in which Finder keeps where the picture is.
private func alias(of file: URL, on volume: URL) throws -> Data {
    let folder = file.deletingLastPathComponent()
    let files = FileManager.default
    func number(_ url: URL) throws -> UInt32 {
        UInt32(truncatingIfNeeded: try files.attributesOfItem(atPath: url.path)[.systemFileNumber] as! Int)
    }

    /// Counted from 1904
    func born(_ date: Date?) -> UInt32 { UInt32((date ?? .now).timeIntervalSince1970 + 2_082_844_800) }
    let facts = try volume.resourceValues(forKeys: [.volumeNameKey, .volumeCreationDateKey])
    let name = facts.volumeName!
    var data = Data()
    data.add(Int16(0))
    data.add(name, box: 28)
    data.add(born(facts.volumeCreationDate))
    data.add("H+")
    data.add(Int16(5))  // 5: a disk that can be ejected
    data.add(try number(folder))
    data.add(file.lastPathComponent, box: 64)
    data.add(try number(file))
    data.add(born(try file.resourceValues(forKeys: [.creationDateKey]).creationDate))
    data.append(Data(count: 8))
    data.add(Int16(-1))
    data.add(Int16(-1))
    data.append(Data(count: 16))
    func tag(_ kind: Int16, _ value: Data) {
        data.add(kind)
        data.add(Int16(value.count))
        data.append(value)
        if value.count % 2 == 1 { data.append(0) }
    }

    func wide(_ text: String) -> Data {
        var value = Data()
        value.add(Int16(text.utf16.count))
        return value + text.data(using: .utf16BigEndian)!
    }
    tag(0, Data(folder.lastPathComponent.utf8))
    tag(2, Data("\(name):\(folder.lastPathComponent):\(file.lastPathComponent)".utf8))
    tag(14, wide(file.lastPathComponent))
    tag(15, wide(name))
    tag(18, Data("/\(folder.lastPathComponent)/\(file.lastPathComponent)".utf8))
    tag(19, Data(volume.path.utf8))
    data.add(Int16(-1))
    data.add(Int16(0))
    var head = Data(count: 4)
    head.add(Int16(data.count + 8))
    head.add(Int16(2))
    return head + data
}

private typealias Record = (file: String, code: String, type: String, value: Data)

/// All records are in one block of 4,096 bytes, so there is no tree to build.
private func store(_ records: [Record]) -> Data {
    var leaf = Data()
    leaf.add(UInt32(0))
    leaf.add(UInt32(records.count))
    for record in records.sorted(by: { ($0.file.lowercased(), $0.code) < ($1.file.lowercased(), $1.code) }) {
        leaf.add(UInt32(record.file.utf16.count))
        leaf.append(record.file.data(using: .utf16BigEndian)!)
        leaf.add(record.code)
        leaf.add(record.type)
        if record.type == "blob" { leaf.add(UInt32(record.value.count)) }
        leaf.append(record.value)
    }
    // Blocks, as "where | power of two": the list itself, the summary and the leaf. The rest, up to 2 GB, is listed as
    // free.
    var root = Data()
    root.add(UInt32(3))
    root.add(UInt32(0))
    for block in [2048 | 11, 32 | 5, 4096 | 12] as [UInt32] { root.add(block) }
    root.append(Data(count: 253 * 4))
    root.add(UInt32(1))
    root.append(4)
    root.add("DSDB")
    root.add(UInt32(1))
    for power in 0..<32 {
        let isFree = (6...10).contains(power) || (13...30).contains(power)
        root.add(UInt32(isFree ? 1 : 0))
        if isFree { root.add(UInt32(1) << UInt32(power)) }
    }

    var summary = Data()
    for number in [2, 0, UInt32(records.count), 1, 4096] { summary.add(number) }
    var head = Data()
    head.add("Bud1")
    head.add(UInt32(2048))
    head.add(UInt32(2048))
    head.add(UInt32(2048))
    head.append(Data(count: 16))
    var file = Data()
    file.add(UInt32(1))
    return file + head.padded(to: 32) + summary.padded(to: 2048 - 32) + root.padded(to: 2048) + leaf.padded(to: 4096)
}

// MARK: - Start

MainActor.assumeIsolated {
    let arguments = CommandLine.arguments
    guard arguments.count >= 3 else {
        print("layout <mounted disk image> <name of the app> [signed]")
        exit(1)
    }
    let volume = URL(filePath: arguments[1], directoryHint: .isDirectory)
    let name = arguments[2]
    let picture = volume.appending(path: ".background/picture.tiff")
    do {
        try FileManager.default.createDirectory(
            at: picture.deletingLastPathComponent(), withIntermediateDirectories: true)
        try draw(Picture(name: name, isSigned: arguments.dropFirst(3).first == "signed"), to: picture)
        func list(_ values: [String: Any]) throws -> Data {
            try PropertyListSerialization.data(fromPropertyList: values, format: .binary, options: 0)
        }

        func place(_ point: CGPoint) -> Data {
            var data = Data()
            for number in [UInt32(point.x), UInt32(point.y), 0xFFFF_FFFF, 0xFFFF_0000] { data.add(number) }
            return data
        }
        let window = try list([
            "WindowBounds": "{{240, 200}, {\(Int(width)), \(Int(height) + 28)}}", "ShowSidebar": false,
            "ContainerShowSidebar": false,  // 28: the title bar
            "ShowToolbar": false, "ShowStatusBar": false, "ShowPathbar": false, "ShowTabView": false,
            "SidebarWidth": 180,
        ])
        let icons = try list([
            "viewOptionsVersion": 1, "backgroundType": 2, "backgroundImageAlias": try alias(of: picture, on: volume),
            "backgroundColorRed": 1.0, "backgroundColorGreen": 1.0, "backgroundColorBlue": 1.0, "gridOffsetX": 0.0,
            "gridOffsetY": 0.0,
            "gridSpacing": 100.0, "arrangeBy": "none", "showIconPreview": false, "showItemInfo": false,
            "labelOnBottom": true,
            "textSize": 13.0, "iconSize": 128.0, "scrollPositionX": 0.0, "scrollPositionY": 0.0,
        ])
        var version = Data()
        version.add(UInt32(1))
        try store([
            (".", "bwsp", "blob", window), (".", "icvl", "type", Data("icnv".utf8)), (".", "icvp", "blob", icons),
            (".", "pBBk", "blob", try picture.bookmarkData()), (".", "vSrn", "long", version),
            ("\(name).app", "Iloc", "blob", place(places.app)),
            ("Applications", "Iloc", "blob", place(places.applications)),
        ])
        .write(to: volume.appending(path: ".DS_Store"))
    } catch {
        print("The window of the disk image was not made: \(error)")
        exit(1)
    }
}
