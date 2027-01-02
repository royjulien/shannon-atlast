---
title: Privacy
description: What leaves your Mac and who gets it, where Shannon keeps things, and what your AI can and can't see.
---

Shannon Atlast has no account, no ads and no tracking. There's no Shannon server: what you do in the app is never sent to us. Here is all of what does go out, and to whom.

## What leaves your Mac

| When | Who gets it | What they get |
| --- | --- | --- |
| You talk to your AI | The maker of that AI: Anthropic, OpenAI, xAI or Google | Your messages, and the files and pages your AI reads |
| You or your AI open a page | That website | What any browser sends |
| You type words in the address bar and press `Return` | Google | Your search |
| You see a site's icon | That same site | A request for the icon |
| You type a site's name, or point at a link | That site | A first contact, so the page opens faster. **Load pages ahead** in Settings turns this off |
| Once a week, with the ad blocker on | pgl.yoyo.org | A request for the list of ad servers. Nothing about you |
| Once a day | GitHub | A check for a new version of Shannon |
| The right panel is open on a project that's on GitHub | GitHub | Questions about its pull requests, signed in as you |
| Shannon is about to ask you for a star, and `gh` is on your Mac | GitHub | Whether you've given one already, signed in as you. Press **Star**, and the star is added. Stars are public |
| Your iPhone is connected and you're away from its Wi-Fi *(next version)* | Apple, in your own iCloud | Your chats, locked with a key that only your iPhone and your Mac have |
| A chat needs you or is done, and your iPhone wants to know *(next version)* | Apple, in your own iCloud | That one needs you or is done. Its name and its question go beside it, locked with that same key |
| You open Settings, until the iPhone app is in the App Store *(next version)* | Apple | A question if it's there yet in your country |
| You press **Install** for an AI | The maker of that AI. For Gemini CLI, also nodejs.org and npm | A download |

The first line is the big one. What you tell an AI goes to its maker, as it does in the AI's own app. Your plan and your settings there decide what they do with it.

Antigravity asks you about this the first time: **Can Google use your chats to improve Antigravity?** Shannon shows you Google's own words and picks nothing for you. See [its first start](../ai/questions.md#antigravitys-first-start).

### Text that goes to Claude without you typing it

2 small features ask Claude something by themselves, through your own Claude Code. They count toward your Claude usage.

- **Write it for me**, when you press it for a pull request. It sends the names of the changed files, up to about 60,000 letters of the changes, and your commit messages.
- How much of your plan is used. Shannon asks Claude Code for the numbers now and then. No message is sent, and it costs nothing. You can turn the line off in **Settings › Chat**.

### Which plan you have

**Settings › AI** shows the plan and the email of your account. Shannon asks the AI's own app on your Mac, and reads no sign-in. It asks only while that page or the plan's window is open. That app may ask its maker. No message to the AI is sent, and nothing goes to us.

## What never leaves

- Your saved passwords and cards.
- Your history, bookmarks and tabs.
- What you copied.
- Reports about how you use Shannon, or about crashes. There are none.

## What your AI can see

On the web, your AI works in its own tabs, signed in as the profile of its project.

| Your AI can | Your AI can't |
| --- | --- |
| Read and use any page in its own tabs, with your sign-ins | See or touch your tabs |
| Run code in those pages | Work in private tabs |
| Ask for another profile. You must say yes | Read your saved passwords or cards. A filled password shows only as "filled" |

On your Mac, your AI's own app decides what it may read and do. In a terminal it can do what you can do, after it asks you, unless you let it go ahead. See [Model, effort and permissions](../ai/model-and-effort.md#choose-what-it-may-do-alone).

A web page can hold words meant to trick an AI. Keep accounts with a lot to lose, like your bank, in a profile that no project uses. See [The right account](../web-for-ai/right-account.md).

## On your iPhone

*(next version)*

[Shannon on your iPhone](../start/iphone.md) collects nothing, like the one on your Mac. No ads, no tracking, no reports.

