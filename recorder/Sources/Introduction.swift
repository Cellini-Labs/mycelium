// Introduction.swift: the short film before the welcome. Introduction/draw.swift makes it.

import AVFoundation
import Combine
import SwiftUI

struct Introduction: View {
    let done: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var showsStart = false
    private let film = Bundle.main.url(forResource: "Introduction", withExtension: "mp4")

    var body: some View {
        GeometryReader { box in
            let scale = max(box.size.width / 1280, box.size.height / 800)
            let isLow = box.size.height / 2 < 240 * scale + 90
            ZStack {
                if let film { Film(file: film, isStill: reduceMotion) { start() } }
                // The film is 1,280 x 800 points and fills the window. The button keeps its place under the words.
                if showsStart || film == nil {
                    Button(action: done) {
                        Text("Get Started").font(.system(size: 16, weight: .semibold)).foregroundStyle(.black).padding(
                            .horizontal, 24
                        ).frame(height: 42).background(Color(white: 0.96), in: Capsule()).contentShape(Capsule())
                    }
                    .buttonStyle(.plain).keyboardShortcut(.defaultAction).offset(
                        y: min(240 * scale, box.size.height / 2 - 37))  // inside a wide, low window too
                    // Under the button, or beside it where there is no room.
                    ByCelliniLabs().foregroundStyle(Color(white: 0.7)).padding(isLow ? 22 : 28).frame(
                        maxWidth: .infinity, maxHeight: .infinity, alignment: isLow ? .bottomTrailing : .bottom)
                } else {
                    Button(action: done) {
                        Text("Skip").font(.system(size: 15, weight: .medium)).foregroundStyle(Color(white: 0.7))
                            .padding(12).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).keyboardShortcut(.cancelAction).padding(16).frame(
                        maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                }
            }
            .frame(width: box.size.width, height: box.size.height)
            .focusEffectDisabled()  // there is only one button, and Return or Escape presses it
        }
        .background(.black).ignoresSafeArea()
        // If the film hangs, nobody waits longer than it takes.
        .task {
            try? await Task.sleep(for: .seconds(8))
            if !Task.isCancelled { start() }
        }
    }

    private func start() { withAnimation(reduceMotion ? nil : .easeOut(duration: 0.5)) { showsStart = true } }
}

private struct Film: NSViewRepresentable {
    let file: URL, isStill: Bool, atName: () -> Void

    func makeNSView(context: Context) -> Screen {
        let screen = Screen()
        let player = AVPlayer(url: file)
        screen.film.player = player
        screen.setAccessibilityElement(true)
        screen.setAccessibilityRole(.image)
        screen.setAccessibilityLabel("Mycelium. Ask your Mac what you saw.")
        screen.trouble = player.currentItem?.publisher(for: \.status).filter { $0 == .failed }.receive(
            on: DispatchQueue.main
        ).sink { _ in atName() }
        if isStill {
            player.seek(to: CMTime(value: 81, timescale: 10), toleranceBefore: .zero, toleranceAfter: .positiveInfinity)
            DispatchQueue.main.async(execute: atName)
        } else {
            // When the name and the line under it are there.
            screen.watch = player.addBoundaryTimeObserver(
                forTimes: [NSValue(time: CMTime(value: 66, timescale: 10))], queue: .main
            ) { MainActor.assumeIsolated(atName) }
            player.play()
        }
        return screen
    }

    func updateNSView(_ view: Screen, context: Context) {}
    static func dismantleNSView(_ view: Screen, coordinator: ()) {
        view.film.player?.pause()
        if let watch = view.watch { view.film.player?.removeTimeObserver(watch) }
        view.film.player = nil
    }

    final class Screen: NSView {
        let film = AVPlayerLayer()
        var watch: Any?, trouble: AnyCancellable?
        init() {
            super.init(frame: .zero)
            film.videoGravity = .resizeAspectFill
            layer = film
            wantsLayer = true
        }
        required init?(coder: NSCoder) { nil }
    }
}
