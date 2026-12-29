// Secrets.swift: takes likely passwords, keys and card numbers out before text is saved, and again before an AI app
// sees it.
// It works from patterns, so it cannot recognise a password that stands alone without a label.

import Foundation

let hiddenMark = "[hidden]"

// Words that come before a secret, as in "API_KEY=…" or "Password: …".
private let labels = "(?:pin|token|\(wordLabels))"
let wordLabels =
    "(?:pass(?:word|code|phrase)?|passwd|pwd|secret|(?:api|access|private|secret|encryption)[ _-]?key"
    + "|recovery (?:code|key|phrase)|seed phrase|cvv2?|cvc|security code|รหัสผ่าน|รหัสลับ|รหัส)"

/// "The password is required." is a note about a password. Other words after "is" could be the password.
private let aboutPasswords = "[ \\t]+required[ \\t]*\\.?[ \\t]*$"

/// Each pattern hides its first group.
private let secretPatterns: [NSRegularExpression] = [
    "(-----BEGIN [A-Z ]*PRIVATE KEY-----[\\s\\S]*?(?:-----END [A-Z ]*PRIVATE KEY-----|\\z))",
    // Keys that announce themselves: OpenAI, Anthropic, Stripe, GitHub, GitLab, Slack, Google, AWS and others.
    "(?<![A-Za-z0-9])((?:sk-|[sr]k_(?:live|test)_|whsec_|gh[pousr]_|github_pat_|glpat-|xox[a-z]-|xapp-|hf_|npm_|shpat_"
        + "|AIza|AKIA|ASIA|ya29\\.|SG\\.)[A-Za-z0-9_.-]{10,})",
    "(eyJ[A-Za-z0-9_-]{8,}\\.[A-Za-z0-9_-]{8,}(?:\\.[A-Za-z0-9_-]*)?)",  // sign-in tokens (JWT)
    "(?i)bearer\\s+([A-Za-z0-9_.~+/=-]{10,})",
    "://[^\\s/:@]*:([^\\s/@]+)@",  // https://name:password@site
    // The label and the secret on one line. The whole rest of the line goes, as a password can have spaces. In WhatsApp
    // the time and the name of the chat stay, or the message could not be read.
    "(?im)(?<![A-Za-z])\(labels)[\"'”’]?[ \\t]*(?:[:=：]|\\bis\\b(?!\(aboutPasswords))|คือ)[ \\t]*([^\\n]+?)"
        + "(?=(?:, [^\\n,]*\\d{1,2}[:.]\\d\\d[^\\n,]*)?, (?:Sent to|Received from|Received in) |$)",
    // The label alone on a line, and the secret on the next one, as in a sign-in form. "Pin" and "Token" alone are also
    // buttons and headings, so there the next line needs a digit, or must be long. "Access token" and "Token:" are not.
    // The secret is only looked at, not used up: "PIN" after "Password" can be the password, or the label of the next
    // line.
    "(?im)(?<![A-Za-z])\(wordLabels)[ \\t]*[:*：]?[ \\t]*\\n[ \\t]*(?=(\\S+)[ \\t]*$)",
    "(?im)(?<![A-Za-z])(?:(?<=\\S[ \\t_-]{0,3})(?:pin|token)[ \\t]*[:*：]?|(?:pin|token)[ \\t]*[:*：])[ \\t]*\\n[ \\t]*(?=(\\S+)[ \\t]*$)",
    "(?im)^[ \\t]*(?:pin|token)[ \\t]*\\n[ \\t]*(?=\\S*\\d|\\S{16})(\\S+)[ \\t]*$",
].map { try! NSRegularExpression(pattern: $0) }

/// Long random-looking strings.
private let randomPatterns: [NSRegularExpression] = [
    "(?<![A-Za-z0-9_+=])((?=[A-Za-z0-9_+=]*[a-z])(?=[A-Za-z0-9_+=]*[A-Z])(?=[A-Za-z0-9_+=]*[0-9])[A-Za-z0-9_+=]{32,})",
    "(?<![A-Za-z0-9])([0-9a-fA-F]{32,})(?![A-Za-z0-9])",
].map { try! NSRegularExpression(pattern: $0) }

/// One-time codes: "your code is 123456", "123456 is your code". They stop working in minutes, and this also finds
/// years and other numbers. So they are only hidden from AI, and are still saved.
private let codePatterns: [NSRegularExpression] = [
    "(?i)(?:\\bcode|\\botp|รหัส)[^\\n\\d]{0,40}\\n?[ \\t]*(\\d{3}[ -]\\d{3}|\\d{4,8})(?!\\d)",
    "(?i)(?<!\\d)(\\d{3}[ -]\\d{3}|\\d{4,8}) (?:is your|เป็นรหัส|คือรหัส)",
].map { try! NSRegularExpression(pattern: $0) }

/// "The shed password is" or "password for the shed", with the password in the next message. Not "i hate password rules
/// so much".
private let announced = try! NSRegularExpression(
    pattern:
        "(?i)(?<![A-Za-z])\(labels)(?:\\W*$|\\W+(?:is|are|for|to|of|at|here|again|pls|plz|please|bro|man|now)\\b[^\\n]{0,20}$)"
)

/// Also as people type it: "pasword", "passwrod", "wifi pw", "door code", "code for the gate".
private let typedLabels =
    "(?:\(labels)|pas+w\\w+|pswd|psswd|pw|(?:wi-?fi|network) key|(?:door|gate|entry|entrance|building|alarm|safe|lock(?:er)?|room|garage|keypad|access|security) (?:code|number|combo)|log-?in)"

/// "Pass" and "code" are also ordinary words: "my bus pass", "this code is bad".
private let looseLabels = "(?:\(typedLabels)|(?<!bus |boarding |mountain |ski )pass|code)"

/// "Whats the wifi password", "can u send me the login" and "the code is": the answer can come later.
private let askedFor = try! NSRegularExpression(
    pattern:
        "(?i)(?:\\b(?:wh?ats?|what['’]s|send|give|gimme|tell|share|drop|remind|need|forgot|can (?:i|we) (?:get|have)|(?:any(?:one|body)|who|(?:do|did) (?:you|u)) (?:have|has|got|knows?|remembers?))\\b[^\\n]*(?<![A-Za-z])\(looseLabels)(?:\\W*$|\\W+(?:is|for|to|of|at|again|pls|plz|please|bro|man|now)\\b[^\\n]{0,20}$)"
        + "|(?<![A-Za-z])(?:\(typedLabels)|(?:the|wi-?fi|netflix|spotify) (?:pass|code))(?:\\W+is\\W*|\\W+(?:pls|plz|please)\\W*|\\s*\\?+\\s*)$|^\\W*(?:\\w+ )?(?:the )?code (?:for|to) (?:the|ur|your|my)\\b[^\\n]{0,20}$|รหัส(?!ไปรษณีย์|นักเรียน|นักศึกษา|วิชา|พนักงาน))"
)

