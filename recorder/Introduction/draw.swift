import Accelerate
// The introduction that plays at the first start. Draws every picture several times inside the time of one picture and
// mixes them: real motion blur.
// Run it in recorder/, only to change the film: "film <samples> <scale>" or "still <seconds,seconds>" writes raw
// pictures (rgb0, 1280 x 800 times the scale, 60 a second) for ffmpeg.
// The film in the app: film 16 1.5, as HEVC at 5 Mbit/s, marked as BT.709 with the sRGB transfer, or macOS shows it
// paler.
import AppKit
import SwiftUI

let W = 1280.0
let H = 800.0
let length = 8.2
let fps = 60.0
let pale = Color(red: 0.93, green: 0.86, blue: 0.77)
func clamp(_ x: Double) -> Double { min(max(x, 0), 1) }

/// Smooth start and end, without a jump in speed or in its change.
func smooth(_ t: Double, _ from: Double, _ to: Double) -> Double {
    let x = clamp((t - from) / (to - from))
    return x * x * x * (x * (x * 6 - 15) + 10)
}

/// Arrives and swings over by very little.
func land(_ t: Double, _ from: Double, _ time: Double) -> Double {
    let x = max(t - from, 0) / time
    return 1 - exp(-5.2 * x) * (cos(4.2 * x) + 1.1 * sin(4.2 * x))
}

struct Dice {
    var s: UInt64
    mutating func next(_ a: Double, _ b: Double) -> Double {
        s = s &* 6364136223846793005 &+ 1442695040888963407
        return a + (b - a) * Double((s >> 33) & 0xFFFFF) / Double(0xFFFFF)
    }
}

// MARK: - The windows. Everything in them is made up.
struct Card: View {
    let kind: Int
    var body: some View {
        let dark = [1, 2, 5].contains(kind)
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                ForEach(0..<3) {
                    Circle().fill(
                        [
                            Color(red: 1, green: 0.37, blue: 0.34), Color(red: 1, green: 0.74, blue: 0.18),
                            Color(red: 0.16, green: 0.79, blue: 0.25),
                        ][$0]
                    ).frame(width: 9, height: 9)
                }
                Spacer()
            }
            .padding(.horizontal, 11).frame(height: 26).background(dark ? Color(white: 0.17) : Color(white: 0.92))
            inside.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).padding(16).foregroundStyle(
                dark ? Color(white: 0.94) : Color(white: 0.12))
        }
        .frame(width: 330, height: 220).background(dark ? Color(white: 0.11) : Color(white: 0.985))
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous)).overlay {
            RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(.white.opacity(0.16))
        }
    }

    private func lines(_ widths: [CGFloat]) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            ForEach(widths.indices, id: \.self) { Capsule().opacity(0.22).frame(width: widths[$0], height: 5) }
        }
    }

    private func picture(_ a: Color, _ b: Color, _ symbol: String) -> some View {
        ZStack {
            LinearGradient(colors: [a, b], startPoint: .topLeading, endPoint: .bottomTrailing)
            Image(systemName: symbol).font(.system(size: 34, weight: .semibold)).foregroundStyle(.white.opacity(0.92))
        }.clipShape(RoundedRectangle(cornerRadius: 7))
    }

    @ViewBuilder private var inside: some View {
        switch kind {
        case 0:
            HStack(alignment: .top, spacing: 14) {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Growing oyster mushrooms at home").font(.system(size: 19, weight: .bold))
                    lines([150, 162, 140, 156, 90])
                }
                picture(Color(red: 0.72, green: 0.55, blue: 0.4), Color(red: 0.38, green: 0.25, blue: 0.2), "leaf.fill")
                    .frame(width: 112, height: 130)
            }
        case 1:
            VStack(alignment: .leading, spacing: 9) {
                Text("Sam Rivera").font(.system(size: 13, weight: .semibold)).opacity(0.6)
                bubble("did you call the landlord?", false)
                bubble("yes, we can have the cellar", true)
                bubble("the deposit is due 5 january", false)
            }
        case 2:
            ZStack(alignment: .bottomLeading) {
                picture(Color(red: 0.2, green: 0.36, blue: 0.3), Color(red: 0.05, green: 0.1, blue: 0.1), "play.fill")
                Text("How to prune a fig tree").font(.system(size: 14, weight: .semibold)).padding(10)
            }
        case 3:
            VStack(alignment: .leading, spacing: 10) {
                Text("Saturday trains").font(.system(size: 19, weight: .bold))
                ForEach(["08:14   Platform 3", "09:44   Platform 1", "11:14   Platform 3"], id: \.self) {
                    Text($0).font(.system(size: 14, weight: .medium)).monospacedDigit()
                    Rectangle().opacity(0.1).frame(height: 1)
                }
            }
        case 4:
            VStack(alignment: .leading, spacing: 12) {
                Text("Rental agreement").font(.system(size: 19, weight: .bold))
                lines([290, 280, 294, 210])
                lines([286, 292, 160])
            }
        case 5:
            VStack(alignment: .leading, spacing: 7) {
                ForEach(0..<8) {
                    Capsule().fill([Color.orange, .teal, .gray, .purple][$0 * 3 % 4].opacity(0.75)).frame(
                        width: [120, 210, 180, 90, 240, 150, 200, 70][$0], height: 6
                    ).padding(.leading, [0, 16, 32, 32, 32, 16, 16, 0][$0])
                }
            }
        case 6:
            VStack(alignment: .leading, spacing: 10) {
                picture(
                    Color(red: 0.93, green: 0.64, blue: 0.35), Color(red: 0.7, green: 0.3, blue: 0.2),
                    "birthday.cake.fill"
                ).frame(height: 92)
                Text("Lemon cake in one bowl").font(.system(size: 17, weight: .bold))
                lines([220])
            }
        default:
            VStack(alignment: .leading, spacing: 10) {
                Text("Budget").font(.system(size: 19, weight: .bold))
                HStack(alignment: .bottom, spacing: 12) {
                    ForEach([40.0, 66, 52, 88, 74, 104, 60, 92], id: \.self) {
                        RoundedRectangle(cornerRadius: 3).fill(Color(red: 0.2, green: 0.55, blue: 0.45)).frame(
                            width: 24, height: $0)
                    }
                }
            }
        }
    }

    private func bubble(_ text: String, _ mine: Bool) -> some View {
        Text(text).font(.system(size: 14)).padding(.horizontal, 11).padding(.vertical, 7).background(
            mine ? Color(red: 0.13, green: 0.45, blue: 0.36) : Color(white: 0.22),
            in: RoundedRectangle(cornerRadius: 12)
        ).frame(maxWidth: .infinity, alignment: mine ? .trailing : .leading)
    }
}

