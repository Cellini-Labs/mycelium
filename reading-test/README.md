# Reading test

This small Swift program answers one question: how much of the text on screen can we get directly from other apps, without a screenshot? It looks for 50 made-up sentences across four apps.

## Before you start

1. Open the **Terminal** app and go to this folder:

   ```bash
   cd reading-test
   ```

2. Build the program. This turns the Swift files into something the Mac can run. Do it again whenever you change the code.

   ```bash
   swiftc Reader.swift Scoring.swift main.swift -o reading-test
   ```

3. Check that it works. This does not read any app.

   ```bash
   ./reading-test check
   ```

4. Start the first test (below). macOS will ask for Accessibility permission. Turn on **Terminal** in System Settings > Privacy & Security > Accessibility, then quit and reopen Terminal and run the test again.

Run the commands in this folder. "Permission denied" for `./reading-test` means you are one folder too high, where `reading-test` is the folder and not the program.

While this is on, anything you run in Terminal can read and control other apps. **Turn it off again when the tests are done.**

## The four tests

After each command you have 5 seconds to click the right window. Keep it in front, with every test line visible, until the result appears in Terminal.

| Test | Put this on screen | Command |
|---|---|---|
| Browser | Open `browser.html` in Chrome | `./reading-test browser` |
| Code editor | Open `sentences/editor.txt` in VS Code | `./reading-test editor` |
| Chat | Paste the lines of `sentences/chat.txt` into a chat with **yourself** and send | `./reading-test chat` |
| Google Docs | Paste the lines of `sentences/docs.txt` into a new blank document in Chrome | `./reading-test docs` |

If a different app is in front, the program names it and reads nothing. It cannot tell a Google Doc from any other browser tab, so check that the Doc is the tab showing.

Then see all four together:

```bash
./reading-test report
```

If Google Docs scores badly, turn on Tools > Accessibility > screen reader support in the document and run it again. Note both scores.

## What the result means

- **Captured:** how many test lines the app gave us as text.
- **Reading time:** the middle of three readings. It leaves out a 3-second wait that apps such as Chrome may need the first time.
- **Screenshot needed:** "yes" if fewer than 90% of the lines were captured.

## Privacy

- The program reads all the text in the window you choose, including chat names in a sidebar. It keeps that in memory and forgets it when it ends.
- It prints and saves only scores, app names and any missed test lines. `results.csv` holds numbers and app names, never text from the window.
- It skips password boxes and never uses the internet.

## Which file does what

- `main.swift`: starts here. Permission, countdown and results.
- `Reader.swift`: reads the text from a window. `recorder/Sources/Reader.swift` grew out of it.
- `Scoring.swift`: compares what we read with the test sentences.

## Known limits

- Tried on macOS 27.0. From 27.3, permission can be given app by app, and this program does not check for that yet.
- Some apps put text from outside the visible area into the same box. That text would count as captured.
