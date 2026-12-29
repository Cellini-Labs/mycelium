// PastQuestions.swift: the questions you asked and their answers, saved with the rest, and the list of them in Ask.

import SwiftUI

/// Never searched, never shown to an AI app, and never something that Ask answers from: an old mistake would prove
/// itself.
/// Only what you said yourself goes to a later question, as your words.
struct SavedAnswer: Codable, Identifiable, Equatable {
    /// Where something is that the answer rests on. When that is deleted, or its app blocked, the answer goes too.
    struct Source: Codable, Equatable {
        enum Kind: String, Codable { case message, moment, visit }
        var kind: Kind
        var id: String  // a keyed mark of a message, the number of a moment, or the place of a visit
        var app: String?
        var date: Date
        var isOnlySeen = false  // looked up for the answer, and not named in it. It counts when its app is blocked.
    }

    var id: Int64 = 0
    var date = Date()
    var question: String
    var text: String
    var lines: [String] = []  // of a whole list
    var writer: String  // the model and its version, or "Mycelium" if no model wrote any of it
    var isChanged = false  // code changed or replaced what the model wrote, such as after a check that failed
    var isGuess = false
    var sources: [Source] = []
    var blocked: Set<String> = []  // when it was saved
    var isRight: Bool?  // what you say of it
    var correction = ""  // in your words, never mixed with the text
    var corrected: Date?  // when you wrote that
    var choice: ClaudeChoice?  // what Claude or GPT could read for it. Nil if that is not known.
    var chosen: String?  // who was chosen to answer: "claude", "gpt" or "mac". Nil is from before there was GPT.
    var told: String?  // `question` is something you said, and this is the question it was about

    /// Nil for a question back to you, and for an error.
    init?(_ answer: Answer, blocked: Set<String>) {
        guard answer.choices.isEmpty, !answer.headline.isEmpty, !answer.headline.hasPrefix("That did not work.") else {
            return nil
        }
        (question, text, isGuess, told, choice, chosen, self.blocked) = (
            answer.question, answer.headline, answer.isGuess, answer.told, answer.choice, answer.chosen, blocked
        )
        lines =
            answer.groups.flatMap { group in
                ["\(group.name): \(group.items.count)"] + group.items.map { "- \($0.title), \($0.when)" }
            }
            + (answer.table?.lines ?? [])
            + (answer.opinion.isEmpty ? [] : ["\(answer.model)'s opinion: " + answer.opinion])
        let isByModel = !answer.isByRules && !answer.written.isEmpty
        writer =
            !isByModel
            ? "Mycelium"
            : [
                "Claude": "Claude (\(answer.sent?.way.model.rawValue ?? claudeModel))", "GPT": "GPT (\(gptModel))",
                "Qwen": "Qwen3.5 9B",
            ][answer.model] ?? answer.model
        isChanged =
            isByModel && (answer.isChanged || answer.headline != answer.written.map(\.text).joined(separator: " "))
        var known: Set<String> = []
        let named =
            answer.picked + answer.grounds + answer.held + answer.groups.flatMap(\.items)
            + (answer.table.map { ($0.rows + $0.unclear + $0.unlikely).compactMap(\.evidence) } ?? [])
        for (place, item) in (named + answer.seen).enumerated() where known.insert(item.id).inserted {
            var source: Source =
                switch item.source {
                case .message(_, let id): Source(kind: .message, id: "\(id)", app: nil, date: item.date)
                case .page(let hit):
                    Source(
                        kind: .moment, id: "\(hit.moments.first?.id ?? 0)", app: hit.moments.first?.capture.bundleID,
                        date: hit.moments.first?.capture.date ?? item.date)
                case .video(let video):
                    Source(
                        kind: .visit, id: video.visits.first?.place ?? "", app: video.visits.first?.app, date: item.date
                    )
                case .place(let place), .search(let place):
                    Source(
                        kind: .visit, id: place, app: place.hasPrefix("app ") ? String(place.dropFirst(4)) : nil,
                        date: item.date)
                }
            source.isOnlySeen = place >= named.count
            sources.append(source)
        }
    }

