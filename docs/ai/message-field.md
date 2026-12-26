---
title: Write a message
description: Send text, files and pictures, use shortcuts with / and @, talk, queue the next message, or stop.
---

The box at the bottom of a chat is where you talk to your AI. Type and press `⏎`.

| Key | What it does |
| --- | --- |
| `⏎` | Sends |
| `⌥⏎` | Adds a line. Shift and `⏎` works too |
| `esc` | Stops your AI while it works |
| `/` | Lists commands |
| `@` | Lists the files of your project |
| `⇥` | Takes what's offered |
| `↑` `↓` | Move in a list |

The box grows with your text, up to 8 lines. Then it scrolls.

## Get back what you wrote

What you write stays in its chat until you send it, also when you go to another chat or quit Shannon.

- Deleted it? Click **Undo delete** in the empty field, or press `⌘Z`. It's there for messages of 12 letters or more.
- Closed the chat? Press `⌘K`. It's under **Not sent yet**. Pick it, and the chat opens again with your message in the field. Shannon keeps the last 30.

## Add a file or a picture

Do it any of these ways:

- Drop it anywhere on the chat, from Finder, Photos or the small picture you get after a screenshot.
- Paste it with `⌘V`.
- Click **+** and pick **A file or picture**.

Each one shows as a small picture above your text. The × takes it away. Up to 5 go with one message. You can send files with no text.

## Use something you copied before

Shannon remembers the last 50 things you copied, in any app: text, pictures and files.

1. Click **+**, then **Something you copied**.
2. Click one. Text goes into your message. A picture or a file is added to it.

Each line says when you copied it and where. Right-click one for **Copy It Again** or **Forget It**. **Forget these** empties the list.

Nothing is written down. The list is gone when you quit Shannon. Passwords from an app that marks them as secret, as 1Password does, are never in it.

## Keep what you often type

Do you type the same thing every day, like `npm run dev` or "Check the orders"? Make it a command.

1. Click **+**, then **One of your commands**, then **Add a command**.
2. Type it. Give it a name if you like.
3. Leave **Run right away** on to send it with one click. Turn it off to only type it, so you can look first.
4. Click **Save**.

They're all in **Settings › Commands**. There you can change them, move them up or down, or remove them. You can also find one with `⌘K` and run it from there.

## Commands with /

Type `/` at the start. You see:

- Claude Code's own commands, like `/compact` and `/context`.
- Commands you made for Claude, for you or for this project.
- Your skills, and the commands of your plugins.

Type more letters to narrow the list. `⏎` sends the one that's picked. `⇥` puts it in the box, so you can add to it. After `/model` or `/effort` and a space, you see the choices.

The list is Claude's. It shows in other AIs' chats too, but they have commands of their own and don't know most of these.

## Name a file with @

Type `@` and part of a file's name. Pick it with `↑` `↓` and `⏎`. Your AI then knows which file you mean.

It looks in the folder of the chat. Hidden folders and folders like `node_modules` are left out.

## Talk

Click the microphone and speak. This is your Mac's own dictation. If nothing happens, turn it on in **System Settings › Keyboard**.

## Take Claude's suggestion

When Claude is done, you may see a gray line in the empty box. It's what Claude thinks you'll say next. Press `⇥` or `→` to take it. Then change it or send it. Claude only.

## Write while your AI works

You don't have to wait. Type the next message and press `⏎`. It shows as **In the queue**.

- Claude reads it as soon as it can, often in the middle of its work.
- ChatGPT, Grok and Gemini get it when their answer is done. Shannon keeps your messages and hands them over in order.

If your AI asks you something, your message waits until you answer that. It's never taken as the answer by mistake.

## Stop

Press `esc`, or click the round button. It's a square while your AI works and the box is empty.

If Claude hadn't answered yet, your message comes back to the box, with its files. Change it and send it again.

What it did so far stays. Tell it what to do instead.

## On a web page

When a page fills the window, the message box floats on it. It talks to the chat that's picked in the sidebar. If there's no chat, your first message starts one.

`⌘J` hides it and brings it back. Right-click it, or use **Settings › Appearance**, to put it **Below** the page or keep it **Hidden**. See [The four views](../window/views.md).

## Good to know

- What you typed stays in the box when you go to another chat and come back. The files too. It's gone when you quit.
- There's no button to change a message in the queue, or to take it back. Send another one that says what changed.
- `↑` doesn't bring back your older messages here. For that, use the AI's own [terminal](terminal.md).
- There's no spell check and no curly quotes in the box, so code stays as you type it.
- Files that aren't pictures are sent by name. Your AI opens them from your Mac.
