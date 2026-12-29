// Claude.swift: lets Claude answer in the Ask screen, only if you choose it in Settings. Claude runs online, at
// Anthropic.
// GPT is the other choice, by the same rules and with a yes of its own: what differs for it is in GPT.swift.
//
// It uses the lookups of Steps.swift. What a lookup finds is sent to Anthropic, together with the question and up to
// seven questions before it. Blocked apps and pictures are never in it. Chats, and mail and talks with AI apps, only if
// you include them. Words that this Mac read from a picture need the switch for chats, because any picture can show a
// chat. Likely passwords, keys and card numbers are hidden. Each request is in the list in Settings before it is sent.

import Foundation
import SwiftUI
import Synchronization

// MARK: - Key and choice

/// The online AIs that can answer in Ask, each with your own key.
enum OnlineAI: String, Codable, CaseIterable {
    case claude, gpt
    var name: String { self == .claude ? "Claude" : "GPT" }
    var model: String { self == .claude ? claudeModel : gptModel }
    var modelName: String { self == .claude ? "Haiku 5.5" : "GPT-6 Luna" }
    var company: String { self == .claude ? "Anthropic" : "OpenAI" }
    var keyPage: String {
        self == .claude ? "https://platform.claude.com/keys/api-keys" : "https://platform.openai.com/api-keys"
    }

    /// The yes to the sheet in Settings: pages and titles, and nothing else.
    var firstYes: ClaudeChoice { ClaudeChoice(ai: self == .claude ? nil : self) }

    /// In the list “What was sent”.
    var client: String { "Ask, with \(name)" }

    /// Each has a place of its own, so that no key can go to the other company.
    var keychain: ClaudeKeychain { ClaudeKeychain(service: "local.startup1.mycelium." + rawValue, owner: name) }
}

/// The key. Your choice is in the encrypted settings instead: it goes with Delete All Data, and an older version drops
/// it.
struct ClaudeKeychain {
    var service = "local.startup1.mycelium.claude"
    var owner = "Claude"

    private func query(_ name: String) -> [CFString: Any] {
        [kSecClass: kSecClassGenericPassword, kSecAttrService: service, kSecAttrAccount: name]
    }

    /// Does not read the key, because macOS can ask for the password then.
    func has(_ name: String) -> Bool { SecItemCopyMatching(query(name) as CFDictionary, nil) == errSecSuccess }

    func read(_ name: String) -> String? {
        var item: CFTypeRef?
        guard
            SecItemCopyMatching(query(name).merging([kSecReturnData: true]) { $1 } as CFDictionary, &item)
                == errSecSuccess, let data = item as? Data, !data.isEmpty
        else { return nil }
        return String(data: data, encoding: .utf8)
    }

    /// Nil deletes it.
    func write(_ name: String, _ text: String?) throws {
        var status = SecItemDelete(query(name) as CFDictionary)
        if let text {
            status = SecItemAdd(
                query(name).merging([kSecValueData: Data(text.utf8), kSecAttrLabel: "Mycelium, \(owner) \(name)"]) {
                    $1
                } as CFDictionary, nil)
        }
        guard status == errSecSuccess || text == nil && status == errSecItemNotFound else {
            throw StoreError("The Keychain did not save the change (\(status)).")
        }
    }
}

/// What you let one online AI have, besides pages and documents. All of it is off at first, and a yes to one is never a
/// yes to another.
struct ClaudeChoice: Codable, Equatable {
    var sendsChats = false
    var sendsMail = false  // and talks with AI apps

    /// The names and previews beside an open chat. Nil in a choice from before they were saved, and that is no.
    var sendsLists: Bool?
    var sortsTopics: Bool?  // nil is off. By itself only titles, which is what the first question for it was about.

    /// The second question: also chats and mail if they are included, a few words of a page, and new topics
    var makesTopics: Bool?
    var ai: OnlineAI?  // who the yes is for. Nil is Claude, the only one there was at first.
    // How Claude answers in Ask. Nil is what it was before you could choose. As text, so that a name this version
    // doesn't know breaks nothing.
    var model: String?, effort: String?, isFast: Bool?
    var maker: OnlineAI { ai ?? .claude }