@MainActor func picture(_ view: some View, _ scale: Double) -> CGImage {
    let r = ImageRenderer(content: view)
    r.scale = scale
    return r.cgImage!
}

// MARK: - Threads
func bezier(_ a: CGPoint, _ b: CGPoint, _ c: CGPoint, _ d: CGPoint, _ t: Double) -> CGPoint {
    let u = 1 - t
    let k = (u * u * u, 3 * u * u * t, 3 * u * t * t, t * t * t)
    return .init(x: a.x * k.0 + b.x * k.1 + c.x * k.2 + d.x * k.3, y: a.y * k.0 + b.y * k.1 + c.y * k.2 + d.y * k.3)
}

struct Branch { var points: [CGPoint], width: Double, from: Double, to: Double }

/// Threads that grow in from the edge, always the same.
func grow(
    _ start: CGPoint, _ turn: Double, _ steps: Int, _ width: Double, _ from: Double, _ dice: inout Dice,
    _ all: inout [Branch]
) {
    var at = start
    var turn = turn
    var points = [start]
    var children: [(CGPoint, Double, Double)] = []
    let bend = dice.next(-0.025, 0.025)
    let time = Double(steps) * 0.011
    for i in 0..<steps {
        turn += bend + dice.next(-0.075, 0.075)
        at = .init(x: at.x + cos(turn) * 7, y: at.y + sin(turn) * 7)
        points.append(at)
        if i > 3, i < steps - 3, dice.next(0, 1) < 0.14 {
            children.append(
                (
                    at, turn + (dice.next(0, 1) < 0.5 ? -1 : 1) * dice.next(0.45, 0.95),
                    from + time * Double(i) / Double(steps)
                ))
        }
    }
    all.append(.init(points: points, width: width, from: from, to: from + time))
    if width > 0.75 {
        for child in children {
            grow(child.0, child.1, Int(Double(steps) * dice.next(0.4, 0.62)), width * 0.62, child.2, &dice, &all)
        }
    }
}

