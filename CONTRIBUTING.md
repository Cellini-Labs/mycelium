# Contributing

Bug reports, ideas and pull requests are welcome. For anything larger than a small fix, please [open an issue](../../issues/new/choose) first, so that nobody writes something that can't be merged.

## Never share real recordings

Mycelium saves what people see and write. Please don't put real screenshots, chats, names, databases or keys into an issue, a test or a pull request, not even your own: they often show other people. Invent the example, and use addresses that end in `.example`.

Report a security problem privately, as described in [SECURITY.md](.github/SECURITY.md).

## Build and test

You need a Mac with Apple silicon, macOS 26 or later, and Apple's command line tools (`xcode-select --install`). There are no other packages.

```bash
./recorder/build.sh check   # builds and runs the tests, and leaves the app alone
./recorder/build.sh         # the same, and then makes recorder/Mycelium.app
```

Keep the screen unlocked, because one test reads a real window. The tests use temporary files, not your saved data. What each file does is listed in the [manual](recorder/README.md#which-file-does-what).

## What a change should keep

- **Privacy first.** Nothing leaves the Mac unless the user turned that on. If it isn't clear whether something may be saved or sent, it isn't.
- **Old data stays readable.** Someone who updates must be able to open everything saved before. New fields in saved types are optional.
- **No new dependencies** without talking about it first. The app uses Apple's frameworks, and Sparkle for the updates of the downloaded app.
- **A test for each fix,** one that fails without it.

## Style

- The layout comes from `swift format`, which is part of Xcode, with the settings in `.swift-format`.
- Names say what something is or does, without abbreviations.
- Comments are short and say why, not what. How the code used to be belongs in the commit message.
- One change per pull request, and nothing unrelated in it.

By contributing, you agree that your work is released under the [MIT licence](LICENSE).
