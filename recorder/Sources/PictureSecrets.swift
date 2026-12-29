// PictureSecrets.swift: finds passwords and bank numbers in words that were read from a picture. There a label can be
// read wrong ("Passvvord"), its value can stand beside or below it, and names and times stand between a question and
// its answer.
// Used before the words of a picture are saved, and on the whole page again before some of its lines go to a model.

import CoreGraphics
import Foundation

private func pattern(_ text: String) -> NSRegularExpression { try! NSRegularExpression(pattern: text) }
private func has(_ pattern: NSRegularExpression, _ text: String) -> Bool {
    pattern.firstMatch(in: text, range: NSRange(location: 0, length: (text as NSString).length)) != nil
}

// MARK: Labels that were read wrong

/// What a reader takes for each other becomes the same: vv and w, rn and m, 0 and o, 1 and l and i.
private func shape(_ text: String) -> [Character] {
    let same: [Character: Character] = [
        "0": "o", "1": "i", "l": "i", "|": "i", "!": "i", "5": "s", "$": "s", "4": "a", "@": "a", "3": "e", "8": "b",
    ]
    let small = text.lowercased().folding(options: .diacriticInsensitive, locale: nil).map { same[$0] ?? $0 }.filter {
        $0.isLetter
    }
    return Array(String(small).replacingOccurrences(of: "vv", with: "w").replacingOccurrences(of: "rn", with: "m"))
}

private func distance(_ a: [Character], _ b: [Character]) -> Int {
    var row = Array(0...b.count)
    for (i, one) in a.enumerated() {
        var corner = row[0]
        row[0] = i + 1
        for (j, other) in b.enumerated() {
            (corner, row[j + 1]) = (row[j + 1], min(row[j + 1] + 1, row[j] + 1, corner + (one == other ? 0 : 1)))
        }
    }
    return row[b.count]
}

private let longLabels = [
    "password", "passcode", "passphrase", "security code", "recovery code", "recovery key", "secret key", "private key",
    "access key", "encryption key",
].map { (text: $0, shape: shape($0)) }

/// Real words that are nearly one of them.
private let otherWords: Set<String> = ["passport", "passports", "passwords", "passcodes"]
private let pieces = pattern("[\\p{L}\\p{M}\\p{N}|$@!]+")
private let thai = pattern("[\\u0E00-\\u0E7F](?:[ ]?[\\u0E00-\\u0E7F])*")

/// Without the small signs above and below, which are lost first.
private func thaiShape(_ text: String) -> [Unicode.Scalar] {
    text.unicodeScalars.filter { (0x0E01...0x0E2E).contains($0.value) || [0x0E32, 0x0E40, 0x0E41].contains($0.value) }
}
private let thaiLabels = ["รหัสผ่าน", "รหัสลับ", "พาสเวิร์ด"].map(thaiShape)

