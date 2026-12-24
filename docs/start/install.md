---
title: Install Shannon
description: Download the app, go through the 5 first steps, say yes to what you want, and keep it up to date by itself.
---

Shannon Atlast is a free app for the Mac. Your AIs and your browser share one window. Installing it takes a few clicks, and there is no account to make with us.

## What you need

- A Mac with macOS 26 (Tahoe) or newer. Both Apple silicon and Intel Macs work.
- An AI you already use: a Claude, ChatGPT or Grok plan, or an API key for Gemini. [Which AI](../ai/which-ai.md) says what works with what.

## Install the app

1. [Download Shannon](https://github.com/royjulien/shannon-atlast/releases/latest/download/Shannon.dmg). The file is called `Shannon.dmg`.
2. Open the file. A window shows Shannon and your Applications folder.
3. Drag Shannon onto Applications.
4. Open Shannon from Applications. The first time, your Mac says the app came from the internet and asks if you want to open it. Say yes.

## The first steps

The first time, 5 short steps cover the window. The small dots at the bottom show where you are. **Continue** goes on, **Back** goes back, and Return does the same as the main button.

1. **Claude and the web, in one window**. Click **Set up Shannon**. If you'd rather look around first, click **Skip for now**.
2. **How should it look?** Pick **Light**, **Dark** or **Like my Mac**.
3. **Bring your browser over**. Three rows, all optional:
   - **From Chrome** brings every Chrome profile, still signed in. You see this row only if Chrome is on your Mac.
   - **From Safari** brings bookmarks, history and passwords.
   - **Open links here** makes Shannon your browser. More on that below.
4. **Two things Claude needs**. Click **Allow** next to each one you want.
5. **You're set** shows the circles you'll see beside your chats, and what each one means. Click **Start using Shannon**.

Skipped them, or want them again? Go to **Settings › Get started** and click **Show them** beside **The first steps**.

Next, sign in to your AI and start a chat. [Your first day](first-day.md) goes through it click by click.

![The third of the 5 first steps](../images/first-steps.webp)

## What your Mac asks you

macOS makes every app ask before it does certain things. You can say no to all of them and still use Shannon.

| Permission | What it's for | When it asks |
| --- | --- | --- |
| **Notifications** | Tells you when an AI is done or has a question | First steps |
| **Files and folders** | Lets your AI work in your Documents and Desktop | First steps |
| **Microphone** | Calls, voice notes, and talking to your AI | The first time it's needed |
| **Speech recognition** | Turns what you say into text | The first time it's needed |
| **Camera** | Video calls | The first time it's needed |
| **Location** | Maps and store finders. Each site still asks you too | The first time it's needed |
| **Screen** | Screenshots, and sharing your screen in a call | The first time it's needed |
| **Other apps** | Lets Claude click and type in other apps | The first time it's needed |

**Files and folders**, **Screen** and **Other apps** can only be turned on in **System Settings**. Shannon opens the right page for you, with a small guide under it:

1. Click **Allow**. **System Settings** opens.
2. Drag Shannon from the guide into the list. If it's already in the list, turn it on.
3. If macOS asks, pick the choice that quits and reopens Shannon. You come back to the step you were on.

Shannon notices when it's on and brings you back. Changed your mind on the way? Click **Stop**.

See the whole list any time in **Settings › Permissions**.

## Make Shannon your browser

Links you click in Mail, Messages and other apps can open in Shannon.

1. Open **Settings › Get started**.
2. Beside **Open links here**, click **Make it my browser**.
3. macOS asks if you're sure. Say yes. The row now says **On**.

To go back to another browser, pick it in your Mac's own settings, under the default web browser.

## Updates

Shannon keeps itself up to date. Once a day it checks for a new version and downloads it in the background. The new version goes in the next time you quit.

Don't want to wait? Pick **Shannon › Check for Updates…**. Every update is signed, and Shannon refuses one that isn't.

## Remove Shannon

1. Quit Shannon.
2. Drag it from Applications to the Trash.

That removes the app. What you did in it stays on your Mac, so everything is there if you install it again. To remove that too, delete these. You can't undo it.

| What | Where |
| --- | --- |
| Your projects, windows, scheduled jobs, and the AIs Shannon installed | `~/Library/Application Support/Shannon` |
| Your browser profiles, tabs, history and bookmarks | `~/Library/Application Support/Atlast` |
| Cookies and sign-ins of the websites | `~/Library/WebKit/com.julienroy.shannon` |
| Saved passwords and cards | The Keychain Access app: search for `com.julienroy.shannon` |

To open one of these folders, press `⇧⌘G` in **Finder** and paste its address.

Claude Code also remembers a link to Shannon's browser. To remove it, type `claude mcp remove --scope user atlast` in a terminal.

Your files, your Claude and ChatGPT accounts, and everything in Chrome and Safari stay as they are.

## Good to know

- Shannon runs only on a Mac. There is no Windows, iPhone or iPad version.
- A copy you [build yourself](../reference/build.md) never updates itself, and has no **Check for Updates…**.
- **Settings › Get started** has all of this in one place: your Claude account, your old browser, your links and your permissions. **Help › Set Up Shannon…** opens it.
