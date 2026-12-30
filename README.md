<p align="center"><picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/pictures/header-dark.svg">
  <img src="docs/pictures/header-light.svg" width="1000" alt="You saw it somewhere. The app is asked when the cellar deposit is due. It answers: On 5 January. A thread leads to the message from Sam that says so.">
</picture></p>

<p align="center"><img src="docs/pictures/icon.png" width="112" alt="Mycelium's logo: a white mushroom with roots on green"></p>
<h1 align="center">Mycelium</h1>
<p align="center">by Cellini Labs<br><sub>Made by Lokesh Chaudhary and Bhagya Modi</sub></p>
<p align="center"><b>Search what you saw on your Mac.</b></p>
<p align="center"><a href="#install">Download</a> · <a href="#saved-on-your-mac-online-ai-is-optional">Privacy</a> · <a href="#the-details">Details</a> · <a href="recorder/README.md">Manual</a> · <a href="#build-it-yourself">Build</a></p>
<p align="center"><sub>For Macs with Apple silicon and macOS 26 or later. An early version, still being tested.</sub></p>

Mycelium is a free, open source Mac app that remembers what was on your screen, so you can search it later. Find a website you visited weeks ago, a message you read, or words inside a screenshot, or ask in your own words. It keeps your screen history encrypted on your Mac, and records nothing until you press Start.

<br>

## Ask it what you saw.

Ask in your own words. The answer comes first, with the saved message or page it rests on. It can be wrong, so look at that.

<img src="docs/pictures/film.webp" width="960" alt="A short film without sound. The question: where did sam say we should grow the oyster mushrooms. It goes back through a week of saved pages and chats, and stops at Sam's message. The answer: In the old cellar, away from the sun.">

<br>

## Find the page you saw.

You open things all day. **Day** keeps them as a strip of pictures, so you can go back to the window as you saw it. **Search** goes through pages, messages, videos and the words inside pictures.

<img src="docs/pictures/day.webp" width="960" alt="The Day screen: a Wikipedia page about mycelium, and under it the strip of the day's pictures">

<br>

## Find dates buried in messages.

A call on Wednesday. A deadline. A birthday. **People** looks for them in your chats and puts them on that person's page. "Possibly" means you haven't confirmed it yet.

<img src="docs/pictures/people.webp" width="960" alt="The page of Sam Rivera, with a call, a deposit and a birthday coming up">

There is more: **Screen Time** counts the time for each app, site, video and document, and other AI apps can read your history through MCP if you turn that on.

<br>

## Saved on your Mac. Online AI is optional.

| By itself | If you choose Claude or GPT |
|:---|:---|
| Everything is saved encrypted on your Mac. There is no account and no Mycelium server. An AI on your Mac writes the answers: Apple's, or the better [Qwen](#better-private-answers-qwen) if you download it. | Answers get better, and your question goes to Anthropic or OpenAI with the saved text that fits it. The pictures themselves don't go. |

<details>
<summary><b>Every way something can leave your Mac</b></summary>
<br>

- **Answers by Claude or GPT.** You choose who answers: an AI on your Mac, Claude by Anthropic or GPT by OpenAI. The online ones are off until you choose one and enter your own key, which its company bills you for. Your earlier questions and their answers can go along, but never from one company to the other. Chats, mail and talks with AI apps have their own switches, for each AI. Words that your Mac read from pictures go only with chats on. A page can quote a chat, and Mycelium knows only the common chat and mail apps. Under each answer you can read what was sent.
- **The download of Qwen.** Only if you press **Download Qwen**. The file comes from huggingface.co, a website for AI models, and the servers it uses. They then see your internet address and that Mycelium asks. Nothing you saved is sent. Once Qwen is on your Mac, it works without internet.
- **Topics by Claude.** A separate switch. It sends the title of new pages with their website or app, and a little of their text when the title says little. Chats go only if you include them.
- **Another AI app.** You can let an app such as Claude or ChatGPT, under your own plan, read your history. What it reads goes to the company behind it. Chats and pictures each need their own yes, and it turns off when you quit.
- **New versions.** The app you download asks at its second start whether it may look for a new version once a day. Until you say yes, it looks only when you choose **Check for Updates…** in the menu. Our website, cellinilabs.com, then sees your internet address, the name and version of the app, and your language. GitHub sees the same if you let the app download the new version. An app you build yourself asks GitHub instead, and only when you choose it.

</details>

<br>

## The details.