    /// Stands in the list for one that cannot be read any more.
    init(damaged id: Int64) {
        (self.id, question, text, writer) = (
            id, "This answer is damaged", "It can't be read any more. You can delete it.", ""
        )
    }

    var isDamaged: Bool { writer.isEmpty }

    /// If it is not known which app a source is from, such as which browser, or if there is no source, any app that you
    /// blocked since then counts.
    func isHidden(_ blocked: Set<String>) -> Bool {
        let isNew = !blocked.isSubset(of: self.blocked)
        return !isDamaged && (sources.isEmpty ? isNew : sources.contains { $0.app.map(blocked.contains) ?? isNew })
    }
}

/// Something you said, such as "Bo also got in", and the question it was about.
struct Statement: Equatable { var about: String, words: String, date: Date? }  // no date: said just now

/// What you said about the same thing as this question, or as the one before it if this one names nothing. The newest
/// first. What you said after Claude had read mail, AI talks or lists beside a chat can come from there, so it stays
/// here while that switch is off.
/// What you said while one company answered never goes to another. What you said while this Mac answered needs every
/// yes.
func statements(for text: String, earlier: [Answer], in saved: [SavedAnswer], sending: ClaudeChoice) -> [Statement] {
    func mayGo(_ one: SavedAnswer) -> Bool {
        let from = one.chosen ?? one.choice?.maker.rawValue ?? OnlineAI.claude.rawValue
        return (from == "mac" || from == sending.maker.rawValue)
            && (sending.sendsMail || one.choice?.sendsMail == false)
            && (sending.sendsLists == true || one.choice.map { $0.sendsLists != true } == true)
    }

    func words(_ text: String) -> Set<String> { Set(whatItIsAbout(text).map(Library.stem)) }
    guard let wanted = ([text] + earlier.reversed().map(\.question)).lazy.map(words).first(where: { !$0.isEmpty })
    else { return [] }
    let all = saved.filter(mayGo).compactMap { one -> Statement? in
        if !one.correction.isEmpty {
            return Statement(about: one.told ?? one.question, words: one.correction, date: one.corrected ?? one.date)
        }
        return one.told.map { Statement(about: $0, words: one.question, date: one.date) }
    }
    // One word in common is not enough, unless the question has only that one.
    let fits = all.filter { words($0.about + " " + $0.words).intersection(wanted).count >= min(2, wanted.count) }
    return Array(
        fits.enumerated().sorted { ($0.element.date!, $1.offset) > ($1.element.date!, $0.offset) }.map(\.element)
            .prefix(10))
}

