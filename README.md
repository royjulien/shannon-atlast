<p align="center">
  <a href="https://royjulien.github.io/shannon-atlast/"><img src="assets/readme/shannon-atlast.webp" width="100%" alt="Shannon Atlast for Mac. Claude Code is testing a gift card page in the browser while Codex fixes the cart."></a>
</p>

<h1 align="center">Your AI agents, side by side.</h1>

<p align="center">
  <strong>Shannon Atlast</strong> runs Claude Code, Codex, Grok and Antigravity in one Mac window.<br>
  Give each project its own browser profile. Work on the same site under two accounts at once.
</p>

<p align="center">
  <a href="https://github.com/royjulien/shannon-atlast/releases/latest/download/Shannon.dmg"><picture><source media="(prefers-color-scheme: dark)" srcset="assets/readme/download-dark.svg"><img src="assets/readme/download-light.svg" alt="Download for Mac" width="222"></picture></a>
</p>

<p align="center">
  <a href="https://royjulien.github.io/shannon-atlast/#demo"><strong>Try the demos</strong></a> &nbsp; · &nbsp;
  <a href="https://royjulien.github.io/shannon-atlast/features.html"><strong>40 features</strong></a> &nbsp; · &nbsp;
  <a href="#install"><strong>Homebrew</strong></a> &nbsp; · &nbsp;
  <a href="https://royjulien.github.io/shannon-atlast/docs/"><strong>Docs</strong></a> &nbsp; · &nbsp;
  <a href="CHANGELOG.md"><strong>What’s new</strong></a>
</p>

## Install

Free and open source for **macOS 26+** on Apple silicon and Intel. Bring an existing AI plan or API key. You can start with one agent.

```sh
brew install --cask royjulien/tap/shannon-atlast
```