    /// What was left out, for the note under an answer.
    var leftOut: String? {
        let left =
            (sendsChats ? (sendsLists == true ? [] : ["lists of other chats"]) : ["chats"])
            + (sendsMail ? [] : ["mail", "talks with AI apps"])
        return left.isEmpty
            ? nil : left.count == 1 ? left[0] : left.dropLast().joined(separator: ", ") + " and " + left.last!
    }
}

/// The Claude models to choose from in Settings, with their prices in dollars for a million tokens, December 2026:
/// https://platform.claude.com/docs/en/about-claude/pricing
enum ClaudeModel: String, CaseIterable {
    case haiku = "claude-haiku-5-5"
    case sonnet = "claude-sonnet-5-6"
    case opus = "claude-opus-5-6"
    case olderOpus = "claude-opus-5-5"
    case fable = "claude-fable-5-2"
    var name: String {
        switch self {
        case .haiku: "Haiku 5.5"
        case .sonnet: "Sonnet 5.6"
        case .opus: "Opus 5.6"
        case .olderOpus: "Opus 5.5"
        case .fable: "Fable 5.2"
        }
    }

    /// For text it reads, for text it reads again from Anthropic's cache, and for text it writes. Saving text in the
    /// cache costs a quarter more than reading it.
    var price: (read: Double, again: Double, written: Double) {
        switch self {
        case .haiku: (0.1, 0.01, 0.5)
        case .sonnet: (2, 0.1, 10)
        case .opus, .olderOpus: (4, 0.2, 20)
        case .fable: (8, 0.2, 40)
        }
    }

    /// With your own key. Anthropic has it for Opus 5.6 only at Google. It costs twice as much:
    /// https://platform.claude.com/docs/en/build-with-claude/fast-mode
    var hasFast: Bool { self == .olderOpus || self == .fable }
}

/// All five models take all five: https://platform.claude.com/docs/en/build-with-claude/effort
enum ClaudeEffort: String, CaseIterable {
    case low, medium, high, xhigh, max
    var name: String {
        switch self {
        case .low: "Low"
        case .medium: "Medium"
        case .high: "High"
        case .xhigh: "Extra high"
        case .max: "Maximum"
        }
    }
}

/// How Claude answers one question in Ask. Sorting into topics always uses Haiku 5.5.
struct ClaudeWay: Equatable {
    var model = ClaudeModel.haiku, effort = ClaudeEffort.high, isFast = false
    var name: String { model.name + (isFast ? ", fast" : "") }

    /// How many times the price of Haiku 5.5 for the same text.
    var times: Int { Int((model.price.written / ClaudeModel.haiku.price.written).rounded()) * (isFast ? 2 : 1) }
    private var isDeep: Bool { effort == .xhigh || effort == .max }

    /// Its thoughts count too, so more effort needs more room.
    var mostWritten: Int { isDeep ? 32000 : 16000 }

    /// Nothing comes back before the whole answer is there.
    var mostSeconds: Double { isDeep ? 600 : model == .haiku ? 120 : 300 }
}

extension ClaudeChoice {
    /// What is not known, or what the model does not have, counts as not chosen.
    var way: ClaudeWay {
        get {
            let model = self.model.flatMap { ClaudeModel(rawValue: $0) } ?? .haiku
            return ClaudeWay(
                model: model, effort: effort.flatMap { ClaudeEffort(rawValue: $0) } ?? .high,
                isFast: isFast == true && model.hasFast)
        }
        set {
            (model, effort) = (
                newValue.model == .haiku ? nil : newValue.model.rawValue,
                newValue.effort == .high ? nil : newValue.effort.rawValue
            )
            isFast = newValue.isFast && newValue.model.hasFast ? true : nil
        }
    }
}

