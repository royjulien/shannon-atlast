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

The first time, a card with 5 short steps covers the window. **Continue** goes on and **Back** goes back. Return presses the button that matters, and Esc goes back too. Nothing here is final: all of it is in Settings later.

1. **Which AI do you use?** Pick Claude, ChatGPT, Grok or Gemini. The best match for your Mac is already picked.
   - It says **Not installed**? Click **Install**. Shannon gets the AI's own app for you. You can go on while it does.
   - Then click **Sign in**. The AI's page opens inside Shannon. Once you're in, you're back at the steps.
   - Have an API key instead? Click **Use an API key**. Gemini always needs one: click **Add a key**.
2. **How do you want to talk to it?** **Chat** shows messages, pictures and buttons. **Terminal** shows the AI's own screen. `⇧⌘R` switches a chat any time.
3. **Bring your browser over**. Three rows, all optional:
   - **From Chrome** brings every Chrome profile, still signed in. You see this row only if Chrome is on your Mac.
   - **From Safari** brings bookmarks, history and passwords.
   - **Open links here** makes Shannon your browser. More on that below.
4. **Make it feel like home**. Pick **Light**, **Dark** or **Like my Mac**, and where the tabs go. The window behind the card changes as you pick.
5. **Know when it needs you**. This shows the circles you'll see beside your chats, and what each one means. Click **Allow** next to each thing you want. **Send a test** shows you a Mac notification. Click **Start using Shannon**.

![The first of the 5 first steps](../images/first-steps.webp)

Your first chat starts by itself. Then 4 small cards point at the places to know in the window. **Next** goes on, and Esc ends it.

The sidebar has a short list, **Get started**. Click a line to do it. Lines get a check mark by themselves once they're done. **Hide this list** takes it away.

Not now? Click **Set up later** on any step. Want them again? Go to **Settings › Get started**. Beside **The first steps**, click **Show them**, or **Show me around** for the small cards.

Next, [your first day](first-day.md) shows how two AIs work for you at once, each in its own account.

## What your Mac asks you

macOS makes every app ask before it does certain things. You can say no to all of them and still use Shannon.

| Permission | What it's for | When it asks |
| --- | --- | --- |
| **Notifications** | Tells you when an AI is done or has a question, while you can't see [Shannon's circle](../window/menu-bar.md) | First steps |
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

When one is ready, **Update ready** shows at the bottom of the sidebar. Click it, and Shannon restarts with your chats and tabs open again. If an AI is working or a command is running, it asks first.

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

- Shannon runs on a Mac. There is no Windows version. [On your iPhone](iphone.md), an app shows the chats of your Mac *(next version)*.
- A copy you [build yourself](../reference/build.md) never updates itself, and has no **Check for Updates…**.
- **Settings › Get started** has all of this in one place: your Claude account, your old browser, your links and your permissions. **Help › Set Up Shannon…** opens it.
