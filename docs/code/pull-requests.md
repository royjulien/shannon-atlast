---
title: Send your changes
description: Name your changes, press one button, and Shannon makes the pull request on GitHub. Then follow its tests, fix what fails and merge it.
---

A pull request is how you send changes to a project on GitHub: others can look, tests can run, and then it goes into the main version. In Shannon you do it from the right panel, without a terminal.

## Before the first time

You need a project that's on GitHub, and GitHub's own tool, `gh`. The bottom of the right panel tells you what's missing:

- **Send changes from here** means `gh` isn't on your Mac. The button there asks your AI to set it up. With no AI in the chat, press **Get it** to download it yourself.
- **Sign in to GitHub** means `gh` doesn't know you yet. Press **Sign in**. A terminal opens below the chat and shows a code. Copy it, press Return, and paste it on the GitHub page that opens. If the terminal asks something about Git first, answer yes.

You only do this once.

## Send your changes *(next version)*

1. Open the right panel with `⌃⌘S`. The **Changed** list has your files.
2. Untick the files you don't want to send.
3. At the bottom, under **Name these changes**, write what you did in a few words. Shannon may have put a name there already. Change it if you like.
4. If you want, press **Add a description** and write what changed and why. Or press **Write it for me**.
5. Press **Create pull request**.

You see each step as it happens:

- **Make a new branch**, if you're on the main one. Your changes get a branch named after them.
- Save the files, in a commit.
- **Send them to GitHub**.
- **Open the pull request**.

Shannon never commits on your main branch, and never sends anything straight to it.

![A name, the files, one button](../images/panel.webp)

### Let Claude write it

**Write it for me** shows once the description is open. Claude reads your changes and writes a name and a description. Read them, and change what's wrong.

Claude only. It needs Claude Code on your Mac, whichever AI is in the chat, and it uses a little of your Claude plan. Files that may hold passwords are never read for this.

### Send it before it's finished

Turn on **Send it as a draft**. Others can see it, but it says it isn't ready. Shannon remembers your choice.

## What stays out *(next version)*

Some files should never go to GitHub. Shannon leaves these unticked:

- new files that often hold passwords or keys, going by their name: `.env`, `credentials.json`, `id_rsa`, files that end in `.pem` or `.key`, and others like them
- files over 100 MB, which GitHub refuses

You can still tick a file if you're sure it's safe.

Shannon goes by the name only. A password written inside `app.js` isn't noticed. GitHub looks for those too, and may refuse them. Then the panel says so.

## Follow it

Once it's sent, the bottom of the panel shows your pull request, how it's doing, and the one thing to do next.

| It says | What to do |
| --- | --- |
| **Tests are running** | Nothing. It looks again every minute |
| **Tests failed** | **See why** shows the test on GitHub. The button asks your AI to fix it |
| **Someone asked for changes** | The button asks your AI to make them |
| It clashes with what's new in the main branch | The button asks your AI to fix it |
| The main branch has changed since | The button asks your AI to catch up |
| **It’s still a draft.** | Press **Say it’s ready** when it is *(next version)* |
| **Waiting for someone to look at it** | Wait, or ask someone |
| **Nothing left to do.** | [Merge it](#merge-it) |

The buttons that ask your AI write to it in the chat for you, with what it needs to know.

The dots at the top of the card have the rest: **Open on GitHub**, **Copy Its Link**, **Change Its Name or Description…** *(next version)* and **Look Again**.

## Add more changes *(next version)*

You or your AI changed something after you sent it? The button now says "Add to pull request" and its number. Tick the files, name the change if you like, and press it. It goes to the same pull request.

## Merge it *(next version)*

Merging puts your changes in the main version.

1. Press the merge button. It names the branch your changes go into, like "Merge into main".
2. Shannon asks if you're sure, and warns you if some tests haven't passed. Say yes.
3. The card says **It’s in main now.** Press the button to go back to the main branch.

That last step gets the newest version on your Mac, so your next work starts from there. If you have changes that aren't saved yet, they come along. If they'd get in the way, nothing moves and the panel tells you.

## Look at someone else's pull request

The other open pull requests of the project are under **Waiting for a look**, below your changes.

1. Click one. You see who made it, what it's about and how its tests are doing.
2. Click its changes to read them beside the chat, like your own. *(next version)*
3. **Back to your changes** takes you back.

To write on a line or say yes to it, use **Open on GitHub**.

## If something goes wrong *(next version)*

The panel says what went wrong and keeps what's done. Press the button again and it goes on from there. It doesn't make a second pull request.

- The project's own checks failed. Some projects run checks before each commit. Shannon never skips them. Press the button that asks your AI to fix it.
- GitHub has newer commits on this branch. Press **Get them and send mine**. If the 2 don't fit together, it puts everything back as it was.
- GitHub refused your sign-in. You may not be allowed to change this project. Ask its owner.
- Your AI is still working. You can send now, but only what's there so far goes.

## Good to know

- It works with github.com only. Not GitLab, and not a company's own GitHub server.
- Pull requests go from a branch of the project into its main branch. To send from a fork (your own copy of somebody's project), use GitHub's site, or ask your AI.
- Shannon never forces a push, so it can't wipe out someone's work on GitHub.
- It merges the way your project is set up to: one commit, all of them, or a rebase.
- It follows the 30 newest open pull requests.
- No more than 1,000 new files go at once. If you see that message, a folder like `node_modules` is probably missing from your `.gitignore`.
- [Send a change to GitHub, start to finish](../recipes/ship-a-change.md) goes through it once with an example.