// MARK: - The film
@MainActor final class Film {
    let cards: [CGImage], icon: CGImage, one: CGImage, two: CGImage, name: CGImage, tag: CGImage
    var stream: [(x: Double, y: Double, z: Double, kind: Int)] = [], branches: [Branch] = []
    let middle = CGPoint(x: W / 2, y: 312)
    let last: [(x: Double, y: Double, size: Double, kind: Int)] = [
        (190, 178, 0.8, 0), (560, 122, 0.52, 7), (905, 140, 0.66, 1), (1134, 296, 0.72, 3), (1010, 620, 0.86, 6),
        (640, 690, 0.58, 4), (300, 640, 0.8, 2), (115, 420, 0.5, 5),
    ]
    let far: [Double]
    init(iconFile: String) {
        cards = (0..<8).map { MainActor.assumeIsolated { [k = $0] in picture(Card(kind: k), 3) } }
        icon = NSImage(contentsOfFile: iconFile)!.representations.compactMap { ($0 as? NSBitmapImageRep)?.cgImage }.max
        { $0.width < $1.width }!
        func text(_ s: String, _ size: CGFloat, _ weight: Font.Weight, _ color: Color, _ track: CGFloat) -> CGImage {
            picture(
                Text(s).font(.system(size: size, weight: weight)).tracking(track).foregroundStyle(color).padding(30)
                    .fixedSize(), 3)
        }
        one = text("Your day goes by fast.", 82, .bold, Color(white: 0.96), -2.6)
        two = text("Keep what you saw.", 74, .bold, Color(white: 0.96), -2.6)
        name = text("Mycelium", 88, .bold, Color(white: 0.96), -2.8)
        tag = text("Ask your Mac what you saw.", 27, .regular, Color(white: 0.66), -0.3)
        var dice = Dice(s: 77)
        for i in 0..<46 {  // beside the way of the camera, so that the words stay free
            let turn = Double(i) * 2.39996 + dice.next(-0.3, 0.3)
            let r = dice.next(620, 1000)
            stream.append((cos(turn) * r * 1.25, sin(turn) * r * 0.86, 1.2 + Double(i) * 0.42, i % 8))
        }
        far = last.map { 1 / $0.size }
        for (at, turn, steps, from) in [
            (CGPoint(x: -8, y: 250), 0.15, 44, 5.55), (.init(x: 1288, y: 200), .pi - 0.1, 44, 5.65),
            (.init(x: 1288, y: 640), .pi + 0.25, 46, 5.8), (.init(x: -8, y: 690), -0.35, 46, 5.75),
            (.init(x: 230, y: 808), -1.1, 26, 6.1), (.init(x: 1040, y: -8), 1.9, 20, 6.0),
        ] {
            grow(at, turn, steps, 1.9, from, &dice, &branches)
        }
    }

    /// Only in the preview: the buttons, which the app puts there itself.
    lazy var skip = picture(
        Text("Skip").font(.system(size: 15, weight: .medium)).foregroundStyle(Color(white: 0.62)).padding(12), 3)
    lazy var start = picture(
        Text("Get Started").font(.system(size: 16, weight: .semibold)).foregroundStyle(.black).padding(.horizontal, 24)
            .frame(height: 42).background(Color(white: 0.96), in: Capsule()).padding(4), 3)
    func buttons(_ c: CGContext, _ t: Double) {
        put(c, skip, 3, .init(x: W - 62, y: H - 42), 1, 1 - smooth(t, 5.6, 6))
        put(c, start, 3, .init(x: W / 2, y: 640), 1, smooth(t, 6.6, 7.1))
    }

    /// Where the camera is: fast at first, then it comes to rest.
    func travel(_ t: Double) -> Double {
        let end = 3.5
        let x = clamp(t / end)
        return 21 * (1 - pow(1 - x, 2.6))
    }

    func put(
        _ c: CGContext, _ image: CGImage, _ scale: Double, _ at: CGPoint, _ size: Double, _ alpha: Double,
        _ turn: Double = 0
    ) {
        guard alpha > 0.004, size > 0.002 else { return }
        let w = Double(image.width) / scale * size
        let h = Double(image.height) / scale * size
        guard at.x + w > 0, at.x - w < W, at.y + h > 0, at.y - h < H else { return }
        c.saveGState()
        c.setAlpha(alpha)
        c.translateBy(x: at.x, y: at.y)
        c.rotate(by: turn)
        c.scaleBy(x: 1, y: -1)
        c.draw(image, in: .init(x: -w / 2, y: -h / 2, width: w, height: h))
        c.restoreGState()
    }