<table>
<tr><td><b>Never saved</b></td><td>Private windows. Sound. Your keystrokes. Common password managers, and any app you block.</td></tr>
<tr><td><b>Websites</b></td><td>Chrome and Brave. Safari, Firefox, Edge and Arc are skipped, because it can't be sure which of their windows are private.</td></tr>
<tr><td><b>Chats</b></td><td>WhatsApp, WhatsApp Web, Instagram in the browser, and Discord in English. Off until you say yes. They hold other people's words, so tell them, and follow the rules where you live.</td></tr>
<tr><td><b>Mail</b></td><td>Apple Mail: the open mail with its sender, subject and date, and the list beside it.</td></tr>
<tr><td><b>Passwords</b></td><td>Likely passwords, keys and card numbers are removed, but some can be missed. One that you make visible can end up in a picture. Pause it when it matters.</td></tr>
<tr><td><b>Language</b></td><td>Questions, and dates found in chats, work in English.</td></tr>
<tr><td><b>Without an online AI</b></td><td>Answers in sentences need Apple Intelligence or <a href="#better-private-answers-qwen">Qwen</a>. Summaries of a page need Qwen, Claude or GPT.</td></tr>
<tr><td><b>Encryption</b></td><td>It protects a copied file. It does not protect against harmful software that already runs as you.</td></tr>
<tr><td><b>macOS</b></td><td>Used on 27.0. From 27.3, macOS asks for each app that may be read, and that is not tested yet.</td></tr>
</table>

The [manual](recorder/README.md) has everything else, and the known problems.

<br>

## Install

**[Download Mycelium for Mac](../../releases/latest)** and take the file that ends in `.dmg`. You can also get it from [cellinilabs.com/mycelium](https://cellinilabs.com/mycelium/). It is free, and needs a Mac with Apple silicon (M1 or later) and macOS 26 or later.

1. **Drag Mycelium into Applications** and open it there.
2. **Allow it once.** Apple has not checked this app, because that needs a paid developer account, so macOS blocks the first start. Press **Done**, then go to **System Settings > Privacy & Security**, scroll down to **Security** and press **Open Anyway**. Do this only with a file from one of the two places above.
3. **Give it two permissions.** Accessibility lets it read the text in the window in front. Screen Recording lets it save a small still picture of that window.
4. **Press Start Recording.** Nothing is recorded before that.

**What it records:** the text and a picture of the window you are using, with its app, title, web address and time. Chats only if you say yes. It never records sound, your keystrokes or private windows, and you can pause it or block an app at any time. Passwords are removed where it recognises them, but [some can be missed](#the-details).

[The install guide](docs/install.md) shows each step, how to check the file, and how to remove everything again.

### Better private answers: Qwen

Qwen is a free AI that runs on your Mac. It answers better than Apple's, and what you ask and saved never leaves the Mac. It is 6 GB, so it is not in the download above:

1. In Mycelium, open **Settings > AI**.
2. Under **On this Mac**, press **Download Qwen**.
3. Wait. You can go on using Mycelium. If the download stops, press **Go On with the Download**.

That is all: Qwen then answers by itself while **On this Mac** is chosen. It needs 8 GB of free space and, as we estimate, a Mac with 16 GB of memory. We tried it only on one with 24 GB. Its answers take longer, about 14 seconds on average on that Mac when we measured it before version 0.3. To get the space back, press **Delete Qwen…** in the same place.

## Build it yourself

You need Apple's command line tools (`xcode-select --install`), not Xcode. There are no other packages to install.

```bash
./recorder/build.sh
```

This runs the tests and makes `recorder/Mycelium.app`. Add `check` to run only the tests. To use Qwen in your own build, run `./recorder/llama.sh` once before. It gets the source of llama.cpp and makes the program that runs Qwen, which takes a few minutes.

| Folder | What is in it |
|:---|:---|
| [`recorder/`](recorder) | The app, in Swift, with its tests |
| [`reading-test/`](reading-test) | A small program that measures how much text other apps give |
| [`research/`](research) | The projects we studied |
| [`docs/`](docs) | [Installing](docs/install.md) and [releasing](docs/releasing.md) |

## Help and ideas

[Open an issue](../../issues/new/choose), or read [how to contribute](CONTRIBUTING.md). Please never attach real screenshots, chats or your database: they can show other people. For a security problem, read [SECURITY.md](.github/SECURITY.md) first.

## Licence

Mycelium's code is under the [MIT licence](LICENSE): you may use, change and share it, also in something you sell, as long as you keep the notice. The names and logos of Mycelium and Cellini Labs are not covered, so please give your own version another name and icon.

The app you download contains [Sparkle](https://sparkle-project.org) for its updates and [llama.cpp](https://github.com/ggml-org/llama.cpp), which runs Qwen. Everything else is our own code and Apple's frameworks. See [Third-party notices](docs/third-party.md).

<sub>The people, chats and answers in the pictures and the film are made up. The header and the film are drawn, the other two pictures show the app. The page shown is from <a href="https://en.wikipedia.org/wiki/Mycelium">Wikipedia</a> (<a href="https://creativecommons.org/licenses/by-sa/4.0/">CC BY-SA 4.0</a>), and <a href="docs/pictures/credits.md">all pages and photos are listed here</a>. Mac and macOS are trademarks of Apple Inc. The other names belong to their owners, and none of them is connected with this app.</sub>