/// "Pass Word: x", "Passvvord: x" and "P assword: x" become "password: x", so that the rules of Secrets.swift find
/// them.
func repairLabels(_ line: String) -> String {
    let source = line as NSString
    let words = pieces.matches(in: line, range: NSRange(location: 0, length: source.length)).map(\.range)
    let shapes = words.map { shape(source.substring(with: $0)) }
    var changes: [(NSRange, String)] = []
    var index = 0
    while index < words.count {
        var best: (far: Int, count: Int)?
        var length = 0
        for count in 1...min(10, words.count - index) {
            let last = index + count - 1
            if count > 1 {
                let gap = NSRange(
                    location: NSMaxRange(words[last - 1]), length: words[last].location - NSMaxRange(words[last - 1]))
                guard source.substring(with: gap).allSatisfy({ " -_.".contains($0) }),
                    count <= 3 || (index...last).allSatisfy({ shapes[$0].count <= 2 })
                else { break }
            }
            length += shapes[last].count
            guard (6...14).contains(length),
                !(count == 1 && otherWords.contains(source.substring(with: words[index]).lowercased()))
            else { continue }
            let whole = shape(
                source.substring(
                    with: NSRange(
                        location: words[index].location, length: NSMaxRange(words[last]) - words[index].location)))
            for label in longLabels where abs(label.shape.count - whole.count) <= 2 {
                let far = distance(whole, label.shape)
                // Two wrong letters only in one piece, or "my password" would be one.
                if far <= (count == 1 && label.shape.count >= 8 ? 2 : 1), far < best?.far ?? 9 { best = (far, count) }
            }
        }
        guard let best else {
            index += 1
            continue
        }
        // A piece that is the label itself is found later, without the word before it.
        if best.far > 0, best.count > 1,
            (index..<index + best.count).contains(where: { one in longLabels.contains { $0.shape == shapes[one] } })
        {
            index += 1
            continue
        }
        let range = NSRange(
            location: words[index].location, length: NSMaxRange(words[index + best.count - 1]) - words[index].location)
        changes.append((range, "password"))
        index += best.count
    }
    for run in thai.matches(in: line, range: NSRange(location: 0, length: source.length)).map(\.range) {
        let text = source.substring(with: run)
        guard !text.contains("รหัสผ่าน") else { continue }
        let letters = Array(text.unicodeScalars)
        let places = letters.indices.filter { !thaiShape(String(letters[$0])).isEmpty }
        search: for label in thaiLabels {
            for count in [label.count, label.count - 1, label.count + 1] where places.count >= count {
                for start in 0...(places.count - count) {
                    let part = places[start..<start + count]
                    guard distance(part.map { Character(letters[$0]) }, label.map { Character($0) }) <= 1 else {
                        continue
                    }

                    var end = part.last! + 1
                    while end < letters.count, thaiShape(String(letters[end])).isEmpty, letters[end] != " " { end += 1 }  // the signs of its last letter
                    func size(_ some: ArraySlice<Unicode.Scalar>) -> Int {
                        some.reduce(0) { $0 + String($1).utf16.count }
                    }
                    changes.append(
                        (
                            NSRange(
                                location: run.location + size(letters[..<part.first!]),
                                length: size(letters[part.first!..<end])), "รหัสผ่าน"
                        ))
                    break search
                }
            }
        }
    }
    let result = NSMutableString(string: source)
    for (range, text) in changes.sorted(by: { $0.0.location > $1.0.location }) {
        result.replaceCharacters(in: range, with: text)
    }
    return result as String
}

// MARK: Bank numbers

private let bankWord = pattern(
    "(?i)(?<![a-z])(?:bank\\w*|iban|a/c|acct|acc(?:ount)?s? ?(?:no|nr|num|number|#)|account|routing|sort code|konto\\w*)(?![a-z])|บัญชี|ธนาคาร|เลขที่บช"
)
private let otherNumber = pattern(
    "(?i)(?<![a-z])(?:orders?|phone|tel|mobile|call|track\\w*|parcel|ref\\w*|invoice|ticket|booking)(?![a-z])|โทร|พัสดุ|ค(?:ำ|ํา)สั่งซื้อ"
)

/// 9 to 18 digits, also with spaces and dashes, and with a letter that looks like one.
private let longNumber = pattern("(?<![\\w])([\\dOolI|](?:[ .\\-–]{0,2}[\\dOolI|]){8,17})(?![\\w])")
private let ibanStart = pattern(
    "(?<![A-Za-z0-9])[A-Z]{2}[ ]?[0-9OIl]{2}(?:[ \\n.\\-]{0,3}[A-Z0-9lo]){9,30}(?![A-Za-z0-9])")
private let cardNumber = pattern("(?<!\\d)\\d(?:[ .\\-–\\n]{0,3}\\d){12,18}(?!\\d)")

