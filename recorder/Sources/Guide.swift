// Guide.swift: Help > Mycelium Help. A short guide that works without the internet.

import SwiftUI

struct HelpButton: View {
    @Environment(\.openWindow) private var openWindow
    var body: some View {
        Button("Mycelium Help") {
            openWindow(id: "help")
            NSApp.activate()
        }.keyboardShortcut("?")
    }
}

struct Guide: View {
    @AppStorage("theme") private var theme = Theme()

    var body: some View {
        Form {
            Section(named: "Find something") {
                line("Day", "What you did, as a film. Scroll or drag the strip, and click a picture to open it.")
                line(
                    "Ask",
                    "Ask in your own words, in English, such as “What did I do today?” Under an answer is what it rests on, in some only after Show more. Click it to see what was saved."
                )
                line(
                    "People",
                    "From your saved chats: dates to remember, details and messages. “Possibly” means Mycelium found it itself. The tick keeps it. People works only with WhatsApp and Instagram, in English."
                )
                line(
                    "Better private answers",
                    "Settings > AI > Download Qwen. Qwen is a free AI that runs on this Mac. It is 6 GB, and we estimate that it needs 16 GB of memory. We tried it only with 24 GB. Press the button once and go on with your work. When it is here, it answers by itself. If the download stops, open the same page and press Go On with the Download."
                )
                line("Search", "Looks in messages, pages, videos and apps. A comma means “or”.")
            }
            Section(named: "Keys") {
                key("Search", "⌘F")
                key("Open a screen, in the order at the top", "⌘1 and up")
                key("Settings", "⌘,")
                key("In Day: go back or on", "← →")
                key("In Day: open, then make the picture larger", "Return")
                key("In Day: play the pictures of an open page", "Space")
                key("In Day: go back", "Esc")
                key("In Day: the day before or after", "⌘[  ⌘]")
            }
            Section(named: "Stop, block and delete") {
                line(
                    "Pause",
                    "Click Recording at the top left, or use the icon in the menu bar. There you can also pause for 15 minutes or an hour. If it was recording when you quit, it records again when you open Mycelium. If you paused it, it stays paused. A pause of 15 minutes or an hour ends by itself."
                )
                line(
                    "Block an app",
                    "Settings > Recording. What was saved from it is hidden, and you can delete it there.")
                line("Delete everything", "Settings > Storage.")
            }
            Section(named: "What goes online") {
                line(
                    "Who answers in Ask",
                    "Settings > AI, or the button in the question field. The AI on this Mac sends nothing. If you choose Claude or GPT, parts of what is saved are sent to Anthropic or OpenAI. Settings > AI and Topics say which."
                )
                line(
                    "Your Claude or ChatGPT plan",
                    "Settings > AI > Connect lets the Claude or ChatGPT app on this Mac ask Mycelium, while “Let AI apps on this Mac read Mycelium” is on. The answers appear in that app. What it reads goes to Anthropic or OpenAI. In that app, choose Haiku 5.5 or GPT-6 Luna yourself."
                )
                line(
                    "The download of Qwen",
                    "Only after you press Download Qwen, the file comes from huggingface.co, a website for AI models, and the servers it uses. They see your internet address and that Mycelium asks, and nothing that is saved. Then Qwen works without internet."
                )
                line(
                    "New versions",
                    "If Settings > Recording has a switch for it, Check for Updates in the menu asks cellinilabs.com, Mycelium can also look once a day, and a new version is downloaded from GitHub. Without that switch, Check for Updates asks GitHub. They see your internet address, the name and version of the app, and your language, and nothing that is saved."
                )
            }
            Section(named: "If something is missing") {
                line(
                    "Nothing is saved",
                    "Settings > Recording says why. Accessibility and Screen Recording must both be on.")
                line(
                    "A browser is missing",
                    "Only Chrome and Brave are read, because Mycelium can't check others, such as Safari, for private windows. The time in them is counted."
                )
                line(
                    "A chat is missing",
                    "Turn on Save chats in Settings > Recording, then open the chat. Only what was on the screen is saved. In People you find only chats from WhatsApp and Instagram, in English."
                )
            }
        }
        .pageStyle()
        // What scrolls away goes behind the title, not through it.
        .overlay(alignment: .top) { Color.clear.frame(height: 0).background(.page, ignoresSafeAreaEdges: .top) }
        .background { Rectangle().fill(.page).ignoresSafeArea() }
        .themed(theme)
        .frame(minWidth: 480, minHeight: 360)
    }

    private func line(_ name: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(name).type(14, .semibold)
            Text(text).foregroundStyle(Color.quiet).fixedSize(horizontal: false, vertical: true)
        }.accessibilityElement(children: .combine)
    }

    private func key(_ what: String, _ keys: String) -> some View {
        LabeledContent(what) { Text(keys) }.accessibilityElement(children: .combine)
    }
}
