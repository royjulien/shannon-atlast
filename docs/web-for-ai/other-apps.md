---
title: Let other apps use the browser
description: Claude's own app, Claude Code in another terminal, Codex and others can work in Shannon's browser too, signed in as you are there.
---

Chats in Shannon always have the browser. Other AI apps on your Mac can use it too: they get the same tools, open their own tabs in Shannon, and are signed in where you are. You see them work the same way.

## Turn it on

| Where your AI runs | What to do |
| --- | --- |
| A chat in Shannon | Nothing |
| Claude Code in another terminal | Nothing. Shannon adds itself when it opens |
| Antigravity in another terminal | Nothing, once you've added it in **Settings › AI** *(next version)* |
| Claude's own app for the Mac | Turn it on in Settings |
| Another app | Give it Shannon's command |

### Claude's own app

1. Open **Settings › AI**.
2. Find **Other apps that can use this browser**.
3. Next to **Claude desktop**, press **Turn on**.
4. If the Claude app is open, press **Restart Claude**. It only sees the browser after it starts again.

The line then says **On**. If it says **Not installed**, the Claude app isn't on this Mac.

### Claude Code in another terminal

Each time Shannon opens, it checks that Claude Code knows its browser, and adds it if not. It works in any terminal, in any folder. Claude Code calls it `atlast`. Type `/mcp` in Claude Code to see it.

Grok reads the same list as Claude Code, so it finds the browser too.

### Antigravity *(next version)*

When you add Antigravity in **Settings › AI**, Shannon adds its browser to Antigravity's own list of tools, as `atlast`. Google's Antigravity app uses the same list. **Stop Using It Here**, in the `⋯` menu, takes it out. Turned it off in Antigravity yourself? Then Shannon leaves it off.

### Codex and other apps

Any app that can use MCP servers can have the browser. MCP is the usual way to give tools to an AI.

1. Open **Settings › AI**.
2. Next to **Another app**, press **Copy command**.
3. Paste it somewhere. It looks like this:

```
claude mcp add atlast -- /Applications/Shannon.app/Contents/MacOS/atlast-mcp
```

The part after `--` is the program your app has to start. Put that in the app's own settings. For Codex, that's these lines in `~/.codex/config.toml`:

```toml
[mcp_servers.atlast]
command = "/Applications/Shannon.app/Contents/MacOS/atlast-mcp"
```

Codex in a Shannon chat doesn't need this. Shannon gives it the browser each time.

![Turn it on for Claude's own app](../images/other-apps.webp)

## What they can do

They have all [the browser tools](tools.md), but not the 3 for scheduled jobs. Those only work in chats inside Shannon.

The same rules hold: their own tabs only, never yours, and no saved passwords.

## Which account they use

- In a folder that belongs to one of your projects, the app uses that project's profile, like a chat there.
- Anywhere else, Shannon asks you the first time: "Which browser profile should it use?" It remembers your answer for that folder.

If it wants another profile, you're asked, and a yes counts for that time only. See [The right account](right-account.md).

## What you see

- Its tabs show in Shannon, to the right of your own, with the name of the folder or the app.
- You can watch it, pause it, take a tab over, or keep and close its tabs, as with any chat. See [How your AI uses the web](how-it-works.md).
- When it needs you, the question comes up in Shannon, with a field for your answer.

If Shannon is closed, it opens by itself in the background when an app needs the browser.

## Turn it off

There's no off switch in Shannon yet.

For Claude's own app:

1. Open `~/Library/Application Support/Claude/claude_desktop_config.json` in a text editor.
2. Under `mcpServers`, remove the part named `atlast`.
3. Start the Claude app again.

For Claude Code, `claude mcp remove --scope user atlast` takes it out, but Shannon adds it back the next time it opens.

You can always pause an app's tabs, or say no when it asks for a profile. With no profile, it can't open a page.

## Good to know

- The door is only for you. Shannon listens through a file on your Mac that only your own account can open, never through the network.
- The first time Shannon writes in the Claude app's settings file, it keeps a copy next to it. Its name ends in `.atlast-backup`.
- If you move Shannon to another folder, open it once. It corrects its address for Claude Code and the Claude app by itself.
- Gemini CLI can't use the browser.
- After 10 minutes without use, an app's tabs go to rest. They wake up when it comes back.
