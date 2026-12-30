# Releasing

```bash
./recorder/dmg.sh <commit>
```

This makes `recorder/build/Mycelium-<version>.dmg` and its checksum from exactly that commit. It does not touch an installed app and runs no tests, so run `./recorder/build.sh check` on the same commit first. The version is `CFBundleShortVersionString` in `recorder/Info.plist`.

It also gets Sparkle, the program that updates the app, once and only that exact file, and puts it into the app. And it makes `llama-server`, which runs Qwen, from the source of llama.cpp with `llama.sh`: a few minutes, once. If there is no `cmake`, that script gets the official one and uses it only there. Qwen itself, 6 GB, is not in the app.

## Updates

An app takes a new version only if it is signed with the key that belongs to `SUPublicEDKey` in its `Info.plist`. The secret half is in the Keychain of whoever makes the releases, as `mycelium-release`. It is not in this repository and must never be: whoever has it can put any program on the Macs of everybody who uses the app. Without it, nobody who has the app can ever get an update. So keep a copy. This makes one, without showing the key:

```bash
./recorder/key-backup.sh
```

macOS asks for a new password, and an encrypted disk image is then on the Desktop. Save the password in the Passwords app, and move the file to another disk or device. To bring the key back, open the image and use `generate_keys --account mycelium-release -f <file>`.

For each release, write what is new in `docs/news/<version>.md`, and add where the files will be:

```bash
DOWNLOADS=https://github.com/Cellini-Labs/mycelium/releases/download/v<version>/ ./recorder/dmg.sh <commit>
```

`recorder/build/release/` then has the disk image and `appcast.xml`, both signed. First put the disk image on the release, then `appcast.xml` at the address in `SUFeedURL`, https://cellinilabs.com/mycelium/appcast.xml. From that moment apps offer the new version. Our website only holds the list. Because it is signed, a changed list is refused.

- The build number is the time of the commit, so a later commit is always higher.
- `SUFeedURL`, the identifier and the key are final with the first release. An app that is out keeps asking at the old address.
- End the news with: "If you quit Mycelium after the new version was downloaded, it is installed then."
- Make `Store.format` higher only if the version before would misread or damage the data. The data is then copied first.
- Never change the key and the certificate in the same release, and never the identifier.

## Without an Apple Developer account

The disk image works, but macOS blocks the first start on other Macs. The window of the disk image then shows how to allow it. Each update needs the two permissions again, because without a certificate macOS sees a new app every time.

## With one

It costs a yearly fee, and the holder has to be of legal age where they live. Do this once:

1. In the developer account, make a **Developer ID Application** certificate and put it in the login keychain. `dmg.sh` finds it by itself.
2. Save the sign-in for Apple's check under a name. It asks for an app-specific password and keeps it in the Keychain:

```bash
xcrun notarytool store-credentials mycelium --apple-id <Apple ID> --team-id <team>
```

Then, for each release:

```bash
NOTARY=mycelium ./recorder/dmg.sh <commit>
```

It signs the app and the disk image, sends the image to Apple, waits, and attaches the answer. The window then leaves out the steps about the blocked start. If Apple refuses it, `xcrun notarytool log <id> --keychain-profile mycelium` says why. This part has not been run yet, because there is no certificate.

## The identifier

The identifier is `com.cellinilabs.mycelium`. It is in `dmg.sh` and nowhere else. macOS ties permissions to the identifier and the certificate, so changing it later costs every user their permissions. Apps built with `build.sh` keep `local.startup1.recorder`.

The folder of the saved data and the names in the Keychain do not depend on it. So on a Mac that already has Mycelium, the new one opens the same data, and the two must not run together.

## Checklist

- [ ] `build.sh check` passes on the commit, with the screen unlocked
- [ ] The version in `Info.plist` is higher than the last one
- [ ] The disk image was opened, and the app started, in a new user account or on another Mac
- [ ] The whole welcome was followed there, up to the first saved moment
- [ ] At the first release: the README and the install guide link to it
- [ ] The pictures in the README still look like the app, with made-up people only
- [ ] If the app contains anything new from others, it is in [Third-party notices](third-party.md)
- [ ] Qwen answers a question in the app from the disk image, and **Download Qwen** starts, stops and goes on
- [ ] The version before still opens data that this one has used, or `Store.format` is higher
- [ ] An app of the last release was updated to this one, and its saved data opened
- [ ] The release on GitHub has the tag `v<version>`, the `.dmg`, the checksum, and [the notes](release-notes.md)
- [ ] `appcast.xml` is on the website, and the app of the last release finds this one

## Before the first release with updates

Tried on a separate test copy, with its own identifier, data and key:

- [x] The full tests, once here, and again on the commit that goes out
- [x] A new, empty app is filled up to a small limit: only the oldest goes
- [ ] An update with the real Keychain: once **Always Allow**, once **Deny**
- [x] Quitting after the download, instead of restarting
- [x] A full disk: it asks, and nothing is changed
- [x] An update while it records, while it is paused, and while an AI app is connected
- [x] Going back to the version before, and updating again
- [ ] The list from cellinilabs.com and the disk image from GitHub, on a Mac or account that never had Mycelium

**An upload of the website must never drop `mycelium/appcast.xml`,** or nobody hears of updates any more. Once a release is out, the website's script has to stop if that file is missing.

## Not done yet

- A start on a Mac that never had Mycelium, and on macOS 27.3 or later
- An update of a real release, from one public version to the next
- Macs with Intel processors: they are not supported
