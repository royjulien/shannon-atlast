<div align="center">

<img src="Resources/AppIcon.png" width="112" height="112" alt="Shannon Atlast icon">

# All your AIs and Chrome had a baby

**Shannon Atlast is a free Mac app. Your AIs work side by side, and each project stays in the right Chrome account.**

Claude · ChatGPT · Grok · Gemini

[**Download for Mac**](https://github.com/royjulien/shannon-atlast/releases/latest) · [Docs](https://royjulien.github.io/shannon-atlast/docs/) · [Report a problem](https://github.com/royjulien/shannon-atlast/issues)

[![Release](https://img.shields.io/github/v/release/royjulien/shannon-atlast)](https://github.com/royjulien/shannon-atlast/releases/latest)
[![CI](https://github.com/royjulien/shannon-atlast/actions/workflows/ci.yml/badge.svg)](https://github.com/royjulien/shannon-atlast/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)

<img src="docs/images/window.webp" width="900" alt="Shannon Atlast on a Mac: projects and chats on the left, a chat with Claude in the middle, and the shop page Claude is building on the right.">

</div>

## Right job. Wrong account.

<img src="assets/wrong-account.gif" alt="Two chats. In Chrome, starting the second one moves the first from the Work account to Personal. In Shannon Atlast, the first stays in Work.">

You have a work account and a personal one. You ask your AI to answer your work email. Then you start a second
chat, and the first one ends up in the wrong account. Nobody tells you.

One person kept count with Claude in Chrome: **244 times in 16 days**
([public report](https://github.com/anthropics/claude-code/issues/88057)). People say the same about
[Codex](https://github.com/openai/codex/issues/40467), the ChatGPT coding app. Both reports were still open on
December 23, 2026. When they're fixed, we'll change this page.

## Pick the account once

Give each project its own Chrome profile. Every chat in that project stays in it. Three jobs, three accounts, all at
the same time. An AI must ask you before it uses a different one.

Your Chrome profiles come over with their logins, passwords, bookmarks and open tabs. Chrome keeps its copy.

## Hit your limit? Switch AI.

Claude says come back at 5 PM. So pick ChatGPT, Grok or Gemini. It opens right next to Claude, in the same project, with
the plan you already pay for. The new AI starts its own chat, and your files are already there.

| | Runs side by side | Uses the browser, in the project's account | Chat view and Run button |
| --- | :---: | :---: | :---: |
| **Claude** (Claude Code) | ✓ | ✓ | ✓ |
| **ChatGPT** (Codex) | ✓ | ✓ | ✓ |
| **Grok** (Grok Build) | ✓ | ✓, with Claude Code on your Mac | ✓ |
| **Gemini** (Gemini CLI) | ✓ | Not yet | ✓ |

Any other AI that runs in a terminal can run in a tab too.

## Stop copying errors for Claude

You know the dance. Copy the command. Run it. Copy the error. Paste it back.

Here, you click **Run**. A terminal opens under the chat, runs it, and tells Claude how it went. When it works, the
terminal closes.

## You also get

- **The page next to the chat.** Watch Claude work, and take over whenever you like.
- **Questions that find you.** Reading mail or watching a video? Claude asks on top of the page.
- **A chat linked to its tab.** Pick one and the other comes up.
- **One page on five screens.** iPhone, Pixel, Galaxy, iPad and desktop sizes, scrolling together.
- **The real Claude Code.** Your plan, `CLAUDE.md`, skills, plugins, MCP servers and hooks all work. Flip between chat
  and terminal any time.

The [docs](https://royjulien.github.io/shannon-atlast/docs/) have the rest.

## Try it

1. [Download the app](https://github.com/royjulien/shannon-atlast/releases/latest) and drag it to Applications.
2. Sign in to Claude, and add your other AIs in Settings › AI. Each uses its plan or an API key.
3. Bring over two Chrome profiles, and give each one a job.

It costs nothing, it updates itself, and your Chrome stays the way it is. Don't like it? Drop it in the trash.

Did your AI stay in the right account? **Give this a star**, so other people find it.

## What's the catch?

- It only runs on a Mac, with **macOS 26** or newer (Apple silicon and Intel).
- The browser uses Safari's engine. Chrome add-ons don't run in it, and passkeys don't work yet.
- Claude gets the most: the Library, plugins and the list of its helpers are for Claude only. Gemini can't use the browser
  yet. [What works with which](docs/ai/which-ai.md#what-works-with-which).

## Is it safe?

There's no account to make with us, no tracking and no server of ours. We give no AI a tool that reads your saved
passwords or cards. It can see and use the pages it opens, like you can, so keep very private accounts in a profile you
don't give it. [SECURITY.md](SECURITY.md) lists what the app reads, writes and runs.

## Why the name?

Put "Claude" in front of each word. **Claude Shannon** worked out how to measure information in 1948.
**Claude Atlast** sounds like Cloud Atlas, and it means your AI can use all your Chrome profiles, at last.

## Build it yourself

```bash
swift test --build-system native   # tests
scripts/bundle.sh --open           # build Shannon.app and open it
```

You need Swift 6.2 and Xcode 26. [CONTRIBUTING.md](CONTRIBUTING.md) has the rest.

---

Made by Julien Roy. An independent project, not made or endorsed by Anthropic, OpenAI, xAI or Google. Claude is
a trademark of Anthropic, and Chrome and Gemini of Google. ChatGPT and Codex belong to OpenAI, and Grok to xAI. [MIT license](LICENSE). Terminal emulation by
[SwiftTerm](https://github.com/migueldeicaza/SwiftTerm) (MIT).