/// Each of the two patterns needs one of these, so a long text without them is not looked through line by line.
private let partOfLabel = try! NSRegularExpression(
    pattern: "(?i)pin|token|pas|ps|pw|secret|key|code|phrase|cv|number|combo|log|รหัส")
func mayAskForPassword(_ text: String) -> Bool {
    partOfLabel.firstMatch(in: text, range: NSRange(location: 0, length: (text as NSString).length)) != nil
}
private let onlyDigits = try! NSRegularExpression(pattern: "^\\s*\\d{4,12}\\s*$")

/// Alone, or at the end after "it is": letters with a digit, such as "tulip77", and not "10mins", an address or "@sam".
private let passwordLike = try! NSRegularExpression(
    pattern:
        "(?:^\\W*|\\b(?:is|it['’]?s)\\b\\W*|[:=]\\s+)(?!\\d+[A-Za-z]{1,6}(?!\\S))(?!@|#|https?:|www\\.|\\S+@\\S+\\.)(?=\\S*[A-Za-z])(?=\\S*\\d)\\S{6,}\\s*$"
)

/// "Blue!sky9": nothing else looks like that.
private let surelyPassword = try! NSRegularExpression(
    pattern:
        "(?<!\\S)(?!@|#|https?:|www\\.|\\S+@\\S+\\.)(?=\\S*[a-z])(?:(?=\\S*\\d)(?=\\S*[A-Z!@#$%^&*_])|(?!\\S*\\.[A-Za-z0-9]{2,4}(?!\\S))(?![A-Za-z]+(?:\\*+[A-Za-z]{0,3}|&[A-Za-z]+)(?![^\\s.,!?]))(?=\\S*[A-Za-z0-9][!@#$%^&*_]+[A-Za-z0-9]))\\S{6,}"
)

/// Words that people write every day are no passwords, and a hidden "yes", "at 6" or "450" would lose what was agreed.
private let commonWords = Set(
    """
    a about ace after afternoon again age ago ah all almost already alright also always am amazing an and angry another any anyone anything anyway are around arrived as ask asleep at ate awake away awesome awful
    baby back bad bag bbl bc be beach beautiful because bed been before behind best bet better between big bit black blue boat book bored both boy break breakfast brb bring bro broken brother bruh bus busy but buy by bye
    cafe cake call called calling came can cant car cash cat cheap check chicken chill class clean close closed cloudy club coffee cold come coming congrats congratulations cool correct could crazy cry cute cya
    dad damn dang dark day days dead deadass deal def definitely depends did didnt died different dinner do doctor does doesnt dog done dont door down downstairs drink drive driving dude dumb
    each early easy eat eating eight eleven else empty end english enough eve even evening ever every everybody everyone everything everywhere exactly exam excited exhausted expensive extra
    facts failed fair family far fast few fine finally finished first five flight food for forever forget forgot four fr free friday friend friends from front full fun funny
    game gave get getting gift girl give gl glad gm gn go goin going gone gonna good goodbye goodnight got gotta great green group gtg guess guys gym
    had haha half happened happy hard has hate have havent hbd he headache hear hehe hell hello help her here hers hey hi him his history hm holy home homework hope hospital hot hour hours house how huge huh hungry hurry hurt
    i idc idgaf idk if ig ikr ill im imma important impossible in inside insane insta interesting into is isnt istg it its itll ive
    jeez jk just k kay kid kinda kk know knows last late later laugh least leave leaving left less let lets library lie like listen little live lmao loading lol lonely long look looking lost lot loud love low lowkey lucky lunch
    mad made make mall man many march market math maths may maybe me mean meet meeting message mid midnight might min mine mins minute minutes miss missed mom monday money month months more morning most mother mountain movie much mum music must my myself
    nah name near nearby need neither never new news next nice night nine no nobody none noodles noon nope normal nos not note nothing now np number nvm nm
    obviously of off ofc office ok okay okey old omg omw on once one ones ong only oops open or orange other others our ours out outside over own
    paid park parents party pass passed peace people perfect perhaps phone phones pick pier pink pizza place plane play playing please pls plz police pool poor possible practice pretty prob probably problem proud purple put
    queue quick quickly quiet rain raining rainy random read ready real really red relax remember reply restart rice right rn road room run running
    sad safe said sale same saturday saw say says scared school science sec second seconds see seen send sent seriously seven shame she shirt shop shopping short should shower shut shy sick since sister sit six sky sleep sleeping sleepy slow slowly small smh snow so some somebody someone something sometimes somewhere soon sorry sounds station stay still stop store stressed strong stupid such sunday sunny sure surprise sus sweet swim
    take taken talk taxi tbh tea teacher tell ten terrible test text than thank thanks that thats the their them then there theres these they theyre thing things think thirsty this those three through thursday thx ticket till time times tired tmr to today together told tomorrow tonight too took top total town traffic train tried trip true trust try tuesday tv twelve twice two ty tysm
    u ugh uh um uncle under understand uni university until up upstairs ur us used useless usual usually very vibe vibes video visit
    wait waiting wake walk walking wanna want warm was wasnt watch watching water way we weather wednesday week weekend weeks weird welcome well went were werent wet what whatever whats when where whereas which while white who whole whos whose why wild will win windy with without woah won wont word work working works worried worry worse worst worth wow write wrong wtf wdym wya wyd
    ya yall yay yeah year years yellow yep yes yesterday yet yikes yo you youre your yours yourself yum yup yw zero
    january february april june july august september october november december jan feb mar apr jun jul aug sep sept oct nov dec mon tue tues wed thu thur thurs fri sat sun
    am pm oclock hr hrs baht thb usd dollar dollars bucks euro euros pounds cents percent km kg cm
    """.split(whereSeparator: \.isWhitespace).map(String.init))

/// "Yesss", "hahaha", "nooo" and "lmaooo".
private let drawnOut = try! NSRegularExpression(
    pattern:
        "^(?:o+k+|ye+s+|ye+a*h*|no+|na+h+|ya+y+|lo+l+|lmf?ao+|(?:a*ha+|he+)+h*|bru+h+|o+h+|a+h+|o+mg+|we+|su+re|5{3,}|w+o+w+|xd+|bye+|hi+|he+y+|ple+a*se|so+|thx+|gn+|[a-z]*ing|[a-z]{3,}ly)$"
)

