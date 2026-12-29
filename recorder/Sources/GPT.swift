// GPT.swift: what is different when GPT-6 Luna answers in Ask, with your own OpenAI key. Everything else is shared with
// Claude, see Claude.swift and Steps.swift: what may be sent, what is hidden, the list of what was sent, and the checks
// of an answer.

import Foundation

let gptModel = "gpt-6-luna"

func gptRequest(_ path: String, key: String, body: Data?) -> URLRequest {
    var request = URLRequest(url: URL(string: "https://api.openai.com/v1/" + path)!, timeoutInterval: 120)
    request.httpMethod = body == nil ? "GET" : "POST"
    request.httpBody = body
    request.setValue("Bearer " + key, forHTTPHeaderField: "authorization")
    request.setValue("application/json", forHTTPHeaderField: "content-type")
    return request
}

func gptProblem(_ status: Int, _ body: Data) -> String {
    let error = (try? JSONSerialization.jsonObject(with: body) as? [String: Any])?["error"] as? [String: Any]
    let said = error?["message"] as? String ?? ""
    let code = error?["code"] as? String ?? ""
    let type = error?["type"] as? String ?? ""
    if code.hasSuffix("spend_limit_exceeded") || code.hasSuffix("usage_limit_exceeded") {
        return
            "The spending limit of this OpenAI account or key is reached. You can change it at platform.openai.com, under Limits."
    }
    if status == 402 || code == "credit_balance_exhausted" || code == "insufficient_quota"
        || type == "insufficient_quota"
    {
        return
            "The OpenAI account of this key has no credit left. You can add some at platform.openai.com, under Billing. A ChatGPT plan does not include any."
    }
    switch status {
    // OpenAI repeats a part of the key in its own words, so they are not shown.
    case 401:
        return
            "OpenAI did not accept the key. Make a new one at platform.openai.com/api-keys and enter it in Settings, under AI."
    case 403:
        return
            "OpenAI did not allow this. The key's permissions may not include it, or OpenAI does not offer it in your country."
    case 404: return "This key may not use GPT-6 Luna. Its project does not have that model."
    case 429: return "OpenAI's limit for this key is reached. Try again in a minute."
    case 500...: return "OpenAI's service is busy or down. Try again in a minute."
    default: return "OpenAI refused the request (\(status)). \(said.prefix(300))"
    }
}

/// A request of Steps.swift, in the form of OpenAI's Responses API:
/// https://developers.openai.com/api/docs/guides/function-calling
func gptBody(_ request: Data) -> Data? {
    guard let request = try? JSONSerialization.jsonObject(with: request) as? [String: Any],
        let talk = request["messages"] as? [[String: Any]]
    else { return nil }
    var rules = ""
    var input: [[String: Any]] = []
    for one in talk {
        let text = one["content"] as? String ?? ""
        let role = one["role"] as? String ?? ""
        let shown = role == "system" ? text : hideSecrets(text)
        let isEmpty = !shown.contains { !$0.isWhitespace }
        switch role {
        case "system": rules = text
        case "tool":
            input.append([
                "type": "function_call_output", "call_id": one["tool_call_id"] as? String ?? "", "output": shown,
            ])
        case "assistant":
            // Its own words and thoughts go back as they came.
            if let items = one["blocks"] as? [[String: Any]] {
                input += items
                continue
            }
            if !isEmpty { input.append(["type": "message", "role": role, "content": shown]) }
            for call in one["tool_calls"] as? [[String: Any]] ?? [] {
                let function = call["function"] as? [String: Any] ?? [:]
                let arguments =
                    (try? JSONSerialization.jsonObject(with: Data((function["arguments"] as? String ?? "{}").utf8))
                        as? [String: Any]) ?? [:]
                let safe =
                    (try? JSONSerialization.data(
                        withJSONObject: arguments.mapValues { value in (value as? String).map(hideSecrets) ?? value },
                        options: .sortedKeys)) ?? Data("{}".utf8)
                input.append([
                    "type": "function_call", "call_id": call["id"] ?? "", "name": function["name"] ?? "",
                    "arguments": String(decoding: safe, as: UTF8.self),
                ])
            }
        default:
            if !isEmpty {
                input.append(["type": "message", "role": "user", "content": [["type": "input_text", "text": shown]]])
            }
        }
    }
    let tools = (request["tools"] as? [[String: Any]] ?? []).compactMap { $0["function"] as? [String: Any] }
        .map {
            [
                "type": "function", "name": $0["name"] ?? "", "description": $0["description"] ?? "",
                "parameters": $0["parameters"] ?? [:], "strict": false,
            ] as [String: Any]
        }
    // Without "store": false, OpenAI would keep the whole conversation for its own lookups. Then its thoughts have to
    // come along, locked.
    let body: [String: Any] = [
        "model": gptModel, "store": false, "include": ["reasoning.encrypted_content"], "reasoning": ["effort": "high"],
        "max_output_tokens": 25_000,
        "instructions": rules, "tools": tools, "input": input,
    ]
    return try? JSONSerialization.data(withJSONObject: body, options: .sortedKeys)
}

