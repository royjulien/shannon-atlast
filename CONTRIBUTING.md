# Contributing to Shannon

Thanks for taking a look. This file exists to save you the archaeology.

## Getting set up

```bash
git clone https://github.com/royjulien/shannon-atlast.git
cd shannon-atlast
swift test --build-system native
scripts/bundle.sh --open
```

You need **macOS 26** and **Xcode 26** (Swift 6.2). You don't need Claude Code
installed to work on the app, only to see the Claude features in action.

## Instances: don't test in the terminal you are using

Shannon is a terminal, so it's easy to kill your own shells while testing it.
There are four kinds of instance:

| | Layout file | Debug channel | Use for |
| --- | --- | --- | --- |
| `scripts/bundle.sh --open` | your real one | no | using it |
| `scripts/dev-run.sh` | `.build/dev-support/` | `dev` | trying a change by hand |
| `scripts/test-run.sh` | `.build/test-support/` (wiped each run, `--keep` to keep it) | `test` | automated checks |
| `scripts/onboarding.sh` | `~/Library/Application Support/Shannon Onboarding` (wiped each time it opens) | `onboarding` | trying the first steps, with stand-in AIs: its Try It menu starts over as another Mac |

Each script restarts only its own instance.

In DEBUG builds with `SHANNON_DEBUG=1`, `scripts/debug.sh <command>` drives an
instance: `snapshot`, `newTab`, `rename`, `group`, `collapse`, `select`, `type`,
`key`, `resize`, `dump`, `state`, `probe`, `wintitle`, `resume`, `importScan` (a dry
run) and more. Set `SHANNON_DEBUG_ID=test` to target the test instance. The
list is in `Sources/Shannon/App/DebugChannel.swift`. Snapshots render inside
the app, so they need no Screen Recording permission.

## How the code fits together

```
Sources/ShannonCore/     no UI, fully unit-tested
  Model.swift                  TerminalTab, TabGroup, GroupColor, DropTarget, StripItem
  WindowLayout.swift           one window: every tab/group operation + invariants
  AppLayout.swift              all windows, cross-window moves, detach
  Panes.swift                  a tab's split panes: tree, geometry, focus, close/promote
  LayoutStore.swift            JSON persistence
  ShellTitle.swift             user@host:path title parsing
  ClaudeCode.swift             Claude titles, session files, transcripts, resume command
  TerminalImport.swift         import planning (group by folder)
Sources/Shannon/
  App/                         AppDelegate, menus, windows, notifications, debug channel
  Model/AppModel.swift         the observable store; every mutation goes through it
  Terminal/                    SwiftTerm sessions, process inspection, the AIs' watchers,
                               Terminal.app profile + tab import
  Views/                       the window: sidebar, Chat, panels, sheets
Sources/AtlastKit/       the browser: profiles, tabs, passwords, cards, ad blocker, Chrome import,
                         and what an AI can do in a page
Sources/atlast-mcp/      the small program an AI's app starts to reach the browser, over a Unix socket
Sources/PhoneLink/       the Mac and the iPhone app: what they say to each other, sealed, over the Wi-Fi and iCloud
Phone/                   the iPhone app (open Phone/Shannon.xcodeproj)
Tests/ShannonCoreTests/
Tests/AtlastKitTests/
docs/                    the docs, in Markdown; docs/WRITING.md says how they're written
site/                    the website: the home page, and the program that turns docs/ into pages
```

Design constraints worth knowing before you change things:

1. **Logic goes in Core.** If a behaviour can be expressed without AppKit (where a
   drop lands, what a title means, how a resume command is built), put it in
   `ShannonCore` and test it there. The app layer should be plumbing.
2. **Tabs of a group stay contiguous.** `WindowLayout` enforces it after every
   operation, and `violations()` plus the fuzz test check it. Keep both passing.
3. **Terminal views outlive SwiftUI.** `SessionRegistry` owns each tab's SwiftTerm
   view, and `TerminalContainer` only re-parents it. Never put a terminal view inside
   a SwiftUI `if`/`else`: SwiftUI would destroy the shell.
4. **Never read the middle of a transcript.** They reach tens of megabytes. Read
   backwards from the end, then tail.
5. **Don't read `layout` inside `mutate {}`.** Swift's exclusivity checks will crash
   the app. Read what you need first, then mutate.

