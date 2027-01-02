---
title: Files and variables
description: Where Shannon keeps its files, what each one holds, how to start over, and the variables and hidden settings you can use.
---

Everything Shannon keeps is in your own Library folder. You never have to touch it. This page is for when something is stuck, or when you like to know.

To open one of these folders: in the Finder, press `Shift-Command-G` and paste its path. Quit Shannon before you change or remove a file. It writes some of them again when it closes.

## Your windows, projects and routines

In `~/Library/Application Support/Shannon/`:

| File or folder | What it holds |
| --- | --- |
| `layout.json` | Your windows, projects, sessions, groups and start buttons |
| `linked.json` | What your AIs asked each other in [linked chats](../ai/linked-chats.md), and the answers |
| `layout.json.prev` | A copy from before the last time a window went away |
| `drafts.json` | Messages you wrote and didn't send. Only you can read it |
| `cloud` | Your chats in the cloud, as they came back. Only you can read it |
| `routines.json` | Your [routines](../places/scheduled.md) |
| `made.json` | The list in the [Library](../places/library.md) |
| `videos.json` | The list in [Videos](../places/videos.md) |
| `pictures/` | The pictures on the Library's cards |
| `keys/` | The API keys you added in **Settings › AI**, one file for each AI. Only you can read them |
| `ai/` | The AI apps Shannon installed for you, like Codex |
| `ai-run` | A small script that starts an AI with its key |

## The browser

In `~/Library/Application Support/Atlast/`. Atlast is the name of Shannon's browser on the inside.

| File or folder | What it holds |
| --- | --- |
| `profiles.json` | Your profiles: names, colors, and which Chrome profile each came from |
| `Profiles/` | One folder for each profile, with its history, bookmarks, form entries and picture. It also lists which passwords and cards exist, without the passwords and numbers |
| `session.json` | A copy of your open tabs |
| `Favicons/` | The small icons of sites |
| `adservers.txt` | The list of ad servers |
| `load-failures.log` | Pages that didn't load: the site, the error and the time. Never more than 200 KB |
| `atlast.sock` | The door your AI uses to reach the browser. Only your own account can open it |

Cookies and what sites store are in `~/Library/WebKit/com.julienroy.shannon/`. macOS runs that folder, with one part for each profile.

Passwords and cards are in your keychain. In the app Keychain Access, their names start with `com.julienroy.shannon`.

## Copies and logs

| Folder | What it holds |
| --- | --- |
| `~/Library/Caches/Shannon/` | Copies of your Codex, Grok, Antigravity and Gemini chats, so Chat can show them |
| `~/Library/Logs/Shannon/` | What Shannon was doing when it froze. The last 10 are kept |
| `~/Library/Logs/Shannon/runs/` | What happened when you pressed **Run** on a command in Chat. The last 50 are kept |

You can remove these at any time. The logs are the first thing to look at, or to send with a problem report. Read them first: they can hold the names of your folders, and what your commands printed.

Your settings are kept by macOS under 2 names: `com.julienroy.shannon` for the app, and `app.atlast.browser` for the browser.

## Start over

Quit Shannon first. Move files to the Desktop instead of deleting them, so you can put them back.

| You want | Move this away |
| --- | --- |
| Empty windows and no projects | `layout.json` |
| Your windows from before one went away | Rename `layout.json.prev` to `layout.json` |
| The Library read again from the start | `made.json` |
| Your routines gone | `routines.json` |

Your chats aren't in these files, so they stay. In a new session, type `/resume` to pick an old Claude chat.

To clear one profile's history or cookies, don't remove files. Use **Settings › Privacy**. To remove a profile, delete it in the [profile menu](../browser/profiles.md).

## Files of your AIs that Shannon reads

Shannon shows your chats by reading the files your AIs write. It never changes a chat.