/// The country, two check digits, and a rest of 97 that is 1.
private func isIBAN(_ text: some StringProtocol) -> Bool {
    let all = Array(text)
    guard (15...34).contains(all.count) else { return false }
    return (all[4...] + all[..<4]).reduce(0) { rest, one in
        one.wholeNumberValue.map { (rest * 10 + $0) % 97 } ?? one.asciiValue.map { (rest * 100 + Int($0) - 55) % 97 }
            ?? 0
    } == 1
}

/// The parts of the text, which has all lines, that are the number of an account or a card.
private func bankNumbers(_ lines: [String]) -> NSIndexSet {
    let text = lines.joined(separator: "\n")
    let source = text as NSString
    let all = NSRange(location: 0, length: source.length)
    let hide = NSMutableIndexSet()
    for match in ibanStart.matches(in: text, range: all).map(\.range) {
        let places = (match.location..<NSMaxRange(match)).filter { place in
            source.substring(with: NSRange(location: place, length: 1)).first.map { $0.isLetter || $0.isNumber } == true
        }
        let whole = String(places.map { Character(source.substring(with: NSRange(location: $0, length: 1))) })
            .uppercased()
        // The number may be followed by other words in capitals. If a digit was read wrong, the check fails, so its
        // look counts too.
        if let count = (15...34).reversed().first(where: { $0 <= whole.count && isIBAN(whole.prefix($0)) }) {
            hide.add(in: NSRange(location: match.location, length: places[count - 1] + 1 - match.location))
        } else if whole.count >= 15, whole.filter(\.isNumber).count >= 10 {
            hide.add(in: match)
        }
    }
    for match in cardNumber.matches(in: text, range: all).map(\.range) {
        let digits = source.substring(with: match).filter(\.isNumber)
        if hasSecrets(digits) { hide.add(in: match) }
    }

    var start = 0
    for (index, line) in lines.enumerated() {
        defer { start += (line as NSString).length + 1 }
        let isHere = has(bankWord, line)
        guard
            isHere
                || !has(otherNumber, line)
                    && [index - 1, index + 1].contains(where: { lines.indices.contains($0) && has(bankWord, lines[$0]) }
                    )
        else { continue }
        for match in longNumber.matches(in: line, range: NSRange(location: 0, length: (line as NSString).length)).map(
            \.range) where (line as NSString).substring(with: match).filter(\.isNumber).count >= 7
        {
            hide.add(in: NSRange(location: start + match.location, length: match.length))
        }
    }
    return hide
}

// MARK: Short labels and ID numbers

/// Short labels have to be read right, or every other word would be one. Only the value is left out.
private struct Labelled {
    let inLine: NSRegularExpression, atEnd: NSRegularExpression, alone: NSRegularExpression, near: NSRegularExpression?

