---
title: "Claude Code uses the wrong Chrome profile: every fix we found"
nav: Wrong Chrome profile
description: Claude calls your Chrome profiles “Browser 1” and “Browser 2” and picks the wrong one. Why, and 6 ways to fix it, 4 of them in the Chrome you have.
---

You use Claude in Chrome, Claude's add-on for the Chrome browser. You have a work profile and a personal one. Claude asks "Browser 1 or Browser 2?", or it just opens the wrong one. You're not doing anything wrong: it's a known problem, and there are ways around it.

There are 6 fixes here. The first 4 work in the Chrome you have now. The last 2 are other apps, and one of those is ours: Shannon Atlast, for the Mac. We read the others' own instructions, but we haven't tested them ourselves. Last checked on December 31, 2026.

## Which fix is for you

| What you want | Try |
| --- | --- |
| Claude only ever needs 1 account | [Fix 1](#fix-1-keep-claude-in-1-profile): nothing to install |
| 1 account for each project, and nothing to install | [Fix 2](#fix-2-write-the-browsers-id-in-your-project) |
| Real names instead of "Browser 1" | [Fix 3](#fix-3-give-the-browsers-their-names-back) |
| Several Claude chats at once, in several profiles | [Fix 4](#fix-4-stop-chats-from-moving-each-other) |
| A separate window for each account | [Fix 5](#fix-5-give-each-account-its-own-window) |
| A browser where the account belongs to the project, on a Mac | [Fix 6](#fix-6-use-a-browser-that-ties-the-account-to-the-project) |

## Why it happens

There are 2 problems, and they look alike.

### The names are lost

When 2 profiles have the add-on, Claude gets a list that says "Browser 1" and "Browser 2". It doesn't say which one is work. The numbers can also swap when a browser connects again. You can type a name when you connect, but many people say that name doesn't show up in the list. It's in reports [#74902](https://github.com/anthropics/claude-code/issues/74902) and [#91620](https://github.com/anthropics/claude-code/issues/91620).

### One chat moves another

You have 2 chats open. The second one picks your personal profile. Now the first one is in your personal profile too, and nobody tells it. It's in report [#88057](https://github.com/anthropics/claude-code/issues/88057). One person there counted 244 of 5,561 actions in the wrong profile, in 16 days of their own work.

The people who say how they saw the second problem were using Claude's desktop app. The maker of one add-on writes that chats started in a terminal with `claude --chrome` should each have a connection of their own. We haven't checked that.

All 3 reports were still open on December 31, 2026.

## Check which account Claude is in

Do this before a job that matters, whatever fix you pick. Ask:

```
Before you do anything, open the site and tell me which account
is signed in. Then wait for my yes.
```

It's a small step, and it catches a wrong profile before anything is sent, posted or deleted.

## Fix 1: Keep Claude in 1 profile

If only 1 profile has the add-on, there's nothing to mix up.

1. Open the Chrome profile Claude should *not* use.
2. Go to `chrome://extensions`.
3. Turn off the Claude add-on there.
4. Do the same in each other profile, and in other browsers like Edge or Brave.

Do you use the same Claude account on another computer? Turn it off there too. In [one report](https://github.com/anthropics/claude-code/issues/109327), Claude worked in the browser of a second computer for about 13 minutes.

- Good: free, takes 2 minutes, nothing to install.
- Not so good: Claude can only use that one profile.

Turn the add-on off, but don't sign out of it. Claude's own help says that signing out [deletes the shortcuts and scheduled tasks saved in it](https://code.claude.com/docs/en/chrome#extension-signed-in-to-a-different-organization).

## Fix 2: Write the browser's ID in your project

The numbers move, but each browser also has a long ID. People in the reports say theirs stayed the same for days or weeks. So you can tell Claude which ID goes with which project.

1. Close your other Claude chats that use Chrome, so you don't move them.
2. Ask Claude:

   ```
   List my connected Chrome browsers with their deviceId. In each one,
   open myaccount.google.com and tell me which account it shows.
   Don't change anything.
   ```

3. In your project's folder, make a file called `CLAUDE.local.md`. Claude Code reads it each time it starts there. Paste this in it, with your own ID:

   ```
   Before you use Chrome, call select_browser with this deviceId:
   PASTE-THE-ID-HERE
   Never choose by "Browser 1" or "Browser 2". Those names change.
   If that browser isn't connected, stop and tell me.
   Don't use another one.
   ```

4. Do the same in your other projects, each with its own ID.

- Good: free, and nothing to install.
- Not so good: Claude has to follow a note, and it could miss it. The ID may change if you install the add-on again. And it doesn't stop one chat from moving another.

Do you use git? Add `CLAUDE.local.md` to your `.gitignore`. The ID is only right on your computer.

One person [wrote on GitHub](https://github.com/anthropics/claude-code/issues/74902#issuecomment-6373858039) that they did much the same on 3 work computers, and that the questions stopped.

## Fix 3: Give the browsers their names back

Some people made small free add-ons for Claude Code. They read your profiles' names on your own computer and match them to "Browser 1" and "Browser 2".

[chrome-profile-router](https://github.com/1devansh/chrome-profile-router) does the most. You can tell it "always use Work in this project", and it remembers. In Claude Code, type:

```
/plugin install chrome-profile-router --marketplace 1devansh/chrome-profile-router
```

Then, in your project, with the name of your own profile:

```
/chrome-profiles use Work
```

Its maker has tried it on Windows with Chrome, and says the Mac and Linux parts aren't tested yet.

[dortort's script](https://gist.github.com/dortort/f04ec5c760de09e31e6f0252c8de6557) only changes the names in the list. It's made for the Mac. You add it to Claude Code's settings by hand.

[Whichrome](https://github.com/chilooby/whichrome) also keeps track of which computer each browser is on. It's good to know about if you use Claude on 2 or more.

- Good: free and open source. You say "Work", not a number.
- Not so good: they read the Claude add-on's own files, so an update could break them. And they don't stop one chat from moving another. The router's page says so itself.

## Fix 4: Stop chats from moving each other

[Chrome Lanes](https://github.com/alitaabbaloch/chrome-lanes) is a free add-on for this one. Each chat picks a profile once. Before every click, the add-on puts that profile back. Chats in other profiles wait their turn.

You need Claude Code 2.1.352 or newer. In a terminal, type:

```
claude plugin install chrome-lanes --marketplace alitaabbaloch/chrome-lanes
```

Restart Claude. Then tell it: "Set up my Chrome profiles."

- Good: it doesn't guess. If the right profile is closed, the click is refused.
- Not so good: chats in different profiles take turns, one action at a time. A chat without the add-on can still move the others.

Its maker used it in a real Chrome on a Mac. On Windows and Linux, only its automatic tests have run so far.

## Fix 5: Give each account its own window

[ZProfile](https://zprofile.app/en/) is an app for Windows, Mac and Linux. Each account gets a window with a fixed name, and Claude asks for it by that name. It's free for 3 profiles, and costs money for more.

- Good: there's no "Browser 1" at all.
- Not so good: it doesn't use the Chrome windows you have open. You sign in once in each new window.

Its makers [show their own test](https://zprofile.app/en/blog/claude-two-chrome-profiles), with the steps to do it yourself.

## Fix 6: Use a browser that ties the account to the project

This one is ours. Shannon Atlast is a free, open source Mac app with a browser in it. You pick a profile once for each project. After that, Claude opens the web signed in as that profile, and another chat can't move it.

You can keep your terminal. Install it with [Homebrew](https://brew.sh), or [download it](https://github.com/royjulien/shannon-atlast/releases/latest/download/Shannon.dmg):

```
brew install --cask royjulien/tap/shannon-atlast
```

1. Open Shannon once. It adds its browser to Claude Code by itself.
2. [Bring your Chrome profiles over](../browser/bring-chrome-or-safari.md). They keep their names, and most sites know you.
3. Start `claude` in your project's folder, in any terminal, and ask for something on the web.
4. Shannon asks which profile to use. It remembers your answer for that folder.

- Good: 2 chats can work in 2 accounts at the same time, without taking turns.
- Not so good: it's a different browser, not Chrome. It needs macOS 26 or newer. It runs on Safari's engine, so Chrome add-ons don't work in it, and passkeys don't work yet.

[The right account](right-account.md) shows how it works, and [What Shannon can't do](../reference/limits.md) has all the limits.

## What doesn't fix it

- Typing a name when you connect. Try it, but don't count on it. In the reports, the list went back to "Browser 1".
- Saying "use Browser 2" in your notes. The numbers can swap, so tomorrow it may be the other one.
- Picking the browser in `/chrome` and leaving it at that. It's the right place to choose. But if another chat picks a different one, yours may move too.

## Good to know

- The real fix has to come from Claude in Chrome. If this bothers you too, add a thumbs up to [#74902](https://github.com/anthropics/claude-code/issues/74902), so its makers see how many people it touches.
- Before you install someone's add-on, look at its page and its code. It runs on your computer.
- Do you know another fix, or did one of these stop working? [Tell us](https://github.com/royjulien/shannon-atlast/issues), and we'll change this page. When the problem is gone, we'll say so here.
