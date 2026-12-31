---
title: See what changed
description: The right panel lists every file your AI changed in the project. Read each change beside the chat before you keep it or send it.
---

Your AI can change 20 files while you get a coffee. The right panel lists them all, and shows you each change next to the chat, so you know what happened before you keep it.

## Open the right panel

Press `⌃⌘S`. Or click the button at the right end of the top row. Or pick **View › Show Right Panel**.

The panel shows the project of the chat you're in. Go to a chat in another project, and the panel changes with it. At the top you see the project's name and the branch it's on.

An AI often works in a copy of the project (git calls it a worktree), so its work stays apart until it's done. The panel follows it there: you see the copy's branch, its changes and its pull request.

- Drag the panel's left edge to make it wider or narrower.
- Drag it almost shut to close it, or press `⌃⌘S` again.
- In a small window, the panel takes the whole place. **Back to the chat** closes it.

The panel has 3 lists: **Changed**, **All files** and **Pull requests**. This page is about the first one. For the others, see [Files](files.md) and [Pull requests](pull-requests.md).

## Read the list

**Changed** has every file that's different from the project's main branch on GitHub. New work comes first. Files that are already saved in a commit on this branch come after, in a paler color.

Each line tells you:

- the file's name and folder
- "new", "moved" or "deleted", if it's one of those. A deleted file's name is crossed out
- how many lines were added (`+`) and removed (`−`)
- a warning if the file may hold a password, or is too big for GitHub

The list keeps up by itself while your AI works. To look again right now, press the round arrow at the top of the panel.

The boxes in front of the files choose what goes in a pull request: see [Send your changes](pull-requests.md).

## Read a change

Click a file. A page opens beside the chat with all the changed files, one under another, and it starts at the one you clicked.

- Lines with a `+`, in green, are new. Lines with a `−`, in red, are gone.
- When only part of a line changed, that part is marked.
- The old and the new lines are in one column, one above the other. There's no view with 2 columns.

You can keep writing in the chat while you read. If your AI changes a file again, the page changes too.

At the top of the page:

| Button | What it does |
| --- | --- |
| **Only changes** | Shows the changed lines and a few around them |
| **Whole file** | Shows the full file, with its changes marked |
| The arrows up and down | Go to the **Previous file** or the **Next file** |
| The dots | Other things to do with the file |
| The arrow at the left | Closes the page |

`Esc` closes it too. When you come back later, you're at the same place.

![What changed, beside the files](../images/changes.webp)

## Find something in the changes

1. Press `⌘F` and type.
2. Press `⌘G` for the next match, `⇧⌘G` for the one before.
3. Press `Esc` to stop.

To copy some lines, select them and press `⌘C`. You get the code only, without line numbers or `+` signs.

## See what one answer changed

After an answer that changed files, the chat has a card with those files. Click a file to go to its changes. **See the changes** opens them all, next to the chat. When an AI asks before it changes a file, the card shows the lines first, so you see what you say yes to.

Right-click a file in the card for **Show the Lines Here**, to read them right in the chat, or **Copy the Changes**.

## Do more with a file

Right-click a file in the list:

- **Edit Beside the Chat** opens it so you can change it.
- **Open in Its App** opens it in the app your Mac uses for it.
- **Show in Finder** shows where it is.
- **Copy Path** and **Copy Full Path** copy its address.
- **Leave Every File Out** and **Send Every File** untick or tick all the boxes at once.

## Take a change back

There's no undo button in the panel. Ask your AI: "Undo what you did in `cart.js`, and leave the rest." Or open the file and change it yourself: see [Files](files.md).

If you know git, `git checkout HEAD -- cart.js` in a terminal takes a file back to its last commit. What wasn't committed in it is gone for good.

## Projects without GitHub or git

| Your project | What you get |
| --- | --- |
| On GitHub | Everything on this page, and [pull requests](pull-requests.md) |
| Uses git, but not on GitHub | The changes, to read. They stay on your Mac |
| Doesn't use git | Only **All files**. The chat still shows what each answer changed |

To start using git, ask your AI: "Put this project on GitHub, as a private repository."

## Good to know

- Files a program wrote, like lock files, and files with more than 1,500 changed lines wait behind **Show it**. The page stays fast that way.
- Pictures show as pictures. Other files that aren't text only say so.
- Your home folder, your Desktop, Documents and Downloads don't count as projects, so the list stays empty there. Put your work in a folder of its own.
- The panel is open or closed for each browser profile on its own.
- Reading changes never touches your files.