/// Everything in the body except Mycelium's own rules and the list of lookups, read from the body itself so that
/// nothing is forgotten.
func gptInWords(_ body: Data) -> String? {
    guard let body = try? JSONSerialization.jsonObject(with: body) as? [String: Any],
        let input = body["input"] as? [[String: Any]]
    else { return nil }
    return input.map { item in
        switch item["type"] as? String {
        case "message":
            return item["content"] as? String
                ?? (item["content"] as? [[String: Any]] ?? []).map {
                    $0["text"] as? String ?? $0["refusal"] as? String ?? ""
                }.joined(separator: "\n")
        case "function_call_output": return item["output"] as? String ?? ""
        case "function_call": return "Lookup: \(item["name"] ?? "") \(item["arguments"] ?? "")"
        case "reasoning":
            let summary = (item["summary"] as? [[String: Any]] ?? []).compactMap { $0["text"] as? String }.joined(
                separator: " ")
            return
                "(GPT's own thoughts, sent back to it: \((item["encrypted_content"] as? String ?? "").count) characters that only OpenAI can read) \(summary)"
        default:
            return String(
                decoding: (try? JSONSerialization.data(withJSONObject: item, options: .sortedKeys)) ?? Data(),
                as: UTF8.self)
        }
    }.joined(separator: "\n\n")
}

struct GPTReply {
    var text = "", calls: [[String: Any]] = [], items: [[String: Any]] = []
    var dollars = 0.0, problem: String?
}

/// Nil if it is not an answer at all.
func readGPT(_ data: Data) -> GPTReply? {
    guard let whole = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
        let output = whole["output"] as? [[String: Any]]
    else { return nil }
    var reply = GPTReply(dollars: gptDollars(whole["usage"] as? [String: Any] ?? [:]))
    if whole["status"] as? String == "failed" {
        reply.problem =
            "GPT did not finish. " + ((whole["error"] as? [String: Any])?["message"] as? String ?? "").prefix(300)
        return reply
    }
    if whole["status"] as? String == "incomplete" {
        let why = (whole["incomplete_details"] as? [String: Any])?["reason"] as? String
        reply.problem =
            why == "content_filter" ? "GPT declined to answer this." : "GPT's answer was too long and got cut off."
        return reply
    }
    let messages = output.filter { $0["type"] as? String == "message" }
    // What it says on the way to the answer is no answer.
    let last = messages.filter { $0["phase"] as? String != "commentary" }
    let parts = (last.isEmpty ? messages : last).flatMap { $0["content"] as? [[String: Any]] ?? [] }
    if parts.contains(where: { $0["type"] as? String == "refusal" }) {
        reply.problem = "GPT declined to answer this."
        return reply
    }
    reply.text = parts.filter { $0["type"] as? String == "output_text" }.compactMap { $0["text"] as? String }.joined()
    reply.calls = output.filter { $0["type"] as? String == "function_call" }.map {
        [
            "id": $0["call_id"] ?? "", "type": "function",
            "function": ["name": $0["name"] ?? "", "arguments": $0["arguments"] as? String ?? "{}"],
        ]
    }
    // All of them, with every field: OpenAI's own library says that they have to come back like that.
    reply.items = output
    return reply
}

/// For a million tokens: $0.10 read, $0.125 read and kept for the next request, $0.01 read again and $0.50 written.
/// Above 272,000 at once, twice that and 1.5 times for what is written.
/// https://developers.openai.com/api/docs/models/gpt-6-luna, December 2026.
func gptDollars(_ usage: [String: Any]) -> Double {
    func count(_ name: String, in usage: [String: Any]) -> Double { (usage[name] as? NSNumber)?.doubleValue ?? 0 }
    let details = usage["input_tokens_details"] as? [String: Any] ?? [:]
    let all = count("input_tokens", in: usage)
    let again = count("cached_tokens", in: details)
    let kept = count("cache_write_tokens", in: details)
    let isLong = all > 272_000
    return
        ((max(0, all - again - kept) * 0.1 + kept * 0.125 + again * 0.01) * (isLong ? 2 : 1) + count(
            "output_tokens", in: usage) * 0.5 * (isLong ? 1.5 : 1)) / 1_000_000
}
