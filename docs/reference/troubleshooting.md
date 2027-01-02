---
title: When something goes wrong
description: Find your problem by what you see. Each one says why it happens and what to do. Common questions are at the end.
---

Look for what you see on your screen. If you see a message, press `⌘F` in your browser and search this page for it.

If nothing helps, quit Shannon and open it again. Your windows, chats and pages come back.

## Your AI

### Shannon can't find your AI

You see "Put Claude on this Mac", or your AI says **Install** in Settings.

Shannon runs the AI's own app, and it isn't on your Mac, or it's in a place Shannon doesn't look.

1. Press **Install**. It takes about a minute for Claude.
2. Just installed it yourself? Go to another app and come back. Shannon looks again.
3. Still not found? Compare where it is with [the places Shannon looks](files-and-variables.md#where-it-looks-for-an-ais-app).

### Installing stops

| You see | Do this |
| --- | --- |
| **Couldn’t download Antigravity. Check your connection and try again.** | Check your internet, then press **Try again** |
| **The Antigravity download came in damaged. Try again.** | Press **Try again**. Shannon checks the file before it uses it |
| **The Codex download didn’t have Codex in it. Try again later.** | Wait a while. The download itself was wrong |
| **Couldn’t install** and the name of the AI | Read the reason after it. **Copy Details** in the `⋯` menu copies all of it |

### You're signed out of Claude

Claude signs you out after about 4 weeks.

| You see | Do this |
| --- | --- |
| **Renew your Claude sign-in** | Press **Renew** before it ends. No chat is interrupted |
| **Sign in to Claude** | Press **Sign in**. The page opens in Shannon |
| **Pick up where Claude stopped** | You're signed in again. Press **Continue**, and the chats that got no answer go on |

### Signing in doesn't work

| You see | Do this |
| --- | --- |
| **That didn’t go through. Try again.** | Press **Sign in** again, and finish in the page that opens. Don't close it before it says you're done |
| **Claude Code didn’t start. Try again.** | Open a terminal with `⌥⌘T`, type `claude`, and see what it says |
| **Sign-in didn’t finish. Try again, or use an API key.** | For Codex, Grok and Antigravity. Press **Try again**, or use **Use an API Key…** in the `⋯` menu |

Google no longer lets personal accounts use Gemini CLI. Use Antigravity instead: it takes your Google account. To stay with Gemini, paste a key in the card the chat shows and click **Use this key**.

### Antigravity doesn't start

| You see | Do this |
| --- | --- |
| **Antigravity hasn’t started. It needs your answer first.** | Click **Answer**, and pick whether Google may use your chats |
| **Antigravity didn’t start. It only works in a folder you trust.** | Click **Ask again**, then **Yes, I trust it** |

### A chat shows nothing

| You see | Why | Do this |
| --- | --- | --- |
| **Reading the conversation…** | An old chat is opening. A long one takes a moment | Wait |
| "Claude needs an answer below before it starts." | It asks if it may work in this folder, for example | Answer below |
| "The earlier messages of this chat aren’t on this Mac any more. New ones show here." | The AI's app threw the old chat away | Go on from here, or start a new session |
| "Nothing here yet." | It's a new chat | Say something |

If a chat looks wrong in Chat, press `⇧⌘R` to see it in the terminal. The terminal always has all of it. `⇧⌘R` brings you back.

### Old chats don't come back when Shannon opens

- You see a bar with **Continue**. The AI had stopped. Press it, and it goes on.
- The chat isn't there at all. Press `⌘K` and type its name. It's under **Earlier sessions**.
- You see a bar with **Resume**. Press it. To have it done for you, turn on **File › Resume Sessions on Launch**.
- Did you move or rename the project's folder? Claude finds an old chat only from the folder it was in. Put the folder back, or start a new session.
- You closed the AI yourself, with `/exit` for example. Then Shannon doesn't offer it again. In a new session, type `/resume` to pick an old Claude chat.

### Your message isn't answered

Codex, Grok and Antigravity read a message after they finish what they're doing. It waits, and goes by itself. If the AI asks you something, it waits until you've answered that.

Is there a line about a limit? Your plan is used up for now. See [Usage](../ai/usage.md).

### "isn’t available in this session"

You picked what your AI may do alone, and this chat doesn't offer that choice. Some have to be allowed when a chat starts. Start a new session with a start button that allows it: see [Projects](../window/projects.md).

### Your AI works in the wrong account

The project uses another browser profile than you think. Right-click the project, open **Browser Profile**, and pick the right one. Tabs that are open already keep the old one, so ask your AI to open a new tab. See [The right account](../web-for-ai/right-account.md).

### Your AI says it has no browser

- Gemini CLI can't use the browser. Antigravity can.
- Grok finds it only if Claude Code is on your Mac.
- In Claude or Antigravity, type `/mcp`. You should see `atlast`. If not, quit Shannon, open it again, and start a new session.
- Did you change where Shannon keeps its files? With a very long folder path, the browser can't be reached.

### Another app doesn't see Shannon's browser

- Claude's own app has to start again after you turn it on. Press **Restart Claude** in **Settings › AI**.
- If you see **Not installed**, Claude's app isn't on this Mac.
- Did you move Shannon? Open it once. It corrects its address by itself.
- Other apps need a command. See [Other apps](../web-for-ai/other-apps.md).

## The web

### A page didn't open

You see the name of the site and **didn’t open**, with the reason. Shannon has already tried again a few times by itself.

Check your internet and the address, then press **Try again**. If other sites work, the site itself may be down.

### A site looks broken, or stays on "Loading"

1. Press `⌘R`, and once more within a minute. The second time, Shannon forgets what the site kept and loads it from scratch.
2. Click the shield in the address bar. It lets this site show its ads. Some sites don't work without them.
3. Still broken? Open it in Safari. If it's broken there too, it's the site. If not, [tell us](https://github.com/royjulien/shannon-atlast/issues).

### A site says you tried to sign in too many times

It can say so on your first try. Someone else may have been guessing your password, or many people share your internet address, as on Starlink and most phones.

1. Stop trying the password. Each try can start the wait again.
2. Pick another way to sign in on that page, like a code by email.
3. Or try from another connection, like your phone's.

### A site asks for a passkey

You see **Passkeys don’t work in Shannon yet**. Apple has to allow each browser to use them, and Shannon is waiting for that.

Pick another way on the page, like a password or a code. Or press **Open in Safari** and do it there. That signs you in in Safari only.

### No sound

- Look for a crossed-out speaker on the tab. Click it.
- Press the button for sound beside the address. It lists what plays, and what is muted.
- Check the sound of your Mac, and which speaker it uses.

### A site can't use your camera or microphone

- Did you press **Don’t allow** on the page? Shannon doesn't ask again for that site until you quit and open it again.
- macOS has to allow it too. Go to **Settings › Permissions** and look at **Camera** and **Microphone**.

### Your Chrome profiles don't show

| You see | Do this |
| --- | --- |
| **Google Chrome isn’t on this Mac, or it has no profiles yet.** | Shannon looks for Google Chrome itself, not for a browser like it. Passwords from Brave, Edge, Arc, Vivaldi and Opera can come over in **Settings › Passwords** |
| **Shannon needs your permission to read Chrome’s key. Try again and choose Allow.** | Try again. When macOS asks, type your Mac's password and press Always Allow |
| **Chrome's key isn't in your keychain. Open Chrome once, then try again.** | Open Chrome, close it, and try again |
| **Chrome's key didn't unlock this profile's sign-ins and passwords, so nothing was brought over.** | Open Chrome with that profile, then try again |

### Your saved passwords can't be read

**Your passwords are locked** is normal. Press **Unlock** and use Touch ID.

"Your Mac's keychain didn't let Shannon read your saved passwords" means macOS said no. Nothing is lost. Try again, and choose Always Allow if macOS asks.

### Links open in another browser

Go to **Settings › Get started**. Next to **Open links here**, press **Make it my browser**. macOS asks you to confirm.

## The app and your Mac

### Shannon doesn't open

- It needs macOS 26 or later. On an older one, macOS says it can't be used.
- Is it still on the disk image? Drag it to your Applications folder first.
- Did somebody give you a test version? Apple hasn't checked those. See [how to open one](build.md#give-your-build-to-someone).

### Shannon doesn't update

Shannon looks once a day, and puts the new version in place when you quit. If you never quit, click **Update ready** at the bottom of the sidebar when it shows.

- Pick **Shannon › Check for Updates…** to do it now.
- Is **Check for Updates…** not in the menu? Then you have a copy built from source, and those never update.
- Keep the app in Applications. It can't replace itself on a disk image.

### `⌘Q` doesn't quit

You see **Hold ⌘Q to quit**. That's so you don't quit by mistake. Hold the keys, or press them twice. To turn it off, pick **Shannon › Warn Before Quitting (⌘Q)**.

### Shannon didn't tell you a chat was done

- Shannon tells you with [the circle at the top of your Mac](../window/menu-bar.md). The words beside it show for 6 seconds. Click the circle to see every chat.
- No circle there? The menu bar may have no room left for it. Quit an app that has an icon there.
- While the circle can't be seen, you get a Mac notification. For that, go to **Settings › Permissions**: **Notifications** should say **Allowed**. A Focus, like Do Not Disturb, hides those.
- You're told nothing about a chat you're looking at, nor about a schedule that's done.
- For a soft sound, click the circle, then **Sound off**.

### Your AI can't open files in Documents or on the Desktop

macOS keeps those folders closed until you allow them. Go to **Settings › Permissions** and press **Allow** next to **Files and folders**. In System Settings that's **Full Disk Access**. macOS wants to open Shannon again after that. Say yes: your chats come back.

### The Mac went to sleep in the middle of a job

- Closing the lid always puts it to sleep.
- Look in **Settings › General** that **Keep this Mac awake** isn't on **Never**.

### A routine didn't run

Routines only run while Shannon is open and the Mac is awake. If Shannon was closed, the missed run starts when you open it.

If the row says **Didn’t run**, point at it for the reason:

| It says | Do this |
| --- | --- |
| **Its project was removed. Pick another one.** | Click the routine and pick a project |
| "The folder of Shop isn’t there anymore." | Put the folder back, or pick another project |
| "Codex isn’t signed in. Sign in from Settings › AI." | Sign in there |

### `⌃←` changes the desktop instead of moving a session

Your Mac uses `⌃←` and `⌃→` to go from one desktop to the next. Press `⌃⌥←` and `⌃⌥→` instead. Or turn the Mac's own off in **System Settings › Keyboard › Keyboard Shortcuts › Mission Control**.

### Your Mac is slow or hot, or the battery drains fast

Open Activity Monitor, an app that comes with your Mac. Click CPU at the top. The apps that use the processor most are at the top of the list when you click the column "% CPU".

- Something your AI started, like `node`? Stop it in the chat or in its terminal.
- A web page? Close tabs with video, games or maps.
- `Shannon` itself? Quit it and open it again. If it goes on, [tell us](https://github.com/royjulien/shannon-atlast/issues) what you were doing.

Is **Keep this Mac awake** on **Always**? That uses battery too.

### A game is slow while your AIs work

- Look in **Settings › General** that **Make room for games** is on. Your AIs then work slower while the game is in front.
- It can't help on a Mac with an Intel chip. Stop the chats that can wait.
- Still slow? Open Activity Monitor and see which app uses the processor. It may not be Shannon.

### Your AI got slow in Blender or another heavy app

Turn off **Make room for games** in **Settings › General**. It slows your AIs down while an app like that is in front. See [Play a game while they work](../ai/long-tasks.md#play-a-game-while-they-work).

### Shannon froze

Wait half a minute. If it stays stuck, press Option, Command and Esc together, pick Shannon and force it to quit. Your chats come back when you open it.

It wrote down where it got stuck, in `~/Library/Logs/Shannon/`. Send us the newest file that starts with `hang`.

### A window or a chat is gone

- `⇧⌘T` brings back a closed window with its web tabs, or the last web tab.
- **File › Reopen Closed Window** brings back the window.
- All of them are gone? There's a copy from before: see [Start over](files-and-variables.md#start-over).

### Bringing over tabs from Terminal.app doesn't work

- **No tabs in Terminal.app**: open the ones you want in Terminal first.
- **Couldn’t read Terminal.app’s tabs**: macOS didn't let Shannon ask Terminal. Allow it in **System Settings › Privacy & Security › Automation**.

## Your code

### GitHub isn't connected

| The right panel says | Do this |
| --- | --- |
| **This project isn’t on GitHub. Its changes stay on this Mac.** | Nothing is wrong. Ask your AI to put it on GitHub, if you want that |
| **Send changes from here** | GitHub's own tool, `gh`, isn't on your Mac. Press the button under it |
| **Sign in to GitHub** | Press **Sign in** and follow the steps in the terminal |

### Sending a pull request stopped

What was done is kept. Fix the cause, then press the same button again.

| You see | Why, and what to do |
| --- | --- |
| **GitHub didn’t answer** or **GitHub can’t be reached** | Check your internet, then press the button again |
| **GitHub refused your sign-in** | You may not change this project. Ask its owner, or sign in with another account |
| **GitHub has newer commits on this branch** | Somebody added to it. Press **Get them and send mine** |
| **They change the same lines as yours** | Nothing was changed. Let your AI bring the 2 together |
| **The project’s own checks said no** | The project tests each change, and one failed. Let your AI fix it |
| **GitHub found a password or key in it** | Take it out, and make a new one on the site it's for. Your AI can help |
| **This branch was merged already** | Your new changes need a branch of their own. Your AI can make one |
| **Your changes touch newer files** | The main branch changed the same files. Let your AI sort it out |
| **The branch changed meanwhile** | Something else changed branches while it was busy. Look, and try again |
| **Couldn’t make a branch**, **Couldn’t take the changes** or **The commit didn’t go through** | Read the text under it. It's what Git said |

Most of these have a button that asks your AI to fix it. See [Pull requests](../code/pull-requests.md).

### A file doesn't open or save

- **This isn't a text file.** The editor only opens text. In Chat, right-click the file and pick **Open in Its App**.
- **This file doesn't exist (any more).** Somebody moved it, renamed it or deleted it.
- **This file can't be read.** You may not open it. Ask whoever owns it.
- **Couldn't save** and a reason: the disk is full, or you may not change this file. Your text is still there. Copy it before you close.

### Plugins don't show or don't work

- **Claude Code isn’t installed, so there are no plugins to show.** Install Claude first.
- **Couldn’t read your plugins.** Press **Try again**.
- You added one and Claude doesn't know it? Start a new session.

## Common questions

### Is it free?

Yes. The app is free, its code is public, and you need no account with us.

### Do I need to pay for an AI?

Most likely. Shannon uses the plan or the API key you have with Anthropic, OpenAI, xAI or Google. It adds nothing to the price. You can use the browser and the terminal without any AI.

### Is it made by Anthropic?

No. It's independent. Anthropic, OpenAI, xAI and Google didn't make it and don't back it.

### Does it work on Windows or Linux?

No. Only on a Mac, with macOS 26 or later. Both Apple silicon and Intel work.

### Can I use my Chrome extensions?

No. Shannon's browser is built on the same engine as Safari. It blocks ads and keeps passwords by itself.

### Does it replace Chrome?

For most people, yes. It has tabs, profiles, bookmarks, history and passwords, and it can bring your Chrome over. Keep Safari or Chrome for sites that only take a passkey. What it can't do is in [Limits](limits.md).

### What happens to my Chrome?

Nothing. Shannon copies from it, and changes nothing in it. You can keep using both.

### Can my AI see my passwords?

No. See [Privacy](privacy.md).

### Where do I ask for help?

[Open an issue on GitHub](https://github.com/royjulien/shannon-atlast/issues). Say what you did, what you saw, and your version of macOS.
