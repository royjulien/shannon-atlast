---
title: Files
description: Browse the project's files, open one from the chat, and change it beside your AI, with colors, line numbers and find.
---

When your AI names a file, you can open it with a click, read it and change it, without leaving the chat. You can also look through all of the project's files.

## Open a file from the chat

File names in your AI's answers are links. Click one, like `Sources/App.swift` or just `App.swift`. If the name ends in a line number, like `App.swift:12`, the file opens at that line.

What a click does depends on the file:

| File | A click |
| --- | --- |
| Text and code | Opens it below the chat, ready to edit |
| A web page (`.html`) | Opens it in the browser. **✎ Edit** next to the name opens its code |
| A picture, PDF, video, song or Word file | Opens it in its own app |
| A `.zip`, `.dmg` or other package | Copies it to your downloads folder and shows it in the Finder |
| A folder | Opens it in the Finder |
| An app, or a file that can run a program, like `.command` | Asks you first, then opens it |

`⌘`-click opens a text file in its own app instead.

Right-click the name for all the ways: **Open Below**, **Open in Browser**, **Edit in Shannon**, **Show in Finder**, **Save a Copy to Downloads** and **Copy Path**. You only see the ones that fit the file.

## Change a file

1. Click the file. It opens in a pane below the chat.
2. Type.
3. Press `⌘S`, or **Save** at the top.

A yellow dot shows at the top of the file until you save. Your AI sees the file as it's saved, so save before you ask about it.

The editor gives you:

- colors for the code, by language
- line numbers
- `⌘F` to find, `⌘Z` to undo, `⇧⌘Z` to redo
- the Tab key that uses what the file already uses, tabs or spaces
- a new line that starts as far in as the one above

It doesn't fix your spelling or change your quotes, so code stays as you typed it.

The next file you open takes the same pane. If you have unsaved changes there, it gets a pane of its own.

![Change a file under the chat](../images/editor.webp)

## When your AI changes the same file

If you haven't changed anything, the open file shows the new version by itself.

If you have unsaved changes, you see **Changed on disk**. Then you pick:

- **Reload** takes the new version. Your unsaved changes are gone.
- **Save** keeps yours, and writes over the new version.

## Close a file

Click in the file and press `⌘W`, or press the × at the top of its pane. If you have unsaved changes, Shannon asks: **Save**, **Don’t save** or **Cancel**.

Open files come back when you open Shannon again. Changes you didn't save don't.

## Look through all the files

1. Press `⌃⌘S` for the right panel.
2. Pick **All files**.
3. Click a folder to open it. Click a file to read it beside the chat.

Files that changed say "changed", "new" or "moved".

To find one, press the magnifying glass and type a part of its name in **Find a file**.

The file opens to read, not to change. To edit it, open the dots at the top and pick **Edit Beside the Chat**. Right-click any file in the list for the same choice, or to open it in its app, show it in the Finder or copy its path.

## Good to know

- A link in a chat that opens another app asks you first, and names the app. Email addresses and phone numbers open right away.
- The editor opens text files up to 4 MB. It says **Can’t be changed** for a bigger one.
- For a very long file, the colors stop. Everything else still works.
- **All files** doesn't show what your project's `.gitignore` hides. In a folder without git, it shows the first 3,000 files, and leaves out hidden ones.
- A name in the chat is only a link if the file is there, in the folder your AI works in.
- It's an editor for quick changes. It doesn't check your code or finish your words. For long work, open the file in your usual code editor from the same menus.
