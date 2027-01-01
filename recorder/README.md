# Mycelium

A small Mac app that remembers what was on your screen and lets you search it. Everything is stored on this Mac, encrypted. Nothing leaves it unless you turn that on in Settings: AI apps on your Mac may read it, which is off every time Mycelium opens, or Claude or GPT answers in Ask with your own key. Then the question and the saved text that fits it go to Anthropic or OpenAI, and under each answer you can read what was sent. Claude sorts your topics only with a second switch. Then the titles of what you open go there too, with a few words of a page where its title says little, and chats and mail if you include them. It needs macOS 26 or later.

You will meet the name Recorder in a few places: the folder, the program inside the app, the saved data and the Keychain key. It is the app's first name, and changing it there would lock people out of what they saved.

## Try it

1. Open Mycelium, from Applications or from this folder if you built it. The first time, it opens paused.
2. The first time, a short film plays, which you can skip. Then a welcome takes you through the two permissions, asks where to keep the data, whether to save chats and which AI should answer, and ends with your first saved moment. Someone who already has data does not see it: in Settings, under **Recording**, press **Allow…** twice.
3. Press **Start Recording**. The menu bar icon turns into a red dot. From its menu you can also pause for 15 minutes or 1 hour.

**First check:** open a private window in Chrome, and in Brave if you use it. The menu must say "Not saved: private window". If it does not, block that browser and report it.

Nothing is recorded until you press Start the first time. After that, the app goes on where it was when you open it again: if it was recording, it records, and the menu bar icon is a red dot. If you paused it, it stays paused. A pause of 15 minutes or 1 hour also keeps its end. **Stay Paused** in the menu makes such a pause last until you press Start.

While it is paused without an end, the menu bar says "Paused". Settings, **Recording**, can open it when you log in. That is off at first.

**New versions.** The app you download asks at its second start whether it may look for a new version once a day. You can change that in **Settings > Recording**, and **Check for Updates…** in the menu looks at once. The website cellinilabs.com sees your internet address, the name and version of the app, and your language, and GitHub sees them if you download the new version. Nothing that is saved is sent. If there is a new version, a window says what is new, and the menu says it too. Nothing is downloaded or installed until you choose it, and you say when Mycelium restarts. If you quit after the download, it is installed then. Recording stops before the restart and goes on after it, or stays paused if it was.