## How Shannon knows what an AI is doing

This is for Claude Code. The other AIs are read the same way, from their own chat files (`Terminal/OtherAIWatcher.swift`).

- **`~/.claude/sessions/<pid>.json`**, one small file per running Claude process, with
  the session id, folder and a status of `busy`, `idle` or `waiting` (plus
  `waitingFor`, such as a permission prompt). The process group in the foreground of a
  tab's terminal *is* that pid, so detection is exact. The file is read about once a
  second, and only while a program other than the shell is in front.
- **tmux**, when a tmux client is in front of a tab: `tmux list-clients`, matched by the tab's tty, says which
  pane the client shows, and that pane's foreground process group is followed instead,
  with the title its program set. A wrapper such as `zsh -c 'claude …'` leads that
  group, so Claude is looked for among the leader's children too.
- **The session transcript** (`~/.claude/projects/…/<session-id>.jsonl`), for the
  `custom-title`, `ai-title`, `last-prompt` and `pr-link` entries. Transcripts reach
  tens of megabytes, so they are never read whole. The app scans backwards from the end
  in growing windows until it finds a title, then reads only newly appended bytes.

The working/idle animation comes straight from the title Claude sets (`◐`/`◑` while
busy, `✳` when idle). The working folder, command line and newest child process come
from the kernel (`libproc`, `sysctl`), so no shell integration or rc-file changes are
needed.

Import uses AppleScript to list Terminal.app's windows and tabs and their ttys, `ps`
to find each tab's shell and foreground job, the Claude session file to recognise
Claude, and `tmux list-clients` to map a tty to a tmux session.

## Tests

```bash
swift test --build-system native
```

## Docs

A change people can see needs its page in `docs/` changed too. Read `docs/WRITING.md` first, then:

```bash
node site/build/check-docs.mjs               # every button, shortcut and link named in the docs exists in the app
cd site && npm ci && npm run docs            # makes the pages in site/public/docs
```

The website puts itself online when a change to `docs/` or `site/` is merged.

If you add a tab or group operation, add a unit test for it and make sure the
invariant fuzz test still passes. Test data must be invented: no real host names,
folders or session names.

## A picture of the app

To show a change in a pull request, take one from the app itself, with nothing real in it. It goes to `assets/screenshot.png`:

```bash
scripts/demo-screenshot.sh
```

A demo copy of the app runs with `HOME=demo/home` (a plain zsh prompt) and a throwaway
`CLAUDE_CONFIG_DIR`. In that shell, `claude` is `demo/fake-claude.swift`, which writes
Claude Code's session file, transcript and subagent transcripts without calling
anything. The shell defines `claude` as a function so the real one can't start, and the
script checks that before playing. It sets up tabs and groups through the debug channel,
starts the fake, opens the sidebar and captures the window with `screencapture -l`
(no pointer; other windows don't matter). Your clipboard is saved and restored.

## Style

- Swift 6.2 with strict concurrency. The UI is `@MainActor`.
- 4 spaces and ~120 columns. `.editorconfig` covers the basics, and there is
  deliberately no formatter to argue with.
- Comment the *why*, not the *what*.

## Pull requests

- One change per PR.
- Add or update tests.
- Add a line to `CHANGELOG.md` under `## [Unreleased]`. Maintainers pick the version
  at release time.
- Say what you tested, and on which macOS version.

## Releases (maintainers)

Bump `VERSION`, move the Unreleased notes under `## [X.Y.Z]`, then run
`scripts/release.sh`. It builds a universal binary, signs it with a Developer ID
under the hardened runtime, notarizes and staples the app and the DMG, and checks
both with Gatekeeper. It refuses to run without a changelog entry for the version.

The Download buttons on the website and in the README ask for the latest release's `Shannon.dmg`. `scripts/release.sh
--publish` puts it in the release next to `Shannon-X.Y.Z.dmg`; it's the same file. Making a release by hand? Add it too.

In the same pull request, make the docs say it's out: set `released` in `site/docs.json` to the version, and take the
*(next version)* marks and `next: true` lines out of `docs/`. The home page names the size and the version it was measured
on, in `site/boards/Site.dc.html`; `cd site && npm run build` puts it in `site/public`.