/// Beside the choice for Claude, which had its own place first. If neither `claude` nor `gpt` is there, the AI on this
/// Mac answers.
struct OtherChoices: Codable, Equatable {
    var gpt: ClaudeChoice?
    var claudeKept: ClaudeChoice?, gptKept: ClaudeChoice?  // these count for nothing until you choose that AI again
}

extension ClaudeChoice {
    /// For sorting into topics. A browser's page without its address can be a chat or mail, so it counts as both.
    func maySort(_ item: SortItem) -> Bool {
        (makesTopics == true && sendsChats || !item.isChat) && (sendsMail || !item.isMail)
    }

    /// A topic from chats or mail can say in its name what they were about.
    func mayKnow(_ topic: Topic) -> Bool {
        !topic.isPrivate
            || makesTopics == true && (topic.fromChats != true || sendsChats) && (topic.fromMail != true || sendsMail)
    }
}

private let mailApps: Set<String> = [
    "com.apple.mail", "com.microsoft.Outlook", "org.mozilla.thunderbird", "com.readdle.smartemail-Mac",
    "com.readdle.SparkDesktop", "com.mimestream.Mimestream", "it.bloop.airmail2", "ch.protonmail.desktop",
    "com.superhuman.electron", "io.canarymail.mac",
]
private let aiApps: Set<String> = [
    "com.anthropic.claudefordesktop", "com.openai.chat", "com.openai.codex", "ai.perplexity.mac",
]
private let mailSites = [
    "outlook.live.com", "outlook.office.com", "outlook.office365.com", "outlook.cloud.microsoft", "app.fastmail.com",
    "app.hey.com", "mail.superhuman.com",
]
private let aiSites = [
    "claude.ai", "chatgpt.com", "chat.openai.com", "gemini.google.com", "aistudio.google.com", "notebooklm.google.com",
    "copilot.microsoft.com", "m365.cloud.microsoft", "perplexity.ai", "grok.com", "deepseek.com",
    "chat.mistral.ai", "meta.ai", "poe.com", "chat.qwen.ai", "kimi.com", "character.ai",
]

/// Mail, and talks with an AI. A browser's page whose address could not be read can be either.
func isMailOrAITalk(app: String, url: String?) -> Bool {
    if mailApps.contains(app) || aiApps.contains(app) { return true }
    guard let site = siteName(url) else { return showsWebsites(app) }
    return site.split(separator: ".").contains { ["mail", "webmail", "email"].contains($0) }
        || (mailSites + aiSites).contains { site == $0 || site.hasSuffix("." + $0) }
        || site.hasSuffix("icloud.com") && url!.contains("/mail") || site == "x.com" && url!.contains("/i/grok")
}

/// Sites with other pages too. Screen Time knows only the site, so there nobody can tell which title is of what.
func holdsMailOrAITalk(_ site: String) -> Bool {
    site == "icloud.com" || site.hasSuffix(".icloud.com") || site == "x.com"
}

@MainActor
final class ClaudeSettings: ObservableObject {
    let ai: OnlineAI

    /// Nil if it does not answer in Ask. Then it gets nothing at all.
    @Published private(set) var choice: ClaudeChoice?
    /// What you allowed it, while another AI answers. It counts for nothing until you choose this one again.
    @Published private(set) var kept: ClaudeChoice?
    @Published private(set) var hasKey = false
    @Published private(set) var isChecking = false
    @Published private(set) var problem: String?
    let keychain: ClaudeKeychain
    private let send: ClaudeSend

    /// Saves the choice with the other settings. Also takes the answers away, because the next question would send them
    /// along.
    var changed: () throws -> Void = {}

    /// Only saves. How Claude answers changes nothing about what it gets, so the conversation and the sorting go on.
    var save: () throws -> Void = {}
    var isOn: Bool { choice != nil }

    /// It has a key and your yes, so one click is enough.
    var isReady: Bool { hasKey && (choice ?? kept) != nil }

    init(_ ai: OnlineAI = .claude, keychain: ClaudeKeychain? = nil, send: @escaping ClaudeSend = sendToClaude) {
        (self.ai, self.keychain, self.send) = (ai, keychain ?? ai.keychain, send)
    }

