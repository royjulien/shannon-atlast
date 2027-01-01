---
title: Bring over your things
description: Move your browser, your open Terminal tabs and your Claude chats into Shannon. The old places keep their copy.
---

Shannon can take over from your browser and your terminal. Do one part today and another next week, in any order. Each part below stands on its own.

| You come from | What comes over |
| --- | --- |
| [Chrome](#from-chrome) | Every profile, with sign-ins, passwords, cards, history, bookmarks and open tabs |
| [Safari](#from-safari) | Bookmarks, history and passwords |
| [Terminal.app](#from-terminalapp) | Your open tabs, and the Claude chats running in them |
| [Claude Code in another terminal](#from-claude-code-in-another-terminal) | Your past chats |
| [The Claude app](#from-the-claude-app) | Nothing moves, but the app can use Shannon's browser |

## From Chrome

1. Open **Settings › Get started**.
2. Beside **Your browser**, click **Bring it over**, then **From Chrome…**.
3. Tick the Chrome profiles you want and click the button at the bottom.
4. Say yes when your Mac checks that it's you. Then it asks to let Shannon use Chrome's key. Type your Mac password and pick **Always Allow**.

Each Chrome profile becomes a profile here, still signed in. Chrome keeps everything it had.

Chrome extensions don't come over. For passwords only, for other browsers, and for bringing a profile over again, see [Bring Chrome or Safari over](../browser/bring-chrome-or-safari.md).

## From Safari

macOS doesn't let other apps read Safari's data. So Safari writes it to a file first, and Shannon reads the file.

1. Open **Settings › Get started**. Beside **Your browser**, click **Bring it over**, then **From Safari…**.
2. Shannon tells you what to do in Safari. Click **Open Safari**.
3. In Safari, export your browsing data to a file.
4. Back in Shannon, choose that file and click **Import**.
5. The file holds your passwords, and anyone could read them. When Shannon asks, click **Delete File**.

It all goes into the profile you're in. Sign-ins and open tabs don't come over, so sign in to your sites once more. The details are in [Bring Chrome or Safari over](../browser/bring-chrome-or-safari.md).

## From Terminal.app

This part is for you if you work in the Mac's own Terminal. Shannon can bring all its open tabs over at once. Claude chats go on where they were.

1. Leave Terminal open, with the tabs you want.
2. In Shannon, pick **File › Bring Over Terminal.app's Tabs…**.
3. The first time, your Mac asks if Shannon may control Terminal. Say yes.
4. A list opens: **Bring your Terminal tabs over**. The tabs are grouped by folder, and they're all ticked, except a Claude that's working right now.
5. Untick what should stay. **Pick none** and **Pick all** do it for the whole list.
6. Click the button at the bottom. It says how many come over.

What happens depends on what runs in the tab. The list says it under each name.

| In the Terminal tab | What Shannon does |
| --- | --- |
| A Claude chat | Closes it in Terminal, and opens the same chat here, with the same options |
| A Claude that's working | The same, but its work stops. That's why it isn't ticked. Wait until it's done if you can |
| tmux | Connects to the same tmux session here, and disconnects Terminal from it |
| Nothing | Opens a new terminal in the same folder |
| Another program, like a dev server | Opens a new terminal in the same folder. The program itself stays in Terminal |

Each folder becomes a group in the sidebar, with the folder's name. The tabs in Terminal stay open, so close them there when you no longer need them.

If something goes wrong, a message says which tab and why. For a Claude that didn't close in time, close it in Terminal yourself. Then click **Resume** above its new session in Shannon.

Nothing in the list? Terminal must be open, with at least one tab. If your Mac didn't let Shannon in, turn it on in **System Settings › Privacy & Security › Automation**.

## From Claude Code in another terminal

This works for iTerm, Ghostty, VS Code or any other terminal. Your past chats are on your Mac already, because it's the same Claude Code. You don't have to move anything.

1. Finish the chat in the other terminal. Type `/exit` there.
2. In Shannon, open a terminal in the project's folder. Right-click the project and pick **New Terminal**.
3. Type `claude --continue` for the last chat in that folder, or `claude --resume` to pick from a list.

The chat opens in the Chat view, with its earlier messages. Your account, your `CLAUDE.md`, skills, plugins and settings are the same as before.

Keep each chat open in one place at a time.

## From the Claude app

Chats from the Claude app and claude.ai don't move into Shannon. They live on Claude's website. Press `⌘T`, go to `claude.ai`, and they're all there in a web tab.

The Claude app can use Shannon's browser, though, with the accounts you're signed in to:

1. Open **Settings › AI**.
2. Under **Other apps that can use this browser**, find **Claude desktop** and click **Turn on**.
3. If it says so, click **Restart Claude**.

[Other apps](../web-for-ai/other-apps.md) has the rest.

## Good to know

- Only the Mac's own Terminal has a list to pick from. Tabs of iTerm and other terminals can't be brought over in one go.
- Codex, Grok and Antigravity chats in Terminal count as another program: you get a new terminal in the folder, and the chat stays behind.
- Bringing the same Chrome profile over again refreshes it. You don't get it twice. Terminal tabs you bring over again do come in twice.
