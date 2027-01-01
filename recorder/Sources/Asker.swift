// The conversation in Ask: a question, its answer, and what comes next.

import Foundation
import Synchronization

// MARK: - The conversation

private func isThanks(_ text: String) -> Bool {
    has("^\\W*((ok(ay)?|k|cool|nice|great|good|perfect|thanks?|thank you|thx|ty|lol|haha|bro|man|got it)\\W*)+$", text)
}

/// Reads what was typed as part of the conversation, and answers it. `person` is the answer to "Who do you mean?". With
/// `sending`, `step` is Claude, and it gets no more than that.
func reply(
    to text: String, person: Person? = nil, earlier: [Answer], store: Store, memory: PeopleMemory, blocked: Set<String>,
    think: @escaping Think, step: Step? = nil, isRefused: () -> Bool = { false }, isStrong: Bool,
    sending: ClaudeChoice? = nil, pictures: PictureReader? = nil, now: Date = Date(), tell: (String) -> Void = { _ in }
) async throws -> Answer {
    // Claude draws what is connected by itself. Only the tree of this Mac has to be named.
    let namesTree = has("\\b(as|in|into) (a|the) (tree|mind ?map)\\b", text)
    // "Show me that as a tree" is the last answer again.
    if sending == nil ? asksForTree(text) : namesTree, var last = earlier.last, last.hasConnections,
        case let read = readQuestion(text, people: memory.people, now: now), read.topic.isEmpty, read.people.isEmpty,
        read.period == nil
    {
        (last.id, last.question) = (UUID(), text)
        last.read?.text += " as a tree"
        return last
    }
    // "Show me in a list" is the same people, each as sure as before. Asked again, Claude finds others and is sure of
    // other ones.
    if sending != nil, person == nil, onlyAnotherForm(text), var again = earlier.last, again.table?.form == .rows,
        !again.table!.rows.isEmpty
    {
        (again.id, again.question, again.saved, again.sent, again.talk, again.told, again.readings) = (
            UUID(), text, nil, nil, nil, nil, []
        )
        if has("\\b(table|spreadsheet|columns?|csv)\\b", text) { again.table!.form = .table }
        return again
    }
    let last = earlier.last { $0.read != nil && $0.choices.isEmpty }?.read
    var question = readQuestion(text, people: memory.people, last: last, now: now)
    // Qwen looks things up by itself. Pictures and trees are found by fixed rules, and so is "Who do you mean?".
    var didStop = false
    var hasFound = false
    var taken: String?
    if step != nil, person == nil {
        let library = try Library(store: store, memory: memory, blocked: blocked, now: now)
        // Two people of one name: only if just one of them ever wrote about it, that one is meant. Else you are asked.
        if !question.choices.isEmpty, !question.isAnyone,
            let one = library.onlyOne(of: question.choices, about: question.topic)
        {
            (question.people, question.choices) = ([one], [])
            taken = "I took this as \(one.name)."
        }
        // A model miscounts, and code doesn't. Nothing of it is sent.
        if let asked = askedCount(question), var answer = library.countedMessages(asked, question) {
            if let taken { answer.notes.append(taken) }
            return answer
        }
        // What is known, and what you corrected, comes before what is read again.
        if question.isDirect, question.people.count == 1, !question.isGuess, sending == nil || !question.isFollowUp,
            isPlainFact(question), !has("\\b(and|how (many|long))\\b", text),
            let known = knownFact(
                question, library.messages(with: question.people[0]), hiding: blocked.union(alwaysBlocked), now: now)
        {
            var answer = Answer(
                question: text, headline: known.text, isByRules: true, people: question.people, read: question)
            answer.written = [Written(text: known.text, messages: known.source.map { [$0.message.id] } ?? [])]
            answer.picked = known.source.map { [messageEvidence($0)] } ?? []
            answer.notes = taken.map { [$0] } ?? []
            return answer
        }
        // Nothing to judge from, and Qwen would need half a minute to say so.
        if sending == nil, let two = askedView(question), library.view(of: two.of, about: two.about).isEmpty {
            return library.plainView(question, of: two.of, about: two.about)
        }
        // It stays there until the answer comes.
        if sending == nil, let found = library.foundSoFar(question) {
            tell(found)
            hasFound = true
        }
    }
    func say(_ text: String) { if !hasFound { tell(text) } }

    /// The fixed rules, and the model on this Mac writes.
    func onThisMac(hasLookups: Bool = false) async throws -> Answer {
        // The last answer again, and never a picture that has nothing to do with it.
        if sending != nil, person == nil, wantsSameList(text), var again = earlier.last {
            let items = again.groups.isEmpty ? again.picked : again.groups.flatMap(\.items)
            guard again.table != nil || !items.isEmpty else {
                return Answer(
                    question: text, headline: "I can't make a list of that without \(sending!.maker.name).",
                    isByRules: true)
            }
            if again.table == nil, !again.isList {
                (again.groups, again.isList) = (
                    again.groups.isEmpty
                        ? [AnswerGroup(name: "From the last answer", symbol: "list.bullet", items: items)]
                        : again.groups, true
                )
            }
            (again.id, again.question, again.headline, again.written, again.picked) = (
                UUID(), text, "Here is the last answer as a list.", [], []
            )
            (again.details, again.lookedAt) = ([], [])
            (again.notes, again.footer, again.sent, again.talk, again.isByRules, again.isGuess, again.model) = (
                [], "", nil, nil, true, false, "Apple's AI"
            )
            (again.readings, again.told, again.opinion, again.held) = ([], nil, "", [])
            return again
        }
        // The rules already know who "she" is, and the writer gets the conversation.
        if isStrong, question.people.isEmpty || question.isGuess || earlier.last?.isFromPages == true {
            guard let whole = await standalone(text, earlier: earlier, think: think) else {
                return Answer(question: text, headline: "OK. Ask me anything else.")
            }
            question = readQuestion(whole, people: memory.people, last: last, now: now)
        }
        if let person { (question.people, question.choices) = ([person], []) }
        var result = try await answer(
            question, earlier: earlier, store: store, memory: memory, blocked: blocked, think: think,
            hasLookups: hasLookups, isStrong: isStrong, now: now)
        result.question = text
        if let taken { result.notes.append(taken) }
        return result
    }
    // Only this Mac can show a saved picture or its tree. If it has none for this, that is no answer yet: Claude looks
    // too.
    // "The video where he explains forks" is asked by what it says, which these rules don't read: they would show any
    // video.
    let wantsWords = pictures != nil && asksInPictures(text)
    let isForMac = question.wantsTree || wantsToSee(text) != nil && !wantsWords
    let asRead = question
    if step != nil, person == nil, sending != nil,
        namesTree
            || wantsToSee(text) != nil && !wantsWords && !question.isFollowUp
                && !has("\\b(where|about|explain\\w*|says?|said|talk\\w*)\\b", text)
    {
        let found = try await onThisMac()
        if namesTree ? !found.groups.isEmpty : found.isByRules && found.picked.contains(where: { $0.picture != nil }) {
            return found
        }
        question = asRead
        try Task.checkCancellation()
    }
    // Most questions are answered by one chat or page, and Qwen reads that in a third of the time that its lookups
    // take. They come if it isn't there.
    // At once if the quick way was often wrong: see `needsLookups`. And only what it is sure of counts.
    if sending == nil, step != nil, person == nil, !isForMac, !question.isGuess, !question.isFollowUp,
        question.choices.isEmpty, question.people.count < 2, earlier.last?.isFromPages != true, !isThanks(text),
        !needsLookups(text), askedMusic(question) == nil
    {
        let quick = try await onThisMac(hasLookups: true)
        if isSure(quick) { return quick }
        question = asRead
        try Task.checkCancellation()
    }
    // With the person you picked, Claude can answer too, if it may read chats.
    if let person, sending?.sendsChats == true { (question.people, question.choices) = ([person], []) }
    if let step, person == nil || sending?.sendsChats == true, question.choices.isEmpty || question.isAnyone,
        sending != nil || !isForMac, !isThanks(text)
    {
        // Neither a name that only the chats know nor an older answer made on this Mac from what stays here may go out.
        var asked = question
        let before = sending?.leftOut == nil ? earlier : earlier.filter { $0.model == sending!.maker.name }
        // A day or topic that this Mac took from what stays here is not in it either: it could go out as the dates of a
        // lookup.
        if let sending, sending.leftOut != nil {
            asked = readQuestion(
                text, people: sending.sendsChats ? memory.people : [],
                last: before.last { $0.read != nil && $0.choices.isEmpty }?.read, now: now)
            (asked.people, asked.choices) = sending.sendsChats ? (question.people, question.choices) : ([], [])
        }

        var library = try Library(
            store: store, memory: memory, blocked: blocked, sending: sending,
            chosen: asked.people.count == 1 ? asked.people[0] : nil,
            asksForServer: asksForServer(text)
                || question.isFollowUp && !Look.wanted(text).contains(.password)
                    && earlier.last.map { asksForServer($0.question) } == true,
            now: now)
        library.wanted = Set(asked.people.map(\.id))
        library.readsOn = text.range(of: asksPlan, options: [.regularExpression, .caseInsensitive]) != nil
        // A conversation has numbers for them already
        if let pictures { try await library.use(pictures, about: text, later: before.isEmpty) }
        if sending?.sendsChats == true {
            library.statements = statements(
                for: text, earlier: earlier, in: try store.savedAnswers(hiding: blocked), sending: sending!)
        }
        let began = Date()
        let failed = Mutex(false)
        let watched: Step = { request in
            let reply = await step(request)
            if reply == nil { failed.withLock { $0 = true } }
            return reply
        }

        var found = await answerInSteps(asked, earlier: before, library: library, now: now, step: watched, tell: say)
        // Something in the conversation made Anthropic refuse it. With less of it, Claude is still better than the
        // rules on this Mac.
        if found == nil, isRefused(), !before.isEmpty, !Task.isCancelled {
            found = await answerInSteps(
                asked, earlier: before, library: library, now: now, step: step, isShort: true, tell: say)
            found?.notes.append(
                "\(sending?.maker.name ?? "Qwen") got only your last question and its answer for this one.")
        }
        // Often it was too long for Qwen. That fails at once, so there is time for a shorter one.
        if found == nil, sending == nil, failed.withLock({ $0 }), !Task.isCancelled,
            Date().timeIntervalSince(began) < 40
        {
            found = await answerInSteps(
                asked, earlier: before, library: library, now: now, step: step, isShort: true, tell: say)
        }
        if let found {
            var found = found
            if let sending { found.model = sending.maker.name }
            if let sending, let left = sending.leftOut {
                found.notes.append(
                    "\(sending.maker.name) did not get your \(left), so they are not in this answer. You can include them in Settings, under AI."
                )
            }
            if let taken { found.notes.append(taken) }
            return found
        }
        didStop = true
        try Task.checkCancellation()
    }

    // One saved page can't say which song it was, and what was open can.
    var result: Answer
    if sending == nil, person == nil, let site = askedMusic(asRead),
        case let library = try Library(store: store, memory: memory, blocked: blocked, now: now),
        case let open = library.music(on: site, asRead), !open.groups.isEmpty
    {
        result = library.music(nil, open, asRead)
    } else if sending == nil, person == nil, let two = askedView(asRead) {
        // The simpler way reads only the chats with the two, and what one thinks of the other is often told to somebody
        // else.
        result = try Library(store: store, memory: memory, blocked: blocked, now: now).plainView(
            asRead, of: two.of, about: two.about)
    } else {
        result = try await onThisMac()
    }
    if didStop, sending == nil {
        result.notes.append(
            "Qwen did not come to an answer, so this was found in a simpler way. Asking again can help.")
    }
    return result
}