- What it shows comes from your Mac: straight over your Wi-Fi, or through your own iCloud. Both ways it's locked with a key only the two have.
- That key is in your iPhone's keychain and your Mac's. Disconnect the phone, and the key and everything in iCloud for it are gone.
- A notification comes from Apple with no more than "A chat needs you". Your iPhone then unlocks the name and the question by itself, before it shows them. With **Ask for Face ID** on, it doesn't show them.
- The camera is used once, to scan the code on your Mac. The photos you pick go to your Mac, and from there to your AI, like anything you send it.
- A page your Mac opens for your phone comes as a picture, locked with that same key. When you close it, the picture goes from iCloud too. A page your iPhone opens itself goes from the website to your phone, like in Safari.
- So you don't sign in again, your Mac gives your phone the cookies of the site you open there, and only of that one. They're locked with the same key, stay in the app on your phone, and go when you disconnect it. Away from your Wi-Fi they pass through your iCloud, and are written over once they have arrived. Your passwords and cards are never sent. **Settings › iPhone › Sign in to sites on your phone** turns this off.
- Nothing of a private window goes to the phone, and no file outside a chat's own folders or your Mac's temporary folder.
- Face ID is your iPhone's own. The app only hears yes or no.
- What it last showed, its pictures and the last 5 videos you watched stay on the phone, to open faster. They go when you disconnect it.

## Where things are kept

Everything stays on your Mac, and what your iPhone shows is a copy.

| What | Where |
| --- | --- |
| Passwords and cards | Your Mac's keychain. The sites, user names and last 4 numbers are also in a file, so lists can show without a Touch ID |
| Cookies and sign-ins | macOS's own store for web pages, one per profile |
| History, bookmarks, open tabs, form entries | Files in your Library folder |
| Your windows, projects and the names of your chats | A file in your Library folder |
| Your chats | In the AI's own files. Shannon only reads them. For Codex, Grok, Antigravity and Gemini it keeps a copy, to show them faster |
| An API key you added | A file only you can read. It isn't in the keychain |
| Messages you wrote and didn't send | A file in your Library folder. The last 30 from closed chats stay in it |
| What you copied | In memory: the last 50 things. Gone when you quit |

The exact folders are in [Files and variables](files-and-variables.md).

What you copied shows behind the `+` in the message field, so you can use it again. Copies that a password app marks as secret are skipped.

Many sites forget your sign-in when a browser closes. Shannon keeps those for 30 days, as Chrome does when it brings back your tabs.

### In a private tab

A private tab keeps no history, tabs, cookies or passwords. Its answers about the camera, the microphone and your location go too. See [Private browsing](../browser/private.md).

### Clear what's there

Go to **Settings › Privacy**, pick a profile, and press **Clear**. See [Settings](settings.md#privacy).

## What Shannon does on your Mac

You may want to know, before you let an app do this much:

- It opens a terminal with your own shell for each chat, and starts your AI's app in it.
- It reads the chats of Claude Code, Codex, Grok, Antigravity and Gemini on your Mac, to show them. It never changes them.
- It adds its browser to Claude Code's settings when it opens, under the name `atlast`. It copies your `~/.claude.json` first if it has to write in it itself.
- It adds it to Antigravity's settings too, under the same name, once you add Antigravity in **Settings › AI**.
- It runs your [routines](../places/scheduled.md) on time, while it's open.
- It runs `git` and GitHub's `gh` while the right panel is open, to show your changes. They only look, until you press a button there. It also runs `gh` before it asks you for a star.
- It copies from Chrome only when you ask, and macOS asks you for Chrome's key first. Chrome's own files are never changed. In a profile that came from Chrome, Shannon also lists the sites Chrome has passwords for.
- If Shannon freezes, it writes down where it got stuck, in a file on your Mac. Nobody gets it unless you send it.

macOS asks you before Shannon can use your camera, microphone, screen, location, notifications or other apps. The list is in **Settings › Permissions**.

## Is the app really from us?

The app you download is signed with an Apple Developer ID and checked by Apple. macOS says so the first time you open it. Each update is signed too, and Shannon refuses one that isn't.

All the code is public on [GitHub](https://github.com/royjulien/shannon-atlast), so you can check this page against it, or [build it yourself](build.md).

## Report a security problem

Please don't open a public issue. Write to us [in private on GitHub](https://github.com/royjulien/shannon-atlast/security/advisories/new). Say what you did, what happened, and what you expected.

Only the newest version gets fixes.
