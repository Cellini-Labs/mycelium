// Draws the app's icon: a mushroom above, and the network of threads (the mycelium) that connects everything below.
// Run it only to change the icon:   swift Icon/draw.swift && iconutil -c icns build/Mycelium.iconset -o
// Icon/Mycelium.icns

import AppKit
import SwiftUI

/// The right half. The left half is the same, mirrored.
private let threads: [(bend1: CGPoint, bend2: CGPoint, to: CGPoint, width: CGFloat, end: CGFloat)] = [
    (.init(x: 512, y: 640), .init(x: 512, y: 720), .init(x: 512, y: 800), 28, 30),
    (.init(x: 512, y: 690), .init(x: 622, y: 690), .init(x: 638, y: 796), 26, 27),
    (.init(x: 512, y: 660), .init(x: 700, y: 610), .init(x: 758, y: 722), 24, 25),
]

private struct Icon: View {
    var body: some View {
        // Apple's template for Mac icons: a shape of 824 points in the middle of 1,024.
        let shape = RoundedRectangle(cornerRadius: 185, style: .continuous)
        ZStack {
            shape.fill(
                LinearGradient(
                    colors: [Color(red: 0.16, green: 0.55, blue: 0.43), Color(red: 0.04, green: 0.25, blue: 0.22)],
                    startPoint: .top, endPoint: .bottom)
            )
            .overlay {
                shape.strokeBorder(
                    LinearGradient(
                        colors: [.white.opacity(0.35), .white.opacity(0.04)], startPoint: .top, endPoint: .bottom),
                    lineWidth: 4)
            }
            .frame(width: 824, height: 824)
            .shadow(color: .black.opacity(0.3), radius: 12, y: 10)
            Canvas { context, _ in
                let light = GraphicsContext.Shading.linearGradient(
                    Gradient(colors: [.white, Color(red: 0.62, green: 0.93, blue: 0.78)]),
                    startPoint: .init(x: 512, y: 560), endPoint: .init(x: 512, y: 830))
                for side in [1.0, -1.0] {
                    func at(_ point: CGPoint) -> CGPoint { .init(x: 512 + (point.x - 512) * side, y: point.y) }
                    for thread in threads {
                        var path = Path()
                        path.move(to: .init(x: 512, y: 560))
                        path.addCurve(to: at(thread.to), control1: at(thread.bend1), control2: at(thread.bend2))
                        context.stroke(path, with: light, style: .init(lineWidth: thread.width, lineCap: .round))
                        let end = at(thread.to)
                        context.fill(
                            Path(
                                ellipseIn: .init(
                                    x: end.x - thread.end, y: end.y - thread.end, width: thread.end * 2,
                                    height: thread.end * 2)), with: light)
                    }
                }

                var stem = Path()
                stem.addRoundedRect(
                    in: .init(x: 474, y: 426, width: 76, height: 130), cornerSize: .init(width: 10, height: 10))
                stem.move(to: .init(x: 474, y: 540))
                stem.addLine(to: .init(x: 550, y: 540))
                stem.addCurve(
                    to: .init(x: 526, y: 672), control1: .init(x: 550, y: 590), control2: .init(x: 526, y: 610))
                stem.addLine(to: .init(x: 498, y: 672))
                stem.addCurve(
                    to: .init(x: 474, y: 540), control1: .init(x: 498, y: 610), control2: .init(x: 474, y: 590))
                context.fill(stem, with: light)
                var cap = Path()
                cap.move(to: .init(x: 512, y: 214))
                cap.addCurve(
                    to: .init(x: 758, y: 392), control1: .init(x: 646, y: 214), control2: .init(x: 740, y: 294))
                cap.addCurve(
                    to: .init(x: 722, y: 432), control1: .init(x: 762, y: 418), control2: .init(x: 746, y: 434))
                cap.addCurve(
                    to: .init(x: 302, y: 432), control1: .init(x: 600, y: 416), control2: .init(x: 424, y: 416))
                cap.addCurve(
                    to: .init(x: 266, y: 392), control1: .init(x: 278, y: 434), control2: .init(x: 262, y: 418))
                cap.addCurve(
                    to: .init(x: 512, y: 214), control1: .init(x: 284, y: 294), control2: .init(x: 378, y: 214))
                // A thin line of the background keeps the cap and the stem apart.
                context.blendMode = .destinationOut
                context.stroke(cap, with: .color(.black), style: .init(lineWidth: 36, lineJoin: .round))
                context.blendMode = .normal
                context.fill(cap, with: .color(.white))
            }
        }
        .frame(width: 1024, height: 1024)
    }
}

MainActor.assumeIsolated {
    let folder = URL(filePath: "build/Mycelium.iconset")
    try! FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    for size in [16, 32, 128, 256, 512] {
        for scale in [1, 2] {
            let renderer = ImageRenderer(content: Icon())
            renderer.scale = CGFloat(size * scale) / 1024
            let png = NSBitmapImageRep(cgImage: renderer.cgImage!).representation(using: .png, properties: [:])!
            try! png.write(to: folder.appending(path: "icon_\(size)x\(size)\(scale == 2 ? "@2x" : "").png"))
        }
    }
}
