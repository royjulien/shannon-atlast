# Working on Shannon

You need macOS 26 and Xcode 26 (Swift 6.2). Then:

```bash
git clone https://github.com/royjulien/shannon-atlast.git && cd shannon-atlast
swift test --build-system native
scripts/bundle.sh --open
```

None of the AIs has to be installed to build it: you only miss what Shannon shows of them.

## Try it in a copy, not in the one you work in

If your shells and chats are in Shannon, a change that crashes it takes them along. So there are copies, each with
its own settings and its own layout, and each script restarts only its own:

| | Layout file | Debug channel | Use for |
| --- | --- | --- | --- |
| `scripts/bundle.sh --open` | your real one | no | using it |
| `scripts/dev-run.sh` | `.build/dev-support/` | `dev` | trying a change by hand |
| `scripts/test-run.sh` | `.build/test-support/` (wiped each run, `--keep` to keep it) | `test` | automated checks |
| `scripts/onboarding.sh` | `~/Library/Application Support/Shannon Onboarding` (wiped each time it opens) | `onboarding` | trying the first steps, with stand-in AIs: its Try It menu starts over as another Mac |

A script can use the dev and test copies too: `scripts/debug.sh <command>`, with `SHANNON_DEBUG_ID=test` for the test
one. `snapshot <file>` has a window draw itself, which needs no permission to record the screen; `newTab`, `split`,
`type`, `key`, `group` and `state` are others. They're all in `Sources/Shannon/App/DebugChannel.swift`, and only in
debug builds.

## What is where

```
Sources/ShannonCore/     what Shannon knows and decides, without a window; all of it can be tested
  TabStrip, WindowLayout, AppLayout   chats, groups and projects, in a window and across them
  TerminalTab, Panes                  a chat, and the panes it's split in
  LayoutStore                         the layout's file
  ClaudeSession, ClaudeTranscriptState, ClaudeUsage, SideWork
                                      what Claude Code's files say: how a chat is doing, its name, what it used,
                                      what it left running
  Conversation, AIMirror              the messages Chat shows, Claude's and the other AIs'
  AgentSessionRef, Tmux               the commands that go back to a chat
Sources/Shannon/         the app
  App/                   its start and end, menus, windows, notifications, the debug commands
  Model/                 AppModel, which everything on screen reads, and what changes it
  Terminal/              the terminals, what runs in them, and following each AI
  Views/                 the window: sidebar, Chat, panels, sheets
Sources/AtlastKit/       the browser: profiles, tabs, passwords, cards, ad blocker, Chrome import,
                         and what an AI can do in a page
Sources/atlast-mcp/      the small program an AI's app starts to reach the browser, over a Unix socket
Sources/PhoneLink/       the Mac and the iPhone app: what they say to each other, sealed, over the Wi-Fi and iCloud
Phone/                   the iPhone app (open Phone/Shannon.xcodeproj)
Tests/                   one folder for each part
specs/                   what must hold when several things happen at once, as TLA+ models
docs/                    the docs, in Markdown; docs/WRITING.md says how they're written
site/                    the website: the home page, and the program that turns docs/ into pages
```

A few things to know first:

- **Decide in `ShannonCore`, draw in the app.** Where a chat lands when it's dropped, what a title means, which command
  resumes a chat: none of it needs a window, so it's there, with its test.
- **A group is a run of chats.** `TabStrip` keeps the runs, not a flat list, so a group can't come apart or be empty.
  `RandomUseTests` does thousands of things in any order and looks for `faults`.
- **SwiftUI must not own a terminal.** Its shell would end each time the view goes. `Terminals` keeps them, and
  `TerminalContainer` only borrows the one it shows.
- **A chat's file can be hundreds of megabytes.** Look for the bytes you need before you parse a line, look near the
  end first, and afterwards read only what's added (`LineTail`).
- **Nothing reads `layout` inside `mutate { }`.** Swift stops the app when something is read while it's being changed.
- **Races are worked out in `specs/` first**, then in the code: `specs/check.sh` runs the models.

## How it knows what an AI is doing

It asks nothing of your shell, and adds nothing to its settings. macOS says which process has a terminal's keyboard, and
the rest is in files the AIs keep for themselves. For Claude Code (`ClaudeWatcher`):

| What | From where |
| --- | --- |
| It's Claude, and how it's doing | `~/.claude/sessions/<process>.json`: works, waits for you, or done. Read about once a second while something other than the shell is in front |
| The chat's name, your last message, its pull request | the chat's own file, `~/.claude/projects/…/<chat>.jsonl` |
| Whether it answered while its commands and agents go on | the same file (`AgentSnapshot`): Claude Code calls itself busy until they end |
| A quick sign, before there's a file | the title it gives its terminal: `✳`, or a turning circle while it works |

In tmux, the terminal only has tmux in front: tmux is asked which pane that client shows (`TmuxClient`), and that pane's
process is followed. Claude may be a child of what's in front there, when a script started it.

ChatGPT, Grok and Gemini are followed in their own files too, by `OtherAIWatcher`; `AISessionMatch` settles which file
belongs to which terminal.

Tabs from macOS's Terminal come over with `TerminalApp`: Terminal lists them itself, over AppleScript, and what
runs in each is found as above.

## Tests

`swift test --build-system native` runs them all, and GitHub does on every pull request. Something new you can do with a
chat or a group also goes in `RandomUseTests`.

## Docs

A change people can see needs its page in `docs/` changed too. Read `docs/WRITING.md` first, then:

```bash
node site/build/check-docs.mjs               # every button, shortcut and link named in the docs exists in the app
cd site && npm ci && npm run docs            # makes the pages in site/public/docs
```

The website puts itself online when a change to `docs/` or `site/` is merged.

## Your change

One thing at a time, in a pull request that says what you tried it on. With it: its tests, and a line at the top of
`CHANGELOG.md`, under `## [Unreleased]`, that someone who uses Shannon would understand. Names, folders and chats in
tests are made up, never real ones.

Comments say why something is as it is; the code says what it does. Lines go to about 120 characters, and nothing
reformats them.

## Making a release

`VERSION` gets the new number, and the Unreleased notes a `## X.Y.Z` of their own: the script stops without it. Then
`scripts/release.sh` tests, builds for both kinds of Mac, signs, has Apple notarize the app and the disk image, and
checks that a Mac would open them.

The Download buttons on the website and in the README ask for the latest release's `Shannon.dmg`. `scripts/release.sh
--publish` puts it in the release next to `Shannon-X.Y.Z.dmg`; it's the same file. Making a release by hand? Add it too.

In the same pull request, make the docs say it's out: set `released` in `site/docs.json` to the version, and take the
*(next version)* marks and `next: true` lines out of `docs/`.