| AI | What Shannon reads |
| --- | --- |
| Claude | `~/.claude/projects/` (your chats), `~/.claude/sessions/` (what each one is doing), `~/.claude/settings.json` (the effort you picked), your commands and skills, and `~/.claude.json` (also for your plan's name, its email, who bills it and your role in a team) |
| Codex | `~/.codex/sessions/`, `~/.codex/archived_sessions/`, `~/.codex/config.toml` and the list of models |
| Grok | `~/.grok/sessions/` and the list of models |
| Antigravity | `~/.gemini/antigravity-cli/` (your chats and the list of them) and `~/.gemini/config/mcp_config.json` (its list of tools) |
| Gemini | `~/.gemini/tmp/` (your chats) and `~/.gemini/settings.json` |

It looks for commands and skills in your project's own `.claude` folder too.

For the plan you have, Shannon reads no file of Codex or Grok. It asks their own apps, with `codex app-server` and `grok usage --json`.

Shannon writes in a few of them. With a key you gave it for Gemini, it notes in `~/.gemini/settings.json` that Gemini signs in with a key, unless you chose something else there. It adds its browser to Claude Code's list of tools, in `~/.claude.json`. When you add Antigravity, it does the same in `~/.gemini/config/mcp_config.json`, through Antigravity's own command. For Claude's own app, it does so in `~/Library/Application Support/Claude/claude_desktop_config.json`, after you turn that on. See [Other apps](../web-for-ai/other-apps.md).

### Where it looks for an AI's app

If your AI is on your Mac and Shannon says it isn't, compare with this list:

- `~/.local/bin`, `~/.npm-global/bin` and `~/.bun/bin`
- `/opt/homebrew/bin` and `/usr/local/bin`
- `~/.claude/local` for Claude and `~/.grok/bin` for Grok
- the versions of Node that `nvm` installed, for Codex, Grok and Gemini

## Variables

An app you open from the Finder doesn't see the variables in your shell's files, like `~/.zshrc`. Give them to Shannon like this, in Terminal, while Shannon is closed:

```
launchctl setenv CLAUDE_CONFIG_DIR "$HOME/my-claude"
open -a Shannon
```

It counts until you log out of your Mac.

| Variable | What it does |
| --- | --- |
| `CLAUDE_CONFIG_DIR` | Where Claude Code keeps its files, if you moved them from `~/.claude`. Shannon reads your chats there, and tells its terminals too |
| `SHANNON_SUPPORT_DIR` | Another folder for your windows, projects, routines and the Library's list |
| `ATLAST_SUPPORT_DIR` | Another folder for the browser's files. Keep its path short: with a very long one, your AI can't reach the browser |

Those last 2 don't move what you have. Copy the files yourself, or you start empty. API keys, cookies, passwords and settings stay where they are.

### What Shannon sets in its terminals

| Variable | Value | Why |
| --- | --- | --- |
| `TERM_PROGRAM` | `Shannon` | Your scripts can tell they run in Shannon |
| `BROWSER` | A small program in the app | Pages your tools open, like a sign-in, come to Shannon's browser |
| `CLAUDE_CODE_ENABLE_CFC` | `false` | Claude uses Shannon's browser, not its extension for Chrome. `claude --chrome` still turns that on |

The rest of your own variables come from your shell's files, as in any terminal. The shell is the one your Mac account uses.

## A hidden setting

Shannon's terminal has its own colors and font. To use the ones of your default profile in Terminal.app instead, type this in any terminal, then open Shannon again:

```
defaults write com.julienroy.shannon useTerminalAppProfile -bool true
```

To go back:

```
defaults delete com.julienroy.shannon useTerminalAppProfile
```

All the others are in [Settings](settings.md).

## Good to know

- There's no button to move Shannon to another Mac. Bring your [Chrome or Safari](../browser/bring-chrome-or-safari.md) over there, and make your projects again.
- Dragging the app to the Trash leaves all these folders in place. Put it back and you go on where you were.
- What leaves your Mac is in [Privacy](privacy.md).
