// BroadTopics.swift: the broad topics, so that everything has a topic, also what fits none of the narrow ones.
//
// This is the only place where they are. Each is there only once something needs it. Its number never changes, so
// nothing else has to be saved about it. If you have a topic with nearly the same name, yours is used. If you remove
// one, its items get the next best.
//
// The examples are made up. The small AI learns from them. They are never shown, and Claude never gets them.

import Accelerate
import Foundation

struct BroadTopic: Sendable { var name: String, about: String, examples: [String] }

let broadTopics: [BroadTopic] = """
    News: articles about world events, politics, crime, disasters, elections and public affairs, newspaper home pages
     Parliament votes on new border law | dailyherald.example ; Breaking news, latest headlines and world news | morningtimes.example ; Police arrest three after bank robbery | citynews.example ; Storm leaves thousands without power | morningtimes.example ; Thieves used AI voices to trick a bank | dailyherald.example ; Peace talks start in the capital | morningtimes.example
    Business: companies, prices, markets, economy, jobs numbers, money and finance
     Carmaker cuts 2,000 jobs as sales fall | marketpaper.example ; Why rents and food prices keep rising | marketpaper.example ; Central bank raises interest rates | dailyherald.example ; Airline profits jump after merger | marketpaper.example ; Startup raises 40 million | bizwire.example ; What small firms pay for insurance | bizwire.example
    Tech: gadgets, phones, AI, software products, apps, internet and computers
     Hands on with the new folding phone | gadgetsite.example ; Chat assistant gets a memory update | technews.example ; The best noise cancelling earbuds tested | gadgetsite.example ; How to speed up an old laptop | YouTube ; New AI model released today | technews.example ; Is this app safe to use? | technews.example
    Health: body, illness, medicine, doctors, sleep, mental health
     Why do I wake up at 3 am? | healthsite.example ; Headache on one side: causes | healthsite.example ; Vitamin D: how much do you need | YouTube ; How to calm down before sleep | YouTube ; Side effects of antibiotics | healthsite.example ; Clinic: book a vaccination | clinic.example
    School: classes, homework, exams, studying, universities, essays
     Biology unit 4 revision notes | studyhub.example ; Assignment 2: due Friday | classroom.example ; How to write a strong conclusion | YouTube ; Past exam papers, 2025 | studyhub.example ; Admission requirements | university.example ; me: did you finish the essay / tom: half of it | WhatsApp
    Work: meetings, documents, projects, tasks, applications and office mail
     Weekly report draft | Docs ; Meeting notes, Tuesday | Docs ; Project board: to do, doing, done | taskapp.example ; Re: contract for March | Mail ; me: slides are ready for the client / ann: great | WhatsApp ; Invoice 118 | Mail
    Entertainment: films, series, music, games, celebrities, comedy and fun videos
     Season 2 finale explained | YouTube ; Funny dogs compilation | YouTube ; New single, official music video | YouTube ; Actor wins award | showsite.example ; Watch films online | filmstream.example ; Boss fight, no damage | YouTube
    Shopping: products, prices, reviews before buying, carts, orders and deliveries
     Running shoes, size 42 | shop.example ; Your cart (2 items) | shop.example ; Order confirmed, arrives Friday | Mail ; Best backpacks under 50 | reviews.example ; Black hoodie, 30% off | shop.example ; Online shopping: electronics, fashion, home | bigstore.example
    Social: feeds, profiles, posts, stories, followers and messages on social networks
     Home feed | Instagram ; lena.k: photos and videos | Instagram ; Notifications | Facebook ; Home / X | x.com ; Reels | Instagram ; r/funny | reddit.com
    Sports: matches, teams, players, races and results
     Final score: Tigers 3, Lions 1 | sportsite.example ; Race highlights, Monaco | YouTube ; Transfer rumours today | sportsite.example ; Tennis: world number one loses | sportsite.example ; Basketball schedule | sportsite.example ; Swimming world record | dailyherald.example
    Science: animals, space, nature, history and how things work
     How do volcanoes form? | YouTube ; Blue whale | Wikipedia ; The fall of the Roman empire | YouTube ; What is inside a black hole? | YouTube ; Why is the sky blue | science.example ; Photosynthesis | Wikipedia
    Tools: settings, sign-in pages, new tabs, files, downloads, converters and system pages
     Settings | Chrome ; New tab | Chrome ; Sign in to your account | login.example ; Downloads | Finder ; PNG to JPG converter | convert.example ; 404, page not found | web
    Everyday: small talk, plans with friends, errands, home, weather, maps and appointments
     me: see you at 8 / jo: ok | WhatsApp ; Rain this afternoon | weather.example ; Directions to the station | Maps ; mum: buy milk please / me: ok | WhatsApp ; Hairdresser: your appointment | Messages ; How to clean a coffee machine | YouTube
    """.split(separator: "\n").reduce(into: []) { all, line in
        if line.hasPrefix(" ") {
            all[all.count - 1].examples = line.components(separatedBy: " ; ").map {
                $0.trimmingCharacters(in: .whitespaces)
            }
            return
        }
        let parts = line.split(separator: ":", maxSplits: 1)
        all.append(
            BroadTopic(name: String(parts[0]), about: parts[1].trimmingCharacters(in: .whitespaces), examples: []))
    }