    func draw(_ c: CGContext, _ t: Double) {
        c.setFillColor(CGColor(gray: 0, alpha: 1))
        c.fill(.init(x: 0, y: 0, width: W, height: H))
        let camera = travel(t)
        let roll = 0.10 * (1 - smooth(t, 0, 3.3))
        let entry = smooth(t, 0, 0.5)
        let center = CGPoint(x: W / 2, y: H / 2)
        // The day goes by.
        c.saveGState()
        c.translateBy(x: center.x, y: center.y)
        c.rotate(by: roll)
        c.translateBy(x: -center.x, y: -center.y)
        for card in stream.reversed() {
            let z = card.z - camera
            guard z > 0.12, z < 9 else { continue }
            put(
                c, cards[card.kind], 3, .init(x: center.x + card.x / z, y: center.y + card.y / z), 1.05 / z,
                entry * clamp((9 - z) / 5) * clamp((z - 0.12) / 0.25) * (0.35 + 0.65 * clamp(2.4 / z)))
        }
        c.restoreGState()
        // The last windows come to rest, and the threads pull them in.
        let free = smooth(t, 4.0, 4.7)
        for (i, card) in last.enumerated().reversed() {
            let z = far[i] + 21 - camera
            guard z < 9 else { continue }
            let rest = CGPoint(x: card.x, y: card.y)
            let k = far[i] / z
            let here = CGPoint(x: center.x + (rest.x - center.x) * k, y: center.y + (rest.y - center.y) * k)
            let side = i % 2 == 0 ? 1.0 : -1.0
            let dx = rest.x - middle.x
            let dy = rest.y - middle.y
            let b1 = CGPoint(x: middle.x + dx * 0.32 - dy * 0.22 * side, y: middle.y + dy * 0.32 + dx * 0.12 * side)
            let b2 = CGPoint(x: middle.x + dx * 0.72 + dy * 0.16 * side, y: middle.y + dy * 0.72 - dx * 0.08 * side)
            let pull = smooth(t, 4.35 + Double(i) * 0.05, 5.45 + Double(i) * 0.05)
            let grown = smooth(t, 2.9 + Double(i) * 0.06, 4.1 + Double(i) * 0.06)
            // It grows from the window towards the middle, and stays off the words until they are gone.
            let near = max((1 - free) * 0.52, 1 - grown)
            let end = 1 - pull
            if end > near, t > 2.9 {
                c.setStrokeColor(NSColor(pale).withAlphaComponent(0.85 * (1 - smooth(t, 5.5, 5.9))).cgColor)
                c.setLineWidth(2.4)
                c.setLineCap(.round)
                c.move(to: bezier(middle, b1, b2, rest, near))
                for n in 1...40 { c.addLine(to: bezier(middle, b1, b2, rest, near + (end - near) * Double(n) / 40)) }
                c.strokePath()
            }
            let at = pull > 0 ? bezier(middle, b1, b2, rest, 1 - pull) : here
            put(
                c, cards[card.kind], 3, at, card.size * k * (1 - 0.93 * pull),
                entry * clamp((9 - z) / 5) * (1 - smooth(pull, 0.9, 1)), side * 0.5 * pull)
        }
        // The words, on a soft shadow, so that no window makes them hard to read.
        func shade(_ alpha: Double, _ wide: Double) {
            guard alpha > 0 else { return }
            c.saveGState()
            c.translateBy(x: center.x, y: center.y)
            c.scaleBy(x: wide, y: 1)
            let g = CGGradient(
                colorsSpace: CGColorSpace(name: CGColorSpace.sRGB),
                colors: [
                    CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.86 * alpha),
                    CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.8 * alpha),
                    CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 0),
                ] as CFArray, locations: [0, 0.5, 1])!
            c.drawRadialGradient(g, startCenter: .zero, startRadius: 0, endCenter: .zero, endRadius: 120, options: [])
            c.restoreGState()
        }
        shade(smooth(t, 0.05, 0.6) * (1 - smooth(t, 1.7, 2.1)), 4.4)
        shade(smooth(t, 2.25, 2.7) * (1 - smooth(t, 2.95, 3.4)), 3.4)
        let leave = smooth(t, 1.55, 2.35)
        put(
            c, one, 3, .init(x: center.x, y: center.y), (0.94 + 0.05 * t) * (1 + 5.5 * leave * leave),
            smooth(t, 0.12, 0.6) * (1 - smooth(t, 1.95, 2.3)))
        let come = smooth(t, 2.15, 3.0)
        put(
            c, two, 3, .init(x: center.x + (middle.x - center.x) * free, y: center.y + (middle.y - center.y) * free),
            (0.35 + 0.65 * come + 0.02 * (t - 3) * come) * (1 - 0.8 * free),
            smooth(t, 2.25, 2.9) * (1 - smooth(t, 4.15, 4.6)))
        // The edge, the logo and the name.
        c.setLineCap(.round)
        c.setLineJoin(.round)
        for branch in branches {
            let share = clamp((t - branch.from) / (branch.to - branch.from))
            guard share > 0 else { continue }
            let eased = 1 - pow(1 - share, 1.6)
            let count = Double(branch.points.count - 1) * eased
            let whole = Int(count)
            c.setStrokeColor(NSColor(pale).withAlphaComponent(0.62).cgColor)
            c.setLineWidth(branch.width)
            c.move(to: branch.points[0])
            for n in 0..<whole { c.addLine(to: branch.points[n + 1]) }
            if whole < branch.points.count - 1 {
                let a = branch.points[whole]
                let b = branch.points[whole + 1]
                let f = count - Double(whole)
                c.addLine(to: .init(x: a.x + (b.x - a.x) * f, y: a.y + (b.y - a.y) * f))
            }
            c.strokePath()
        }
        if t > 5.0 { put(c, icon, Double(icon.width) / 210, middle, max(land(t, 5.0, 0.85), 0), smooth(t, 5.0, 5.2)) }
        let rise = land(t, 5.45, 0.9)
        put(c, name, 3, .init(x: center.x, y: 478 + 110 * (1 - rise)), 1, smooth(t, 5.45, 5.95))
        put(c, tag, 3, .init(x: center.x, y: 548 + 60 * (1 - land(t, 5.8, 0.9))), 1, smooth(t, 5.8, 6.35))
    }
}