    /// `sure` has to stand between the label and the value in one line.
    init(_ label: String, _ value: String, sure: String = "", near: String? = nil) {
        // Cleaned text has this letter in two parts.
        let label = "(?i:(?<![\\p{L}\\p{N}])(?:\(label)))".replacingOccurrences(of: "ำ", with: "(?:ำ|ํา)")
        let more = "(?i:\\W{0,3}(?:code|number|no|nr|num|id|เลขที่|เลข|รหัส|หมายเลข)(?!\\p{L}))?"
        inLine = pattern(
            label + more + "(?i:\\W{0,3}(?:is|คือ)(?!\\p{L}))?" + (sure.isEmpty ? "[^\\p{L}\\p{N}]{0,5}" : sure)
                + "(\(value))")
        atEnd = pattern(label + more + "\\W*$")
        alone = pattern("^[^\\p{L}\\p{N}]*(\(value))[^\\p{L}\\p{N}]*$")
        self.near = near.map { pattern("(?i)" + $0) }
    }
}
private let labelled = [
    Labelled("p/?w|pswd|psw|pwd", "\\S.*", sure: "\\s*[:=：]\\s*"),
    Labelled("p/?w|pswd|psw|pwd", "(?=\\S*\\d)\\S{6,}", sure: "\\s+"),
    Labelled(
        "(?:wi-?fi |network |security |wpa\\d? )?key", "\\S.*", sure: "\\s*[:=：]\\s*",
        near: "(?<![a-z])(?:wi-?fi|wlan|ssid|network|router|hotspot|pass\\w*|pw)(?![a-z])|ไวไฟ|รหัส|เครือข่าย"),
    Labelled("wi-?fi|wlan|ไวไฟ", "(?=\\S*[A-Za-z])(?=\\S*\\d)(?!\\d+[.]|802)\\S{6,}", sure: "\\s+"),
    Labelled("pin|รหัส ?pin|รหัสพิน|พิน", "\\d{4,8}(?![\\p{L}\\p{N}])"),
    Labelled("cvv2?|cvc2?|cvn|security code", "\\d{3,4}(?![\\p{L}\\p{N}])"),
    Labelled(
        "passport|เลข(?:ที่)?หนังสือเดินทาง|หนังสือเดินทาง|พาสปอร์ต", "[A-Za-z]{0,2}[ ]?\\d(?:[ -]?\\d){5,8}(?![\\p{L}\\p{N}])"),
    Labelled("ssn|social security", "\\d{3}[ -]?\\d{2}[ -]?\\d{4}(?![\\p{L}\\p{N}])"),
    Labelled(
        "เลข(?:ประจำตัว|บัตร)ประชาชน|เลขประจำตัวประชาชน|เลขประจำตัว|บัตรประชาชน|(?:thai |national )?id card|national id|citizen id",
        "\\d(?:[ -]{0,2}\\d){12}(?!\\d)"),
]

/// Between a label and its value: ":", ";", " - ", ". ", "is", and "for the boat is".
private let anySign =
    "(?:(?: (?:for|to|of|at) [^\\n:=;]{1,24}?)?(?:\\s*[:=：;]\\s*|\\W{1,3}(?:is|คือ)(?!\\p{L})[^\\p{L}\\p{N}]{0,3})|\\s*[-–—>→]+\\s+|\\s+[-–—>→]+\\s*|\\s*\\.\\s+)"

/// The same labels with a looser sign, where the value has to look like one: these signs also stand in titles and
/// sentences.
private let loose: [(label: NSRegularExpression, isValue: ([String]) -> Bool)] = {
    func label(_ words: String) -> NSRegularExpression {
        pattern("(?i)(?<![\\p{L}\\p{N}])(?:\(words))[\"'”’]?" + anySign + "(\\S.*)")
    }
    let about: Set<String> = [
        "required", "needed", "changed", "incorrect", "invalid", "expired", "manager", "reset", "protected", "saved",
        "settings", "hidden", "optional", "strength", "must", "same", "case", "help",
    ]
    let network: Set<String> = [
        "wifi", "wi-fi", "wlan", "network", "networks", "internet", "connected", "connecting", "disconnected",
        "connection", "available", "unavailable", "enabled", "disabled", "settings", "system", "preferences", "guest",
        "guests", "lobby", "included",
        "signal", "strong", "speed", "ghz", "mbps", "router", "secure", "secured", "unsecured", "none", "unknown",
        "searching", "auto", "calling", "assist", "down", "slow", "password", "bluetooth", "ethernet",
    ]
    func isOrdinary(_ word: String, _ more: Set<String>, all: Bool = false) -> Bool {
        !looksLikePassword(word) && (more.contains(word.lowercased()) || isEverydayWord(word, all: all))
    }
    return [
        // "The pw is wrong", "pw - can you send it". Any other first word begins a password.
        (
            label("p/?w|pswd|psw|pwd"),
            {
                looksLikePassword($0[0]) || $0.count > 1 && $0.contains(where: looksLikePassword)
                    || $0.count <= 6 && !isOrdinary($0[0], about)
            }
        ),
        // "Reset password - Harbour" is the title of a page.
        (
            label(
                "(?<!forgot |reset |change |update |new to |manage |create |forgotten |your )(?:pass(?:word|code|phrase)|passwd|wi-?fi pass|รหัสผ่าน)"
            ),
            {
                looksLikePassword($0[0]) || $0.count > 1 && $0.contains(where: looksLikePassword)
                    || $0.count <= 4 && !isOrdinary($0[0], about)
            }
        ),
        (
            label("wi-?fi|wlan|hotspot|ไวไฟ|ไวฟาย"),
            { words in
                words.contains(where: looksLikePassword)
                    || words.count <= 3 && !words.contains { isOrdinary($0, network) }
                        && !(words.count == 1 && isEverydayWord(words[0], all: true))
            }
        ),
        // "Key: C major" and "Key: three ideas" are no keys.
        (
            label("(?:[\\p{L}-]+ )?key"),
            { looksLikePassword($0[0]) || $0.count == 1 && $0[0].count >= 6 && !isOrdinary($0[0], about, all: true) }
        ),
    ]
}()