    /// Outside the saved data, and noted before anything else: if the settings cannot be saved, the old ones there
    /// would turn it on again when Mycelium opens. It can only turn off. Gone means that the settings are right.
    private(set) var staysOff: Bool {
        get { UserDefaults.standard.bool(forKey: keychain.service + ".off") }
        set { if newValue { UserDefaults.standard.set(true, forKey: keychain.service + ".off") } else { forgetOff() } }
    }

    func forgetOff() { UserDefaults.standard.removeObject(forKey: keychain.service + ".off") }

    /// A yes that was for another AI is no yes.
    func load(_ saved: ClaudeChoice?, kept: ClaudeChoice? = nil) {
        hasKey = keychain.has("key")
        choice = hasKey && !staysOff && saved?.maker == ai ? saved : nil
        self.kept = hasKey && choice == nil && kept?.maker == ai ? kept : nil
    }

    /// Another one answers now. Not saved here, because that one saves it.
    func pause() {
        guard let choice else { return }
        (kept, self.choice, staysOff) = (choice, nil, true)
    }

    /// Saves what `pause` did, where nobody else answers online.
    func savePause() {
        do {
            try changed()
            problem = nil
        } catch {
            (kept, problem) = (
                nil, "\(ai.name) is off now, but your choice was not saved. \(error.localizedDescription)"
            )
        }
    }

    /// Nil takes your yes back.
    func choose(_ new: ClaudeChoice?) {
        guard new == nil || hasKey && new?.maker == ai else { return }
        (choice, kept, problem, staysOff) = (new, nil, nil, true)
        do {
            try changed()
            if new != nil { staysOff = false }
        } catch {
            // Off is safe, also if it could not be saved.
            (choice, problem) = (
                nil, "\(ai.name) is off now, but your choice was not saved. \(error.localizedDescription)"
            )
        }
    }

    /// The model, the effort and fast mode. What cannot be saved is not used either.
    func answer(_ way: ClaudeWay) {
        guard ai == .claude, let old = choice, way != old.way else { return }
        choice!.way = way
        do {
            try save()
            problem = nil
        } catch {
            (choice, problem) = (
                old, "This was not changed, because it could not be saved. \(error.localizedDescription)"
            )
        }
    }

    /// Asks the company if the key works, which is free and sends nothing that was saved. Only then it is kept.
    func save(_ typed: String) async {
        let key = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty, !isChecking else { return }
        (isChecking, problem) = (true, nil)
        defer { isChecking = false }
        do {
            let (data, status) = try await send(ai.request("models/" + ai.model, key: key, body: nil))
            guard status == 200 else {
                problem = ai.problem(status, data)
                return
            }
            try keychain.write("key", key)
            hasKey = true
        } catch { problem = ai.problem(error) }
    }

    func removeKey() {
        choose(nil)
        do {
            try keychain.write("key", nil)
            hasKey = false
        } catch { problem = error.localizedDescription }
    }
}

// MARK: - Anthropic's API

let claudeModel = "claude-haiku-5-5"

/// Sends one request, and gives back the body and the HTTP status.
typealias ClaudeSend = @Sendable (URLRequest) async throws -> (Data, Int)

/// Keeps nothing on the disk.
private let claudeSession = URLSession(configuration: .ephemeral)

/// Stays with Anthropic's address: the key and the text would go along to another one.
final class NoRedirects: NSObject, URLSessionTaskDelegate {
    func urlSession(
        _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest
    ) async -> URLRequest? { nil }
}

let sendToClaude: ClaudeSend = { request in
    let (data, response) = try await claudeSession.data(for: request, delegate: NoRedirects())
    return (data, (response as? HTTPURLResponse)?.statusCode ?? 0)
}

func claudeRequest(_ path: String, key: String, body: Data?) -> URLRequest {
    var request = URLRequest(url: URL(string: "https://api.anthropic.com/v1/" + path)!, timeoutInterval: 120)
    request.httpMethod = body == nil ? "GET" : "POST"
    request.httpBody = body
    request.setValue(key, forHTTPHeaderField: "x-api-key")
    request.setValue("2026-10-21", forHTTPHeaderField: "anthropic-version")
    request.setValue("application/json", forHTTPHeaderField: "content-type")
    return request
}