struct PastQuestions: View {
    let store: Store?
    let blocked: Set<String>
    let didDelete: (Int64?) -> Void  // nil is all of them
    @Environment(\.dismiss) private var dismiss
    @State private var all: [SavedAnswer]?
    @State private var opened: Int64?
    @State private var draft = ""
    @State private var problem: String?
    @State private var askingToClear = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                Text("Past questions").type(26, .bold)
                Spacer()
                if all?.isEmpty == false { Button("Delete All…", role: .destructive) { askingToClear = true } }
                Button("Done") { dismiss() }.keyboardShortcut(.cancelAction)
            }
            .padding(20)
            if let problem { Warning(problem).padding(.horizontal, 20).padding(.bottom, 10) }
            if store == nil {
                ContentUnavailableView(
                    "Your Data Could Not Be Opened", systemImage: "exclamationmark.triangle",
                    description: Text("So your past questions can't be shown now. The top of the main window says why.")
                ).frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let all, all.isEmpty, problem == nil {
                ContentUnavailableView(
                    "No questions yet", systemImage: "clock",
                    description: Text("What you ask is saved here, encrypted, on this Mac.")
                ).frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let all {
                List(all) { row($0) }.scrollContentBackground(.hidden)
                Text(
                    "If something that an answer rests on is deleted, or its app is blocked, the answer goes too, with what you wrote about it."
                ).type(12).foregroundStyle(Color.quiet).padding(20)
            } else {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(width: 720, height: 560)
        .task { load() }
        .confirmationDialog("Delete all past questions?", isPresented: $askingToClear) {
            Button("Delete All Past Questions", role: .destructive) { delete(nil) }
        } message: {
            Text(
                "This deletes the questions, the answers and your corrections. They also leave the open conversation and “What was asked”. It cannot be undone. Nothing else that was saved is deleted."
            )
        }
    }

    private func load() {
        guard let store else { return }
        do { all = try store.savedAnswers(hiding: blocked) } catch {
            (all, problem) = (all ?? [], error.localizedDescription)
        }
    }

    private func delete(_ id: Int64?) {
        change { try $0.deleteAnswers(id) }
        if problem == nil { didDelete(id) }
    }

    private func change(_ body: (Store) throws -> Void) {
        guard let store else { return }
        do {
            try body(store)
            problem = nil
        } catch { problem = "That did not work. \(error.localizedDescription)" }
        load()
    }

    @ViewBuilder private func row(_ one: SavedAnswer) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Button {
                (opened, draft) = (opened == one.id ? nil : one.id, one.correction)
            } label: {
                HStack(alignment: .firstTextBaseline) {
                    Text(one.question).type(15, .medium).multilineTextAlignment(.leading)
                    Spacer()
                    if let isRight = one.isRight {
                        Image(systemName: isRight ? "checkmark" : "xmark").foregroundStyle(Color.quiet)
                            .accessibilityLabel(isRight ? "You said it is right" : "You said it is wrong")
                    }
                    Text(dayAndTime(one.date)).type(12).foregroundStyle(Color.quiet)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(RowButton()).accessibilityHint(opened == one.id ? "Hides the answer" : "Shows the answer")
            if opened == one.id {
                Text(([one.text] + one.lines).joined(separator: "\n")).type(15).textSelection(.enabled).fixedSize(
                    horizontal: false, vertical: true)
                if !one.isDamaged {
                    Text(
                        "Written by \(one.writer)" + (one.isChanged ? ", and changed by Mycelium's checks" : "")
                            + (one.isGuess ? ". A guess" : "") + "."
                    ).type(12).foregroundStyle(Color.quiet)
                }
                HStack {
                    if !one.isDamaged {
                        Button("Right", systemImage: one.isRight == true ? "checkmark.circle.fill" : "checkmark.circle")
                        { mark(one, one.isRight == true ? nil : true) }
                        Button("Wrong", systemImage: one.isRight == false ? "xmark.circle.fill" : "xmark.circle") {
                            mark(one, one.isRight == false ? nil : false)
                        }
                    }
                    Spacer()
                    Button("Delete", systemImage: "trash", role: .destructive) { delete(one.id) }
                }
                if let told = one.told {
                    Text("You said this about “\(told)”. Ask keeps it as your own words.").type(12).foregroundStyle(
                        Color.quiet)
                }
                if !one.isDamaged {
                    HStack(alignment: .firstTextBaseline) {
                        TextField(
                            "The right answer", text: $draft,
                            prompt: Text("Write the right answer. Ask will use it as your words"), axis: .vertical
                        ).lineLimit(1...5)
                        Button("Save") {
                            change {
                                var new = one
                                new.correction = draft.trimmingCharacters(in: .whitespacesAndNewlines)
                                new.corrected = Date()
                                try $0.update(new)
                            }
                        }
                        .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines) == one.correction)
                    }
                }
            }
        }
        .padding(.vertical, 6)
    }

    private func mark(_ one: SavedAnswer, _ isRight: Bool?) {
        change {
            var new = one
            new.isRight = isRight
            try $0.update(new)
        }
    }
}