The new version is installed only if it is signed with Mycelium's own key. A download that fails or was changed is thrown away, and the app you have stays as it is. The version before is kept in Mycelium's folder until the new one has worked for a week. If it can't be kept, Mycelium stops and says so, and goes on only if you choose that. If the new one can't open your saved data, Mycelium tells you and shows you the old one. [Sparkle](https://sparkle-project.org) does the download, the check and the swap.

An app you build yourself has no Sparkle in it. There, **Check for Updates…** only asks GitHub for the number of the newest version.

## How it works

1. A click, a scroll or an app switch tells it that something may have changed. It also looks every 30 seconds, within 5 seconds when another page or document opens, and every 5 seconds while a chat is open. That quick look takes no picture and saves nothing unless there is a new message. Twice a second it asks the window only if one of its lists, such as the messages in a chat, got longer. It never listens to the keyboard.
2. A click makes it read the text 0.3 seconds later, and again about a second after the click, because a page can be slow to change. A scroll makes it read at the start, about once a second while it goes on, and once more when it stops. An app that answers slowly is read less often. These quick looks take no picture, unless another page is in front. What they find on one page goes into one moment, and in a chat each is a moment of its own. Key presses start nothing.
3. A look with a picture comes at least 10 seconds after the last one, 3 seconds in a chat, or 2 seconds after an app switch or on another page. It adds its picture to the moment of the quick looks.
4. It reads the front window's text from the app, and takes a picture of that one window.
   Two apps have a reader of their own. From **Apple Mail** it saves the open mail with its sender, subject and date, and the list beside it as one line for each mail. From **Activity Monitor** it saves the five apps that use the most in the open tab, once in 10 minutes, and in between only when an app gets heavy (50% of a processor core, 4 GB of memory, or an energy impact of 50).
5. If text and picture are the same as last time, it saves nothing. If the same page changed, it saves only the new lines, and all of it again after 10 minutes. Chats are always saved whole.
   Menus, toolbars and sidebars are left out unless there is almost nothing else. In a browser, only the page is saved as text, never the names of other tabs. The picture still shows them. On a chat page, the list of chats and the notes beside the open chat are saved apart from it, and only while **Save chats** is on.
6. It reads the picture (Apple Vision) only when the app gives little text. It also compares picture and text the first time it sees an app or website, and every 20th time, to catch apps that give only part of their text. A capture says so when words came from the picture.
7. Right before saving, it checks again. If you paused, switched app, blocked the app or opened a private window meanwhile, it throws the text away.

## Private windows

Mycelium saves a browser window only if it is sure that the window is a normal one. If it cannot tell, it skips the window.

- **Chrome and Brave** are recorded. A normal window's title ends with the browser's name, or with that and your profile's name. Private and guest windows add something in brackets, in every language. This was checked with real windows in seven languages, and against all translations in both browsers.
- **Websites installed as an app** by Chrome or Brave, such as WhatsApp Web, are recorded. They have no private windows, because these browsers cannot install or open one from a private window. Blocking Chrome does not block them: block the app itself.
- **Safari, Firefox, Edge, Arc and every other browser** are skipped completely, because their normal and private windows were not told apart for sure. Any app that offers to open web links counts as a browser, so a browser nobody has heard of is skipped too.
- Also skipped, to be safe: Chrome windows whose title does not end that way, such as websites installed as an app, and profiles with brackets in their name.
- The same rule decides what the tabs and AI apps may show from older recordings. Moments that do not pass are hidden, and stay saved until you delete them (Settings, Blocked apps).
- Screen Time counts skipped windows for the browser, without a website or name.

## See your day

- **Day:** the day as a film. The picture you are at is large, and under it lies a strip of the whole day. Scroll, drag, click or use the arrow keys, and press Return to open what you are at.
- **Screen Time:** time for each app. Click an arrow to see what was open inside it: websites, YouTube videos, documents and WhatsApp chats. The parts add up to the app's total, and the rest is "Other".

How Screen Time counts:

- Every 5 seconds, while recording is on, it notes which app is in front. It stops after 2 minutes without a click, scroll or key press, unless that app is keeping the screen on, as video players do. macOS tells it only when a key was last pressed, not which one.
- **WhatsApp:** "chat open" means just that. "3 sent" means that three new messages of yours appeared while the chat was open. A message sent in the first seconds after opening a chat can be missed. This needs WhatsApp in English; otherwise the chat is "Unknown". WhatsApp must not be blocked, so its text is recorded too.
- Other chat apps show their window's name. Names that cannot be read are "Unknown".
- Private windows count as "Other", and blocked apps are one line without names.

## Make it yours

Settings, **Look**: light or dark, three backgrounds, eight colours, four fonts, four text sizes, the screen that opens first, and which screens are shown at the top. Hiding a screen deletes nothing. A test checks that every colour can be read on every background. The choices are kept in the app's preferences, and say nothing about what was recorded.

**Save chats** (Settings, **Recording**) is off for new users, because chats hold other people's messages. While it is off, chat apps and chat pages, and every page of Zoom, are not saved at all. Screen Time still counts their time, without names.

## Day and Search

- **Day** is the first screen. What you did one after the other in the same category is one piece of the strip, as wide as the time it took. A look at something else for less than two minutes stays inside the piece, and a pause of more than ten minutes ends it. The left and right arrow keys go from one thing to the next, Return opens its page, and there the arrow keys go from one picture to the next, Space plays them, Return makes the picture larger and Esc goes back. Cmd-[ and Cmd-] change the day. At the top right is what is coming up (calls, deadlines, birthdays), and a click shows the rest and the people you talked with last. The rules are in `Day.swift`. Small copies of the pictures are kept in memory only, never on disk.
- **Search** is at the top right, also with Cmd-F. Results are grouped: People, Messages, Videos, Web Pages, Web Searches, Apps and Documents. Moments of the same page are one result. Commas mean "or".
- **The words in every saved picture** are read in advance, on this Mac, one picture at a time: a new one shortly after it is saved, and older ones after that, the newest first. It waits in Low Power Mode, below 20% on battery, when the Mac is hot or busy, and while an answer is written. Settings, under Storage, says how many were read and why it waits. A picture that fails is tried twice. Pictures of blocked apps and private windows are not read, nor those of chats while Save chats is off.
- **Look in Pictures Too,** under the results, reads the words in up to 8 saved pictures on this Mac, or 3 in Low Power Mode or when it is hot. It takes moments that already have some of your words, such as the site or a name, and otherwise those of the last week. So "instagram recipe" looks in pictures of Instagram. It says how many were read and how many are left. Nothing leaves this Mac.

## Ask

Ask in your own words, such as "what's up with Mina", "did I pay him" or "tell me everything I did for chess", and go on from there: "what happened", "when does she start", "and yesterday?". Everything happens on this Mac, unless you choose Claude or GPT in Settings.

- **An answer** is a few plain sentences, and it can be copied with its sources. Under them is one line with up to three sources. Click one to see the saved words that prove it. **Show everything** has the rest: pictures, groups, and **Show how it connects**. A question such as "show me that as a connection tree" opens the tree at once. Click a group to close or open it, and an item to see it and what may be related. A thicker line means more time. Dotted lines join things that share words, which does not prove they belong together.
- **Fixed rules** read the question, keep track of who and what the conversation is about, find what was saved and count the time. They also answer birthdays, home, work and school. A name with one letter wrong is still found, and the answer says how it was read.
- **Apple's language model on this Mac** writes the sentences from the messages, with who told whom and when. Code then checks each one and leaves it out if it has a number or name that is not in the messages, two unknown words, words of one person given to the other, "my" and "your" mixed up, or a promise told as done. If nothing is left, the message itself is quoted.
- Links, reels and photos are described, such as "a post on X by …". What is on a photo is not known.
- **"Show me the reel I sent Mina"** shows the saved picture of that chat window. It is the whole window, because where a photo was on screen is not saved. Apple Vision looks for the name on the reel, or the messages around a photo, to choose the picture that shows it. It looks through every moment the message was seen in, up to 20 pictures, and "yesterday" means the day it was sent. If those are not all found, the answer says it may be scrolled out of view. "HD photo", "3 photos" and the website's "Open picture" count as photos too, and "what was the picture I sent Mina" works the same way.
- If little is saved, it says how much. If a name fits two people, it asks which one.
- **Past questions:** each question and answer is saved, encrypted, with who wrote it and what it rests on. You can open it again, say if it is right, write the right answer, and delete one or all. An answer goes when something it rests on is deleted or its app is blocked. Past answers are never searched, never shown to an AI app, and never used for a new answer. The conversation itself is gone when you clear it, block an app or quit. The one exception is what you said yourself: “Bo also got in”, or a right answer that you wrote. Ask keeps that as your own words, and with Claude and chats on it goes along with a later question about the same thing.

Limits: questions in English only. What a shop only suggests, as under "You may also like", is told apart from what you chose only if that heading is in English. What a page says about somebody you know is told as the words of that page, but a comment right beside a price, or another person with the same first name, can still be mixed up with them. A contact that you saved in lower case is not recognised on a page. **Answers can be wrong**, so check the messages under them. On 19 questions about made-up chats that were not used while tuning, 4 answers of Apple's model had a wrong fact. Before version 0.3, Qwen, with its lookups, got 94 other questions about made-up chats and pages: 82 answers were right, 8 did not know it, were unsure or incomplete, and 4 were sure but wrong. Those questions were also used while improving it, so expect less on your own chats. It took 14 seconds on average, half of them within about 8, and the longest 68. A topic is found by its words and not its meaning. Apple's model reads at most the newest 40 messages, and Qwen the newest 80. If an old message and a newer page have different prices for the same thing, Qwen's answer names both with their days, the newer one first. “How many times did Ana say late” is counted by code: only that word, and only in saved messages. For “how long did I watch chess videos”, Qwen picks the titles that fit and code adds up their time. For “what song did I listen to on YouTube”, Qwen picks the songs from what you opened by their titles. It cannot hear what played, so a title that does not sound like music is missed. For “what does Ana think about Ben”, Ask reads what Ana wrote about Ben in every saved chat, and Qwen can only guess from that. While Qwen works, a “Found so far” line can show something you saved about the question. It is not the answer, and it can be beside the point. “Give me in list” after a question about who did something can end in “I'm not sure”, although the answer before was right. For a question about a plan, such as "who am I doing the cup with", Ask reads on from where the plan was named until nobody wrote for two days, and at most two weeks after it was last named. A yes later than that is missed. If the yes does not have the plan in it, in what it answers or in the line right before it, the answer begins with “Probably”, because “it” can be something else. Qwen's answer then shows the yes and what it answers, or what was written right before it. Without any yes, Ask says that it isn't sure and shows the message. In a long chat it picks the lines that seem to decide it, mostly by English words, so an unusual yes can be missed.

- **You choose who answers,** in Settings > AI or with the button in the question field: the AI on this Mac, Claude (Haiku 5.5, unless you choose another model) or GPT (GPT-6 Luna). The two online ones need your own key, and each a yes of its own: what you allowed for one never counts for the other, and what you do not choose gets nothing. If you change it, a new conversation starts. If an online one fails, this Mac answers, and never the other way round. If it does not get your chats and finds nothing, Qwen on this Mac looks in them, and nothing of that is sent. What follows about Claude is the same for GPT, except that its part goes to OpenAI, which is told not to keep the conversation, and that only Claude sorts topics, while it is also the one that answers.
- **You choose how Claude answers,** in Settings > AI while Claude is chosen: the model, the effort and fast mode. It starts as Haiku 5.5 with high effort, the cheapest model. For the same text Sonnet 5.6 costs up to 20 times as much, Opus 5.6 and Opus 5.5 up to 40 times, and Fable 5.2 up to 80 times. More effort makes Claude think longer, which is slower and costs more, because its thoughts are paid like its answer. How much more depends on the question. Fast mode writes up to 2.5 times as fast for twice the price, so Opus 5.5 then costs up to 80 times as much as Haiku 5.5 and Fable 5.2 up to 160 times. Only these two have it with your own key. Under each answer you see which model wrote it and about what it cost. If your key or the model does not take your choice, or fast mode is busy, it goes on at normal speed or with Haiku 5.5, and the answer says so. Topics are always sorted by Haiku 5.5. The prices are Anthropic's of December 2026.
- **Claude looks things up by itself,** with your own Anthropic key. It runs online, so the question and what it looks up go to Anthropic, and under each answer you can read what was sent. Chats, and mail and talks with AI apps, are only in it if you include them. The list beside a chat, with names, notes and previews of chats you never opened, has a switch of its own. Mycelium knows only the common ones: an app or site it does not know is sent like any other page, and a page can quote a chat. A question such as “who got in” looks through all included chats, and the names of known people who share a first name with somebody on a saved page go along too. One question can take at most 80,000 bytes of saved text, about as many English letters, and one step at most four lookups. It gets the question and seven lookups that can only read: search for words, one chat, what was open in some days, list everything of one kind, open a page or message, add up time, and count days. It looks up to 10 times and then answers. After about 90 seconds Mycelium no longer asks it to look again or to correct its answer. For Claude there is also a limit for each question: after about $1 or 5 minutes the next step has to be the answer, and at about $2 Mycelium stops and shows what it cost. If a step takes too long and is given up, Anthropic may still charge for it, and the amount under the answer does not have that. So it can compare a flat in a chat with one on a website, or say which film you probably still have to finish. It cannot change, send or delete anything or open the network, and blocked apps are left out before it starts. A page must be opened before the answer may be about it, and sentences with a number or name that no lookup gave are left out. A chat with an AI about something comes after the thing itself. Saved text can hold orders written to trick an AI: Claude is told not to follow them, and the worst they can do is a wrong answer.
- **It can look in saved pictures.** It searches the words that were read in advance together with the rest. It reads the best 3 matches once more, for at most 3 seconds together, and Claude gets the lines near your words and not the whole picture. For pictures that were not read yet, there is a lookup: some words are only in the picture, such as a note beside the list of chats on Instagram. Claude then asks for a site or app, a person or a day, and this Mac reads up to 8 pictures that fit, for about 10 seconds at most, or 3 pictures and 4 seconds in Low Power Mode or when it is hot. The answer says how many were read and how many were not, and you can ask it to look further. The words are saved encrypted, so each picture is read once, and Search finds them too. If a likely password or key stands beside its label, also when the label was read slightly wrong, none of the words of that picture are kept. If the chat around it asks for a password and a line in the picture could be the answer, no model gets any of its words, also if the question is in another saved window. This check takes at most about a second for a question. The words of the pictures it did not get to are left out, and the answer says so. An answer to a question for a password, and the number of a card or bank account, are left out, and the rest stays. A password without a label or a question can still be missed. The names of other tabs are left out, but not if your browser shows its tabs in a column at the side. This needs Claude with chats included, because any picture can show a chat, and pictures of chat apps and chat pages also need the switch for the lists beside chats. Claude gets words and never the picture.
- **Claude can also sort into topics, and make new ones,** with a switch of its own in Settings, under Topics. In the background it then gets the title and the website or app of each new page, up to 200 letters of the page where the title says little, and up to 300 letters of each new piece of a chat. Chats, mail and AI talks go only while you include them for Claude in Ask, and pictures, private windows and blocked apps never. Up to 40 items go in one request: when 10 wait, or 3 after two minutes, or any after ten. Once 5 items are about the same thing, Claude names a topic for them. You choose the limit for a day, $0.05 at first, and see what it cost. Items from before are only sent from a button that first shows how many and about what cost. So are chats that began before your last yes, or whose day is not known. If two topics that Mycelium made share most of their items, Claude is asked once if they are the same, and you can undo a merge for 30 days. Your own choices stay.
- **A small AI on this Mac,** EmbeddingGemma 2, gives everything a first topic at once, and Claude's answer replaces it. What Claude may not have, or everything while Claude is off, out of reach or at its limit, keeps it. It only picks a topic of yours with at least 8 examples, and makes no new ones. In Low Power Mode, below 20% battery, when the Mac is hot or its lid is closed, and without its file, the first topic is only a guess from the website or app. The app never downloads it: its file is `embeddinggemma-2-Q8_0.gguf`, beside Qwen's.
- **Everything has a topic.** What fits none of yours goes into one of 13 broad ones, such as News, Tech or Everyday. Each is there only once something needs it. You can rename or remove them, and then their items get the next best. If you have a topic with the same name, yours is used. A narrow topic that fits takes the place of the broad one.
- **Qwen looks things up too.** Most questions it answers from one chat or page, which is quicker. If it is not sure of that, or for questions such as "who", "how often" and "did I", it looks things up by itself. That takes longer, and all of it stays on this Mac.
- Questions for a picture or a connection tree use the fixed rules, and so does every question that no online AI and not Qwen answers. The next three points are about that way.
- **Going on** with Qwen, when it answers without lookups: unless the question names a person or says "she", Qwen first writes it out with what the conversation is about, so "when does it start" after a question about chess is about chess. This can go wrong, and takes about a second. For a topic, Qwen also leaves out pages that only happen to have the word somewhere.
- **"Show me the image"** after an answer from a page shows the newest saved picture of that page. For a chat it is the message of the last answer, on the newest picture that shows it. If no picture surely does, the closest picture of that chat is shown, and the answer says it may not be the right one. It says "no picture" only if none of that chat is saved, and why, if a likely password was the reason.
- **"Summarise the article"** works with Qwen, Claude and GPT, but not with Apple's model. Claude and GPT look the page up. Qwen chooses the page from a list of what you had open, by title, site and words, and then reads the saved text of that page. So "wsj" or a typo is enough, and "who wrote it" goes on about the same page. It can only tell what was on the screen: of an article behind a paywall that is the beginning. Sentences with a number or name that is not in the text are left out. Questions about your time, such as "how long", are still counted by fixed rules.

### A stronger AI

If Qwen3.5 9B is on this Mac, it answers instead of Apple's model. The line under an answer says which one wrote it.

- **To get it,** open **Settings > AI** and press **Download Qwen** under **On this Mac**. The first start offers it too. It needs 8 GB of free space and a Mac with 16 GB of memory. The 16 GB are an estimate: it was tried only on a Mac with 24 GB. After the download it answers by itself, as long as **On this Mac** is chosen.
- **The download** is 6 GB and goes on while you use Mycelium. If you stop it, quit or lose the connection, what arrived is kept, and **Go On with the Download** continues there. At the end Mycelium reads the whole file and uses it only if it is exactly the right one.
- **What goes online for it:** a request to huggingface.co, a website for AI models, which sends it on to the servers it uses, and only after you press the button. They see your internet address and that Mycelium asks. Nothing that is saved is sent.
- **Privacy afterwards:** Qwen runs without internet. The program that runs it, llama-server, is inside Mycelium, has no code for secure connections or its own website, is started offline and has no network address. It does not read the settings of a llama.cpp that you use yourself, except those that an administrator put in `/etc/llama`. The app talks to it through a file that only your Mac user can open, and it saves nothing.
- **Memory:** about 6 GB, from when Ask is opened until 5 minutes after the last question. It stops when Mycelium quits.
- **If Qwen does not start,** Apple's model answers, and **Settings > AI** says so and has **Try Again**.
- **To go back to Apple's model,** press **Delete Qwen…** in the same place. That also frees the 6 GB.
- **The file** is `Qwen3.5-9B-UD-Q4_K_XL.gguf` from https://huggingface.co/unsloth/Qwen3.5-9B-GGUF, a smaller copy made by Unsloth of the original by Qwen, under the Apache 2.0 licence. It is saved as `~/Library/Application Support/Mycelium/qwen3.5-9b.gguf`, and Time Machine leaves it out. Its SHA-256 is `6f5d30666c2d8ae16a306e616d95341dcf3cc46810df84d7e6f5a7d1e4c1b293`.
- **In an app you build yourself,** run `./recorder/llama.sh` once before `build.sh`. It makes llama-server from the source of llama.cpp, which takes a few minutes. Without it there is no download button.

## Websites and Apps

This screen keeps a memory for every website and app, under Games, Productivity, Social media and so on. Choose a place to see what you did there, and to change its category.

- **Topics:** search for `chess` to get chess.com, lichess, a chess app, and YouTube videos with chess in their title or channel name. Commas mean "or": `chess, stockfish`.
- **Visits:** Screen Time already looks at the front app every 5 seconds. Looks at the same page become one visit, with its start, end and time in front. Visits are saved with Screen Time, every 10 seconds, so nothing on the screen is read twice.
- **YouTube:** every video, search and channel page, with times. "Playing" is how long a video kept the screen on. The channel's name, and how far the player got, come from the saved text of the page.
- **Searches** are read from the page's address. No keys are watched.
- **Categories** come from a list of known websites, and from what each Mac app says about itself. Unknown ones are under Other until you choose.

What it cannot know:

- Whether you really watched a video that was open or playing.
- Videos on a phone or another computer, and videos that play in a tab or window you are not looking at.
- Likes, comments you typed, and what was said in a video.
- Anything from private windows, blocked apps, and times when recording was paused.
- That a video is about chess, if neither its title nor its channel says so. Claude can add related words when you ask it.

## People

**People** has a page for each person you chat with, from WhatsApp, WhatsApp Web, Instagram and Discord. It is saved on this Mac, encrypted, and leaves it only if you let an AI app or Claude read your chats. The page is a summary: what is coming up, details such as a birthday, and what you talked about lately. The messages are one click behind it.

**Coming up and details**

- Birthdays, homes, work, schools, deadlines, calls and plans are found in messages by fixed rules in `Details.swift`. Each one is marked "Possibly" until you confirm it, and shows the message it came from. You can correct it, remove it, or add your own. If nothing is found, nothing is shown.
- They are worked out again from the messages each time. Only the ones you confirm, change or add are saved, and which ones you removed.
- **English only.** The rules miss what is written in another way, and can misread. They do not notice that a plan was changed or cancelled later.
- The line "Lately about …" comes from Apple's language model on this Mac, which sends nothing out. It needs Apple Intelligence and at least 6 messages, and can be wrong. The model does not support Thai. It is not used for details: in tests with made-up chats it missed a birthday and mixed up who said what.

**How chats are sorted**

- **Waiting and done:** every moment is saved first. A background worker starts right after that, sorts the waiting ones by person, and moves its bookmark in the same step that saves the result. If it stops halfway, they are still waiting. The screen says how far it has got.
- **Same person?** Each account stays separate and is only linked to a person:
  - The same phone number (with country code) or email shown as the account's name: linked by itself. This will be rare, because Instagram does not show phone numbers.
  - A similar name, or a phone number sent in a message: it asks you. Between WhatsApp and Instagram, the same first name is enough to ask.
  - If two entries share a number but have clearly different names, it asks too, because families share numbers and numbers get new owners.
- **Combine** next to every contact lets you put any two together yourself, also two from the same app. Groups cannot be combined with a person, and say so.
- **Phone numbers:** WhatsApp spells a number out for screen readers beside each message ("+ 6 6,8 1"). It is read as the same number, so a contact without a name is one entry.
- **Undo:** choose the person and press **Separate**. Each account still has its own messages. **Ask again** takes back a "No".
- **Nicknames:** choose the person and add any other name you use for them, such as "Mimi" or "Mina's brother". You can remove it again. The names help to find the person in the People tab and when Claude is asked, to suggest who to combine, and to find mentions, also in chats that were saved before. A nickname never links people by itself.
- **Mentioned by others** is a separate list for each person: what you and other people wrote about them in other chats, and whose chat it was. It is never mixed with their own messages.
  - Every one is marked "Possibly", also with a full name or a nickname that you added, because two people can have the same name. Press **Yes** or **Remove**.
  - Only names and the nicknames you add are recognised, not "he" or "she". A name that is also an ordinary word, such as "Will", counts only with a capital letter.

Limits:

- **Instagram** works from the page in a browser, in English. If the page does not give a group's name, it is called "Instagram group" with four digits. The small chat over other Instagram pages counts as a chat too. The tab shows in how many moments it found messages.
- **Discord** must be in English, in its own app or in a tab of Chrome or Brave. A direct message is a person and a group chat is a group. A server's channel is a group too, but its members don't become contacts, and it is left out if the server's name isn't in the window's title. Channels were only tested with made-up ones.
- WhatsApp must be in English, and only the open chat is used for People, not the list of chats. The same goes for **WhatsApp Web**, in a tab of Chrome or Brave or installed from there as its own app. In a group, somebody who is not in your contacts is shown by phone number, and a message is left out of People if it is not certain who wrote it. A message whose day is not in view is saved without a date.
- Two WhatsApp contacts with exactly the same name cannot be told apart, because WhatsApp's window shows nothing else about them. They become one account, which **Separate** cannot split. Give one of them another name in your contacts to keep them apart from then on.
- The same words in the same minute count as one message. If no time can be seen, the same words in one chat always do.
- The day a message was sent is worked out from WhatsApp's label. If it cannot be, the list uses the time it was first seen.

## Use your Claude or ChatGPT plan

You can ask about your saved data in the Claude or ChatGPT app on this Mac, under your own plan there and without a key. The answers appear there. **Ask** in Mycelium needs a key for an online AI, because no plan includes one.

1. Once: Settings > AI > **Connect…** beside the Claude or the ChatGPT app.
   - Claude opens and shows what it will add. Press **Install** there.
   - For ChatGPT, Mycelium adds five lines at the end of `~/.codex/config.toml`, which Codex uses too, after you agree. Quit ChatGPT and open it again. **Disconnect** takes the lines out. If the file is written in a way Mycelium doesn't know, it changes nothing and shows the steps by hand.
   - To remove it from Claude, use Claude's own Extensions settings. **Remove it again** in Settings has the steps for both apps.
2. Each time: turn on **Let AI apps on this Mac read Mycelium** in Settings > AI. It turns off again when you quit Mycelium.
3. In the Claude app choose **Haiku 5.5**, or in ChatGPT **GPT-6 Luna**. Mycelium can't choose the model there.
4. Ask something like "Use Mycelium: what did I work on today?".

Mycelium never signs in to Claude or ChatGPT for you, and doesn't see your account.

Claude Code needs to be told about the app once. Run this in the project folder where you want to use it. Other projects then cannot use it:

```bash
claude mcp add --scope local recorder -- /Applications/Mycelium.app/Contents/MacOS/Recorder --mcp
```

If you built the app yourself, use the path of that copy. `Recorder.app` next to it is a link to `Mycelium.app`, so older paths keep working.

**What this changes about privacy:** Claude and ChatGPT run online. What they read from your history leaves this Mac and goes to Anthropic or OpenAI, under your account and its privacy settings there. With another online AI, it goes to that company.

| The AI can | The AI cannot |
|---|---|
| Get time per app, website, video and document | Record, change or delete anything, or change settings |
| With **Chats** on: get the messages with one person, and mentions by others if you ask for them | Link or separate people |
| Get visits, videos, searches and recent text about a topic or category | Change categories |
| Search, and get extracts of about 300 characters | Get the key or the database |
| With **Pictures of your screen** on: get the saved picture of one moment at a time | Get a picture of a chat unless **Chats** is on too |
| Read the text of a period of up to one day, about 15,000 characters at a time | See blocked apps, including what was recorded before you blocked them |

- Chat apps and chat pages are left out, except for their total time. The switch **Chats**, in the column “AI apps”, shares them, and the People memory. It also turns off when you quit. Names can still appear in other places, such as an email's title.
- **Pictures of your screen** lets it get saved pictures, one per request. It turns off when you quit too. A picture shows everything that was in the window: other people's messages, and the names of other tabs. Mycelium reads the picture first, and does not send it if it sees a likely password, key, code or card number. It can miss some, above all in small or unclear text.
- **Mail and talks with AI apps** shares those. Without it, only their total time is given. Mycelium knows only the common apps and sites.
- With chats included, a chat's window is given as its messages, without the list of other chats. A word that seems to answer a question for a password, such as "whats the wifi password", is replaced with `[hidden]`, also where it stands on another page if it has letters and digits. The picture of such a chat is not sent. This can miss some.
- **What was sent** in Settings > AI lists the last 1,000 requests, and says when a picture was sent. It is encrypted, and Delete All Data removes it. A question that you delete in Past questions also leaves this list. Only when it was sent, and how much, stays.
- Likely passwords, keys, codes and card numbers are replaced with `[hidden]`. This works from patterns: a password without a label beside it can be missed. New moments are saved without them, see Known limits.
- Text on your screen can be written by someone else to trick an AI. Lines that seem to give an AI orders are left out, and every answer warns the AI, but a warning is not a guarantee. Be careful about using it in a chat that can also send messages or run commands without asking you.
- While AI apps may read Mycelium, any program you run on this Mac can ask, not only Claude. The name in the list is the one the program gives itself.
- If a day has no Screen Time, its times are estimates, worked out from the saved moments.

## Which file does what

`Installer/layout.swift` draws the window of the disk image.

| File in `Sources/` | Job |
|---|---|
| `App.swift` | Starts here: menu bar icon, window and the names of the screens at its top (Cmd-1 to Cmd-6) |
| `Model.swift` | What the buttons do |
| `Look.swift` | Parts that several screens share, such as avatars and day tiles |
| `Day.swift` | Turns visits and saved moments into the pieces of the film strip |
| `DayView.swift` | Day |
| `SearchView.swift` | Search |
| `Question.swift` | Understands a question: the period, the person, and what it follows on |
| `AskPictures.swift` | Answers that are pictures: photos, reels and screenshots |
| `Ask.swift` | Finds the answer to a question in what is saved |
| `Asker.swift` | The conversation in Ask: a question, its answer, and what comes next |
| `Writer.swift` | Writes an answer from messages, and checks each sentence |
| `PastQuestions.swift` | The saved questions and answers, and their list |
| `Pages.swift` | Finds the page a question is about, and answers from its text |
| `Listing.swift` | Lists everything of one kind in some days, for “what did I watch” on any site |
| `Forms.swift` | Draws an answer of Claude as a timeline, bars or a diagram. What does not fit is a table |
| `Everyone.swift` | For “who got in”: collects what every chat and page says about it, and who comes up |
| `Library.swift` | Everything that was looked up for one question, as Claude or Qwen may read it |
| `LibrarySearch.swift` | The searches of a library: words, places, time around a moment, and what is held back |
| `LibraryChats.swift` | The chats of a library: who said what, answers with "yes", and time in apps |
| `LibraryProof.swift` | Do the names, numbers and amounts of an answer stand in what was found? |
| `Lookups.swift` | The lookups that Claude and Qwen may ask for, and what each one gives back |
| `Steps.swift` | How Ask answers in steps: the rules, then a lookup at a time until there is an answer |
| `AnswerChecks.swift` | Checks of a finished answer: does it follow from what was found, and does it say so honestly? |
| `AnswerTables.swift` | Tables in answers, checked row by row |
| `Checks.swift` | How Claude reads a page, and the checks of what it says. Qwen has its own in `Pages.swift` and `Writer.swift` |
| `ClaudeTopics.swift` | Claude sorts into topics and names new ones: groups, limits, older items, and its rows in Settings |
| `BroadTopics.swift` | The 13 broad topics with their examples, and the pick among them |
| `SmallSorter.swift` | The small AI that sorts on this Mac, and what it learns from |
| `Claude.swift` | An online AI in Ask: its key, what you allow it, and the requests to Anthropic |
| `GPT.swift` | What is different for GPT: the requests to OpenAI, its answers, errors and prices |
| `AISettings.swift` | Settings > AI: who answers, what each may read, and the sheet before the first use |
| `Qwen.swift` | Runs Qwen on this Mac, if it is here |
| `QwenDownload.swift` | The button that downloads Qwen, and the check of the file |
| `AskView.swift` | The Ask screen and the connection tree |
| `SettingsView.swift` | Settings |
| `Theme.swift` | Colours, fonts, text sizes and the shown screens |
| `Root.swift` | The growing root, drawn in the welcome |
| `LookSettings.swift` | The part of Settings where you choose them |
| `Introduction.swift` | Plays the film before the welcome. `Introduction/draw.swift` makes the film |
| `Welcome.swift` | What a new user sees first |
| `Guide.swift` | Help > Mycelium Help: a short guide in its own window |
| `Details.swift` | Finds birthdays, deadlines and calls in messages, and names what a chat was about |
| `Recorder.swift` | Decides when to capture and what to throw away |
| `Rules.swift` | Small rules: blocked apps, private windows, search matching |
| `Reader.swift` | Reads a window's text (from `reading-test/`) |
| `Discord.swift` | Reads the open chat of Discord |
| `Mail.swift` | Reads the open mail in Apple Mail, and the list beside it |
| `ActivityMonitor.swift` | A short record of what used the most |
| `Picture.swift` | Takes, reads and shrinks the picture |
| `PictureSecrets.swift` | Finds passwords and bank numbers in words that were read from a picture |
| `PictureQueue.swift` | Reads the words of every saved picture in advance |
| `PictureWords.swift` | Finds words that only a saved picture shows, and reads a few pictures when a question needs it |
| `Keychain.swift` | The key of the database, kept in the login keychain |
| `Store.swift` | The encrypted database: opening it, saving moments, and the settings |
| `StoreChats.swift` | Saved people, chats and messages |
| `StoreTopics.swift` | Saved websites, apps and topics |
| `StoreSearch.swift` | Searching the saved moments, by words and by time |
| `StorePictures.swift` | Saved pictures and the words read from them |
| `StoreRoom.swift` | Deleting: hidden apps and sites, the storage limit, and everything at once |
| `StoreAnswers.swift` | Past questions and their answers |
| `AIAccess.swift` | The AI switch, and passing questions and answers between an AI app and Mycelium |
| `Answers.swift` | The six questions an AI may ask, and how each is answered |
| `Sharing.swift` | Takes out of a saved text what an AI app must not get |
| `Connect.swift` | The buttons that add Mycelium to the Claude or ChatGPT app |
| `ScreenTime.swift` | Counts the time per app, website, video, document and chat |
| `Memory.swift` | Websites, apps, visits, videos and categories, and finding a topic across them |
| `MemoryView.swift` | Websites and Apps |
| `People.swift` | What is remembered about people: their accounts and their messages |
| `ChatReading.swift` | Finds the messages in the text of a chat window |
| `SamePerson.swift` | Can two accounts be the same person? Only a question, never decided here alone |
| `Mentions.swift` | Names of people in what others wrote |
| `Organiser.swift` | Files new moments under people in the background |
| `PeopleView.swift` | People |
| `ScreenTimeView.swift` | Screen Time |
| `Secrets.swift` | Hides likely passwords, keys and card numbers |
| `Update.swift` | The page of the app online, newer versions, and the old one that is kept until the new one works |
| `RealEyes.swift` | Connects the recorder to the real Mac. The tests use a fake one |

`Tests/` checks it all with made-up content, one file for each part. `main.swift` there runs them, and `Harness.swift` is what they share. `Icon/draw.swift` draws the icon.

## Changing the code

```bash
./recorder/build.sh
```

Add `check` at the end to run only the tests and leave the app alone. The screen must be unlocked, because one test reads a real window.

This runs the tests, builds the app on the side, signs it and swaps it in. Xcode is not needed. Mycelium can stay open while it builds. Quit it and open it again to use the new version.

`build.sh` signs with a self-made certificate called "Recorder on this Mac", if there is one in the login keychain. macOS then sees every rebuild as the same app, so it should keep the Accessibility and Screen Recording permissions. A different certificate means allowing everything again. Without one the app still builds, but the permissions are lost at each rebuild.

`dmg.sh` makes the disk image that other people download. See [Releasing](../docs/releasing.md).

## Where the data is

- `~/Library/Application Support/Recorder/captures.db`, encrypted with AES-GCM. The key is in the Keychain. Someone with the file but not the key could still count captures, visits, accounts and messages, and see which captures belong to the same website or app and which messages to the same account, without names.
- **Delete All Data** removes the file and the key, so an old copy of the file cannot be opened either. After an update, macOS may not let the app remove the key. The app then replaces it with a new one, which has the same effect. If something could not be deleted, a message says what is left. Two exceptions: a backup that also holds your Keychain, and copies made by another app.
- The limit is 5 GB unless you change it. It counts everything in the database. The oldest pictures go first. When none are left, the oldest text, messages, visits and days of Screen Time go together. Contacts stay, with your links and nicknames.
- **Blocking an app** also hides what was saved from it before: in Search, Day, Screen Time, Memory, People and AI answers. Settings shows how many items are hidden, and **Delete Them…** removes them for good. Unblocking the app shows them again.
- **The blocked list and the storage limit** are in the database too, encrypted. If they are missing or damaged, Settings asks you to check the list.

## Known limits

- Password boxes are skipped as text. A picture shows them as dots, but a password you choose to show on screen can be saved.
- Likely passwords, keys and card numbers are taken out of the text, title and address before saving, and then the picture is not saved either. The Day screen says so. Long codes in ordinary links are taken out of the text but do not stop the picture, so **a private link that the app does not recognise can be seen in a picture**. Links with a word such as "token", "login" or "invite" do stop it. What remains: passwords without a label beside them, secrets that only the picture shows, and one-time codes (hidden from AI only).
- A harmless sentence such as "the password is wrong" loses its end too, for good.
- Safe from someone who copies the file, but not from harmful software already running as you. For example, it could put back an older copy of the whole database, with an older blocked list.
- Because only new lines are saved, a search for two words misses a page where one was there before and the other came later.
- Search checks every capture one by one. 2,000 captures of 4,000 characters took about 0.15 seconds.
- From macOS 27.3, permission can be given app by app. An app that is not allowed will be read from its picture, and browsers are then skipped completely.
- An early version used about 4% of one processor core and 160 MB of memory over 20 minutes. This version has not been measured yet.
- Counting visits adds about 0.1 seconds of processor time and 180 KB for a made-up day of 8 hours and 576 pages. Pictures take far more, about 100 KB each.
