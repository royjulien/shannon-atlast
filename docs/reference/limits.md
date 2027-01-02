---
title: What Shannon can't do
nav: Limits
description: What isn't there yet, what works another way than you may expect, and what to do instead. Read it before you move in.
---

Shannon Atlast is new, and some things are missing. Better to read it here than to find out in the middle of your work. Where there's another way, it's next to it.

## Where it runs

| What you can't do | Instead |
| --- | --- |
| Run it on Windows or Linux | Nothing yet. It's an app for the Mac |
| Do the work on an iPhone or iPad | An app shows [your Mac's chats on your iPhone](../start/iphone.md) *(next version)*. The work stays on the Mac |
| Run it on macOS 15 or older | Update to macOS 26. It's free, if your Mac can have it |
| Sync between 2 Macs | Set up each Mac on its own. [Bring Chrome or Safari over](../browser/bring-chrome-or-safari.md) on both |

## The browser

It's built on Safari's engine. If a site works in Safari, it should work here.

| What you can't do | Instead |
| --- | --- |
| Sign in with a passkey | Use a password or a code. Or press **Open in Safari** for that one step. Apple has to give each browser its permission, and we've asked for it |
| Add Chrome extensions | [Ads](../browser/ad-blocker.md) are blocked and [passwords](../browser/passwords.md) are filled without one |
| Search with something other than Google | Type the address of the other search site first, like `duckduckgo.com` |
| See a bookmarks bar, make bookmark folders, or rename a bookmark | `⌥⌘B` lists and searches them all. Pin the tabs you use every day |
| Get notifications from websites | Use the site's Mac app, or its emails |
| Take back one site's yes to your camera or microphone | Turn it off for Shannon in **System Settings › Privacy & Security** |
| Clear the cookies of one site only | Clear the whole profile in **Settings › Privacy** |
| Open an email link or a Zoom link in its app | Copy the address, or join the call in the browser |
| Float a video over your other apps | Drag its tab out into a window of its own |
| Change a saved password in the list | Sign in with the new one. Shannon offers to save it |

## Your AIs

| What you can't do | Instead |
| --- | --- |
| Use 2 accounts of the same AI | One sign-in for each AI. Accounts on websites are another thing: have as many as you like, with [profiles](../browser/profiles.md) |
| See how much of your plan is used in a Grok chat | Click **Change plan** next to Grok in **Settings › AI** |
| See how much of your plan is used with Antigravity | Type `/usage` in its terminal |
| See what your plan costs, or when it renews | Look on the company's page. **Change plan** in **Settings › AI** [opens it](../ai/which-ai.md#see-and-change-your-plan) |
| Use Gemini CLI with a personal Google account | Use Antigravity. Google moved those accounts there |
| Move a chat from one AI to another | Start the other AI in the same project and [tell it where you were](../recipes/switch-at-the-limit.md) |
| Reopen a chat you closed, with a button | `claude --resume` in a terminal gets a Claude chat back: see [Sessions](../window/sessions.md#close-one-and-find-it-back) |
| Change a message that waits its turn, or take it back | Send another one that says what changed |
| Search inside your chats | `⌘K` finds a chat by its name |

Claude gets the most. Library, Design, Plugins, the list of agents and the guess of your next message are for Claude only. The whole list is in [What works with which](../ai/which-ai.md#what-works-with-which).

Many buttons say "Claude" in every chat, also when it's another AI. They act on the AI of that chat. **Ask Claude** in `⌘K` is the exception: it always starts Claude.

## Your AI on the web

| What it can't do | Instead |
| --- | --- |
| See or use your own tabs | Tell it the address. It opens the page itself, signed in the same way |
| Read your saved passwords and cards | On purpose. You sign in, and it goes on |
| Pick a file on your Mac to send to a site | The Mac's window opens, and you pick it |
| See what's in a frame, a page inside the page | Ask it to take a picture of the page |
| Know for sure that a page tells the truth | Keep your bank in a profile that no project uses |

## Your code

| What you can't do | Instead |
| --- | --- |
| Send pull requests to GitLab, Bitbucket or a company's own GitHub | Ask your AI to do it in the terminal |
| Send one from a fork | GitHub's own site, or your AI |
| Take back a change with a button | Ask your AI to undo it, or use git |
| See the old and the new version in 2 columns | They're one above the other |
| Debug, or get your words finished as you type | Open the file in your usual code editor from its right-click menu |

## Jobs that run by themselves

| What you can't do | Instead |
| --- | --- |
| Run a routine while Shannon is closed or the Mac sleeps | It runs once when you're back. Or use Claude's own `/schedule`, which runs on Anthropic's computers, without your sign-ins |
| Run one every 15 minutes, every month, or only once | Every hour is the most often. For one time, press **Run Now** |
| Work with the lid closed | Leave it open. The screen turns off by itself |

## The window

| What you can't do | Instead |
| --- | --- |
| Put the page on the left and the chat on the right | The chat is always on the left |
| Pick your own keys inside the app | macOS can change any key that's in a menu: see [Shortcuts](shortcuts.md#good-to-know) |
| Pick another font for the chat | You can change its size with `⌘+` and `⌘−` |
| Put back a page you took off the Library | Copy its link before you take it off |

## Missing something?

[Tell us on GitHub](https://github.com/royjulien/shannon-atlast/issues). Say what you wanted to do, not only which button you missed. Or [build it](build.md) and send it to us.
