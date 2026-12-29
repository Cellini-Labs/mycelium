// Theme.swift: how the app looks, as chosen in Settings: light or dark, background, colour, font, text size and
// screens.

import SwiftUI

struct Theme: Equatable {
    enum Mode: String, CaseIterable {
        case auto = "Automatic"
        case light = "Light"
        case dark = "Dark"
    }

    enum Background: String, CaseIterable {
        case plain = "Plain"
        case paper = "Paper"
        case slate = "Slate"
    }

    enum Tint: String, CaseIterable {
        case coral = "Coral"
        case amber = "Amber"
        case green = "Green"
        case teal = "Teal"
        case blue = "Blue"
        case violet = "Violet"
        case pink = "Pink"
        case graphite = "Graphite"
    }

    enum Typeface: String, CaseIterable {
        case standard = "Standard"
        case rounded = "Rounded"
        case serif = "Serif"
        case mono = "Mono"
    }

    enum Size: String, CaseIterable {
        case small = "Small"
        case standard = "Standard"
        case large = "Large"
        case huge = "Extra Large"
    }

    var mode = Mode.auto, background = Background.plain, tint = Tint.coral, typeface = Typeface.standard,
        size = Size.standard
    var first = Screen.home
    var hidden: Set<Screen> = []

    /// Hex colours for light and dark. Tests/main.swift checks that every pair can be read.
    static func accent(_ tint: Tint) -> (light: UInt32, dark: UInt32) {
        switch tint {
        case .coral: (0xBE3512, 0xFF5B3D)
        case .amber: (0x855700, 0xF2B33D)
        case .green: (0x21703A, 0x4CC46A)
        case .teal: (0x0B6A72, 0x35C2C4)
        case .blue: (0x1F5FD0, 0x6B9BFF)
        case .violet: (0x6B4BC4, 0xA68CFF)
        case .pink: (0xB5286A, 0xFF6FA8)
        case .graphite: (0x4A4A50, 0xC9C9CF)
        }
    }

    static func page(_ background: Background) -> (light: UInt32, dark: UInt32) {
        switch background {
        case .plain: (0xFFFFFF, 0x0B0B0C)
        case .paper: (0xFBF7F0, 0x15120E)
        case .slate: (0xF6F8FB, 0x0C1016)
        }
    }

    static func raised(_ background: Background) -> (light: UInt32, dark: UInt32) {
        switch background {
        case .plain: (0xF3F3F4, 0x1B1B1D)
        case .paper: (0xF1EBE0, 0x231F19)
        case .slate: (0xE9EDF3, 0x1A2029)
        }
    }

    /// Text on the strong colour.
    static let onAccent: (light: UInt32, dark: UInt32) = (0xFFFFFF, 0x0B0B0C)

    var colorScheme: ColorScheme? { mode == .auto ? nil : mode == .dark ? .dark : .light }
    var scale: CGFloat {
        switch size {
        case .small: 0.92
        case .standard: 1
        case .large: 1.12
        case .huge: 1.25
        }
    }

    var isWide: Bool { scale > 1 || typeface == .mono }  // the names of the screens need more room
    var design: Font.Design { Self.design(typeface) }
    static func design(_ typeface: Typeface) -> Font.Design {
        switch typeface {
        case .standard: .default
        case .rounded: .rounded
        case .serif: .serif
        case .mono: .monospaced
        }
    }

    /// The screens at the top of the window. Day and Settings always stay.
    var screens: [Screen] { Screen.allCases.filter { !hidden.contains($0) || !$0.canHide } }
}

/// Kept as a short text in the app's preferences. It says nothing about what was recorded.
extension Theme: RawRepresentable {
    init?(rawValue: String) {
        let parts = Dictionary(
            rawValue.split(separator: ";").compactMap { part -> (String, String)? in
                let pair = part.split(separator: "=", maxSplits: 1).map(String.init)
                return pair.count == 2 ? (pair[0], pair[1]) : nil
            }, uniquingKeysWith: { $1 })
        func read<T: RawRepresentable>(_ key: String, _ standard: T) -> T where T.RawValue == String {
            parts[key].flatMap(T.init) ?? standard
        }
        self.init(
            mode: read("mode", .auto), background: read("background", .plain), tint: read("tint", .coral),
            typeface: read("font", .standard),
            size: read("size", .standard), first: read("first", .home),
            hidden: Set((parts["hidden"] ?? "").split(separator: ",").compactMap { Screen(rawValue: String($0)) }))
    }

    var rawValue: String {
        "mode=\(mode.rawValue);background=\(background.rawValue);tint=\(tint.rawValue);font=\(typeface.rawValue);size=\(size.rawValue);first=\(first.rawValue);hidden="
            + hidden.map(\.rawValue).sorted().joined(separator: ",")
    }
}

private struct ThemeKey: EnvironmentKey { static let defaultValue = Theme() }  // @Entry needs Xcode
extension EnvironmentValues {
    var theme: Theme {
        get { self[ThemeKey.self] }
        set { self[ThemeKey.self] = newValue }
    }
}

/// The colours of the theme. As a style they change at once in every view.
struct Paint: ShapeStyle {
    let colors: @Sendable (Theme) -> (light: UInt32, dark: UInt32)
    func resolve(in environment: EnvironmentValues) -> Color {
        Color(colors(environment.theme), environment.colorScheme)
    }

    static let strong = Paint { Theme.accent($0.tint) }
}

extension ShapeStyle where Self == Paint {
    /// The one strong colour: the line of the film, what is chosen, and large numbers.
    static var accent: Paint { .strong }
    static var onAccent: Paint { Paint { _ in Theme.onAccent } }
    static var page: Paint { Paint { Theme.page($0.background) } }
    static var raised: Paint { Paint { Theme.raised($0.background) } }
}

extension Color {
    /// For text that matters less. The Mac's own grey is hard to read when the text is small.
    static let quiet = Color.primary.opacity(0.72)
    init(_ pair: (light: UInt32, dark: UInt32), _ scheme: ColorScheme) {
        let hex = scheme == .dark ? pair.dark : pair.light
        self.init(light: hex, dark: hex)
    }
}

/// Text in one of the app's sizes: 12, 13, 14, 15, 17, 19, 22, 26, 34, 48 or 68, times the size chosen in Settings.
private struct Typed: ViewModifier {
    @Environment(\.theme) private var theme
    let size: CGFloat, weight: Font.Weight
    func body(content: Content) -> some View { content.font(.system(size: size * theme.scale, weight: weight)) }
}

extension View {
    func type(_ size: CGFloat, _ weight: Font.Weight = .regular) -> some View {
        modifier(Typed(size: size, weight: weight))
    }

    /// Puts the theme on a whole window.
    func themed(_ theme: Theme) -> some View { modifier(Themed(theme: theme)) }
}

private struct Themed: ViewModifier {
    let theme: Theme
    @Environment(\.colorScheme) private var scheme
    func body(content: Content) -> some View {
        content
            .type(14).fontDesign(theme.design)
            .controlSize(theme.scale > 1 ? .large : .regular)  // buttons and choices of macOS do not follow the font
            .tint(Color(Theme.accent(theme.tint), theme.colorScheme ?? scheme))
            .environment(\.theme, theme)
            // Not preferredColorScheme: from Light back to Automatic it stays light on a dark Mac.
            .onChange(of: theme.mode, initial: true) {
                NSApp.appearance =
                    theme.mode == .auto ? nil : NSAppearance(named: theme.mode == .dark ? .darkAqua : .aqua)
            }
    }
}