MainActor.assumeIsolated {
    let a = CommandLine.arguments
    let film = Film(iconFile: "Icon/Mycelium.icns")
    func canvas(_ scale: Double) -> CGContext {
        let c = CGContext(
            data: nil, width: Int(W * scale), height: Int(H * scale), bitsPerComponent: 8,
            bytesPerRow: Int(W * scale) * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        c.interpolationQuality = .medium
        c.translateBy(x: 0, y: H * scale)
        c.scaleBy(x: scale, y: -scale)
        return c
    }

    @MainActor func mixed(_ t: Double, _ samples: Int, _ c: CGContext, _ sum: inout [Float], _ out: inout [UInt8]) {
        let n = vDSP_Length(sum.count)
        let bytes = c.data!.assumingMemoryBound(to: UInt8.self)
        vDSP_vclr(&sum, 1, n)
        var one = [Float](repeating: 0, count: sum.count)
        for s in 0..<samples {  // the shutter is open for three quarters of a picture
            let now = max(t + (Double(s) / Double(samples) - 0.5) * 0.75 / fps, 0)
            film.draw(c, now)
            if a.last == "buttons" { film.buttons(c, now) }
            vDSP_vfltu8(bytes, 1, &one, 1, n)
            vDSP_vadd(sum, 1, one, 1, &sum, 1, n)
        }

        var share = 1 / Float(samples)
        vDSP_vsmul(sum, 1, &share, &sum, 1, n)
        vDSP_vfixru8(sum, 1, &out, 1, n)
    }
    let scale = a[1] == "film" ? Double(a[3])! : 1.0
    let c = canvas(scale)
    let size = c.width * c.height * 4
    var sum = [Float](repeating: 0, count: size)
    var out = [UInt8](repeating: 0, count: size)
    if a[1] == "film" {
        let from = a.count > 4 ? Int(a[4])! : 0
        let to = a.count > 5 ? Int(a[5])! : Int(length * fps)
        for f in from..<to {
            autoreleasepool {
                MainActor.assumeIsolated {
                    mixed(Double(f) / fps, Int(a[2])!, c, &sum, &out)
                    FileHandle.standardOutput.write(Data(out))
                }
            }
        }
    } else {
        for t in a[2].split(separator: ",") {
            mixed(Double(t)!, 12, c, &sum, &out)
            FileHandle.standardOutput.write(Data(out))
        }
    }
}