/// What stands around a password: "its … i think", "here you go …", "pw is …".
private let aroundPasswords = Set(
    "its it is it's it’s was should be maybe probably try trying i think guess ok okay now here you u go heres here's here’s the pw pass password passwd pin code login wifi wi-fi bro man pls please sorry found lol yeah yes ah oh so just use type for"
        .split(separator: " ").map(String.init))

/// Two words with one of these answer something: "one sec", "no idea", "ask mina", "at home". "Blue boat" and "purple
/// monkey" have none.
private let replyWords = Set(
    """
    a about after again ago ah all almost already alright also always am an and another any anyone are around ask asked at away
    back bad battery be because been before best bet better both brb bro bruh but by bye call can cant check come coming congrats cool could cya
    boss chill damn deal did died didnt do does doesnt done dont dude each else even every exactly expensive few fine first for forgot found free from fun
    get getting gimme gonna gotta give go going good got great had haha half happy has hate have he hello her here hey hi him his hold homework how hurry
    i idc idk if im in is isnt it its ive just k kk know knows last late later leave left less let lets lol long look love
    lemme many maybe me mean min mins minute minutes miss more most much must my near need never new next nice no nope nor not nothing now np
    of off ofc oh ok okay omg on one only or our out over perfect phone please pls probably problem ready really right rn
    said same say saw sec secs second seconds see send sent she should sleep slow so some someone somewhere soon sorry still stop such super sure
    take talk tell text than thank thanks that thats the them then there these they think this those too tried true try ty
    u ugh um under until up ur us very wait want was wasnt watch way we welcome well went were what whatever when where which who why will with without wont work working works worth wow wrong wtf
    ya yeah yep yes yet yo you your yup today tonight tomorrow tmr yesterday morning afternoon evening night weekend week month monday tuesday wednesday thursday friday saturday sunday
    """.split(whereSeparator: \.isWhitespace).map(String.init))

/// These come before one, so that a word after "one sec", "let me look" and "ok" is still found.
private let leadsToPassword = try! NSRegularExpression(
    pattern:
        "(?i)\\b(?:it['’]?s|it is|should be|try|here (?:you|u) go|here it is|here['’]?s|heres|pw|pass|password|code|pin|wi-?fi|use|type)\\b"
)

/// "How much is it?" is answered by "450", also right after a password was asked for.
private let otherQuestion = try! NSRegularExpression(
    pattern: "(?i)\\b(?:how (?:much|many|long|old|far|was|is|are|did|do)|what time|when|where|who|which|why)\\b")

/// A door code or PIN can have three digits. A password for the internet has at least eight.
private let asksForDigits = try! NSRegularExpression(pattern: "(?i)\\b(?:code|pin|cvv2?|cvc|combo|number)\\b")

/// "The boat costs 1450 baht", "in 2027" and "call me on 0812345678" say what the number is.
private let saysWhatNumber = try! NSRegularExpression(
    pattern:
        "(?i)[$€£฿%]|\\b(?:baht|thb|usd|dollars?|bucks|euros?|pounds|cents|km|kg|steps|people|call|phone|text me|since|until|by|in|at|year|class of|room|flight|bus|page|cost\\w*|paid|pay|price|total)\\b"
)

/// "Abc123" is a password more often than a course, when it is the whole answer.
private let shortMix = try! NSRegularExpression(pattern: "(?i)^(?!mp3|ps\\d|h2o)[a-z]{1,3}\\d{2,4}$")
private let year = try! NSRegularExpression(pattern: "^(?:19|20)\\d\\d$")

/// "Tulip77" or "sunny_day22" as the whole message, also if nobody asked. Not a time, an amount, a model, a course, an
/// address or a file.
private let aloneLikePassword = try! NSRegularExpression(
    pattern:
        "^(?!\\S*(?:://|/|@\\S+\\.|\\.[A-Za-z]{2,5}$))(?![@#])(?=\\S*[A-Za-z])(?=\\S*\\d|\\S*[A-Za-z][@$%^_][A-Za-z])[!-~]{6,40}$"
)
private let ordinaryMix = try! NSRegularExpression(
    pattern:
        "(?i)^\\W*(?:\\$?\\d[\\d.,:x-]*[a-z%]{0,6}|[a-z]{1,3}-?\\d{1,4}[a-z]{0,5}\\d{0,2}|(?:gpt|claude|v)-?[\\d.]+\\w*|s\\d+e\\d+|2(?:day|morrow|nite|night|gether)|4ever|(?:any|every|some|no)1|gr8\\w*|str8|sk8\\w*"
        + "|(?:covid|iphone|ipad|galaxy|pixel|airpods|windows|macos|xbox|boeing|airbus|formula|euro|worldcup|math|maths|phys|chem|bio|hist|engl?|econ|psych|room|gate|chapter|lesson|level|unit|week|day|season|episode|page|grade|class|group|team|part|step|quiz|test|exam|version|top|area|route|line|bus|flight)-?\\d+[a-z]{0,6}|img_\\w+)\\W*$"
)
private let onlyDigitsInside = try! NSRegularExpression(pattern: "(?<![\\w$.,:/-])\\d{4,12}(?![\\w%:/-]|[.,]\\d)")
private let spelledOut = try! NSRegularExpression(
    pattern:
        "(?i)\\b(?:lower ?case|upper ?case|all caps|no caps|small letters|in capitals|capital (?:letters?|[a-z]\\b)|no spaces?|(?:all|its|as) one word)\\b"
)
private let anyQuestion = try! NSRegularExpression(
    pattern: "(?i)\\?|^\\W*(?:wh?ats?|how|when|where|who|which|why|do|did|are|is|can|could)\\b")

/// "Tulip77", "Blue!sky9" and "48213377", and not "iphone15", "10mins", "192.168.1.1" or a year.
func looksLikePassword(_ word: String) -> Bool {
    func has(_ pattern: NSRegularExpression) -> Bool {
        pattern.firstMatch(in: word, range: NSRange(location: 0, length: (word as NSString).length)) != nil
    }
    return has(aloneLikePassword) && !has(ordinaryMix) || has(surelyPassword) || has(onlyDigits) && !has(year)
}

