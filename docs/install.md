# Install Mycelium

**[Download the newest version](../../../releases/latest)**: the file that ends in `.dmg`. [cellinilabs.com/mycelium](https://cellinilabs.com/mycelium/) has the same file. You can also [build it yourself](../README.md#build-it-yourself).

You need a Mac with Apple silicon (M1 or later) and macOS 26 or later. To see yours, open the Apple menu and choose **About This Mac**.

## 1. Put it in Applications

1. Open the downloaded `.dmg`.
2. Drag Mycelium onto the Applications folder in the same window.
3. Close the window, and eject "Mycelium" in the Finder's sidebar.

If you open Mycelium inside the `.dmg`, it asks you to move it first.

## 2. Open it the first time

Apple has not checked this version, because that needs a paid developer account. So macOS blocks it once. Do this only if you got the file from this project's own Releases page or from cellinilabs.com:

1. Open Mycelium from Applications. macOS says it could not check it. Press **Done**, not **Move to Trash**.
2. Open **System Settings**, then **Privacy & Security**, and scroll down to **Security**.
3. Press **Open Anyway** next to Mycelium. The button is there for about an hour after you tried to open it.
4. Confirm, and enter your Mac password if macOS asks for it.

From then on it opens with a double-click. [Apple's own page about this](https://support.apple.com/guide/mac-help/open-a-mac-app-from-an-unknown-developer-mh40616/mac)

You can check first that the file arrived unchanged. This number has to match the one on the Releases page:

```bash
shasum -a 256 ~/Downloads/Mycelium-*.dmg
```

## 3. Give it two permissions

The welcome takes you through both. Each one opens a list in System Settings, where you turn on Mycelium.

- **Accessibility** lets it read the text in the window in front. macOS says that it wants to control your Mac. It only reads.
- **Screen Recording** lets it save a small still picture. macOS may mention audio, but no sound is recorded. If macOS asks, quit and reopen it.

On macOS 27.3 and later, Accessibility can be given app by app. Add the apps you want to remember.

## 4. Start

Press **Start Recording**. A red dot in the menu bar shows that it is saving. **Paused** in the menu bar means that nothing is saved. When you open it again, also after a restart, it goes on as you left it: recording, or paused.

To check that private windows are left out, open one in Chrome. The menu then says "Not saved: private window".

**Better answers (optional):** in **Settings > AI** you have two ways.

- **Qwen, private and free.** Press **Download Qwen** under **On this Mac**. It is 6 GB, and you can go on using Mycelium meanwhile. If the download stops, press **Go On with the Download**. When it is done, Qwen answers by itself, also without internet. It needs 8 GB of free space and, as we estimate, a Mac with 16 GB of memory. We tried it only on one with 24 GB. The file comes from huggingface.co and the servers it uses, which see your internet address. Nothing you saved is sent.
- **Claude or GPT,** with your own key. They answer online. Read there what they get.

## Update

Mycelium tells you when there is a new version, if you allowed it to look, or choose **Check for Updates…** in the menu. Choose **Install Update**, and then when to restart. If you quit after the new version was downloaded, it is installed then. What you saved stays.

Until Apple checks these versions, macOS treats each one as a new app. After an update it wants both permissions again, and asks for your Mac password to open the saved data: choose **Always Allow**. If a permission is on but does not work, remove Mycelium from that list with the minus button and add it again.

If it says that macOS did not give out the key, quit, open Mycelium again and choose **Always Allow**.

**To go back:** the version from before is kept for a week. In Finder, choose **Go > Go to Folder…**, paste `~/Library/Application Support/Recorder`, and open `Mycelium before the update.zip`. Quit Mycelium and drag the app onto Applications.

## Remove it

1. If you downloaded Qwen, press **Delete Qwen…** in **Settings > AI**. This frees 6 GB.
2. In Settings, under **Storage**, choose **Delete All Data…**. This deletes what was saved, and its key.
3. In Settings, under **Recording**, turn off **Open Mycelium when you log in**, if it is on.
4. Quit Mycelium from the menu bar, and move it from Applications to the Trash.

## If something does not work

| What you see | What to do |
|---|---|
| "Mycelium" is damaged and can't be opened | Download it again and compare the number above |
| You can't use this version of the application | It needs macOS 26 or later, and Apple silicon |
| Nothing is saved | Look at the menu bar. It says why, such as "Paused" or a missing permission |
| A page from Safari is missing | Only Chrome and Brave are read |
| Answers are short or only quote messages | Download Qwen in Settings > AI, turn on Apple Intelligence in System Settings, or choose Claude or GPT in Mycelium |
| Settings says that Qwen did not start | Press **Try Again** there, or restart the Mac. Until then Apple's AI answers, if it is on |
| Download Qwen is not there | Mycelium offers Qwen only on a Mac with 16 GB of memory or more. To see yours, open the Apple menu and choose **About This Mac** |
| The download of Qwen says that something else arrived | The Wi-Fi may want you to sign in first. Open any website, sign in, and try again |
| macOS asks for "Recorder database key" | That is Mycelium's key for the saved data. It was first called Recorder |
