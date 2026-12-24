---
title: Build it yourself
description: Make Shannon from its source code, try a change in a copy of its own, run the tests, and send us your work.
---

Shannon Atlast is open source, under the MIT license. You can read it, change it and build your own. This page is for people who code.

If you only want to use the app, [download it](../start/install.md). A copy you build never updates itself.

## What you need

- A Mac with macOS 26 or later.
- Xcode 26, which has Swift 6.2.

You don't need Claude Code to build it. You need it to see the parts about Claude at work.

## Build and open it

```bash
git clone https://github.com/royjulien/shannon-atlast.git
cd shannon-atlast
scripts/bundle.sh --open
```

This makes `Shannon.app` in the project's folder and opens it. The first build also fetches 3 packages: SwiftTerm (the terminal), Sparkle (updates) and zstd (packed chats).

| Command | What it does |
| --- | --- |
| `scripts/bundle.sh` | Builds the app, without opening it |
| `scripts/bundle.sh --release` | Builds the faster version, without the tools for testing |

This copy uses your real windows, projects and profiles, the same as the app you downloaded. Quit that one first. To try things safely, use the copy below.

## Try a change without risk

Shannon is a terminal. If you test it in the copy you work in, you can close your own work by mistake. So there are other kinds of copy, and each keeps its own windows and its own browser.

| Command | What you get | Use it to |
| --- | --- | --- |
| `scripts/dev-run.sh` | Shannon Dev, with an icon of its own. It remembers its windows | Try a change by hand |
| `scripts/dev-watch.sh` | Shannon Dev, built again each time you save a file | Work on the look of something |
| `scripts/test-run.sh` | A copy that starts with no windows each time. Add `--keep` to keep them | Run checks |
| `scripts/onboarding.sh` *(next version)* | Shannon Onboarding: it opens as if for the first time, each time. Its AIs are made up, and its menu starts it over | Try the first steps |

Each one only restarts itself. The first 3 keep their files in the project's `.build` folder. You can delete that folder at any time. To take Shannon Onboarding away with all it kept, run `scripts/onboarding.sh --remove`.

## Run the tests

```bash
swift test --build-system native
```

If you leave out `--build-system native`, Xcode may ask for its Metal Toolchain, for the terminal's graphics. The scripts always use it for that reason.

A few parts where timing matters also have models in `specs/`: which chat a tab follows, how Chat scrolls, how a pull request is sent, and how tabs and windows move. `specs/check.sh` checks them. It needs Java and `tla2tools.jar`.

To see how much of your Mac the app uses while an AI works, run `scripts/perf/run.sh`.

## Find your way in the code

| Folder | What's in it |
| --- | --- |
| `Sources/ShannonCore/` | The rules, without any screen: windows, groups, projects, routines, how a chat file is read. All tested |
| `Sources/AtlastKit/` | The browser: tabs, profiles, passwords, ad blocking, and the tools your AI uses |
| `Sources/Shannon/` | The app: menus, sidebar, Chat, terminal, Library, Settings |
| `Sources/atlast-mcp/` | The small program other AI apps start to reach the browser |
| `Tests/` | Tests for the rules and the browser |
| `scripts/` | Build, test and release |

5 rules keep it from breaking. They're explained in [CONTRIBUTING.md](https://github.com/royjulien/shannon-atlast/blob/main/CONTRIBUTING.md):

1. What can be decided without a screen goes in `ShannonCore`, with a test.
2. Sessions of a group stay next to each other.
3. The terminal is never put inside a view that can come and go. Its shell would die.
4. Never read a whole chat file. They get very big. Read from the end.
5. Don't read the layout while you change it. The app would crash.

## Send your change

1. Make one change per pull request.
2. Add a test, or change the one that's there.
3. Add a line to `CHANGELOG.md`, under Unreleased.
4. Say what you tested, and on which version of macOS.

Use made-up names in tests: no real people, folders or websites.

## Give your build to someone

```bash
scripts/beta-dmg.sh
```

You get a disk image in `dist/`, for Macs with Apple silicon and with Intel. Its name has the version and the word beta. The script runs the tests first and stops if one fails.

Apple hasn't checked this one, so macOS stops it the first time. To open it:

1. Drag Shannon to Applications and open it. macOS says it can't check it. Press Done.
2. Go to **System Settings › Privacy & Security** and scroll down.
3. Click Open Anyway, and confirm.

The disk image has a note with these steps in it.

`scripts/release.sh` makes the real release: signed, checked by Apple, with the update feed. It needs our certificate and our key, so it only works for us.

## Good to know

- Without an Apple certificate on your Mac, macOS sees each build as a new app. It asks for permissions again after every build. A free Apple Development certificate in Xcode fixes that.
- Passkeys can't work in your build. They need a permission from Apple that belongs to our app. The app you download doesn't have it yet either.
- Found a security problem? Don't open an issue. See [Privacy](privacy.md#report-a-security-problem).