/// Stands in place of a question that was deleted, where something that you said was about it.
let deletedQuestion = "an earlier question"

/// The conversation without one of its questions. What came after it has it in its memory too.
func without(_ id: Int64, in answers: [Answer]) -> [Answer] {
    guard let place = answers.firstIndex(where: { $0.saved == id }) else { return answers }
    var left = answers
    let gone = left.remove(at: place)
    for index in left.indices.dropFirst(place) {
        left[index].talk = nil
        if left[index].read?.isFollowUp == true { left[index].read = nil }  // it took its topic from there
        if left[index].told == gone.question { left[index].told = deletedQuestion }
    }
    return left
}

/// If it only says that it isn't there: "No partner is named on the page". "I'm not sure, but the order page says
/// Friday" has an answer.
/// Only the first sentence counts: "The match is on 9 March. No price is listed." has one too. For a question about
/// who, what comes after "but" counts as well: "The cup is on 9 January, but no partner is named" tells everything
/// except what was asked.
func findsNothing(_ answer: String, _ question: String = "") -> Bool {
    let headline = answer.firstRange(of: #/[.!?”)]\s+(?=\p{Lu})/#).map { String(answer[..<$0.upperBound]) } ?? answer
    let said =
        "(names?|named|mentions?|mentioned|lists?|listed|says?|said|shows?|shown|saved|found|gives?|given|tells?|includes?|there)\\b"
    let denies = "\\b(no(?!,)|none|nobody|nothing)\\b[^.]{0,80}\\b\(said)|(n['’]t|\\bnot)( \\w+)? \(said)"
    let but = headline.range(of: "\\b(but|however|though)\\b", options: [.regularExpression, .caseInsensitive])

    /// "but no meeting time is given" is no such gap
    let person = "\\b(partners?|teammates?|whom?|persons?|people|any(one|body)|no(body| ?one)|no names?)\\b"
    if let but, question.range(of: whoAsks + "|" + asksPlan, options: [.regularExpression, .caseInsensitive]) != nil,
        [denies, person].allSatisfy({
            headline[but.upperBound...].range(of: $0, options: [.regularExpression, .caseInsensitive]) != nil
        })
    {
        return true
    }
    return but == nil
        && (givesUp(headline) || headline.range(of: denies, options: [.regularExpression, .caseInsensitive]) != nil)
}

/// The answer of Claude or GPT, whichever `sending` is for, or one made on this Mac that says why there is none. What
/// was sent is always with it.
func askClaude(
    _ text: String, person: Person? = nil, key: String, sending: ClaudeChoice, earlier: [Answer], store: Store,
    memory: PeopleMemory, blocked: Set<String>,
    pictures: PictureReader? = nil, send: @escaping ClaudeSend = sendToClaude, local: Think? = nil,
    localStep: Step? = nil, now: Date = Date(), tell: (String) -> Void = { _ in }
) async throws -> Answer {
    let began = Date()
    let ai = sending.maker
    let name = ai.name
    // What another company got or wrote stays there. Switching clears the conversation already, so this is only a
    // second lock.
    let earlier =
        earlier.contains { one in
            OnlineAI.allCases.contains { $0 != ai && ($0.name == one.model || $0 == one.sent?.ai) }
        } ? [] : earlier
    let talk = ClaudeTalk(ai, key: key, way: sending.way, send: send) { count in
        try store.log(
            AIRequest(client: ai.client, tool: "question", details: String(text.prefix(500)), charactersSent: count))
    }
    // Qwen starts only if Claude did not answer, and Apple's AI writes if Qwen does not start.
    let isQwen = Mutex(false)
    let didRead = Mutex(false)
    let model: Think = { rules, turns, text in
        if let local { return await local(rules, turns, text) }
        guard await Qwen.shared.start() else { return await thinkOnThisMac(rules, turns, text) }
        isQwen.withLock { $0 = true }
        return await Qwen.shared.think(rules, turns, text)
    }
    let think: Think = { rules, turns, text in
        let said = await model(rules, turns, text)
        if said != nil { didRead.withLock { $0 = true } }
        return said
    }

    /// The answer of Qwen, from all that is saved. Nil if it is not on this Mac or did not come to one.
    func here() async throws -> Answer? {
        guard local == nil ? await Qwen.shared.start() : localStep != nil else { return nil }
        tell("Looking in your chats on this Mac")
        guard
            var own = try? await reply(
                to: text, person: person, earlier: earlier, store: store, memory: memory, blocked: blocked,
                think: think, step: localStep ?? Qwen.shared.forOneQuestion().step, isStrong: true, now: now, tell: tell
            )
        else {
            try Task.checkCancellation()
            return nil
        }
        try Task.checkCancellation()
        (own.model, own.talk) = ("Qwen", nil)
        return own.isUnread ? nil : own
    }
    // "And when?" after an answer from the chats: the online AI knows nothing of that answer, so it could only guess
    // what is meant.
    if !sending.sendsChats, let last = earlier.last, last.model != name,
        readQuestion(text, people: memory.people, last: last.read, now: now).isFollowUp, var own = try await here()
    {
        own.notes.append(
            "This goes on from an answer that this Mac made, so \(name) got nothing of it, and this Mac answered.")
        return own
    }

    var result: Answer
    do {
        result = try await reply(
            to: text, person: person, earlier: earlier, store: store, memory: memory, blocked: blocked, think: think,
            step: { await talk.step($0) }, isRefused: { talk.use.isRefused }, isStrong: Qwen.isHere, sending: sending,
            pictures: pictures, now: now, tell: tell)
    } catch {
        guard talk.use.requests > 0 else { throw error }
        result = Answer(question: text, headline: "That did not work. \(error.localizedDescription)")
    }
    if result.model == name, let note = talk.use.note { result.notes.append(note) }
    // "No chat names a partner" is wrong if it never got the chats. This Mac may read them, and nothing of its answer
    // goes to the online AI.
    if result.model == name, !sending.sendsChats, findsNothing(result.headline, text), !Task.isCancelled {
        let own = try await here()
        let notes = result.notes
        let hasSource =
            !result.picked.isEmpty || result.written.contains { !$0.evidence.isEmpty || !$0.messages.isEmpty }
        if var own, isSure(own) || !hasSource {
            own.notes.append(
                "\(name) does not get your chats and found nothing without them, so this Mac looked in them. Nothing of that was sent."
            )
            result = own
        } else if hasSource {
            result.notes =
                [
                    own == nil
                        ? "The answer may be in your chats."
                        : "This Mac looked in your chats too, and found nothing that is sure."
                ] + notes
        } else {
            (result.headline, result.written) = ("\(name) doesn't get your chats, and the answer may be in them.", [])
            result.notes = ["In the pages that it got, it found nothing."] + notes
        }
        result.sent = talk.use
        result.sent!.total = Date().timeIntervalSince(began)
        return result
    }
    let use = talk.use
    if result.model != name {
        if isQwen.withLock({ $0 }) { result.model = "Qwen" }
        // An AI on this Mac that read it and wrote nothing did not work it out either.
        let isOnlyFound = !result.groups.isEmpty && result.written.isEmpty && result.picked.isEmpty
        if result.isUnread, isOnlyFound || !didRead.withLock({ $0 }), use.problem != nil || use.requests > 0 {
            // Large and first, or it looks as if nothing was saved.
            if result.picked.isEmpty { result.notes.insert("Looking only for its words: " + result.headline, at: 0) }
            result.headline =
                use.problem.map { "I couldn't work that out without \(name). " + $0 }
                ?? "I couldn't work that out. \(name) did not come to an answer."
        } else if let problem = use.problem ?? (use.requests > 0 ? "\(name) did not come to an answer." : nil) {
            result.notes.append(problem + " So this was answered on this Mac, in a simpler way.")
        }
    }
    if use.requests > 0 {
        result.sent = use
        result.sent!.total = Date().timeIntervalSince(began)
    }
    return result
}

/// The conversation is in memory only, and gone when the app quits. Each answer is also saved for the list, see
/// PastQuestions.swift.
@MainActor
final class Asker: ObservableObject {
    @Published var answers: [Answer] = []
    @Published var working: String?
    @Published var doing: String?  // such as "Reading the chat with Mina"
    private let recorder: Recorder, organiser: Organiser
    let claude: ClaudeSettings, gpt: ClaudeSettings
    var online: [ClaudeSettings] { [claude, gpt] }
    func settings(of ai: OnlineAI) -> ClaudeSettings { ai == .claude ? claude : gpt }

    /// Nil is the AI on this Mac.
    var answering: OnlineAI? { online.first { $0.isOn }?.ai }
    var store: Store? { recorder.store }
    private var task: Task<Void, Never>?

    init(recorder: Recorder, organiser: Organiser, claude: ClaudeSettings? = nil, gpt: ClaudeSettings? = nil) {
        (self.recorder, self.organiser, self.claude, self.gpt) = (
            recorder, organiser, claude ?? ClaudeSettings(), gpt ?? ClaudeSettings(.gpt)
        )
    }

    /// Who answers from now on, only by your click. A new conversation starts, so that nothing of this one goes to
    /// another company.
    /// `first` is your yes from the sheet in Settings. Without it, only one that has your yes already can be chosen.
    /// Not while the saved data is closed: the choice could not be saved, and every online AI would stay off.
    func answer(with ai: OnlineAI?, first: ClaudeChoice? = nil) {
        guard recorder.store != nil else { return }
        guard let ai else {
            guard let old = online.first(where: { $0.isOn }) else { return }
            objectWillChange.send()
            old.pause()
            return old.savePause()
        }
        let new = settings(of: ai)
        guard new.hasKey, !new.isOn, let choice = first ?? new.kept, choice.maker == ai else { return }
        objectWillChange.send()
        for other in online where other.ai != ai { other.pause() }
        new.choose(choice)
    }

    /// `person` is your answer to "Who do you mean?", which then takes the place of that question.
    func ask(_ text: String, person: Person? = nil) {
        guard working == nil, let store = recorder.store else { return }
        if person != nil, answers.last?.choices.isEmpty == false { answers.removeLast() }
        (working, doing) = (text, nil)
        let memory = organiser.memory
        let blocked = recorder.blocked
        let earlier = answers
        // After damaged settings nothing is blocked until you have looked at them, so nothing goes out before that.
        let online = answering.map(settings)
        let name = online?.ai.name ?? ""
        let sending = recorder.needsCheck ? nil : online?.choice
        let keychain = online?.keychain
        let unchecked = online != nil && recorder.needsCheck ? "Not sent to \(name). " + Recorder.checkFirst : nil
        let pictures = recorder.pictureReader(of: store, sending: sending)
        task = Task {
            let work = Task.detached {
                let doing: @Sendable (String) -> Void = { doing in
                    Task { @MainActor in if self.working == text { self.doing = doing } }
                }

                var note = unchecked
                if let sending, let keychain {
                    // macOS may ask for the password here, and waits for the answer.
                    if let key = keychain.read("key") {
                        return try await askClaude(
                            text, person: person, key: key, sending: sending, earlier: earlier, store: store,
                            memory: memory, blocked: blocked, pictures: pictures, tell: doing)
                    }
                    note =
                        "Not sent to \(name), because its key could not be read from the Keychain. You can enter it again in Settings, under AI."
                }
                let isStrong = await Qwen.shared.start()
                let qwen = Qwen.shared.forOneQuestion()
                // With the lookups of Steps.swift Qwen takes about twice as long and is right more often. Being right
                // was chosen over being fast.
                var result = try await reply(
                    to: text, person: person, earlier: earlier, store: store, memory: memory, blocked: blocked,
                    think: isStrong ? qwen.think : thinkOnThisMac, step: isStrong ? qwen.step : nil, isStrong: isStrong,
                    tell: doing)
                if isStrong { result.model = "Qwen" }
                if let note { result.notes.append(note) }
                return result
            }

            var result: Answer
            do {
                result = try await withTaskCancellationHandler {
                    try await work.value
                } onCancel: {
                    work.cancel()
                }
            } catch { result = Answer(question: text, headline: "That did not work. \(error.localizedDescription)") }
            guard !Task.isCancelled else { return }
            result.chosen = online?.ai.rawValue ?? "mac"
            // An answer of this Mac can come from mail that an online AI may not have, and what you say next can too.
            result.choice = (earlier + [result]).allSatisfy { $0.model == name } ? sending : nil
            if let saved = SavedAnswer(result, blocked: blocked) {
                do { result.saved = try await Task.detached { try store.save(saved) }.value } catch {
                    result.notes.append(
                        "This answer is not in Past questions, because it could not be saved. \(error.localizedDescription)"
                    )
                }
                guard !Task.isCancelled else { return }
            }
            answers.append(result.sharing(answers))
            (working, doing) = (nil, nil)
        }
    }

    /// What you said is no longer kept as true. The question and its answer stay in Past questions.
    func forgetTold(_ answer: Answer) {
        guard let store = recorder.store, let place = answers.firstIndex(where: { $0.id == answer.id }) else { return }
        do {
            if let id = answer.saved, var one = try store.savedAnswers(hiding: []).first(where: { $0.id == id }) {
                one.told = nil
                try store.update(one)
            }
            answers[place].told = nil
            answers[place].notes.append("Not kept.")
        } catch { answers[place].notes.append("That did not work. \(error.localizedDescription)") }
    }

    /// Deleted in Past questions: then it leaves the open conversation too, and what the later answers remember of it.
    /// Nil is all of them.
    func forget(saved id: Int64?) {
        guard let id else { return forget() }
        guard answers.contains(where: { $0.saved == id }) else { return }
        if working != nil {
            task?.cancel()
            (working, doing) = (nil, nil)
        }  // it has the whole conversation
        answers = without(id, in: answers)
    }

    /// Also when an app is blocked, because an old answer could still show it.
    func forget() {
        task?.cancel()
        (answers, working, doing) = ([], nil, nil)
    }
}
