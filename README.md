<h1 align="center"><img src="assets/readme/icon.png" alt="" width="64" height="64" valign="middle"> Shannon Atlast</h1>

<p align="center">
  <a href="https://github.com/royjulien/shannon-atlast/releases/latest"><img src="https://img.shields.io/github/v/release/royjulien/shannon-atlast?label=version&color=E0475B" alt="Latest version"></a>
  <a href="https://github.com/royjulien/shannon-atlast/actions/workflows/ci.yml"><img src="https://github.com/royjulien/shannon-atlast/actions/workflows/ci.yml/badge.svg" alt="Tests"></a>
  <img src="https://img.shields.io/badge/macOS-26%20or%20newer-5B9FE6" alt="Needs macOS 26 or newer">
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-5B9FE6" alt="License: MIT"></a>
</p>

<h2 align="center">Give Claude Code a browser that’s signed in to the right account.<br>Keep your terminal.</h2>

<p align="center">
  Work account in one project. Personal in another. Both at the same time.<br>
  You pick the account once for each project, and Claude stays in it.
</p>

<p align="center">
  <a href="https://github.com/royjulien/shannon-atlast/releases/latest/download/Shannon.dmg"><picture><source media="(prefers-color-scheme: dark)" srcset="assets/readme/download-dark.svg"><img src="assets/readme/download-light.svg" alt="Download for Mac" height="56"></picture></a>
</p>

<p align="center">
  <a href="https://royjulien.github.io/shannon-atlast/"><b>See it work</b></a> &nbsp;·&nbsp; <a href="https://royjulien.github.io/shannon-atlast/docs/"><b>Docs</b></a> &nbsp;·&nbsp; <a href="CHANGELOG.md"><b>What’s new</b></a>
</p>

<p align="center"><sub>Free and open source. Needs macOS 26 or newer. It’s a browser of its own, on Safari’s engine: no Chrome add-ons.</sub></p>

<!-- VIDEO GOES HERE: the 30-second film of two Claudes working in two accounts at once.
     When it's ready, put it in place of the picture below. -->
<p align="center">
  <img src="docs/images/window.webp" width="960" alt="Shannon Atlast on a Mac: projects and chats on the left, a chat with Claude in the middle, and the shop page Claude is building on the right.">
</p>

## Try it from your own terminal

```sh
brew install --cask royjulien/tap/shannon-atlast
```

1. **Open Shannon once.** It adds its browser to Claude Code by itself. If you use Chrome, bring your profiles over: most sites still know you.
2. **Start a new `claude` in your project,** in the terminal you like. Ask for something on the web: “Open my store and list yesterday’s orders.”
3. **Say which account.** Shannon asks the first time, and remembers it for that folder.