/// In one line: only the value goes.
private func hideLoose(_ line: String) -> String {
    var line = line
    for (label, isValue) in loose {
        let source = line as NSString
        guard let match = label.firstMatch(in: line, range: NSRange(location: 0, length: source.length)),
            case let value = source.substring(with: match.range(at: 1)), value != hiddenMark
        else { continue }
        let words = value.split(whereSeparator: \.isWhitespace).map {
            $0.trimmingCharacters(in: CharacterSet(charactersIn: ".,;:?\"'“”()"))
        }.filter { !$0.isEmpty }
        if !words.isEmpty, isValue(words) {
            line = source.replacingCharacters(in: match.range(at: 1), with: hiddenMark)
        }
    }
    return line
}

private let bareSSN = pattern("(?<![\\p{N}-])(\\d{3}-\\d{2}-\\d{4})(?![\\p{N}-])")
private let thirteen = pattern("(?<![\\p{N}-])(\\d(?:[ -]{0,2}\\d){12})(?![\\p{N}-])")

/// The last digit of a Thai ID number follows from the others.
private func isThaiID(_ text: String) -> Bool {
    let digits = text.compactMap(\.wholeNumberValue)
    guard digits.count == 13, digits[0] > 0, Set(digits).count > 1 else { return false }
    return (11 - digits.prefix(12).enumerated().reduce(0) { $0 + $1.element * (13 - $1.offset) } % 11) % 10
        == digits[12]
}

private func hideFirst(_ found: [NSTextCheckingResult], in text: String) -> String {
    let result = NSMutableString(string: text)
    for match in found.reversed() { result.replaceCharacters(in: match.range(at: 1), with: hiddenMark) }
    return result as String
}

private func hideLabelled(_ texts: [String], beside: (Int) -> [Int]) -> [String] {
    func all(_ pattern: NSRegularExpression, _ text: String) -> [NSTextCheckingResult] {
        pattern.matches(in: text, range: NSRange(location: 0, length: (text as NSString).length))
    }

    var result = texts
    for index in texts.indices {
        result[index] = hideFirst(all(bareSSN, result[index]), in: result[index])
        if !has(otherNumber, result[index]) {
            result[index] = hideFirst(
                all(thirteen, result[index]).filter {
                    isThaiID((result[index] as NSString).substring(with: $0.range(at: 1)))
                }, in: result[index])
        }
        for one in labelled {
            if let near = one.near,
                !(max(0, index - 3)...min(texts.count - 1, index + 3)).contains(where: { has(near, texts[$0]) })
            {
                continue
            }
            result[index] = hideFirst(all(one.inLine, result[index]), in: result[index])
            guard has(one.atEnd, texts[index]) else { continue }
            for other in Set(beside(index) + [index + 1]) where texts.indices.contains(other) {
                result[other] = hideFirst(all(one.alone, result[other]), in: result[other])
            }
        }
    }
    return result
}

