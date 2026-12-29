// LookSettings.swift: the part of Settings where the app is made your own. Every choice shows at once, in the whole
// window.

import SwiftUI

struct LookSettings: View {
    @AppStorage("theme") private var theme = Theme()
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Section(named: "Appearance") {
            Picker("Light or dark", selection: $theme.mode) {
                ForEach(Theme.Mode.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }.pickerStyle(.segmented)
            choices("Background", Theme.Background.allCases, chosen: $theme.background) { one in
                RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color(Theme.page(one), scheme))
                    .overlay(alignment: .topLeading) {
                        VStack(alignment: .leading, spacing: 5) {
                            Capsule().fill(.accent).frame(width: 26, height: 6)
                            RoundedRectangle(cornerRadius: 4, style: .continuous).fill(Color(Theme.raised(one), scheme))
                        }
                        .padding(9)
                    }
                    .overlay {
                        RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(.primary.opacity(0.15))
                    }
                    .frame(width: 84, height: 54)
            }
            choices("Colour", Theme.Tint.allCases, chosen: $theme.tint, showsName: false) { one in
                Circle().fill(Color(Theme.accent(one), scheme)).frame(width: 24, height: 24)
            }
        }
        Section(named: "Text") {
            choices("Font", Theme.Typeface.allCases, chosen: $theme.typeface) { one in
                Text("Ag").font(.system(size: 28, weight: .semibold, design: Theme.design(one))).fontDesign(
                    Theme.design(one)
                ).frame(width: 66, height: 46)
            }
            Picker("Size", selection: $theme.size) {
                ForEach(Theme.Size.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }.pickerStyle(.segmented)
        }
        Section(named: "Screens") {
            Picker("Open Mycelium with", selection: $theme.first) {
                ForEach(theme.screens.filter { $0 != .settings }, id: \.self) { Text($0.name).tag($0) }
            }
            ForEach(Screen.allCases.filter(\.canHide), id: \.self) { screen in
                Toggle(
                    "Show \(screen.name)",
                    isOn: Binding {
                        !theme.hidden.contains(screen)
                    } set: { isShown in
                        if isShown { theme.hidden.remove(screen) } else { theme.hidden.insert(screen) }
                        if theme.hidden.contains(theme.first) { theme.first = .home }
                    })
            }
            Text(
                "A screen you hide only leaves the top of the window. Nothing in it is deleted, and recording does not change."
            ).type(12).foregroundStyle(Color.quiet)
        }
        if theme != Theme() { Button("Back to the Standard Look") { theme = Theme() } }
    }

    /// Things to pick from by how they look, with a ring around the chosen one.
    private func choices<Choice: Hashable & RawRepresentable>(
        _ name: String, _ all: [Choice], chosen: Binding<Choice>, showsName: Bool = true,
        @ViewBuilder picture: @escaping (Choice) -> some View
    ) -> some View where Choice.RawValue == String {
        LabeledContent {
            HStack(spacing: showsName ? 10 : 6) {
                ForEach(all, id: \.self) { one in
                    let isChosen = chosen.wrappedValue == one
                    Button {
                        chosen.wrappedValue = one
                    } label: {
                        VStack(spacing: 4) {
                            picture(one).padding(3).overlay {
                                RoundedRectangle(
                                    cornerRadius: showsName ? 12 : 15, style: showsName ? .continuous : .circular
                                ).strokeBorder(
                                    isChosen ? AnyShapeStyle(Paint.strong) : AnyShapeStyle(.clear), lineWidth: 2)
                            }
                            if showsName {
                                Text(one.rawValue).type(12, isChosen ? .semibold : .regular).foregroundStyle(
                                    isChosen ? Color.primary : .quiet)
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).help(one.rawValue).accessibilityLabel("\(name): \(one.rawValue)")
                    .accessibilityAddTraits(isChosen ? .isSelected : [])
                }
            }
        } label: {
            Text(name)
            if !showsName { Text(chosen.wrappedValue.rawValue) }
        }
    }
}