extension URLError {
    /// Nothing left the Mac.
    var isWithoutConnection: Bool { [.notConnectedToInternet, .cannotFindHost, .cannotConnectToHost].contains(code) }
}

func claudeProblem(_ error: Error) -> String { OnlineAI.claude.problem(error) }

extension OnlineAI {
    func request(_ path: String, key: String, body: Data?) -> URLRequest {
        self == .claude ? claudeRequest(path, key: key, body: body) : gptRequest(path, key: key, body: body)
    }

    func problem(_ status: Int, _ body: Data) -> String {
        self == .claude ? claudeProblem(status, body) : gptProblem(status, body)
    }

    func problem(_ error: Error) -> String {
        switch (error as? URLError)?.code {
        case .notConnectedToInternet, .networkConnectionLost, .cannotFindHost, .cannotConnectToHost:
            "There is no connection to \(company). Check the internet."
        case .timedOut: "\(name) took too long to answer."
        default: error.localizedDescription
        }
    }
}

func claudeProblem(_ status: Int, _ body: Data, _ model: ClaudeModel = .haiku) -> String {
    let error = (try? JSONSerialization.jsonObject(with: body) as? [String: Any])?["error"] as? [String: Any]
    let said = error?["message"] as? String ?? ""
    if status == 402 || said.localizedCaseInsensitiveContains("credit balance") {
        return
            "The Anthropic account of this key has no credit left. You can add some at platform.claude.com, under Billing."
    }
    if said.localizedCaseInsensitiveContains("usage limit") {
        return
            "The spending limit of this Anthropic account is reached. You can change it at platform.claude.com, under Limits."
    }
    switch status {
    case 401:
        return
            "Anthropic did not accept the key. Make a new one at platform.claude.com/keys/api-keys and enter it in Settings, under AI."
    case 403: return "This key may not use Claude \(model.name). Its workspace or role does not allow it."
    case 429: return "Anthropic's limit for this key is reached. Try again in a minute."
    case 500...: return "Anthropic's service is busy or down. Try again in a minute."
    default: return "Anthropic refused the request (\(status)). \(said.prefix(300))"
    }
}

// MARK: - One question

/// What one question sent, and what it cost.
struct ClaudeUse {
    var ai = OnlineAI.claude
    var requests = 0, characters = 0, dollars = 0.0
    var seconds = 0.0, total = 0.0  // waiting for the AI, and for the whole answer
    var sent = ""  // the whole last request in words, see `inWords`. Each one repeats all that was in those before.
    var problem: String?
    var isRefused = false  // for its form or its length, and not for the key or the money
    var way = ClaudeWay()  // of the last answer, for Claude
    var instead: (way: ClaudeWay, why: String)?  // if that did not work, and another way can
    var note: String?  // that it answered in another way than you chose
}

/// Makes the requests of Steps.swift into requests to Claude or GPT, and the replies back.
final class ClaudeTalk: Sendable {
    private let ai: OnlineAI, key: String, send: ClaudeSend, log: @Sendable (Int) throws -> Void
    private let state: Mutex<ClaudeUse>, began: Date

    /// One question can take many requests. From here on the next one has to answer, with what was found so far.
    static let lastFrom = (dollars: 1.0, seconds: 300.0)

    /// One question never costs much more than this. What it reads can only be estimated before.
    static let mostDollars = 2.0
    var use: ClaudeUse { state.withLock { $0 } }

    /// `log` gets the number of characters before they are sent. If it fails, nothing is sent.
    init(
        _ ai: OnlineAI = .claude, key: String, way: ClaudeWay = ClaudeWay(), began: Date = Date(),
        send: @escaping ClaudeSend = sendToClaude, log: @escaping @Sendable (Int) throws -> Void
    ) {
        (self.ai, self.key, self.began, self.send, self.log) = (ai, key, began, send, log)
        state = Mutex(ClaudeUse(ai: ai, way: way))
    }

