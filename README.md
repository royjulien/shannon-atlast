<h1 align="center"><img src="assets/readme/icon.png" alt="" width="60" height="60" valign="middle"> Shannon Atlast</h1>

<h2 align="center">Every AI. Every account. One window.</h2>

<p align="center">
  A free Mac app that runs Claude Code, Codex, Grok and Antigravity side by side,<br>
  next to a real browser they can use. Each project stays signed in to its own account.
</p>

<p align="center">
  <a href="https://github.com/royjulien/shannon-atlast/releases/latest/download/Shannon.dmg"><picture><source media="(prefers-color-scheme: dark)" srcset="assets/readme/download-dark.svg"><img src="assets/readme/download-light.svg" alt="Download for Mac" height="56"></picture></a>
</p>

<p align="center">
  <a href="https://royjulien.github.io/shannon-atlast/"><b>Website</b></a> &nbsp;·&nbsp; <a href="https://royjulien.github.io/shannon-atlast/docs/"><b>Docs</b></a> &nbsp;·&nbsp; <a href="CHANGELOG.md"><b>What’s new</b></a>
</p>

<p align="center"><sub>MIT license. Needs macOS 26 or newer, on Apple silicon or Intel.</sub></p>

<p align="center">
  <picture><source media="(prefers-reduced-motion: reduce)" srcset="site/public/pictures/desk-still.webp"><img src="site/public/pictures/desk.webp" width="100%" alt="The app. Claude Code and Codex are both working, one above the other. Beside them, Claude fills in the gift card page it just made."></picture>
</p>

<p align="center"><sub>Claude Code made a gift card page and is buying one to check it. Codex is fixing the slow cart. It’s the real app, with scripted chats and a made-up shop.</sub></p>

## Try it from the terminal you have

```sh
brew install --cask royjulien/tap/shannon-atlast
```

1. **Open Shannon Atlast once.** It adds its browser to Claude Code by itself.
2. **Start a new `claude` in your project** and ask for something on the web: “Open my store and list yesterday’s orders.”
3. **Say which account.** You’re asked the first time. After that, it knows.