/// A word that answers or tells something. `all`: also one that people write every day, such as "blue", which can still
/// be a password.
func isEverydayWord(_ word: String, all: Bool = false) -> Bool {
    let small = word.lowercased().replacingOccurrences(of: "['’]", with: "", options: .regularExpression)
    let range = NSRange(location: 0, length: (small as NSString).length)
    return replyWords.contains(small) || all && commonWords.contains(small)
        || drawnOut.firstMatch(in: small, range: range) != nil || ordinaryMix.firstMatch(in: small, range: range) != nil
}

/// Hides a short message soon after one that ends with a word for a password. `texts` are of one chat, the oldest
/// first.
/// Later on that day only one that looks like a password, because "one sec" and "let me look" can stand between. A
/// number, or a word such as "iphone15", answers the last question, so another question in between ends it.
// Known limit: without a day, one whose question was saved far from it, or with another question in between, can still
// be missed.
// Known limit: a plain word such as "sunflower" after more than two messages is not found. Nothing tells it from any
// other word.
/// An app shows minutes, so within one the order is not known, and the question counts as the first. A message without
/// a day has only the time it was seen, so such chats come in the order they were saved (`bySaving`). Two of one look
/// are in the order of the chat there. Else the question can stand on either side, and two that both have a day are
/// left to the list by date.
/// `addresses`: a server was asked for, so "play.kites.example:25565" alone stays, unless a password was asked for or
/// announced that day.
/// With `onlyLast`, only the last one is judged. `known` is what `asksOrAnnounces` says of the first ones, if that was
/// worked out before.
func hideAnnounced(
    _ texts: [(text: String, date: Date, hasDay: Bool)], bySaving: Bool = false, addresses: Bool = false,
    onlyLast: Bool = false, known: [(asks: Bool, announces: Bool)] = []
) -> [String] {
    func has(_ pattern: NSRegularExpression, _ text: String) -> Bool {
        pattern.firstMatch(in: text, range: NSRange(location: 0, length: (text as NSString).length)) != nil
    }
    let kinds = known + texts.dropFirst(known.count).map { asksOrAnnounces($0.text) }
    let asks = kinds.map(\.asks)
    let announces = kinds.map(\.announces)
    func canFollow(_ index: Int, _ start: Int, within limit: Double) -> Bool {
        let (one, first) = (texts[index], texts[start])
        let gap = one.date.timeIntervalSince(first.date)
        if bySaving {
            return !(one.hasDay && first.hasDay) && abs(gap) < limit
                && (start < index || gap != 0 || one.hasDay != first.hasDay)
        }
        return gap < limit
            && (start < index || Int(one.date.timeIntervalSince1970 / 60) == Int(first.date.timeIntervalSince1970 / 60))
    }
    return (onlyLast ? texts.indices.suffix(1) : texts.indices).map { index in
        let one = texts[index]
        let words = one.text.split(whereSeparator: \.isWhitespace).count
        func near(_ count: Int) -> [Int] {
            (max(0, index - count)...min(texts.count - 1, index + count)).filter { $0 != index }
        }

        func isPassword(_ word: String) -> Bool { has(aloneLikePassword, word) && !has(ordinaryMix, word) }
        func isDigits(_ word: String) -> Bool { word.count >= 4 && word.allSatisfy(\.isNumber) }
        let parts = one.text.split(whereSeparator: \.isWhitespace).map {
            String($0).trimmingCharacters(in: CharacterSet(charactersIn: ".,;:!?\"'“”()"))
        }.filter { $0.contains { $0.isLetter || $0.isNumber } }
        if words == 1, parts.allSatisfy(isPassword), !parts.isEmpty {
            return addresses && isServerAddress(parts[0])
                && !near(30).contains(where: { announces[$0] && canFollow(index, $0, within: 86_400) })
                ? one.text : hiddenMark
        }

        func isReply(_ word: String) -> Bool {
            let small = word.lowercased().replacingOccurrences(of: "['’]", with: "", options: .regularExpression)
            return replyWords.contains(small) || has(drawnOut, small)
        }
        // Another script is no password, and neither are "at 6", "red one" or "tmr".
        func isOrdinary(_ word: String, _ start: Int) -> Bool {
            let small = word.lowercased()
            let plain = small.replacingOccurrences(of: "['’]", with: "", options: .regularExpression)
            if isPassword(word) || isDigits(word) {
                return has(saysWhatNumber, one.text) && isDigits(word) || has(drawnOut, small)
            }
            if small.count <= 3, small.allSatisfy(\.isNumber) {
                return !has(asksForDigits, texts[start].text) || words > 1 && !has(leadsToPassword, one.text)
            }
            if words == 1, has(shortMix, word) { return false }
            return word.contains { !$0.isASCII } || commonWords.contains(plain) || has(drawnOut, plain)
                || has(ordinaryMix, word) || word.contains(":") || word.contains("-") && !word.contains { $0.isLetter }
        }
        if !announces[index], words <= 8, !parts.isEmpty,
            near(5).contains(where: { start in
                guard announces[start], canFollow(index, start, within: 900) else { return false }
                // The one word that is left could be it: "try greenboat maybe". Two are said to somebody: "ask mina",
                // "blue shirt".
                let rest = parts.filter { !aroundPasswords.contains($0.lowercased()) }
                let isNext = abs(index - start) <= 2
                let leads = has(leadsToPassword, one.text)
                // "Blue boat" as the first answer that is more than "one sec".
                if index > start, index - start <= 4, rest.count == 2, words <= 3 || leads, !one.text.hasSuffix("?"),
                    !rest.contains(where: isReply),
                    rest.allSatisfy({ $0.allSatisfy { $0.isASCII && $0.isLetter || $0 == "'" || $0 == "’" } }),
                    texts[start + 1..<index].allSatisfy({
                        !has(anyQuestion, $0.text)
                            && $0.text.split { !$0.isLetter && !"'’".contains($0) }.allSatisfy { isReply(String($0)) }
                    })
                {
                    return true
                }
                guard
                    rest.count == 1 || words <= 3 && isNext && rest.contains(where: { isPassword($0) || isDigits($0) })
                else { return false }
                guard isNext || leads, rest.contains(where: { !isOrdinary($0, start) }) else { return false }
                if !leads, one.text.hasSuffix("?"), !rest.contains(where: isPassword) { return false }
                // It answers what was asked after that.
                return isPassword(rest[0])
                    || !texts[min(start, index) + 1..<max(start, index)].contains { has(otherQuestion, $0.text) }
            })
        {
            return hiddenMark
        }
        // Below, only what follows a question is hidden. Seen first, because the patterns take the longest.
        guard near(30).contains(where: { asks[$0] && canFollow(index, $0, within: 86_400) }) else { return one.text }
        let isSure =
            words <= 8 && has(surelyPassword, one.text)
            || words <= 8 && has(spelledOut, one.text) && near(4).contains { asks[$0] }
        guard
            isSure || words <= 8 && (has(passwordLike, one.text) || parts.contains(where: isPassword))
                || (has(onlyDigits, one.text) || words <= 5 && has(onlyDigitsInside, one.text))
                    && !has(saysWhatNumber, one.text) && !parts.contains(where: { has(year, $0) || has(drawnOut, $0) })
        else { return one.text }
        // Its own question stands right before it.
        if !isSure, index > 0, has(anyQuestion, texts[index - 1].text), !asks[index - 1], bySaving,
            texts[index - 1].date == one.date, !one.hasDay, !texts[index - 1].hasDay
        {
            return one.text
        }
        return near(30).contains { start in
            asks[start] && canFollow(index, start, within: 86_400)
                && (isSure || bySaving && texts[start].date != one.date && !has(onlyDigitsInside, one.text)
                    || !texts[(min(start, index) + 1)..<max(start, index)].contains { has(anyQuestion, $0.text) })
        } ? hiddenMark : one.text
    }
}

