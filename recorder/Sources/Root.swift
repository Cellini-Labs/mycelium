// Root.swift: the root that Mycelium draws, from one point to the next, with fine side roots.

import SwiftUI

/// One line through what is certain. What is only possible hangs from it on a thin dotted one.
struct Root: View, Animatable {
    let points: [(at: CGPoint, isPossible: Bool)], isWide: Bool
    var drawn: Double
    @Environment(\.theme) private var theme
    @Environment(\.colorScheme) private var scheme
    var animatableData: Double {
        get { drawn }
        set { drawn = newValue }
    }

    var body: some View {
        Canvas { context, _ in
            let strong = Color(Theme.accent(theme.tint), scheme)
            let count = Double(max(points.count - 1, 1))

            /// How much of a part is there, when it starts at one step and ends at another.
            func share(_ from: Int, _ to: Int) -> Double {
                min(max((drawn * count - Double(from)) / Double(max(to - from, 1)), 0), 1)
            }

            var last: Int?
            for (index, point) in points.enumerated() {
                guard let from = last else {
                    last = index
                    continue
                }
                let a = points[from].at
                let b = point.at
                let done = share(from, index)
                let half = (b.y - a.y) * 0.5
                let bend: CGFloat = isWide ? 34 : 8
                let c1 = CGPoint(x: a.x + (point.isPossible ? 0 : from % 2 == 0 ? bend : -bend), y: a.y + half)
                let c2 = CGPoint(
                    x: b.x + (point.isPossible ? 0 : index % 2 == 0 ? bend : -bend),
                    y: b.y - half * (point.isPossible ? 1.4 : 1))
                var path = Path()
                path.move(to: a)
                path.addCurve(to: b, control1: c1, control2: c2)
                if point.isPossible || points[from].isPossible {  // also after a start that is only possible
                    context.stroke(
                        path.trimmedPath(from: 0, to: done), with: .color(.primary.opacity(0.45)),
                        style: StrokeStyle(lineWidth: 1.3, lineCap: .round, dash: [1, 5]))
                    if !point.isPossible { last = index }
                    continue
                }
                context.stroke(
                    path.trimmedPath(from: 0, to: done), with: .color(strong),
                    style: StrokeStyle(lineWidth: max(4.2 - Double(index) * 0.28, 2), lineCap: .round))
                hairs(&context, a, c1, c2, b, done, seed: index, strong)
                last = index
            }
            for (index, point) in points.enumerated() where drawn * count >= Double(index) - 0.02 {
                dot(
                    &context, point.at, point.isPossible ? 3.5 : index == 0 ? 7 : 4.5,
                    point.isPossible ? .primary.opacity(0.5) : strong)
            }
            // The end is still growing.
            if let last, drawn > 0.9 {
                let a = points[last].at
                let grown = min(max((drawn - 0.9) * 10, 0), 1)
                for (index, turn) in [-0.55, -0.18, 0.16, 0.5].enumerated() {
                    let long = (index % 3 == 0 ? 34.0 : 54) * grown
                    var path = Path()
                    path.move(to: a)
                    path.addQuadCurve(
                        to: CGPoint(x: a.x + sin(turn) * long * 1.3, y: a.y + cos(turn) * long),
                        control: CGPoint(x: a.x + sin(turn) * 4, y: a.y + long * 0.55))
                    context.stroke(
                        path,
                        with: .linearGradient(
                            Gradient(colors: [strong, strong.opacity(0)]), startPoint: a,
                            endPoint: CGPoint(x: a.x, y: a.y + 56)), style: StrokeStyle(lineWidth: 1.4, lineCap: .round)
                    )
                }
            }
        }
    }

    private func dot(_ context: inout GraphicsContext, _ at: CGPoint, _ radius: Double, _ color: Color) {
        context.fill(
            Path(ellipseIn: CGRect(x: at.x - radius, y: at.y - radius, width: radius * 2, height: radius * 2)),
            with: .color(color))
    }

    /// Fine side roots, always the same for the same step. They stay inside the free middle, so they never cross a
    /// text.
    private func hairs(
        _ context: inout GraphicsContext, _ a: CGPoint, _ b: CGPoint, _ c: CGPoint, _ d: CGPoint, _ done: Double,
        seed: Int, _ color: Color
    ) {
        let count = min(Int((d.y - a.y) / 46), 5)
        for index in 0..<max(count, 0) {
            let t = (Double(index) + 0.6 + 0.25 * sin(Double(seed * 7 + index * 3))) / Double(count)
            let u = 1 - t
            let here = min(max((done - t) * 4, 0), 1)
            guard here > 0, t < 0.95 else { continue }
            func curve(_ v: (CGPoint) -> CGFloat) -> CGFloat {
                u * u * u * v(a) + 3 * u * u * t * v(b) + 3 * u * t * t * v(c) + t * t * t * v(d)
            }
            let start = CGPoint(x: curve(\.x), y: curve(\.y))
            let side = !isWide || (index + seed) % 2 == 0 ? -1.0 : 1
            let long = (isWide ? 26 : 13) + abs(sin(Double(index * 5 + seed * 3))) * (isWide ? 14 : 5)
            // It bends down like the rest of the root, and splits once.
            let tip = CGPoint(x: start.x + side * long, y: start.y + long * 1.15)
            let bend = CGPoint(x: start.x + side * long * 0.8, y: start.y + long * 0.25)
            var path = Path()
            path.move(to: start)
            path.addQuadCurve(to: tip, control: bend)
            context.stroke(
                path.trimmedPath(from: 0, to: here), with: .color(color.opacity(0.55)),
                style: StrokeStyle(lineWidth: 1.3, lineCap: .round))
            var fork = Path()
            let from = CGPoint(x: start.x + side * long * 0.62, y: start.y + long * 0.35)
            fork.move(to: from)
            fork.addQuadCurve(
                to: CGPoint(x: from.x - side * long * 0.12, y: from.y + long * 0.75),
                control: CGPoint(x: from.x + side * long * 0.08, y: from.y + long * 0.35))
            context.stroke(
                fork.trimmedPath(from: 0, to: min(max(here * 2 - 1, 0), 1)), with: .color(color.opacity(0.35)),
                style: StrokeStyle(lineWidth: 1, lineCap: .round))
        }
    }
}
