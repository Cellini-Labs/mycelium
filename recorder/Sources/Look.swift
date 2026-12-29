// Look.swift: the small pieces that every screen shares: round initials, app and website icons, labels and dates.
// Everything else is a standard macOS control, so it follows the Mac's own look, colours and text sizes.

import SwiftUI

let cameBack = NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)

/// A person's initials, as in Contacts. The colour always stays the same for the same name.
struct Avatar: View {
    let name: String
    var isGroup = false
    var size: CGFloat = 36

    var body: some View {
        ZStack {
            Circle().fill(color.gradient)
            if isGroup || initials.isEmpty {
                Image(systemName: isGroup ? "person.2.fill" : "person.fill").font(.system(size: size * 0.4))
            } else {
                Text(initials).font(.system(size: size * 0.4, weight: .medium, design: .rounded))
            }
        }
        .foregroundStyle(.white)
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }

    private var initials: String {
        let words = name.split { !$0.isLetter && !$0.isNumber }.filter { $0.first!.isLetter }
        return ([words.first] + [words.count > 1 ? words.last : nil]).compactMap { $0?.first.map(String.init) }.joined()
            .uppercased()
    }

    private var color: Color {
        let colors: [Color] = [.blue, .teal, .indigo, .orange, .brown, .green, .red, .gray]
        return colors[name.unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) & 0xFFFF } % colors.count]
    }
}

extension Category {
    var symbol: String {
        switch self {
        case .games: "gamecontroller.fill"
        case .productivity: "briefcase.fill"
        case .social: "bubble.left.and.bubble.right.fill"
        case .video: "play.fill"
        case .learning: "graduationcap.fill"
        case .news: "newspaper.fill"
        case .shopping: "bag.fill"
        case .web: "magnifyingglass"
        case .other: "globe"
        }
    }

    /// Nine colours that stay apart next to each other, a little lighter in Dark Mode.
    var color: Color {
        switch self {
        case .games: Color(light: 0x4C9A45, dark: 0x6DB866)
        case .productivity: Color(light: 0x2F69D9, dark: 0x5E90F2)
        case .social: Color(light: 0xE0672B, dark: 0xF08A54)
        case .video: Color(light: 0xCB3A55, dark: 0xE86A80)
        case .learning: Color(light: 0x11878A, dark: 0x3FB3B3)
        case .news: Color(light: 0x7B6452, dark: 0xB0967F)
        case .shopping: Color(light: 0xB98A10, dark: 0xDDB13E)
        case .web: Color(light: 0x64789B, dark: 0x93A6C8)
        case .other: Color(light: 0x85858A, dark: 0x9A9AA0)
        }
    }
}

extension Color {
    init(light: UInt32, dark: UInt32) {
        self.init(
            nsColor: NSColor(name: nil) { look in
                let hex = look.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
                return NSColor(
                    srgbRed: Double(hex >> 16) / 255, green: Double(hex >> 8 & 255) / 255,
                    blue: Double(hex & 255) / 255, alpha: 1)
            })
    }
}

/// The four kinds of motion in this app. Each one is short and shows where something came from or went.
enum Motion {
    static let open = Animation.spring(duration: 0.38, bounce: 0.12)  // something opens or closes
    static let move = Animation.spring(duration: 0.5, bounce: 0)  // something goes to another place
    static let touch = Animation.easeOut(duration: 0.14)  // under the mouse

    /// One after the other
    static func inOrder(_ part: Double, over time: Double = 0.55) -> Animation { open.delay(part * time) }
}

/// The real icon of an app. A website gets a tile for its category, as in System Settings.
struct PlaceIcon: View {
    let key: String  // see placeKey
    var category: Category?
    var size: CGFloat = 28

    var body: some View {
        Group {
            if key.hasPrefix("app "),
                let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: String(key.dropFirst(4)))
            {
                Image(nsImage: NSWorkspace.shared.icon(forFile: app.path)).resizable()
            } else if key.hasPrefix("app ") {
                tile("macwindow", .gray)
            } else {
                let category = category ?? Place(key: key, name: key).category
                tile(category.symbol, category.color)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }

    private func tile(_ symbol: String, _ color: Color) -> some View {
        RoundedRectangle(cornerRadius: size * 0.24, style: .continuous).fill(color.gradient)
            .overlay {
                Image(systemName: symbol).font(.system(size: size * 0.42, weight: .medium)).foregroundStyle(.white)
            }
            .padding(size * 0.08)  // app icons have the same empty edge
    }
}

struct TopicIcon: View {
    var size: CGFloat = 28