private func asksOrAnnounces(_ text: String) -> (asks: Bool, announces: Bool) {
    func has(_ pattern: NSRegularExpression) -> Bool {
        pattern.firstMatch(in: text, range: NSRange(location: 0, length: (text as NSString).length)) != nil
    }
    guard mayAskForPassword(text) else { return (false, false) }
    let asks = has(askedFor)
    return (asks, asks || has(announced))
}

func asksForPassword(_ text: String) -> Bool { asksOrAnnounces(text).announces }

/// Is one of these lines a password that the chat around it asks for or announces? They were read in a picture, so
/// nobody knows whether the question came first: what stands after them counts as if it stood before. `around` has the
/// nearest message last.
/// Once it is late, it says yes, because then nobody knows.
func isAnnounced(_ lines: [String], around sides: [[(text: String, apart: Double)]], isLate: () -> Bool = { false })
    -> Bool
{
    let sides =
        sides.map { side in
            (
                texts: side.map { ($0.text, Date(timeIntervalSince1970: -$0.apart), true) },
                known: side.map { asksOrAnnounces($0.text) }
            )
        }.filter { $0.known.contains(where: \.announces) } + [([], [])]
    // The same messages by date and as they were saved are tried once. Of a question alone, only its kind counts for
    // the line after it:
    // dozens can have been in the app, and each would be tried with each line.
    var seen: Set<[String]> = []
    let different = sides.filter { side in
        guard side.texts.count == 1 else {
            return seen.insert(side.texts.flatMap { [$0.0, "\($0.1.timeIntervalSince1970)"] }).inserted
        }
        let text = side.texts[0].0
        let isForDigits =
            asksForDigits.firstMatch(in: text, range: NSRange(location: 0, length: (text as NSString).length)) != nil
        return seen.insert(["\(side.known[0]) \(isForDigits) \(side.texts[0].1.timeIntervalSince1970)"]).inserted
    }
    // Each by itself, or a long menu would stand between the question and the answer.
    return Set(lines).contains { line in
        if isLate() { return true }
        // `hideAnnounced` hides none that is longer
        guard line.split(whereSeparator: \.isWhitespace).count <= 8 else { return false }
        let known = asksOrAnnounces(line)
        return different.contains { side in
            isLate()
                || hideAnnounced(
                    side.texts + [(line, Date(timeIntervalSince1970: 0), true)], onlyLast: true,
                    known: side.known + [known]
                ).last == hiddenMark
        }
    }
}

/// Of some chats, such as Telegram, only the text of the window is saved. This hides a line there that answers a
/// question for a password, which stands in that window or was in that app within half an hour. `windows` are of one
/// app, the oldest first. Gives those that changed.
/// Known limit: a plain word is only found close under or above its question, or first in the next window. Farther away
/// it looks like any other word.
func hideInWindows(_ windows: [(text: String, date: Date, isShown: Bool)], addresses: Bool = false) -> [Int: String] {
    // The time and "Read" under a message are not between the question and the answer. The same lines come again in
    // each window.
    struct Line { var isSaid: Bool, asks: Bool, looks: Bool }
    var known: [Substring: Line] = [:]
    var done: [[Substring]: Set<Substring>] = [:]
    var changed: [Int: String] = [:]
    func line(_ text: Substring) -> Line {
        if let one = known[text] { return one }
        let words = text.split(whereSeparator: \.isWhitespace).map {
            $0.trimmingCharacters(in: CharacterSet(charactersIn: ".,;:!?\"'“”()"))
        }
        let isSaid =
            text.contains { $0.isLetter || $0.isNumber }
            && text.range(
                of: "^\\W*(\\d{1,2}[:.]\\d{2}( ?[ap]m)?|read|seen|sent|delivered|today|yesterday)\\W*$",
                options: [.regularExpression, .caseInsensitive]) == nil
        let asks = text.count < 300 && mayAskForPassword(String(text)) && asksForPassword(String(text))
        let one = Line(
            isSaid: isSaid, asks: asks,
            looks: isSaid && !asks && words.count <= 8
                && words.contains {
                    $0.count > 3 && (words.count == 1 || $0.contains(where: \.isLetter)) && looksLikePassword($0)
                })
        known[text] = one
        return one
    }

    func hidden(_ some: [Substring]) -> Set<Substring> {
        if let old = done[some] { return old }
        // All at one time, because the order in a window is not always that of the messages.
        let new = Set(
            zip(some, hideAnnounced(some.map { (String($0), .distantPast, true) }, addresses: addresses)).filter {
                $1 == hiddenMark
            }.map(\.0))
        done[some] = new
        return new
    }
    let asked = windows.map { one in
        !mayAskForPassword(one.text) ? nil : one.text.split(separator: "\n").contains { line($0).asks } ? one.date : nil
    }.compactMap { $0 }
    guard !asked.isEmpty else { return [:] }
    var first = 0
    for index in windows.indices where windows[index].isShown {
        let date = windows[index].date
        while first < asked.count, date.timeIntervalSince(asked[first]) > 1800 { first += 1 }
        guard first < asked.count, asked[first].timeIntervalSince(date) <= 1800 else { continue }
        let own = windows[index].text.split(separator: "\n", omittingEmptySubsequences: false)
        let said = own.filter { line($0).isSaid }
        var found: Set<Substring> = []
        for place in said.indices where line(said[place]).asks {
            found.formUnion(hidden(Array(said[max(0, place - 5)...min(said.count - 1, place + 5)])))
        }
        if index > 0, date.timeIntervalSince(windows[index - 1].date) <= 1800 {
            let last = windows[index - 1].text.split(separator: "\n").filter { line($0).isSaid }
            let old = Set(last)
            if let ask = last.lastIndex(where: { line($0).asks }) {
                found.formUnion(
                    hidden([last[ask]] + last[(ask + 1)...].prefix(3) + said.filter { !old.contains($0) }.prefix(3)))
            }
        }
        let text = own.map { found.contains($0) || line($0).looks ? hiddenMark : String($0) }.joined(separator: "\n")
        if text != windows[index].text { changed[index] = text }
    }
    return changed
}