    /// If the key or the model does not take what you chose, it goes on without fast mode, and then as Haiku 5.5 did
    /// before there was a choice.
    func step(_ request: Data) async -> Data? {
        let first = use
        while true {
            if let reply = await once(request) { return reply }
            guard let (way, why) = use.instead, !Task.isCancelled else { break }
            state.withLock { ($0.way, $0.note) = (way, why) }
        }
        state.withLock { ($0.way, $0.note) = (first.way, first.note) }  // it was not the choice, so the next try has it again
        return nil
    }

    private func once(_ request: Data) async -> Data? {
        let way = use.way
        let isChosen = ai == .claude && way != ClaudeWay()
        func instead(_ why: String, isFast: Bool = false) {
            let next = isFast ? ClaudeWay(model: way.model, effort: way.effort) : ClaudeWay()
            state.withLock {
                $0.instead = (
                    next,
                    why
                        + ", so \(next.name) answered\(isFast ? " at normal speed" : way.model == .haiku ? " with high effort" : ""). You can change this in Settings, under AI."
                )
            }
        }

        func fail(_ problem: String) -> Data? {
            state.withLock { $0.problem = problem }
            return nil
        }
        let spent = use.dollars
        let isLast =
            ai == .claude
            && (spent >= Self.lastFrom.dollars || Date().timeIntervalSince(began) >= Self.lastFrom.seconds)
        // About three bytes are a token. What is left of the limit is the room for its thoughts and its answer.
        let left =
            Self.mostDollars - spent
            - Self.dollars(["input_tokens": Double(request.count) / 3, "speed": way.isFast ? "fast" : "standard"], way)
        let room = min(way.mostWritten, Int(max(0, left) / Self.dollars(["output_tokens": 1.0], way)))
        state.withLock { ($0.problem, $0.isRefused, $0.instead) = (nil, false, nil) }
        if ai == .claude, room < 1000 {
            return fail(
                "Mycelium stopped this question, because it has cost about \(Self.money(spent)) and one question may cost about $2 at most."
            )
        }
        guard let body = ai == .claude ? Self.translate(request, way, isLast: isLast, room: room) : gptBody(request),
            let sent = ai == .claude ? Self.inWords(body) : gptInWords(body)
        else { return fail("The request could not be made.") }
        let before = use.sent
        do {
            try Task.checkCancellation()  // cleared, or another AI was chosen
            try log(sent.count)
            state.withLock {
                ($0.requests, $0.characters, $0.sent) = ($0.requests + 1, $0.characters + sent.count, sent)
            }
            let start = Date()
            defer { state.withLock { $0.seconds += Date().timeIntervalSince(start) } }
            var message = ai.request(ai == .claude ? "messages" : "responses", key: key, body: body)
            if isChosen { message.timeoutInterval = way.mostSeconds }
            let (data, status) = try await send(message)
            guard status == 200 else {
                let problem = ai == .claude ? claudeProblem(status, data, way.model) : ai.problem(status, data)
                if isChosen {
                    if way.isFast, [429, 529].contains(status) {
                        instead("Fast mode was busy or at its limit", isFast: true)
                    } else if [403, 404].contains(status) || status == 400 && problem.hasPrefix("Anthropic refused") {
                        instead(
                            "\(way.isFast ? "Fast mode" : way.model == .haiku ? way.effort.name + " effort" : way.model.name) did not work with your key or this question (\(status))",
                            isFast: way.isFast)
                    }
                }
                state.withLock {
                    $0.isRefused = [400, 413].contains(status) && problem.hasPrefix("\(ai.company) refused")
                }
                return fail(problem)
            }
            if ai == .gpt {
                guard let reply = readGPT(data) else { return fail("GPT's answer could not be read.") }
                state.withLock { $0.dollars += reply.dollars }
                if let problem = reply.problem { return fail(problem) }
                return try JSONSerialization.data(withJSONObject: [
                    "content": reply.text, "tool_calls": reply.calls, "blocks": reply.items,
                ])
            }
            guard let reply = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                let blocks = reply["content"] as? [[String: Any]]
            else { return fail("Claude's answer could not be read.") }
            let cost = Self.dollars(reply["usage"] as? [String: Any] ?? [:], way)
            state.withLock { $0.dollars += cost }
            switch reply["stop_reason"] as? String {
            case "refusal":
                if way.model != .haiku { instead("\(way.model.name) declined to answer this") }
                return fail("Claude declined to answer this.")
            case "max_tokens" where room < way.mostWritten:
                return fail(
                    "Claude's answer got cut off, because one question may cost about $2 at most. This one cost about \(Self.money(use.dollars))."
                )
            case "max_tokens": return fail("Claude's answer was too long and got cut off.")
            default: break
            }
            let text = blocks.filter { $0["type"] as? String == "text" }.compactMap { $0["text"] as? String }.joined()
            let calls: [[String: Any]] = blocks.filter { $0["type"] as? String == "tool_use" }.map { block in
                let input =
                    (try? JSONSerialization.data(withJSONObject: block["input"] as? [String: Any] ?? [:]))
                    ?? Data("{}".utf8)
                return [
                    "id": block["id"] ?? "", "type": "function",
                    "function": ["name": block["name"] ?? "", "arguments": String(decoding: input, as: UTF8.self)],
                ]
            }
            return try JSONSerialization.data(withJSONObject: [
                "content": text, "tool_calls": calls, "blocks": blocks, "isLast": isLast,
            ])
        } catch {
            // Without a connection nothing left the Mac.
            if (error as? URLError)?.isWithoutConnection == true {
                state.withLock {
                    ($0.requests, $0.characters, $0.sent) = ($0.requests - 1, $0.characters - sent.count, before)
                }
            }
            let mayCost = [.timedOut, .networkConnectionLost].contains((error as? URLError)?.code)
            return fail(
                ai.problem(error)
                    + (mayCost
                        ? " \(ai.company) may still charge for this request, and the amount here doesn't have it." : "")
            )
        }
    }