// MARK: All of it

private let asksForSecret = pattern(
    "(?i)pass|(?<![a-z])(?:pw|pswd|pwd|wi-?fi|code|pin|log-?in|key|combo)(?![a-z])|รหัส|พาส|ไวไฟ")

/// "Mina Park", "10:32", "Yesterday 10:32 PM", "Seen" and "Delivered" stand between messages.
private let betweenMessages = pattern(
    "^\\W*(?:(?:\\p{Lu}[\\p{L}'’.-]*|@?[a-z]+[._][a-z._]+)(?: \\p{Lu}[\\p{L}'’.-]*){0,2}(?:[ ,·•]+\\d{1,2}[:.]\\d\\d(?: ?[AaPp]\\.?[Mm]\\.?)?)?|(?i:(?:today|yesterday|(?:mon|tues?|wed(?:nes)?|thu(?:rs)?|fri|sat(?:ur)?|sun)(?:day)?|seen|read|sent|delivered|edited)?[ ,]*(?:at )?(?:\\d{1,2}[:.]\\d\\d(?: ?[ap]\\.?m\\.?)?)?)|[\\p{Thai} ]{0,12}\\d{1,2}[:.]\\d\\d(?: ?น\\.?)?)\\W*$"
)
private let oneName = pattern("^\\W*\\p{Lu}[\\p{L}'’]+\\W*$")
private let onlyLabel = pattern(
    "(?i)^(?!\\W*(?:forgot|change|reset|no|new to|manage|save)\\b)(?:[^\\s:：=]+[ \\t]+){0,3}\(wordLabels)[\"'”’]?\\W*$")

/// Goes up with each change of the rules in this file.
/// Words from before a change stay out of every search until PictureQueue has checked them again, see `checkedAgain`.
let pictureRulesVersion = 2

struct PictureSecrets {
    /// The words without what has to be hidden, line for line.
    var lines: [PictureLine]

    /// A password or key stands beside its label, or is one by its look. Then none of the words of the picture are
    /// kept.
    var isSecret: Bool
}