Or [download Shannon.dmg](https://github.com/royjulien/shannon-atlast/releases/latest/download/Shannon.dmg) and drag Shannon into Applications.

**Try it in a project you already have.** Open Shannon Atlast, sign in to your agent and choose a project folder. Start with a read-only task like this one.

> Open my local site. Check the checkout page at phone width, show me what breaks and wait before changing any files.

## Two projects, two logins, one website

Ask Claude to draft a reply from the store’s inbox. While it works, start a second chat about dinner in your personal inbox. **Shop** still uses the store’s address. **Home** uses yours.

<p align="center">
  <a href="site/public/pictures/two.webp"><img src="site/public/pictures/profiles.webp" width="670" alt="The same inbox site open under two accounts. Shop replies to a customer and Home answers a dinner invitation."></a>
</p>

Right-click a project and choose **Browser Profile** once. New tabs in that project use its cookies and sign-ins. Each chat has its own tabs. If your agent wants to use a different profile, Shannon asks you first.

[Try switching projects](https://royjulien.github.io/shannon-atlast/#demo) · [Set up two accounts](https://royjulien.github.io/shannon-atlast/docs/recipes/two-accounts/) · [Import from Chrome or Safari](https://royjulien.github.io/shannon-atlast/docs/browser/bring-chrome-or-safari/)

### Already using Claude in a terminal or on the desktop?

If you keep reaching for `/chrome` to choose a profile, point Claude at Shannon’s built-in browser. Your project folder determines which profile it uses. Outside a project, Shannon asks once and remembers the folder.

| Where you work | Connect the browser |
| --- | --- |
| Claude Code in a terminal | Open Shannon Atlast once. Start a fresh `claude` session. Check `/mcp` for `atlast`. |
| Claude Desktop | In Shannon, turn on **Settings → AI → Claude desktop**. Restart Claude. |
| Codex in a terminal | Add the [MCP configuration](https://royjulien.github.io/shannon-atlast/docs/web-for-ai/other-apps/#codex-and-other-apps). Local Codex chats inside Shannon already have browser access. |

You can also [make Shannon your default browser](https://royjulien.github.io/shannon-atlast/docs/browser/basics/#open-links-from-other-apps-here). It uses WebKit. Chrome extensions and passkeys aren’t supported.

## Open the chat or the page. Get both back.

Click the chain between a chat and one of your tabs in **Side by side**. Switch to another project, then open either the chat or its page. The other comes back too, even after a restart. The preview refreshes when your agent finishes.

<p align="center">
  <a href="assets/readme/continuity.webp"><img src="assets/readme/continuity.webp" width="100%" alt="On the left, Claude and the linked Northlight gift card page. On the right, two questions in the Mac menu bar with answers you can choose."></a>
</p>

**Give the preview the whole window.** Choose Chat, Side by side, Stacked or Web with `⌃⌘1` through `⌃⌘4`. In Web, press `⌘J` to bring the chat back or put it away. [Try the four views](https://royjulien.github.io/shannon-atlast/#pair).

**Keep working in another app.** When a chat needs you, the circle next to your Mac’s clock turns yellow. Answer from the menu bar, or open the chat for questions that need more room. [Try answering two questions](https://royjulien.github.io/shannon-atlast/#notifications).

## Ask Codex to review Claude’s fix

In this demo, Claude fixes a checkout total and all 14 tests pass. Type `@Codex` in the same chat for a second opinion. Codex catches a bug the tests missed — a declined card leaves the **Pay now** button disabled.

<p align="center">
  <a href="site/public/pictures/review.webp"><img src="site/public/pictures/review.webp" width="710" alt="Codex points Claude to line 48 in checkout.ts so the customer can retry a failed payment."></a>
</p>

Both agents can read the project files. Codex gets your question in a linked chat, and its answer appears in both. Only you can approve a command that needs permission. [How linked chats work](https://royjulien.github.io/shannon-atlast/docs/ai/linked-chats/).

## From a browser tab to a pull request

| In Shannon Atlast | Try it |
| --- | --- |
| [Watch an agent’s tabs](https://royjulien.github.io/shannon-atlast/docs/web-for-ai/how-it-works/) | See where it clicks while you keep using your mouse. |
| [Run a command](https://royjulien.github.io/shannon-atlast/docs/ai/run-commands/) | Open a terminal below the chat. The agent gets the output, including errors. |
| [Check three screen sizes](https://royjulien.github.io/shannon-atlast/docs/browser/screens/) | Scroll the laptop, tablet and phone previews together. |
| [Review a change](https://royjulien.github.io/shannon-atlast/docs/code/pull-requests/) | Read the diff, choose the files and open a GitHub pull request with `gh`. |

[Explore all 40 features](https://royjulien.github.io/shannon-atlast/features.html) for scheduled jobs, design tools and agent handoffs. [Browse the screenshot gallery](https://royjulien.github.io/shannon-atlast/features.html?view=gallery).

<details>
<summary><strong>See four agents, the terminal, browser tabs and code review</strong></summary>

[![Claude Code, Codex, Grok and Antigravity in four panes](site/public/pictures/wall.webp)](site/public/pictures/wall.webp)

[![A terminal running an export directly below the chat](assets/readme/run.webp)](docs/images/run.webp)

[![The agent’s own tabs with controls to watch or pause](assets/readme/own-tabs.webp)](docs/images/ai-tabs.webp)

[![Shop changes and the Create pull request button](assets/readme/changes.webp)](docs/images/changes.webp)

</details>

## Compatibility

| Agent | Sign in with | Browser access |
| --- | --- | --- |
| Claude Code | Claude plan or API key | Built in |
| Codex | ChatGPT plan or API key | Built in |
| Grok Build | Grok plan or API key | Requires Claude Code installed |
| Antigravity CLI | Google account | Asks before each new kind of browser action |

- Each provider supports one AI sign-in at a time. Your projects can use multiple **website** accounts through browser profiles.
- Gemini CLI with a work account or API key can run commands and answer linked chats, without browser access.
- The Library and plugins are Claude-only. You can [pair a chat](https://royjulien.github.io/shannon-atlast/docs/window/views/#keep-a-chat-and-its-page-together) with your own regular tab. Private tabs and tabs an agent owns can’t be paired.
- The [iPhone companion](https://royjulien.github.io/shannon-atlast/docs/start/iphone/) is coming to the App Store. Work stays on your Mac.

## Privacy and permissions

Shannon Atlast has no account service or tracking. Your AI provider receives your messages and the files and pages your agent reads. The browser gives agents no tool to retrieve saved passwords or cards, but they can use pages where you’re signed in. Keep sensitive sites in a separate profile.

[Privacy guide](https://royjulien.github.io/shannon-atlast/docs/reference/privacy/) · [Security and vulnerability reporting](SECURITY.md) · [Build from source](CONTRIBUTING.md) · [Report a bug](https://github.com/royjulien/shannon-atlast/issues)

---

<sub>Made by Julien Roy. The app screenshots use scripted chats and fictional accounts. The staged storefront and desktop wallpaper use AI-generated artwork.</sub>

<sub>Shannon Atlast is an independent project. The names and trademarks of Anthropic, OpenAI, xAI, Google and Apple belong to their respective owners. The app code uses the [MIT license](LICENSE). The [website](site/LICENSE.txt), [documentation](docs/LICENSE.txt), [name and logos](brand/LICENSE.txt) and [pictures](assets/LICENSE.txt) have separate terms. The terminal uses [SwiftTerm](https://github.com/migueldeicaza/SwiftTerm) (MIT).</sub>