    var body: some View {
        RoundedRectangle(cornerRadius: size * 0.24, style: .continuous).fill(Color.purple.gradient)
            .overlay {
                Image(systemName: "tag.fill").font(.system(size: size * 0.42, weight: .medium)).foregroundStyle(.white)
            }
            .padding(size * 0.08)
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

/// Something is wrong. The symbol has the colour, and the words stay easy to read.
struct Warning: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Label {
            Text(text).foregroundStyle(.primary).fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
        }
    }
}

/// For VoiceOver, when something new is on the screen that you did not go to yourself.
@MainActor func announce(_ text: String) { AccessibilityNotification.Announcement(text).post() }

/// Something is under the mouse. A button that can't be pressed does not react.
private struct Pointed<Content: View>: View {
    @ViewBuilder let content: (Bool) -> Content
    @State private var isOver = false
    @Environment(\.isEnabled) private var isEnabled
    var body: some View {
        content(isOver && isEnabled).onHover { isOver = $0 }.pointerStyle(isEnabled ? .link : nil).animation(
            Motion.touch, value: isOver)
    }
}

/// A small button on the page. It has a shape of its own, because coloured words alone don't look like something to
/// click.
struct AccentLink: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: 14, style: .circular)  // a long name can need two lines
        Pointed { isOver in
            configuration.label.foregroundStyle(isEnabled ? AnyShapeStyle(Paint.strong) : AnyShapeStyle(Color.quiet))
                .multilineTextAlignment(.leading)
                .padding(.horizontal, 12).padding(.vertical, 5).frame(minHeight: 28)
                .background(.raised, in: shape).overlay {
                    shape.strokeBorder(isOver ? AnyShapeStyle(Paint.strong) : AnyShapeStyle(.primary.opacity(0.14)))
                }
                .opacity(configuration.isPressed || !isEnabled ? 0.6 : 1).contentShape(shape)
        }
    }
}

/// A menu that says what is chosen now, with an arrow. The label is a ChoiceName.
extension View {
    func choiceMenu() -> some View { menuStyle(.button).buttonStyle(AccentLink()).menuIndicator(.hidden) }
}

struct ChoiceName: View {
    let name: String
    var symbol: String?
    var body: some View {
        HStack(spacing: 6) {
            if let symbol { Image(systemName: symbol).accessibilityHidden(true) }
            Text(name).lineLimit(1)
            Image(systemName: "chevron.down").type(11, .semibold).accessibilityHidden(true)
        }
    }
}

/// A whole row that you can click. It lights up under the mouse, a little wider than its words.
struct RowButton: ButtonStyle {
    var wider = 8.0, radius = 8.0
    func makeBody(configuration: Configuration) -> some View {
        Pointed { isOver in
            configuration.label.contentShape(Rectangle())
                .overlay {
                    RoundedRectangle(cornerRadius: radius, style: .continuous).fill(
                        .primary.opacity(configuration.isPressed ? 0.14 : isOver ? 0.08 : 0)
                    ).padding(.horizontal, -wider).padding(.vertical, wider > 0 ? -3 : 0).allowsHitTesting(false)
                }
        }
    }
}

/// A symbol without words, with enough room around it to hit.
struct IconButton: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    func makeBody(configuration: Configuration) -> some View {
        Pointed { isOver in
            configuration.label.foregroundStyle(isOver ? Color.primary : .quiet).frame(width: 28, height: 28)
                .background(.primary.opacity(configuration.isPressed ? 0.18 : isOver ? 0.1 : 0), in: Circle()).opacity(
                    isEnabled ? 1 : 0.4
                ).contentShape(Circle())
        }
    }
}

/// Only what is on has the strong colour. The buttons around it stay quiet.
struct AccentSwitch: ToggleStyle {
    @Environment(\.theme) private var theme
    @Environment(\.colorScheme) private var scheme
    func makeBody(configuration: Configuration) -> some View {
        Toggle(isOn: configuration.$isOn) { configuration.label }.toggleStyle(.switch).tint(
            Color(Theme.accent(theme.tint), scheme))
    }
}

