// ScreenTimeView.swift: the Screen Time screen, and the buttons that choose a day.

import SwiftUI

struct DayPicker: View {
    @Binding var day: Date
    @State private var isOpen = false

    var body: some View {
        ControlGroup {
            Button("Previous day", systemImage: "chevron.left") { move(-1) }
            Button("Next day", systemImage: "chevron.right") { move(1) }.disabled(Calendar.current.isDateInToday(day))
        }
        Button(
            Calendar.current.isDateInToday(day)
                ? "Today" : day.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated)),
            systemImage: "calendar"
        ) { isOpen = true }
        .labelStyle(.titleAndIcon)
        .popover(isPresented: $isOpen, arrowEdge: .bottom) {
            DatePicker("Day", selection: $day, in: ...Date(), displayedComponents: .date).datePickerStyle(.graphical)
                .labelsHidden().padding()
        }
    }

    private func move(_ days: Int) { day = min(Calendar.current.date(byAdding: .day, value: days, to: day)!, Date()) }
}

// MARK: - Screen Time

struct ScreenTimeView: View {
    @ObservedObject var screenTime: ScreenTime
    @ObservedObject var recorder: Recorder
    @State private var day = Date()
    @State private var older: ScreenDay?

    var body: some View {
        let shown = Calendar.current.isDateInToday(day) ? screenTime.today : older
        let rows = shown.map { timeRows($0, blocked: recorder.blocked) } ?? []
        let total = rows.reduce(0) { $0 + $1.seconds }
        Group {
            if rows.isEmpty {
                VStack {
                    HStack {
                        Spacer()
                        DayPicker(day: $day).fixedSize().tint(.primary)
                    }.padding(.horizontal, 28).padding(.top, 14)
                    ContentUnavailableView(
                        "No Screen Time", systemImage: "chart.bar",
                        description: Text("Time is counted only while recording is on.")
                    ).frame(maxHeight: .infinity)
                }
            } else {
                Form {
                    PageHeader {
                        HStack(alignment: .top) {
                            VStack(alignment: .leading, spacing: 2) {
                                BigTime(seconds: total)
                                Text(
                                    recorder.isRecording || !Calendar.current.isDateInToday(day)
                                        ? day.formatted(.dateTime.weekday(.wide).day().month(.wide))
                                        : "Not counting while recording is paused"
                                )
                                .foregroundStyle(Color.quiet)
                            }
                            Spacer()
                            DayPicker(day: $day).fixedSize().tint(.primary).padding(.top, 14)
                        }
                        .type(14)
                    }
                    Section {
                        ForEach(rows) { row in
                            // Click the arrow of an app to see what was open inside it.
                            if let children = row.children {
                                Fold {
                                    ForEach(children) { inside($0) }
                                } name: {
                                    TimeBar(row: row, total: rows[0].seconds)
                                }
                            } else {
                                TimeBar(row: row, total: rows[0].seconds)
                            }
                        }
                    } footer: {
                        Text(
                            "Stops after 2 minutes without a click, scroll or key press, unless a video keeps the screen on. Click an app to see what was open in it. The time of private windows is in there too, under Other and without a name."
                        )
                    }
                }
                .pageStyle()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .navigationTitle("Screen Time")
        .onAppear(perform: load)
        .onReceive(cameBack) { _ in load() }
        // At midnight the day that is shown becomes yesterday, which is read from what was saved.
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged).receive(on: RunLoop.main)) { _ in
            load()
        }
        .onChange(of: screenTime.today?.day) { load() }  // the last minutes of yesterday are saved then
        .onChange(of: dayName(day)) { load() }
        .onChange(of: recorder.store.map(ObjectIdentifier.init)) { load() }
    }

    private func load() {
        screenTime.load()
        older =
            Calendar.current.isDateInToday(day)
            ? nil : (try? recorder.store?.screenDays())?.first { $0.day == dayName(day) }
    }

    private func inside(_ row: TimeRow) -> AnyView {
        let line = LabeledContent {
            Text(spent(row.seconds)).monospacedDigit()
        } label: {
            Text(row.name).lineLimit(2).help(row.name)
            if let note = row.note { Text(note) }
        }
        guard let children = row.children else { return AnyView(line) }
        return AnyView(
            Fold {
                ForEach(children) { inside($0) }
            } name: {
                line
            })
    }
}

/// One app with its time, and a bar compared with the most used one.
struct TimeBar: View {
    let row: TimeRow
    let total: Double

    var body: some View {
        HStack(spacing: 10) {
            PlaceIcon(key: "app " + row.id)
            VStack(alignment: .leading, spacing: 5) {
                HStack {
                    Text(row.name).lineLimit(1)
                    Spacer()
                    Text(spent(row.seconds)).foregroundStyle(Color.quiet).monospacedDigit()
                }
                GeometryReader { space in
                    Capsule().fill(.quaternary)
                    Capsule().fill(.accent).frame(width: max(5, space.size.width * min(row.seconds / max(total, 1), 1)))
                }
                .frame(height: 5).accessibilityHidden(true)
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }
}