private let serverAddress = try! NSRegularExpression(
    pattern:
        "(?i)^(?:(?:(?:25[0-5]|2[0-4]\\d|1?\\d?\\d)\\.){3}(?:25[0-5]|2[0-4]\\d|1?\\d?\\d)|(?:[a-z0-9](?:[a-z0-9-]{0,40}[a-z0-9])?\\.){1,4}"
        + "(?:com|net|org|gg|me|io|xyz|fun|club|host|online|site|world|games?|pro|live|tech|app|dev|cloud|co|eu|uk|us|de|fr|nl|th|in|sg|jp|au|ca|example))(?::\\d{2,5})?$"
)

/// "185.23.4.9:25565" or "play.kites.example". With capitals only if it has three parts, because "Blue7.me" is more
/// like a password.
func isServerAddress(_ word: String) -> Bool {
    serverAddress.firstMatch(in: word, range: NSRange(location: 0, length: (word as NSString).length)) != nil
        && (word == word.lowercased() || word.count { $0 == "." } > 1)
}

/// Not "the server password": then a word that looks like an address can be the password.
func asksForServer(_ question: String) -> Bool {
    let looks = Look.wanted(question)
    return looks.contains(.server) && !looks.contains(.password)
}

/// What an answer looks like, when the message has no word of the question: "send me the ip", and later only the
/// address.
/// The whole name of a month or its short form, not "10 marks" or "at 6 maybe". "6 may be late" is no day in May.
let monthName =
    "(?:jan(?:uary)?|feb(?:ruary)?|mar(?:ch)?|apr(?:il)?|may(?! (?:be|not|have|also|still|i|we|you|he|she|they|it)\\b)|june?|july?|aug(?:ust)?|sept?(?:ember)?|oct(?:ober)?|nov(?:ember)?|dec(?:ember)?)\\b"

/// Two names for each: the first is January.
let thaiMonths = [
    "ม.ค.", "มกราคม", "ก.พ.", "กุมภาพันธ์", "มี.ค.", "มีนาคม", "เม.ย.", "เมษายน", "พ.ค.", "พฤษภาคม", "มิ.ย.", "มิถุนายน",
    "ก.ค.", "กรกฎาคม", "ส.ค.", "สิงหาคม", "ก.ย.", "กันยายน", "ต.ค.", "ตุลาคม", "พ.ย.", "พฤศจิกายน", "ธ.ค.", "ธันวาคม",
]