/// Says that something was found and not confirmed. Nothing that the app worked out is shown without it.
struct PossiblyLabel: View {
    var body: some View {
        Text("Possibly").type(12).foregroundStyle(Color.quiet)
            .padding(.horizontal, 7).padding(.vertical, 2)
            .background(.quaternary, in: Capsule())
            .help("Found in your messages and not confirmed by you")
    }
}

/// Says that an AI put it into the topic, and that nothing in its words says so.
struct SortedByAILabel: View {
    var body: some View {
        Text("sorted by AI").type(12).foregroundStyle(Color.quiet).fixedSize()
            .padding(.horizontal, 7).padding(.vertical, 2)
            .background(.quaternary, in: Capsule())
            .help(
                "An AI put this into the topic: Claude online if you turned that on, or one on this Mac. If that is wrong, change it in Websites and Apps"
            )
    }
}

/// A day as a small calendar page.
struct DayTile: View {
    let date: Date

    var body: some View {
        VStack(spacing: 0) {
            Text(date.formatted(.dateTime.month(.abbreviated))).type(12, .semibold).foregroundStyle(.accent).textCase(
                .uppercase)
            Text(date.formatted(.dateTime.day())).type(15, .medium).monospacedDigit()
        }
        .frame(width: 40, height: 40)
        .background(.quinary, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        .accessibilityHidden(true)
    }
}

/// "2 hours ago", and after a week "12 Dec". The year is shown only if it is another one.
func ago(_ date: Date, now: Date = Date()) -> String {
    if now.timeIntervalSince(date) < 60 { return "just now" }
    if now.timeIntervalSince(date) < 6 * 86_400 { return date.formatted(.relative(presentation: .named)) }
    return dayAndMonth(date, now: now)
}

func dayAndMonth(_ date: Date, now: Date = Date()) -> String {
    let isThisYear = Calendar.current.isDate(date, equalTo: now, toGranularity: .year)
    return date.formatted(isThisYear ? .dateTime.day().month(.abbreviated) : .dateTime.day().month(.abbreviated).year())
}

/// "12 Dec at 14:05".
func dayAndTime(_ date: Date) -> String {
    "\(dayAndMonth(date)) at \(date.formatted(date: .omitted, time: .shortened))"
}

/// "1h 30m", "21m", and seconds only below a minute.
func spent(_ seconds: Double) -> String {
    let minutes = Int(seconds / 60)
    if minutes >= 60 { return minutes % 60 == 0 ? "\(minutes / 60)h" : "\(minutes / 60)h \(minutes % 60)m" }
    return minutes > 0 ? "\(minutes)m" : "\(Int(seconds))s"
}

/// "Today", "Tomorrow", "Sunday", and after a week "Sun 12 Jan". With the time, if there is one.
func dayText(_ date: Date, hasTime: Bool, now: Date = Date()) -> String {
    let calendar = Calendar.current
    let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: date))
        .day!
    let day =
        switch days {
        case 0: "Today"
        case 1: "Tomorrow"
        case 2...6: date.formatted(.dateTime.weekday(.wide))
        default: date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))
        }
    return hasTime ? "\(day) at \(date.formatted(date: .omitted, time: .shortened))" : day
}

/// The name of a section in Settings. macOS makes the first one below a PageHeader small and grey, and the others not.
struct SectionName: View {
    let name: String
    var body: some View {
        Text(name).type(15, .semibold).foregroundStyle(.primary).padding(.top, 6).accessibilityAddTraits(.isHeader)
    }
}

extension Section where Parent == SectionName, Content: View, Footer == EmptyView {
    init(named name: String, @ViewBuilder content: () -> Content) {
        self.init(content: content) { SectionName(name: name) }
    }
}

/// The name of a group in a list. As a row, because macOS puts a list's own headers on a white or grey band.
struct ListName: View {
    let name: String
    init(_ name: String) { self.name = name }
    var body: some View {
        Text(name).type(12, .semibold).foregroundStyle(Color.quiet).padding(.top, 10).listRowSeparator(.hidden)
            .selectionDisabled().accessibilityAddTraits(.isHeader)
    }
}

