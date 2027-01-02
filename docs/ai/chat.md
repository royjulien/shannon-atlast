---
title: Read a chat
description: What you see in a chat: your messages, the answers, what your AI did, and what you can click.
---

A chat shows what you asked, what your AI answered, and what it did to get there. It works the same for Claude, Codex, Grok and Antigravity.

![One question and its answer](../images/chat.webp)

## Your messages

Yours are on the right. While you scroll through a long answer, your message stays at the top, so you know what it answers.

- Rest the pointer on a message to see when you sent it.
- A long message is folded. Click it to see all of it.
- If your AI didn't take a message, it stays in the chat with **Not sent** under it. Click **Send again**, or **Edit** to change it first.
- Click a picture you sent to open it.

## The answer

When your AI is done, you see, from top to bottom:

1. A card with the files it changed, if any.
2. The answer.
3. One line that sums up its steps, like "Ran the tests, changed 1 file".
4. How long it took. Rest the pointer on it to see when it was done.

If you stopped it, it says **You stopped it here.**

Sometimes the AI's app has something to say too: a limit is reached, the connection is gone, a command finished. That shows as a note in the chat. If the AI only answered in its terminal, the chat shows that text as well.

## While it works

The last line has a moving orange circle. It says what your AI does right now, like "Running the tests", and for how long.

Under it, you may see:

- The [agents and commands](helpers.md) it started. Claude only.
- The web tabs it uses, like **Using 3 tabs**. Click it to see them all at once, live.
- Your messages that wait for their turn. See [Write a message](message-field.md).

## See what it did

Click the line of steps to open it. Click it again to fold it.

Each step is in plain words: "Read App.swift", "Searched the web". Click one to see what came of it. A step that failed shows the first line of the problem in red.

Right-click a step to copy it. On a step about a file, you can also pick **Open Below**, **Open in Browser** for a web page, **Open in Its App** or **Show in Finder**.

A very long answer shows its last 100 steps. A link above them brings back earlier ones.

To see every step all the time, open the ⋯ menu at the top of the chat and turn on **Show Steps**. This is for that one chat.

## See what changed

The card says how many files changed, and how many lines were added and removed in each.

- **See the changes** opens them next to the chat, line by line. In a smaller window the right panel makes room, and comes back when you close them. See [See what changed](../code/changes.md).
- Click one file to see only that one.
- Right-click a file and pick **Show the Lines Here** to read the lines in the chat. Right-click the lines for **Copy the Changes** or **Copy the New Lines**.
- With more than 9 files, a button shows them all.

## Click what's in the answer

| You see | A click does this |
| --- | --- |
| A web link | Opens it in Shannon's browser |
| A web address, written any way | Opens it too |
| A file name, like `Sources/App.swift:12` | Opens the file under the chat, at that line |
| A file that is a web page | Opens it in the browser. **✎ Edit** next to it opens it to edit |
| A download, like a `.zip` | Saves a copy in your Downloads folder |
| **Run in terminal** on a command | Runs it. See [Run a command](run-commands.md) |
| The copy button on code | Copies it |

Web addresses open in a sentence, in a table, in code, in your own messages and in what a command printed. It works without `https://` too, for `localhost:3000` or an address that ends in `.com` or `.org`. In code and in what a command printed, only full addresses and `localhost` ones do, so a file name never opens a website by mistake.

A file name works when the file is in your project's folder. A name alone, like `prices.json`, is enough: Shannon looks for it.

Right-click a file name for more: **Edit in Shannon**, **Show in Finder**, **Save a Copy to Downloads** and **Copy Path**. See [Files](../code/files.md).

## Copy text

Select it, then press `⌘C`. You can select across many paragraphs at once. Code and tables are selected one at a time.

Selecting is enough to copy. To turn that off, use **Settings › Chat** and switch off **Copy what I select**.

## Long chats

When a new answer is longer than the window, Chat stops at its first line, with your message above it. The rest is written below while you read down. Click the round arrow to follow the end instead.

A long chat opens at its end. Scroll up and earlier messages load by themselves. The round arrow button takes you back to the latest one.

Go to another chat and come back: you're at the same place.

When a chat gets very long, your AI sums up its beginning to make room. When you ask for it, with `/compact`, you see a line that says **Earlier messages summed up**. When Claude does it by itself, nothing shows. You can still read everything above it. See [How full, how much](usage.md).

## Bigger or smaller text

Press `⌘+` or `⌘−` with the pointer on the chat. `⌘0` is the normal size. It changes the chat and the terminal together. It's also in **Settings › Appearance**, next to **Text size**.

## An empty chat

A new chat asks **What are we doing?** Type and go.

If the chat was there before but its messages are gone from your Mac, it says so. New messages show from then on.

## Good to know

- A finished chat you haven't looked at is bold in the sidebar, with a blue circle. Inside the chat, nothing marks where you left off. To come back to one later, right-click it in the sidebar and pick **Mark as Unread**. See [Sessions](../window/sessions.md).
- There is no button to go back to an earlier point, or to make a copy of a chat. In a Claude chat, type `/rewind` to go back and `/resume` to open an older one. `⌘K` finds older ones of every AI.
- Tables and code can't be selected together with the text around them.