/// Lines without a place (from saved words) have a box of no size, and are only read in their order.
func hidePictureSecrets(_ lines: [PictureLine], title: String = "", parts: [[Int]] = []) -> PictureSecrets {
    let texts = lines.map { clean($0.text) }
    var hidden: Set<Int> = []
    var result = texts

    // Numbers first, while the lines are as they were. Only they are left out, and the rest of the line stays.
    let numbers = bankNumbers(texts)
    var start = 0
    for (index, text) in texts.enumerated() {
        let size = (text as NSString).length
        let line = NSMutableString(string: text)
        numbers.enumerateRanges(in: NSRange(location: start, length: size), options: .reverse) { range, _ in
            line.replaceCharacters(
                in: NSRange(location: range.location - start, length: range.length), with: hiddenMark)
        }
        result[index] = line as String
        start += size + 1
    }

    /// What stands beside a line and right under it.
    func beside(_ index: Int, not skip: (Int) -> Bool = { _ in false }) -> [Int] {
        let box = lines[index].box
        guard box.height > 0 else { return [] }
        let others = lines.indices.filter { $0 != index && lines[$0].box.height > 0 && !skip($0) }
        let right = others.filter {
            abs(lines[$0].box.midY - box.midY) < max(box.height, lines[$0].box.height) * 0.7
                && lines[$0].box.minX >= box.midX && lines[$0].box.minX - box.maxX < 0.35
        }
        let below = others.filter {
            box.midY - lines[$0].box.midY > box.height * 0.7 && box.minY - lines[$0].box.maxY < box.height * 3
                && lines[$0].box.minX < box.maxX && lines[$0].box.maxX > box.minX - 0.03
        }
        return right + (below.max { lines[$0].box.midY < lines[$1].box.midY }.map { [$0] } ?? [])
    }
    result = hideLabelled(result) { beside($0) }

    let repaired = result.map(repairLabels)
    let isSecret = [repaired, result].contains { hasSecrets(([title] + $0).joined(separator: "\n")) }

    for (index, line) in repaired.enumerated() {
        let shown = hideLoose(hideSecrets(line, codes: false))
        if shown != line { result[index] = shown }
        guard has(onlyLabel, line) else { continue }
        // What stands under it, and beside it, is its value. A line of its own for each, also if another column was
        // read in between.
        if index + 1 < texts.count, hasSecrets(line + "\n" + repaired[index + 1]) { hidden.insert(index + 1) }
        if !line.contains("?") { hidden.formUnion(beside(index) { has(onlyLabel, repaired[$0]) }) }
    }

    // A question and its answer, by the rule for saved chats: in the order it was read, in each part of the page, and
    // each time also without the names and times between the messages.
    let hasPlaces = lines.contains { $0.box.height > 0 }
    let down = lines.indices.sorted { lines[$0].box.midY > lines[$1].box.midY }
    var orders = [Array(texts.indices)] + parts
    if hasPlaces { orders += [down.filter { lines[$0].box.minX >= 0.3 }, down.filter { lines[$0].box.minX < 0.3 }] }
    for order in orders where order.contains(where: { has(asksForSecret, repaired[$0]) }) {
        // "Sunflower" can be a name or the answer, so once it counts as each.
        for some in [
            order, order.filter { !has(betweenMessages, repaired[$0]) },
            order.filter { !has(betweenMessages, repaired[$0]) || has(oneName, repaired[$0]) },
        ] {
            guard let first = some.firstIndex(where: { has(asksForSecret, repaired[$0]) }) else { continue }
            // Without a day, each at the same time: then what comes first asks.
            let answers = hideAnnounced(some[first...].map { (repaired[$0], .distantPast, false) }, bySaving: true)
            var lastAsked = -100
            for (place, index) in some[first...].enumerated() {
                if answers[place] == hiddenMark, place - lastAsked <= 30 { hidden.insert(index) }
                if has(asksForSecret, repaired[index]) { lastAsked = place }
            }
        }
    }
    for index in hidden { result[index] = hiddenMark }
    return PictureSecrets(lines: zip(lines, result).map { PictureLine(text: $1, box: $0.box) }, isSecret: isSecret)
}

func hidePictureSecrets(_ texts: [String]) -> (texts: [String], isSecret: Bool) {
    let hidden = hidePictureSecrets(texts.map { PictureLine(text: $0, box: .zero) })
    return (hidden.lines.map(\.text), hidden.isSecret)
}

extension PictureWords {
    /// By the rules of now, from the words alone. The column beside a chat is read first, as it was in the picture.
    var checkedAgain: PictureWords {
        guard rules != pictureRulesVersion, result == .read else { return self }
        let first = beside?.components(separatedBy: "\n") ?? []
        let rest = words?.components(separatedBy: "\n") ?? []
        let hidden = hidePictureSecrets(first + rest)
        var new = self
        new.rules = pictureRulesVersion
        (new.beside, new.words) = (
            first.isEmpty ? nil : hidden.texts.prefix(first.count).joined(separator: "\n"),
            rest.isEmpty ? nil : hidden.texts.dropFirst(first.count).joined(separator: "\n")
        )
        if hidden.isSecret { (new.result, new.beside, new.words, new.dots) = (.secret, nil, nil, nil) }
        return new
    }

    /// As they may leave the store: none that were checked by older rules. To check them now would take seconds for all
    /// pictures.
    var usable: PictureWords {
        guard rules != pictureRulesVersion else { return self }
        var new = self
        (new.beside, new.words) = (nil, nil)
        return new
    }
}