That’s all. There’s no add-on to connect, and no “Browser 1 or Browser 2?” to answer. Codex and Claude’s own app
[can use it too](https://royjulien.github.io/shannon-atlast/docs/web-for-ai/other-apps/).

Would you rather stay in Chrome? Here is [every fix we found](https://royjulien.github.io/shannon-atlast/docs/web-for-ai/wrong-chrome-profile/), also the ones other people made.

## How it became one app

First I built **Shannon**, because I wanted Claude Code to be nicer to use: a chat you can read, with the real thing
running underneath. Then I added Codex, Grok and Gemini.

Then I built **Atlast**, my fix for Chrome: a browser where each project keeps its own accounts.

Each one solved half of the problem, so I fused them. Use only the browser, from your terminal. Or move in, and have
**every AI and every Chrome profile in one window.**

## Today, you're the go-between

Your AIs live in terminals. Your accounts live in Chrome. And you carry things from one to the other, all day long.

<img src="assets/one-window.gif" alt="On the left, three terminals: claude, codex and grok. On the right, Chrome, signed in to the wrong account. You run back and forth between them. Then they slide together into one Shannon Atlast window: the chats, the answer, and the page, signed in as Work.">

| Today | With Shannon Atlast |
| --- | --- |
| A terminal for Claude Code, one for Codex, one for Grok | **Every AI in one list.** The one that needs you goes to the top |
| Answers in small gray type, scrolling by | **A chat you can read,** with pictures and buttons. The terminal is one click away |
| Copy the command, run it, paste the error back | **You click Run.** Your AI hears how it went |
| Type `/chrome` to pick which browser Claude gets | **Each project keeps its own account.** You pick it once |
| Look for the tab your AI was in | **The page is next to the chat.** Watch it work |

## Your AI stays in the right account

You have a work account and a personal one. You ask your AI to answer your work email. Then you start a second chat,
and the first one ends up in the wrong account. Nobody tells you.

<img src="assets/wrong-account.gif" alt="Two chats. In Chrome, starting the second one moves the first from the Work account to Personal. In Shannon Atlast, the first stays in Work.">

One person kept count with Claude in Chrome: **244 times in 16 days**
([public report](https://github.com/anthropics/claude-code/issues/88057)). People ask for the same fix in
[Codex](https://github.com/openai/codex/issues/40467), the ChatGPT coding app. Both reports were still open on
December 23, 2026. When they're fixed, we'll change this page.

In Shannon you pick the account once, for the whole project. Three jobs, three accounts, all at the same time.

## Features

<table>
<tr>
<td width="50%" valign="middle">

### All your AIs, side by side

Claude, ChatGPT, Grok and Gemini, each with the plan or key you already have. Start as many chats as you like. The one that needs you moves to the top.

[Docs →](https://royjulien.github.io/shannon-atlast/docs/window/sessions/)

</td>
<td width="50%">
  <a href="https://royjulien.github.io/shannon-atlast/docs/window/sessions/"><img src="assets/readme/side-by-side.webp" alt="The sidebar: one chat needs you, two are working, the others are done" width="100%"></a>
</td>
</tr>
<tr>
<td width="50%" valign="middle">

### Click Run. That’s it.

Your AI gives you a command. You click, a terminal opens under the chat and runs it, and your AI hears how it went. When it works, the terminal closes.

[Docs →](https://royjulien.github.io/shannon-atlast/docs/ai/run-commands/)

</td>
<td width="50%">
  <a href="https://royjulien.github.io/shannon-atlast/docs/ai/run-commands/"><img src="assets/readme/run.webp" alt="A command in the chat, running in a terminal under it" width="100%"></a>
</td>
</tr>
<tr>
<td width="50%" valign="middle">

### The right account, every time

Give each project its own browser profile: work, home, each client. Every chat in the project opens the web signed in as that one. An AI has to ask you before it uses another.

[Docs →](https://royjulien.github.io/shannon-atlast/docs/web-for-ai/right-account/)

</td>
<td width="50%">
  <a href="https://royjulien.github.io/shannon-atlast/docs/web-for-ai/right-account/"><img src="assets/readme/account.webp" alt="A project’s settings. Signed in as: Shop. Claude asks before it uses another." width="100%"></a>
</td>
</tr>
<tr>
<td width="50%" valign="middle">

### Your Chrome comes with you

Bring over every Chrome profile, still signed in to most sites, with its passwords, bookmarks, history and open tabs. Safari too. Your old browser keeps its copy.

[Docs →](https://royjulien.github.io/shannon-atlast/docs/browser/bring-chrome-or-safari/)

</td>
<td width="50%">
  <a href="https://royjulien.github.io/shannon-atlast/docs/browser/bring-chrome-or-safari/"><img src="assets/readme/bring-chrome.webp" alt="Bring your browser over: from Chrome, or from Safari" width="100%"></a>
</td>
</tr>
<tr>
<td width="50%" valign="middle">

### Your AI has its own tabs

It opens pages, clicks and types in tabs of its own, while you go on in yours. Watch them all live, pause them, or take one over.

[Docs →](https://royjulien.github.io/shannon-atlast/docs/web-for-ai/how-it-works/)

</td>
<td width="50%">
  <a href="https://royjulien.github.io/shannon-atlast/docs/web-for-ai/how-it-works/"><img src="assets/readme/own-tabs.webp" alt="Claude is using 3 tabs, shown live, with a button to pause them all" width="100%"></a>
</td>
</tr>
<tr>
<td width="50%" valign="middle">

### Questions with buttons

When your AI needs an answer from you, you click it. In the chat, or right on the page you’re reading.

[Docs →](https://royjulien.github.io/shannon-atlast/docs/ai/questions/)

</td>
<td width="50%">
  <a href="https://royjulien.github.io/shannon-atlast/docs/ai/questions/"><img src="assets/readme/question.webp" alt="Claude asks: Put the winter sale live now? With four answers to click" width="100%"></a>
</td>
</tr>
<tr>
<td width="50%" valign="middle">

### From changes to pull request

See every line your AI changed, red and green. Name it, press one button, and it’s a pull request on GitHub. A test failed? Your AI fixes it.

[Docs →](https://royjulien.github.io/shannon-atlast/docs/code/pull-requests/)

</td>
<td width="50%">
  <a href="https://royjulien.github.io/shannon-atlast/docs/code/pull-requests/"><img src="assets/readme/changes.webp" alt="Changed lines in red and green, and the Create pull request button" width="100%"></a>
</td>
</tr>
<tr>
<td width="50%" valign="middle">

### One page, every screen

Your page on a laptop, a tablet and a phone, all at once. Scroll one and the others follow.

[Docs →](https://royjulien.github.io/shannon-atlast/docs/browser/screens/)

</td>
<td width="50%">
  <a href="https://royjulien.github.io/shannon-atlast/docs/browser/screens/"><img src="assets/readme/screens.webp" alt="The same shop page on a laptop, a tablet and a phone" width="100%"></a>
</td>
</tr>
<tr>
<td width="50%" valign="middle">

### Look inside any page

Safari’s own Web Inspector, docked beside the page. See how it’s made, and change it right there.

[Docs →](https://royjulien.github.io/shannon-atlast/docs/browser/inspector/)

</td>
<td width="50%">
  <a href="https://royjulien.github.io/shannon-atlast/docs/browser/inspector/"><img src="assets/readme/inspector.webp" alt="A page with the Web Inspector open beside it" width="100%"></a>
</td>
</tr>
<tr>
<td width="50%" valign="middle">

### Jobs that run by themselves

“Every weekday at 9, look at last night’s orders.” Your AI does it on your Mac, signed in as you, and tells you when it needs you.

[Docs →](https://royjulien.github.io/shannon-atlast/docs/places/scheduled/)

</td>
<td width="50%">
  <a href="https://royjulien.github.io/shannon-atlast/docs/places/scheduled/"><img src="assets/readme/routine.webp" alt="A new routine: what to do, in which project, weekdays at 9:00 AM" width="100%"></a>
</td>
</tr>
</table>

**Also in the box:**

- **[Chat or terminal](https://royjulien.github.io/shannon-atlast/docs/ai/terminal/)**: under each chat runs the real thing, like Claude Code or Codex. Flip between the two any time. Your `CLAUDE.md`, skills, plugins, MCP servers and hooks all work.
- **[Switch AI at the limit](https://royjulien.github.io/shannon-atlast/docs/recipes/switch-at-the-limit/)**: Claude says come back at 5 PM? Go on with another AI in the same project, with the same files.
- **[Your plan at a glance](https://royjulien.github.io/shannon-atlast/docs/ai/usage/)**: see how much of your Claude or ChatGPT plan you've used, and when it starts over.
- **[Split and more windows](https://royjulien.github.io/shannon-atlast/docs/window/split/)**: put chats and terminals left, right, up and down, in as many windows as you want.
- **[Ad blocker](https://royjulien.github.io/shannon-atlast/docs/browser/ad-blocker/)**: on from the start, with nothing to install.
- **[Passwords and cards](https://royjulien.github.io/shannon-atlast/docs/browser/passwords/)**: kept in your Mac's keychain and filled in for you.
- **[Search everything](https://royjulien.github.io/shannon-atlast/docs/window/search/)**: `⌘K` finds any chat, tab, site or command.
- **[The browser for your other apps](https://royjulien.github.io/shannon-atlast/docs/web-for-ai/other-apps/)**: Claude's own app, or Claude Code in another terminal, can use it too.

The [docs](https://royjulien.github.io/shannon-atlast/docs/) have the rest: 58 short pages.

## Works with the AIs you have

| | Runs side by side | Chat view and Run button | Uses the browser, in the project's account |
| --- | :---: | :---: | :---: |
| **Claude** (Claude Code) | ✓ | ✓ | ✓ |
| **ChatGPT** (Codex) | ✓ | ✓ | ✓ |
| **Grok** (Grok Build) | ✓ | ✓ | ✓, with Claude Code on your Mac |
| **Gemini** (Gemini CLI) | ✓ | ✓ | Not yet |

Any other AI that runs in a terminal can run in a tab too.

## Install

1. **[Download Shannon.dmg](https://github.com/royjulien/shannon-atlast/releases/latest/download/Shannon.dmg)**, open it, and drag Shannon to Applications.
2. Open Shannon. A few short steps bring your browser over.
3. Sign in to your AI in Settings › AI, and start a chat.

Or with [Homebrew](https://brew.sh):

```sh
brew install --cask royjulien/tap/shannon-atlast
```

It updates itself. Every version, with its checksum, is under [Releases](https://github.com/royjulien/shannon-atlast/releases).
Don't like it? Drop it in the trash. Your Chrome stays the way it is.

## What's the catch?

- It only runs on a Mac, with **macOS 26** or newer.
- The browser uses Safari's engine. Chrome add-ons don't run in it, and passkeys don't work yet.
- Claude gets the most: the Library, plugins and the list of its helpers are for Claude only. Gemini can't use the browser
  yet. [What works with which](https://royjulien.github.io/shannon-atlast/docs/ai/which-ai/#what-works-with-which).

## Is it safe?

There's no account to make with us, no tracking and no server of ours. We give no AI a tool that reads your saved
passwords or cards. It can see and use the pages it opens, like you can, so keep very private accounts in a profile you
don't give it. [SECURITY.md](SECURITY.md) lists what the app reads, writes and runs.

## Help and ideas

- **Stuck?** [When something goes wrong](https://royjulien.github.io/shannon-atlast/docs/reference/troubleshooting/) has the common answers.
- **Found a bug, or missing something?** [Tell us](https://github.com/royjulien/shannon-atlast/issues).
- **Did your AI stay in the right account?** Give this a star, so other people find it.

## Build it yourself

```bash
swift test --build-system native   # tests
scripts/bundle.sh --open           # build Shannon.app and open it
```

You need Swift 6.2 and Xcode 26. [CONTRIBUTING.md](CONTRIBUTING.md) has the rest.

## Why the name?

Claude and Chrome had a baby. It began as two apps: Shannon ran the AIs, and Atlast was a browser with profiles. Each one needed the other all day
long, so we made them one.

Put "Claude" in front of each word: **Claude Shannon** worked out how to measure
information in 1948, and **Claude Atlast** sounds like Cloud Atlas. It means your AI can use all your Chrome profiles, at
last.

---

Made by Julien Roy. An independent project, not made or endorsed by Anthropic, OpenAI, xAI or Google. Claude is
a trademark of Anthropic, and Chrome and Gemini of Google. ChatGPT and Codex belong to OpenAI, and Grok to xAI. The app is free under the [MIT license](LICENSE): use it, change it, share it. The [website](site/LICENSE.txt), the [documentation](docs/LICENSE.txt), the [name and logos](brand/LICENSE.txt) and the [pictures](assets/LICENSE.txt) aren’t part of that: all rights reserved. Terminal emulation by
[SwiftTerm](https://github.com/migueldeicaza/SwiftTerm) (MIT).