    private static func money(_ dollars: Double) -> String { "$" + String(format: "%.2f", dollars) }

    static func dollars(_ usage: [String: Any]) -> Double { dollars(usage, ClaudeWay()) }

    /// Haiku 5.5 costs five times as much if more than 100,000 tokens are read at once. Fast mode costs double, and the
    /// reply says if it was used.
    static func dollars(_ usage: [String: Any], _ way: ClaudeWay) -> Double {
        func count(_ name: String) -> Double { (usage[name] as? NSNumber)?.doubleValue ?? 0 }
        let new = count("input_tokens")
        let kept = count("cache_creation_input_tokens")
        let again = count("cache_read_input_tokens")
        let price = way.model.price
        let isFast = (usage["speed"] as? String).map { $0 == "fast" } ?? way.isFast
        return
            (new * price.read + kept * price.read * 1.25 + again * price.again + count("output_tokens") * price.written)
            / 1_000_000
            * (way.model == .haiku && new + kept + again > 100_000 ? 5 : 1) * (isFast ? 2 : 1)
    }

    /// Everything in the body except Mycelium's own rules and the list of lookups, read from the body itself so that
    /// nothing is forgotten.
    static func inWords(_ body: Data) -> String? {
        guard let body = try? JSONSerialization.jsonObject(with: body) as? [String: Any],
            let messages = body["messages"] as? [[String: Any]]
        else { return nil }
        return messages.flatMap { $0["content"] as? [[String: Any]] ?? [] }.map { block in
            switch block["type"] as? String {
            case "text": return block["text"] as? String ?? ""
            case "tool_result": return block["content"] as? String ?? ""
            case "tool_use":
                let input =
                    (try? JSONSerialization.data(
                        withJSONObject: block["input"] ?? [:], options: [.sortedKeys, .withoutEscapingSlashes]))
                    ?? Data()
                return "Lookup: \(block["name"] ?? "") \(String(decoding: input, as: UTF8.self))"
            case "thinking":
                return
                    "(Claude's own thoughts, sent back to it: \((block["signature"] as? String ?? "").count) characters that only Anthropic can read) \(block["thinking"] ?? "")"
            default:
                return String(
                    decoding: (try? JSONSerialization.data(withJSONObject: block, options: .sortedKeys)) ?? Data(),
                    as: UTF8.self)
            }
        }.joined(separator: "\n\n")
    }