/// A row that unfolds. All of it is one button, as wide as the page, with the arrow at its end. macOS opens a line only
/// at a tiny arrow.
struct Fold<Name: View, Content: View>: View {
    var isOnPage = false  // it needs a surface of its own there. A row of Settings has one.
    @ViewBuilder let content: () -> Content
    @ViewBuilder let name: () -> Name
    @State private var isOpen = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        // Two views side by side, so that each thing inside becomes a row of its own in Settings.
        Button {
            withAnimation(reduceMotion ? nil : Motion.open) { isOpen.toggle() }
        } label: {
            HStack(spacing: 12) {
                name().frame(maxWidth: .infinity, alignment: .leading).multilineTextAlignment(.leading)
                Image(systemName: "chevron.down").type(13, .semibold).foregroundStyle(.primary).rotationEffect(
                    .degrees(isOpen ? 180 : 0)
                )
                .frame(width: 26, height: 26).background(.quaternary, in: Circle()).accessibilityHidden(true)
            }
            .padding(.horizontal, isOnPage ? 14 : 0).padding(.vertical, isOnPage ? 7 : 0).frame(
                minHeight: isOnPage ? 40 : 30
            )
            .background(
                isOnPage ? AnyShapeStyle(.raised) : AnyShapeStyle(.clear),
                in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(RowButton(wider: isOnPage ? 0 : 8, radius: 10)).accessibilityValue(isOpen ? "Open" : "Closed")
        if isOpen { content().padding(.leading, isOnPage ? 0 : 16) }
    }
}

extension Fold where Name == Text {
    init(_ name: String, isOnPage: Bool = false, @ViewBuilder content: @escaping () -> Content) {
        self.init(isOnPage: isOnPage, content: content) { Text(name) }
    }
}

/// The company behind Mycelium: its axolotl, and its name in the app's own letters. The file is black, and takes the
/// color of the text around it.
struct ByCelliniLabs: View {
    static let axolotl = Bundle.main.url(forResource: "CelliniLabs", withExtension: "svg").flatMap(
        NSImage.init(contentsOf:))

    var body: some View {
        HStack(spacing: 7) {
            Text("by")
            if let axolotl = Self.axolotl {
                Image(nsImage: axolotl).renderingMode(.template).resizable().scaledToFit().frame(height: 36)
            }  // about 22 of it are the animal
            Text("Cellini Labs").fontWeight(.semibold)
        }
        .type(14).accessibilityElement(children: .ignore).accessibilityLabel("by Cellini Labs")
    }
}

/// The standard window, with the line above.
@MainActor func showAbout() {
    func text(_ text: String, _ weight: NSFont.Weight) -> NSAttributedString {
        .init(
            string: text,
            attributes: [.font: NSFont.systemFont(ofSize: 13, weight: weight), .foregroundColor: NSColor.labelColor])
    }
    let words = NSMutableAttributedString(attributedString: text("by ", .regular))
    if let axolotl = ByCelliniLabs.axolotl {
        let picture = NSTextAttachment()
        // Drawn each time, so it is black in light mode and white in dark mode.
        picture.image = NSImage(size: NSSize(width: 34, height: 34), flipped: false) { box in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            context.beginTransparencyLayer(auxiliaryInfo: nil)
            axolotl.draw(in: box)
            NSColor.labelColor.set()
            box.fill(using: .sourceIn)
            context.endTransparencyLayer()
            return true
        }
        picture.bounds = NSRect(x: 0, y: -12, width: 34, height: 34)  // its middle beside the middle of the letters
        words.append(NSAttributedString(attachment: picture))
    }
    words.append(text(" Cellini Labs", .semibold))
    let middle = NSMutableParagraphStyle()
    middle.alignment = .center
    words.addAttribute(.paragraphStyle, value: middle, range: NSRange(location: 0, length: words.length))
    NSApp.activate()
    NSApp.orderFrontStandardAboutPanel(options: [.credits: words])
}

/// The top of a page, on the page itself instead of in a box.
struct PageHeader<Content: View>: View {
    @ViewBuilder let content: Content
    var body: some View {
        Section {
        } header: {
            content.textCase(nil).foregroundStyle(.primary).fontWeight(nil).frame(
                maxWidth: .infinity, alignment: .leading
            ).padding(.bottom, 4)
        }
    }
}

extension View {
    /// The page of one thing: a standard grouped form that does not get too wide to read.
    func pageStyle() -> some View {
        formStyle(.grouped).scrollContentBackground(.hidden).frame(maxWidth: 680).frame(maxWidth: .infinity)
    }
}