/// Their numbers are from here on, in the order above. New ones only at the end.
let firstBroad = 1001

extension Topic {
    /// One of those above, also if you gave it another name. Your own topic with such a name is not: it takes the broad
    /// one's place, but keeps all its items.
    var isBroad: Bool { Self.isBroad(id) }
    static func isBroad(_ id: Int) -> Bool { broadTopics.indices.contains(id - firstBroad) }
}

/// The topic that stands for each broad one now: yours with that name, or its own. Nil if you removed it.
func broadOnes(_ topics: [Topic], _ notes: TopicNotes) -> [Topic?] {
    broadTopics.enumerated().map { index, one in
        if let topic = topics.first(where: { $0.id == firstBroad + index })
            ?? topics.first(where: { isNearlySame($0.name, one.name) })
        {
            return topic
        }
        return notes.never.contains { isNearlySame($0, one.name) }
            || notes.removed.contains { $0.id == firstBroad + index }
            ? nil : Topic(id: firstBroad + index, name: one.name, about: one.about)
    }
}

/// Without an AI: by the website or app, and a few words. The best first, and all others after it, for when you do not
/// want that one.
func guessBroad(_ item: SortItem) -> [Int] {
    func number(_ name: String) -> Int { broadTopics.firstIndex { $0.name == name }! }
    let title = item.text.split(whereSeparator: \.isNewline).first.map { $0.lowercased() } ?? ""
    let key = item.place ?? "app " + item.app
    let isTool =
        ["settings", "sign in", "log in", "login", "new tab", "downloads", "404", "page not found", "untitled"].contains
    { title.hasPrefix($0) } || ["app com.apple.finder", "app com.apple.systempreferences"].contains(key)
    let found =
        if item.isTalk { "Everyday" } else if isTool { "Tools" } else if item.isMail { "Work" } else {
            switch Place(key: key, name: key).category {
            case .news: "News"
            case .shopping: "Shopping"
            case .social: "Social"
            case .games, .video: "Entertainment"
            case .learning: key.hasSuffix("wikipedia.org") ? "Science" : "School"
            case .productivity: "Work"
            case .web: "Tools"
            case .other: "Everyday"
            }
        }
    return [number(found), number("Everyday"), number("Tools")] + broadTopics.indices
}

/// The examples as the small AI reads them, like any other item.
let broadExamples = broadTopics.flatMap(\.examples)

/// The numbers of the examples, worked out once on this Mac.
struct SeedNumbers: Codable, Sendable { var model: String, texts: [String], numbers: [Data] }

/// Which broad topic fits best: one softmax regression over all of them. Its settings were tried out on made-up items,
/// so change none alone.
struct BroadLessons: Sendable {
    private var mean: [Float] = [], weights: [Float] = [], topics: [Int] = []
    private static let scale: Float = 8, shrink: Float = 0.001, rounds = 600