    static func translate(_ request: Data, _ way: ClaudeWay = ClaudeWay(), isLast: Bool = false, room: Int? = nil)
        -> Data?
    {
        guard let request = try? JSONSerialization.jsonObject(with: request) as? [String: Any],
            let talk = request["messages"] as? [[String: Any]]
        else { return nil }
        var system = ""
        var messages: [(role: String, blocks: [[String: Any]])] = []

        /// Two in a row of one side are one message: the results of lookups made together have to be.
        func add(_ role: String, _ blocks: [[String: Any]]) {
            if messages.last?.role == role {
                messages[messages.count - 1].blocks += blocks
            } else {
                messages.append((role, blocks))
            }
        }
        for one in talk {
            let text = one["content"] as? String ?? ""
            let role = one["role"] as? String ?? ""
            let shown = role == "system" ? text : hideSecrets(text)
            switch role {
            case "system": system = text
            case "tool":
                add(
                    "user",
                    [["type": "tool_result", "tool_use_id": one["tool_call_id"] as? String ?? "", "content": shown]])
            case "assistant":
                // Claude's own words and thoughts go back exactly as they came, or Anthropic refuses them.
                if let blocks = one["blocks"] as? [[String: Any]] {
                    // Except empty ones: Anthropic refuses an empty text and an empty message.
                    let kept = blocks.filter {
                        $0["type"] as? String != "text"
                            || ($0["text"] as? String)?.contains { !$0.isWhitespace } == true
                    }
                    if !kept.isEmpty { add(role, kept) }
                    continue
                }

                var blocks: [[String: Any]] = shown.isEmpty ? [] : [["type": "text", "text": shown]]
                for call in one["tool_calls"] as? [[String: Any]] ?? [] {
                    let function = call["function"] as? [String: Any] ?? [:]
                    let input =
                        (try? JSONSerialization.jsonObject(with: Data((function["arguments"] as? String ?? "{}").utf8))
                            as? [String: Any]) ?? [:]
                    let safe = input.mapValues { value in (value as? String).map(hideSecrets) ?? value }
                    blocks.append([
                        "type": "tool_use", "id": call["id"] ?? "", "name": function["name"] ?? "", "input": safe,
                    ])
                }
                if !blocks.isEmpty { add(role, blocks) }
            default:
                add(role, [["type": "text", "text": shown]])
            }
        }
        let tools = (request["tools"] as? [[String: Any]] ?? []).compactMap { $0["function"] as? [String: Any] }.map {
            ["name": $0["name"] ?? "", "description": $0["description"] ?? "", "input_schema": $0["parameters"] ?? [:]]
        }
        // What is the same again is read from Anthropic's cache, for a tenth of the price.
        let cache = ["type": "ephemeral"]
        // It thinks before and between its lookups, as much as it finds the question needs. "high", unless you chose
        // otherwise, is what Anthropic advises for work like this.
        var body: [String: Any] = [
            "model": way.model.rawValue, "max_tokens": room ?? way.mostWritten, "thinking": ["type": "adaptive"],
            "output_config": ["effort": way.effort.rawValue], "cache_control": cache, "tools": tools,
            "system": [["type": "text", "text": system, "cache_control": cache] as [String: Any]],
            "messages": messages.map { ["role": $0.role, "content": $0.blocks] as [String: Any] },
        ]
        if way.isFast { body["speed"] = "fast" }
        // The lookups stay in the list, because the ones before are in the conversation
        if isLast { body["tool_choice"] = ["type": "none"] }
        return try? JSONSerialization.data(withJSONObject: body, options: .sortedKeys)
    }
}
