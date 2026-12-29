// How long searching and the day take with much data.

import Foundation

/// Ask got a minute slower once, because each text from a picture was checked again. The limit is generous, for a busy
/// Mac.
func testPictureSpeed() async throws {
    let store = newStore()
    let now = Date()
    let image = Data("a".utf8)
    let text = (0..<60).map { "line \($0) about kites and the harbour" }.joined(separator: "\n")
    for number in 0..<3000 {
        try store.save(
            Capture(
                date: now - Double(4000 - number), app: "App", bundleID: "test.notes", title: "Plan \(number)",
                url: nil, text: "Moment \(number)\n" + text, fromPicture: number % 2 == 0),
            image: number < 850 ? image : nil)
    }
    for id in try store.savedPictures() {
        _ = try store.save(
            PictureWords(
                result: .read, words: "picture \(id)\n" + text.replacingOccurrences(of: "kites", with: "boats"),
                rules: pictureRulesVersion), of: id)
    }

    var start = Date()
    var library = try Library(store: store, memory: PeopleMemory(), blocked: [], now: now)
    let first = Date().timeIntervalSince(start)
    start = Date()
    try await library.use(PictureReader(store: store) { PictureRules(blocked: [], savesChats: true) })
    let second = Date().timeIntervalSince(start)
    print(
        "Getting Ask ready with 3,000 moments took \(Int(first * 1000)) ms, and with the words of 850 pictures \(Int(second * 1000)) ms more."
    )
    check(library.things.count { $0.picture != nil } == 850 && first + second < 15, "Ask has to be ready soon")
}

func measureSearch() throws {
    let store = newStore()
    let words = ["harbour", "lantern", "garden", "ประชุม", "งบประมาณ", "bridge", "survey", "report"]
    for number in 1...2000 {
        let text = (0..<400).map { words[($0 * 7 + number) % words.count] }.joined(separator: " ")
        try store.save(example(text), image: nil)
    }
    let start = Date()
    check(try store.search("giraffe").isEmpty, "searching everything")
    print("Searching 2,000 captures of about 4,000 characters took \(Int(Date().timeIntervalSince(start) * 1000)) ms.")
}

/// One made-up day of eight hours, with a new page every 50 seconds. Prints what counting it costs.
@MainActor
func measureDay() async throws {
    let mac = FakeMac()
    let time = ScreenTime(recorder: mac.recorder, eyes: mac.eyes)
    mac.recorder.start()
    mac.front = FakeMac.chrome
    var now = readTime("2026-03-02T09:00")!
    let size = try mac.store.bytesUsed()
    let before = clock()
    for tick in 0..<5760 {
        let page = tick / 10
        (mac.title, mac.pageTitle, mac.url) = (
            "Page \(page) - Google Chrome", "Page \(page) about lanterns",
            "https://site\(page % 40).example/page/\(page)"
        )
        now += 5
        await time.tick(now: now)
    }
    time.save(now: now)
    let cpu = Double(clock() - before) / Double(CLOCKS_PER_SEC)
    print(
        String(
            format: "Counting a made-up day of 8 hours took %.2f s of CPU and %d KB of storage.", cpu,
            (try mac.store.bytesUsed() - size) / 1000))
}

/// A month of visits, and one place among many moments.
@MainActor
func measureMemory() throws {
    let store = newStore()
    let start = readTime("2026-03-01")!
    for day in 0..<30 {
        let visits = (0..<576).map { number in
            Visit(
                app: FakeMac.chrome, title: "Page \(day * number) about lanterns",
                url: "https://site\(number % 40).example/page/\(number)", seconds: 50,
                playing: false, now: start + Double(day) * 86_400 + Double(number) * 50)!
        }
        try store.save(ScreenDay(day: "day \(day)"), visits: visits)
    }
    let text = String(repeating: "harbour lantern garden bridge ", count: 130)
    for number in 0..<2000 {
        try store.save(
            Capture(
                date: start + Double(number) * 60, app: "Chrome", bundleID: FakeMac.chrome.bundleID,
                title: "Page - Google Chrome",
                url: "https://site\(number % 40).example/", text: text, fromPicture: false), image: nil)
    }

    func milliseconds(_ work: () throws -> Void) rethrows -> Int {
        let before = Date()
        try work()
        return Int(Date().timeIntervalSince(before) * 1000)
    }
    let organising = try milliseconds { while try store.organise() {} }
    var found = 0
    let topic = try milliseconds {
        check(
            try store.memories(about: ["page 58"], from: start, to: start + 40 * 86_400) { _ in true }.visits.isEmpty
                == false, "a month")
    }
    let place = try milliseconds {
        try store.captures(in: ["site7.example"]) { _ in
            found += 1
            return true
        }
    }
    check(found == 50, "every moment of one place")
    print(
        "Organising 2,000 moments took \(organising) ms. A topic in a month of 17,280 visits took \(topic) ms, and one place's moments \(place) ms."
    )
}