    /// `ones` is the topic for each broad one, nil if you removed it. `seeds` are the numbers of all examples in their
    /// order.
    init(_ seeds: [Data], _ examples: [SortedExample], _ ones: [Int?]) {
        let known = Array(Set(ones.compactMap { $0 })).sorted()
        var rows: [(numbers: [Float], topic: Int)] = zip(
            broadTopics.indices.flatMap { index in broadTopics[index].examples.map { _ in ones[index] } }, seeds
        ).compactMap { topic, data in
            topic.flatMap { topic in known.firstIndex(of: topic) }.flatMap { place in unpack(data).map { ($0, place) } }
        }
        let count = rows.count
        for one in examples where one.unsure.isEmpty && one.topics.count == 1 {
            if let place = known.firstIndex(of: one.topics.first!), let numbers = one.numbers.flatMap(unpack) {
                rows.append((numbers, place))
            }
        }
        guard known.count > 1, !rows.isEmpty else {
            topics = known
            return
        }
        let size = numbersPerItem + 1
        let kinds = known.count
        let all = rows.count
        mean = vDSP.divide(
            rows.reduce(into: [Float](repeating: 0, count: numbersPerItem)) { vDSP.add($0, $1.numbers, result: &$0) },
            Float(all))
        let table = rows.flatMap { prepared($0.numbers) }
        var turned = [Float](repeating: 0, count: table.count)
        vDSP_mtrans(table, 1, &turned, 1, vDSP_Length(size), vDSP_Length(all))
        // Every topic counts the same, however many examples it has.
        var counts = [Float](repeating: 0, count: kinds)
        for row in rows { counts[row.topic] += 1 }
        let present = Float(counts.count { $0 > 0 })
        let shares = rows.map { 1 / (present * counts[$0.topic]) }
        // With more than the examples above, a full step can be too long to settle.
        var step: Float = 1
        if all > count {
            var way = [Float](repeating: 1 / Float(size).squareRoot(), count: size)
            var sums = [Float](repeating: 0, count: all)
            var steepest: Float = 0
            for _ in 0..<20 {
                vDSP_mmul(table, 1, way, 1, &sums, 1, vDSP_Length(all), 1, vDSP_Length(size))
                vDSP_mmul(turned, 1, vDSP.multiply(sums, shares), 1, &way, 1, vDSP_Length(size), 1, vDSP_Length(all))
                steepest = vDSP.sumOfSquares(way).squareRoot()
                guard steepest > 0 else { break }
                way = vDSP.divide(way, steepest)
            }
            step = min(1, 1.8 / (steepest / 2 + Self.shrink))
        }

        var now = [Float](repeating: 0, count: size * kinds)
        var sums = [Float](repeating: 0, count: all * kinds)
        var slope = now
        for _ in 0..<Self.rounds {
            guard !Task.isCancelled else { return }
            vDSP_mmul(table, 1, now, 1, &sums, 1, vDSP_Length(all), vDSP_Length(kinds), vDSP_Length(size))
            for row in 0..<all {
                let places = row * kinds..<(row + 1) * kinds
                let most = sums[places].max()!
                var total: Float = 0
                for place in places {
                    sums[place] = exp(sums[place] - most)
                    total += sums[place]
                }
                for place in places {
                    sums[place] = (sums[place] / total - (place - row * kinds == rows[row].topic ? 1 : 0)) * shares[row]
                }
            }
            vDSP_mmul(turned, 1, sums, 1, &slope, 1, vDSP_Length(size), vDSP_Length(kinds), vDSP_Length(all))
            var pull = vDSP.multiply(Self.shrink, now)
            for kind in 0..<kinds { pull[numbersPerItem * kinds + kind] = 0 }
            now = vDSP.subtract(now, vDSP.multiply(step, vDSP.add(slope, pull)))
        }
        (weights, topics) = (now, known)
    }

    private func prepared(_ numbers: [Float]) -> [Float] {
        vDSP.multiply(Self.scale, vDSP.subtract(numbers, mean)) + [1]
    }

    /// All of them, the best first.
    func ranked(_ data: Data) -> [Int] {
        guard !weights.isEmpty, let numbers = unpack(data) else { return topics }
        var sums = [Float](repeating: 0, count: topics.count)
        vDSP_mmul(
            prepared(numbers), 1, weights, 1, &sums, 1, 1, vDSP_Length(topics.count), vDSP_Length(numbersPerItem + 1))
        return sums.indices.sorted { sums[$0] > sums[$1] }.map { topics[$0] }
    }
}