Like it there? Move your chats in too, and you get everything below. [Codex and Claude’s own app](https://royjulien.github.io/shannon-atlast/docs/web-for-ai/other-apps/) can use the browser as well.

## Four AIs, four jobs, same time

<img src="site/public/pictures/wall.webp" width="100%" alt="One window split in four: Claude Code, Codex, Grok and Antigravity, each at work on its own job.">

Split the window as often as you like. Each AI is the real program, with your own plan or key, your skills and your MCP servers.

## Stuck? They can ask each other

<img src="site/public/pictures/linked.webp" width="100%" alt="Claude fixed a checkout page. The user asks Codex if the total is right now. Codex answers in the same chat, and finds one more thing to fix.">

Type `@Codex` and your question in a Claude chat, or tell Claude to ask by itself. Codex answers in a chat of its own, and you read every message in both. It works with all four. Only you can say yes when an AI wants to run a command. [How linked chats work](https://royjulien.github.io/shannon-atlast/docs/ai/linked-chats/).

## Why: the second chat

With Claude in Chrome, people report that the browser you pick in one chat becomes the browser of every chat. So the first one can go on in the wrong account, and nobody tells you.

Here, each project keeps its own account. This is one mail site, at one moment, in two chats:

<img src="site/public/pictures/two.webp" width="100%" alt="Two windows on the same mail site. On the left, Claude answers a customer as orders@northlight.example. On the right, Claude answers a friend as ana@home.example.">

In Chrome, one person counted **244 steps in the wrong account in 16 days**: [their report](https://github.com/anthropics/claude-code/issues/88057). People want [the same fix in Codex](https://github.com/openai/codex/issues/40467). Both were open on December 31, 2026.

Would you rather stay in Chrome? Here is [every fix we found](https://royjulien.github.io/shannon-atlast/docs/web-for-ai/wrong-chrome-profile/), also the ones other people made.

## What’s in the window

<table>
<tr>
<td width="50%" valign="top">
<img src="assets/readme/account.webp" width="100%" alt="A project’s settings. Signed in as: Shop. Claude asks before it uses another.">
<h3>The right account</h3>
Each project has its own. An AI has to ask before it uses another. <a href="https://royjulien.github.io/shannon-atlast/docs/web-for-ai/right-account/">Docs</a>
</td>
<td width="50%" valign="top">
<img src="assets/readme/run.webp" width="100%" alt="A command in the chat, running in a terminal under it.">
<h3>Click Run</h3>
A terminal opens and runs it. Your AI hears how it went. <a href="https://royjulien.github.io/shannon-atlast/docs/ai/run-commands/">Docs</a>
</td>
</tr>
<tr>
<td width="50%" valign="top">
<img src="assets/readme/own-tabs.webp" width="100%" alt="Claude is using 3 tabs, shown live, with a button to pause them all.">
<h3>Tabs of its own</h3>
Your AI works in its tabs while you go on in yours. <a href="https://royjulien.github.io/shannon-atlast/docs/web-for-ai/how-it-works/">Docs</a>
</td>
<td width="50%" valign="top">
<img src="assets/readme/changes.webp" width="100%" alt="Changed lines in red and green, and the Create pull request button.">
<h3>Changes to pull request</h3>
See every line. Name it, and press one button. <a href="https://royjulien.github.io/shannon-atlast/docs/code/pull-requests/">Docs</a>
</td>
</tr>
<tr>
<td width="50%" valign="middle">
<h3>On your iPhone</h3>
Your AI needs a yes and you’re out? Your chats come one at a time, with the question and its answers. Say yes, write back or start a new one. The work stays on your Mac. The two talk over your Wi-Fi or your own iCloud, never through us. Free, and coming to the App Store. <a href="https://royjulien.github.io/shannon-atlast/docs/start/iphone/">Docs</a>
</td>
<td width="50%" valign="top">
<img src="assets/readme/iphone.webp" width="100%" alt="The iPhone app: a card asks if the winter sale can go live, with No and Yes, and a finished chat shows the page it made.">
</td>
</tr>
</table>

<details>
<summary><b>More that’s in the box</b></summary>

- [A circle at the top of your Mac](https://royjulien.github.io/shannon-atlast/docs/window/menu-bar/): it shows when a chat needs you. Answer there, from any app.
- [Videos](https://royjulien.github.io/shannon-atlast/docs/places/videos/): every video your chats made, in one place.
- [Chat or terminal](https://royjulien.github.io/shannon-atlast/docs/ai/terminal/): the real Claude Code or Codex runs underneath, with your skills, plugins and MCP servers.
- [Bring Chrome or Safari](https://royjulien.github.io/shannon-atlast/docs/browser/bring-chrome-or-safari/): profiles, sign-ins on most sites, passwords, bookmarks, history and open tabs. Your old browser stays as it is.
- [Every screen](https://royjulien.github.io/shannon-atlast/docs/browser/screens/): your page on a laptop, a tablet and a phone, all at once.
- [Web Inspector](https://royjulien.github.io/shannon-atlast/docs/browser/inspector/): Safari’s own, beside the page.
- [Jobs on a schedule](https://royjulien.github.io/shannon-atlast/docs/places/scheduled/): “Every weekday at 9, look at last night’s orders.”
- [Switch AI at the limit](https://royjulien.github.io/shannon-atlast/docs/recipes/switch-at-the-limit/): go on with another one, in the same project.
- [Search everything](https://royjulien.github.io/shannon-atlast/docs/window/search/): `⌘K` finds any chat, tab, site or command.
- [Ad blocker](https://royjulien.github.io/shannon-atlast/docs/browser/ad-blocker/): on from the start.

</details>

## Works with the AIs you have

| | Side by side | Chat and Run | Uses the browser |
| --- | --- | --- | --- |
| **Claude** (Claude Code) | Yes | Yes | Yes |
| **Codex** (with your ChatGPT plan) | Yes | Yes | Yes |
| **Grok** (Grok Build) | Yes | Yes | Yes, with Claude Code on your Mac |
| **Antigravity** (Google’s Antigravity CLI) | Yes | Yes | Yes, and it asks first |

Do you use Gemini CLI with a key or a work account? That still runs here too, without the browser.

## What’s the catch?

- It only runs on a Mac, with macOS 26 or newer.
- The browser uses Safari’s engine. Chrome add-ons don’t run in it, and passkeys don’t work yet.
- Claude gets the most. The Library and plugins are for Claude only.

## Is it safe?

There’s no account to make with us, no tracking and no server of ours. We give no AI a tool that reads your saved passwords or cards. It can see and use the pages it opens, like you can, so keep very private accounts in a profile you don’t give it. [SECURITY.md](SECURITY.md) lists what the app reads, writes and runs.

## It was two apps first

First I built Shannon, because I wanted Claude Code to be nicer to use. Then I added Codex, Grok and Gemini. Then I built Atlast, my fix for Chrome: a browser where each project keeps its own accounts. Each one solved half of the problem. So I fused them.

## Did it stay in the right account?

**Give it a star, so other people find it.** Did it not? [Tell me what happened](https://github.com/royjulien/shannon-atlast/issues). Want to build it yourself? [CONTRIBUTING.md](CONTRIBUTING.md) has the steps.

---

<sub>Made by Julien Roy. An independent project, not made or endorsed by Anthropic, OpenAI, xAI or Google. Claude is a trademark of Anthropic. ChatGPT and Codex belong to OpenAI, Grok to xAI, Chrome, Gemini and Antigravity to Google. The app is under the [MIT license](LICENSE). The [website](site/LICENSE.txt), [docs](docs/LICENSE.txt), [name and logos](brand/LICENSE.txt) and [pictures](assets/LICENSE.txt) aren’t part of that: all rights reserved. The terminal is [SwiftTerm](https://github.com/migueldeicaza/SwiftTerm) (MIT).</sub>