/// The numbers, months and weekdays that a text says, to compare two of them. Months and weekdays are their first three
/// letters. A year is left out, because mostly only one of two texts has it, and "tomorrow" and "in 3 days" are the day
/// that they mean.
func saidDays(_ text: String, on date: Date) -> (numbers: Set<Int>, months: Set<String>, weekdays: Set<String>) {
    let months = ["jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec"]
    func has(_ pattern: String, _ text: String) -> [String] {
        text.matches(of: try! Regex(pattern)).map { String(text[$0.range]) }
    }

    func day(_ date: Date) -> String {
        let day = Calendar(identifier: .gregorian).dateComponents([.day, .month], from: date)
        return " \(day.day!) \(months[day.month! - 1]) "
    }

    var text = text.lowercased()
    for (place, name) in thaiMonths.enumerated() {
        text = text.replacingOccurrences(of: name, with: " \(months[place / 2]) ")
    }
    text = text.replacing(#/\b\d{4}-(\d{2})-(\d{2})\b/#) { found in
        Int(found.1).flatMap { (1...12).contains($0) ? " \(found.2) \(months[$0 - 1]) " : nil } ?? " "
    }
    text = text.replacing(#/\btomorrow\b|\btmrw?\b|พรุ่งนี้/#) { _ in day(date + 86_400) }
    let counts = ["a": 1, "an": 1, "two": 2, "three": 3, "four": 4, "five": 5, "six": 6, "seven": 7, "ten": 10]
    text = text.replacing(#/\bin (\d{1,3}|an?|two|three|four|five|six|seven|ten) (day|week)s?\b/#) { found in
        day(date + Double((Int(found.1) ?? counts[String(found.1)]!) * (found.2 == "week" ? 7 : 1)) * 86_400)
    }
    let days = ["จันทร์": "mon", "อังคาร": "tue", "พุธ": "wed", "พฤหัส": "thu", "ศุกร์": "fri", "เสาร์": "sat", "อาทิตย์": "sun"]
    return (
        Set(has("[0-9]+", text).compactMap { Int($0) }.filter { !(1900...2700).contains($0) }),
        Set(has("\\b" + monthName, text).map { String($0.prefix(3)) }),
        Set(
            has("\\b(mon|tues|wednes|thurs|fri|satur|sun)day", text).map { String($0.prefix(3)) }
                + days.filter { text.contains("วัน" + $0.key) }.map(\.value))
    )
}

enum Look: CaseIterable {
    case server, phone, link, amount, date, password
    private var asked: String {
        switch self {
        case .server: "\\b(ip|servers?|host ?name|realm|port)\\b"
        case .phone:
            "\\b(phone|mobile|cell|whatsapp|line|his|her|their)\\b.*\\bnumber\\b|\\bnumber (of|from)\\b|['’]?s number\\b"
        case .link: "\\b(links?|urls?|invites?|website)\\b"
        case .amount: "\\b(how much|price|costs?|rent|fee)\\b"
        case .date: "\\b(when|(what|which) (day|date)|deadline)\\b"
        case .password: "\\b(passwords?|passcode|pwd?|pin|wi-?fi|log-?in|codes?|otp|key)\\b"
        }
    }

    static func wanted(_ question: String) -> [Look] {
        allCases.filter { question.range(of: $0.asked, options: [.regularExpression, .caseInsensitive]) != nil }
    }

    func fits(_ text: String) -> Bool {
        func has(_ pattern: String) -> Bool {
            text.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil
        }
        return switch self {
        case .server:
            text.split(whereSeparator: \.isWhitespace).contains {
                isServerAddress($0.trimmingCharacters(in: CharacterSet(charactersIn: ".,;!?\"'“”()")))
            }
        case .phone: has("(?<!\\d)\\+?\\d(?:[ -]?\\d){7,13}(?!\\d)")
        case .link: has("https?://|\\b[a-z0-9-]+\\.[a-z]{2,}/\\S")
        case .amount: has("[$€£฿]|\\b\\d{2,}\\b")
        case .date:
            has(
                "\\b(\\d{1,2}(st|nd|rd|th)|(mon|tues|wednes|thurs|fri|satur|sun)day|tomorrow|tmr|tonight|\(monthName)[.,]? (the )?\\d{1,4}(st|nd|rd|th)?|\\d{1,2} (of )?\(monthName)|\\d{1,2}[/.]\\d{1,2}|\\d{4}-\\d{2}-\\d{2}|in (\\d+|an?|two|three|four|five|six|seven|ten) (days?|weeks?|months?))\\b"
            )
                || text.utf8.contains { $0 > 127 } && has(thaiDate)
        case .password: true
        }
    }
}

/// Made once, because it is looked for in every message.
private let thaiDate =
    "\\d{1,2} ?(\(thaiMonths.joined(separator: "|").replacingOccurrences(of: ".", with: "\\.")))|วันที่ ?\\d{1,2}|วัน(จันทร์|อังคาร|พุธ|พฤหัส|ศุกร์|เสาร์|อาทิตย์)|พรุ่งนี้|มะรืน"

/// Digits that could be a card number. The look-ahead also tries a start inside another match.
private let cardPattern = try! NSRegularExpression(
    pattern:
        "(?<!\\d)(?=((?:\\d{4}[\\s-]?){3}\\d{4}|3[47]\\d{2}[\\s-]?\\d{6}[\\s-]?\\d{5}|\\d{13,19})(?!\\d))")

/// The check digit rule that every payment card follows (Luhn).
private func isCardNumber(_ text: String) -> Bool {
    let digits = text.unicodeScalars.compactMap {
        $0.properties.numericType == .decimal ? Int($0.properties.numericValue!) : nil
    }
    let sum = digits.reversed().enumerated().reduce(0) { sum, item in
        let value = item.offset % 2 == 1 ? item.element * 2 : item.element
        return sum + (value > 9 ? value - 9 : value)
    }
    // "2021, 2022, 2023, 2024" in a list is four years.
    let isYears =
        digits.count == 16
        && stride(from: 0, to: 16, by: 4).allSatisfy { [[1, 9], [2, 0]].contains(Array(digits[$0..<$0 + 2])) }
    return sum % 10 == 0 && Set(digits).count > 1 && !isYears
}

/// What each of `secretPatterns` cannot do without, in small letters and in the same order.
private let signs: [[String]] = [
    ["-----begin "],
    [
        "sk-", "k_live_", "k_test_", "whsec_", "ghp_", "gho_", "ghu_", "ghs_", "ghr_", "github_pat_", "glpat-", "xox",
        "xapp-", "hf_", "npm_", "shpat_", "aiza", "akia", "asia", "ya29.", "sg.",
    ],
    ["eyj"], ["bearer"], ["://"], ["pin", "token"] + wordSigns, wordSigns, ["pin", "token"], ["pin", "token"],
]
private let wordSigns = [
    "pass", "pwd", "secret", "key", "recovery", "seed phrase", "cvv", "cvc", "security code", "รหัส",
]
private let codeSigns = ["code", "otp", "รหัส", "is your"]

/// The patterns that can find something in this text. One look at its letters, because all of them on every saved text
/// took most of the wait before an answer.
private func neededPatterns(_ text: String, codes: Bool) -> (patterns: [NSRegularExpression], mayHaveCard: Bool) {
    var text = text
    return text.withUTF8 { bytes in
        var low = [UInt8](repeating: 0, count: bytes.count)
        var run = 0
        var longest = 0
        var digits = 0
        var isOther = false
        for (index, byte) in bytes.enumerated() {
            let small = (65...90).contains(byte) ? byte + 32 : byte
            let isDigit = (48...57).contains(byte)
            low[index] = small
            if isDigit { digits += 1 }
            run = isDigit || (97...122).contains(small) || byte == 95 || byte == 43 || byte == 61 ? run + 1 : 0
            longest = max(longest, run)
            // Only Latin, Thai and common signs are known to have no other digits. Thai ones count.
            if byte >= 0xC0, !(0xC2...0xC5).contains(byte), byte != 0xE0, byte != 0xE2 { isOther = true }
            if byte == 0xE0, index + 2 < bytes.count {
                if bytes[index + 1] == 0xB9, (0x90...0x99).contains(bytes[index + 2]) {
                    digits += 1
                } else if ![0xB8, 0xB9].contains(bytes[index + 1]) {
                    isOther = true
                }
            }
        }

        func has(_ sign: String) -> Bool {
            let sign = Array(sign.utf8)
            return low.withUnsafeBytes { memmem($0.baseAddress, $0.count, sign, sign.count) != nil }
        }
        // Letters that count as s, k or ss when capitals do not matter.
        guard !low.isEmpty, !isOther, !["ß", "ſ", "\u{212A}"].contains(where: has) else {
            return (secretPatterns + randomPatterns + (codes ? codePatterns : []), true)
        }
        return (
            zip(secretPatterns, signs).filter { $0.1.contains(where: has) }.map(\.0)
                + (longest >= 32 ? randomPatterns : []) + (codes && codeSigns.contains(where: has) ? codePatterns : []),
            digits >= 13
        )
    }
}

/// For the test: the places of the patterns that find something in this text, and of those that `neededPatterns` lets
/// run.
func patternCheck(_ text: String) -> (count: Int, found: Set<Int>, run: Set<Int>) {
    let all = secretPatterns + randomPatterns + codePatterns
    let needed = neededPatterns(text, codes: true).patterns
    let places = { (isIn: (NSRegularExpression) -> Bool) in Set(all.indices.filter { isIn(all[$0]) }) }
    return (
        all.count,
        places { $0.firstMatch(in: text, range: NSRange(location: 0, length: (text as NSString).length)) != nil },
        places { one in needed.contains { $0 === one } }
    )
}

func hideSecrets(_ text: String) -> String { hideSecrets(text, codes: true) }

func hideSecrets(_ text: String, codes: Bool) -> String {
    let source = text as NSString
    let all = NSRange(location: 0, length: source.length)
    let hide = NSMutableIndexSet()
    let needed = neededPatterns(text, codes: codes)
    for pattern in needed.patterns {
        for match in pattern.matches(in: text, range: all) { hide.add(in: match.range(at: 1)) }
    }
    for match in needed.mayHaveCard ? cardPattern.matches(in: text, range: all) : []
    where isCardNumber(source.substring(with: match.range(at: 1))) {
        hide.add(in: match.range(at: 1))
    }
    let result = NSMutableString(string: source)
    hide.enumerateRanges(options: .reverse) { range, _ in result.replaceCharacters(in: range, with: hiddenMark) }
    return result as String
}

/// Links, also without "https://" as in the address bar.
private let linkPattern = try! NSRegularExpression(
    pattern: "(?i)(?:https?://|(?<![\\w@.-])(?:[a-z0-9-]+\\.)+[a-z]{2,}(?::\\d+)?[/?])\\S*")

/// Words in links that let somebody in, or that hold a card number.
private let privateLink = try! NSRegularExpression(
    pattern:
        "(?i)token|auth(?!or)|session|secret|passw|pwd|signature|jwt|saml|log-?_?in|sign-?_?in|reset|verif|magic|invit|confirm|activat|recover|otp|sso|ticket|card|cvv|credential"
        + "|[?&#;](?:code|state|sid|sig|key|api_?key|nonce)=")

private let addressPattern = try! NSRegularExpression(
    pattern:
        "(?i)[a-z][a-z0-9+.-]*:/|(?<![\\w@.-])(?:(?:[\\p{L}\\p{N}-]+\\.)+\\p{L}{2,}|\\d{1,3}(?:\\.\\d{1,3}){3}|\\[[0-9a-f:.]+\\])(?::\\d+)?[/?#]\\S|^\\S+[/?&#]\\S*=\\S*$|\\blocalhost\\b|[^\\s@]+@(?:[\\p{L}\\p{N}-]+\\.)*[\\p{L}\\p{N}-]+(?::\\d+)?[/?#]\\S|[^\\s@:]+:[^\\s@]+@[\\p{L}\\p{N}]"
)

/// Every form of an address has one of these signs. A quick look, because most lines have none, and `hasAddress` takes
/// long for each word.
func hasNoAddress(_ text: String) -> Bool {
    text.unicodeScalars.allSatisfy { one in
        one.isASCII ? !["/", "?", "#", "@", "&"].contains(one) : (0x0E00...0x0E7F).contains(one.value)
    } && text.range(of: "localhost", options: .caseInsensitive) == nil
}

/// A page that is loading can have its address as its title, and that can hold a link that signs somebody in.
func hasAddress(_ title: String) -> Bool {
    if hasNoAddress(title) { return false }
    // A browser reads the wide dots and slashes of Chinese and Japanese like the ordinary ones.
    let title = title.precomposedStringWithCompatibilityMapping.replacingOccurrences(of: "。", with: ".")
    return addressPattern.firstMatch(in: title, range: NSRange(location: 0, length: (title as NSString).length)) != nil
}

/// Is there a likely password, key or card number, so that the picture must not be saved? The long codes in most links
/// only track where you came from, so they do not count. Those in links that can sign you in do.
func hasSecrets(_ text: String) -> Bool {
    let source = text as NSString
    let rest = NSMutableString(string: source)
    for link in linkPattern.matches(in: text, range: NSRange(location: 0, length: source.length)).reversed() {
        let address = source.substring(with: link.range)
        let all = NSRange(location: 0, length: link.range.length)
        guard !(secretPatterns + [privateLink]).contains(where: { $0.firstMatch(in: address, range: all) != nil })
        else { continue }
        rest.replaceCharacters(in: link.range, with: "link")
    }
    return hideSecrets(rest as String, codes: false) != rest as String
}

/// Keeps the site and page, and drops the parts that often hold sign-in tokens or typed searches.
func shortAddress(_ url: String?) -> String? {
    guard let url, var parts = URLComponents(string: url) else { return nil }
    // Only the fragment says that a page of Gmail is a chat.
    (parts.query, parts.fragment, parts.user, parts.password) = (
        nil, chatPart(url) != nil && parts.fragment?.hasPrefix("chat") == true ? "chat" : nil, nil, nil
    )
    return parts.string.map(hideSecrets)
}

/// The address as it is saved: without a name and password, and without the parts that look like a sign-in token.
/// `chatMark` stands in for a chat's number in Discord that looks like a card, see Store.
func safeAddress(_ url: String?, chatMark: ((String) -> String)? = nil) -> String? {
    guard let url, var parts = URLComponents(string: url) else { return nil }
    func isSafe(_ text: String) -> Bool { hideSecrets(text, codes: false) == text }
    func isToken(_ name: String) -> Bool {
        let name = name.lowercased()
        return ["token", "auth", "session", "secret", "passw", "pwd", "signature", "jwt", "saml"].contains(
            where: name.contains)
            || ["code", "state", "sid", "sig", "key", "apikey", "api_key", "otp", "ticket", "nonce"].contains(name)
    }
    (parts.user, parts.password) = (nil, nil)
    let chat = chatPart(url)  // what is left must still say that it is a chat
    if let fragment = parts.fragment, fragment.contains("=") || !isSafe(fragment) {
        parts.fragment = chat != nil && fragment.hasPrefix("chat") ? "chat" : nil
    }
    if let items = parts.queryItems {
        let kept = items.filter { !isToken($0.name) && isSafe("\($0.name)=\($0.value ?? "")") }
        if kept.count < items.count { parts.queryItems = kept.isEmpty ? nil : kept }
    }
    // Discord's numbers have 17 digits or more. A shorter one that looks like a card can be a card, and is hidden
    // below.
    if let chatMark, let host = parts.host, host == "discord.com" || host.hasSuffix(".discord.com"),
        parts.path.hasPrefix("/channels/")
    {
        parts.path = parts.path.split(separator: "/").map {
            isSafe("/\($0)/") || $0.count < 17 || !$0.allSatisfy(\.isNumber) ? String($0) : chatMark(String($0))
        }.reduce("") { $0 + "/" + $1 }
    }
    if !isSafe(parts.path) { parts.path = (chat.flatMap { isSafe($0) ? $0 : nil } ?? "") + "/hidden" }
    return parts.string
}
