---
title: The terminal under a chat
description: Every chat has a real terminal behind it. Switch to it, open plain ones, find text, use tmux.
---

Each chat is your AI's own app, running in a terminal. The chat is an easier way to read it. The terminal is always there when you want it, and both show the same conversation.

## Switch between chat and terminal

Do one of these:

- Click the terminal button at the top of the chat. It's lit while the terminal shows. Click it again to go back.
- Press `⇧⌘R`.
- Pick **Pane › Show as Chat**. When the chat shows, the menu says **Show as Terminal**.

To start in the terminal every time, go to **Settings › General** and turn off **Open new sessions in Chat**.

## When the terminal is better

- To use the AI's own keys and screens. Everything Claude Code, Codex, Grok Build and Gemini CLI can do works there.
- To bring back an older message with `↑`.
- To type in a screen the chat can't show well.

You need it less than you think. Questions, models, limits and commands all work in the chat.

## Open a plain terminal

Press `⌥⌘T`, or pick **File › New Terminal**. It opens in the folder you're in, with your own shell and settings. Use it for anything: `git`, a server, or another AI.

To have one next to a chat, split it: `⌘D` puts it on the right, `⇧⌘D` below. See [Split a window](../window/split.md).

When you start `claude`, `codex`, `grok` or `gemini` in a plain terminal, Shannon sees it and shows a chat for it.

## Keys that work as on your Mac

| Keys | What they do |
| --- | --- |
| `⌥←→` | One word back or forward |
| `⌘←→` | Start or end of the line |
| `⌥⌫` | Delete a word |
| `⌘⌫` | Delete the line |
| `⌘F` | Find |
| `⌘G` `⇧⌘G` | Next match, match before |
| `⌥⌘K` | Clear the terminal |
| `⌘+` `⌘−` `⌘0` | Text bigger, smaller, normal |

Finding and clearing are in the **Edit** menu too.

## Click and drop

- Click a web address to open it in Shannon's browser.
- Click a file's name to open it, as in the chat. Right-click it for **Show in Finder**, **Copy Path** and more.
- Drop a file from Finder to type its path. Drop a picture on Claude Code to attach it.
- Selecting text copies it. Turn that off with **Settings › Chat** and **Copy what I select**.

## Use your look from Terminal.app

Shannon has its own colors and font. To use the ones from Terminal.app, run this in any terminal and start Shannon again:

```
defaults write com.julienroy.shannon useTerminalAppProfile -bool true
```

It takes the default profile of Terminal.app: font, colors, how see-through it is, and its choice "Use Option as Meta key". Without this, Option types special letters, as everywhere on your Mac. To undo it, run the same line with `false`.

You can also bring over the tabs that are open in Terminal.app: **File › Bring Over Terminal.app's Tabs…** See [Bring your things over](../start/bring-your-things.md).

## tmux

tmux keeps programs running when the window closes. If you use it, start Claude inside it. Shannon finds it there: the name, the circle and the notifications all work.

After you quit and reopen Shannon, the terminal offers:

- **Reattach**, if tmux still runs. Nothing stopped.
- **Resume in tmux**, if it's gone, after your Mac restarted for example. Shannon makes it again and opens the same Claude chat in it.
- **Recreate**, if it's gone and no Claude was in it.

If you leave tmux yourself, Shannon forgets it.

## The window's name

You see a window's name in the **Window** menu and in Mission Control. It tells you what runs in it, from left to right:

```
group — folder — what the program calls itself — the command — 132×38
```

The numbers are how many letters fit across and down. The folder comes first when the chat isn't in a group.

## Good to know

- Programs in a terminal stop when you quit Shannon, unless they run in tmux. Chats with an AI come back. See [Long tasks](long-tasks.md).
- Closing a terminal where something runs asks you first.
- A page that a program opens goes to Shannon's browser.
- Claude's Chrome add-on is off in Shannon, so Claude uses the browser in the window. Start Claude with `claude --chrome` to use Chrome that one time.
- The button says "Show Claude Code's terminal" in every chat. In a ChatGPT chat, it shows Codex.
