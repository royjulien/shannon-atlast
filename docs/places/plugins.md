---
title: Plugins
description: Add new skills and tools to Claude with a click, turn them on or off, and take them out again.
---

A plugin teaches Claude something new, or lets it use another app. You could add them by typing commands in Claude Code. On this page you do it with a click. Claude only.

## See your plugins

Click **Plugins** at the foot of the sidebar. Or pick **View › Plugins**.

What you have is under **Yours**. What you can add is under **You can add**, with the ones most people added first.

![Yours on top, the rest below](../images/plugins.webp)

## Add one

1. Look in the list, or type in **Search**. It looks at names and at what each plugin does.
2. Press **Add**.
3. Press **New session**. A plugin only counts in sessions you start after you added it.

Point at a plugin to see where it comes from and how many times it was added.

Some plugins need your yes first. Then Shannon opens a new session with the command typed in, and Claude Code asks you there.

## Turn one off, or remove it

- Click its switch to turn it off. It stays on your Mac, and Claude leaves it alone.
- To take it out, right-click it and pick **Remove…**. You can add it again later.

Sessions that are already open keep what they had. Start a new one to use your changes.

## Add plugins from somewhere else

Claude Code gets its plugins from marketplaces. A marketplace is a list of plugins that somebody keeps, often on GitHub. The page shows the plugins of every marketplace that Claude Code knows on your Mac.

You can't add a marketplace on this page. Do it in a Claude chat:

1. Type `/plugin marketplace add` and then the owner and name of its GitHub page, like `/plugin marketplace add someone/some-plugins`.
2. Quit Shannon and open it again. The page reads the list once, when you first open it.

A plugin can run commands on your Mac. Only add a marketplace from people you trust.

## Good to know

- These are Claude Code's own plugins. One you add here also works in Claude Code in any other terminal, and the other way around.
- Codex, Grok and Antigravity don't use them.
- If a project turned a plugin on, you can't change it here. Use `/plugin` in a chat of that project.
- Plugins that come with Claude Code itself aren't listed.
- The list shows the first 30. Search to find the others.
- Not what you were looking for? Shannon's browser doesn't take Chrome extensions. See [What Shannon can't do](../reference/limits.md).
