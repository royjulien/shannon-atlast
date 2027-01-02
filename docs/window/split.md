---
title: Split a session, use more windows
description: Two or more chats or terminals side by side in one session, and as many windows as you want. How to split, move and close.
---

Split a session to see two things at once: a chat and a terminal, or two chats. Each part is called a pane. For more room, give a session a window of its own.

## Split

| Where the new pane goes | How |
| --- | --- |
| To the right | `⌘D`, or **File › Split Pane Right** |
| Below | `⇧⌘D`, or **File › Split Pane Down** |
| To the left, or above | **Split Pane Left** and **Split Pane Up** in the **Pane** menu |

The three dots at the top of a chat have the same choices, and so does a right-click on the chat in the sidebar.

The new pane is a terminal in the same folder. Use it for a dev server, or type `claude` to start a second chat there. You can split a pane again, as often as it fits.

A command you start with **Run in terminal** in a chat opens a pane below by itself. See [Run commands](../ai/run-commands.md).

![One session in 3 panes: a chat and 2 terminals](../images/panes.webp)

## Move between panes

- Click in one.
- `⌥⌘←`, `⌥⌘→`, `⌥⌘↑` and `⌥⌘↓` go to the pane on that side.
- `⌘]` and `⌘[` go to the next one and the one before. On a web page these mean forward and back, so click in a pane first.

The pane you're in has a line under its header. A pane that needs you has a yellow one.

## Change the sizes

Drag the line between two panes. Double-click it to make both the same size.

A pane that opens below takes 30% of the height. Pick 20%, 40% or 50% beside **Height of the lower pane** in **Settings › Chat**.

## Close a pane

Press `⌘W`, or click the × in its header. The rest of the session stays. In a terminal you can also type `exit`.

If an AI is working there, or a command runs, Shannon asks first.

## In the sidebar

A split session is still one row. It has one small dot for each pane. Its circle shows the pane that needs you most, and its name is the name of the pane you used last.

Each pane counts on its own. If two chats in one session finish, each one tells you.

## Use more windows

Put one project on each screen, or one account in each window.

| You want | Do this |
| --- | --- |
| A new window | `⌘N` |
| A chat in a window of its own | Drag it from the sidebar onto the desktop. Or right-click it and pick **Open in a New Window** |
| A group in a window of its own | Drag its name onto the desktop. Or right-click it and pick **Move Group to New Window** |
| To move a chat to another window | Drag it into that window's sidebar |
| The next window | `` ⌘` ``, and `` ⇧⌘` `` for the one before |
| Another browser profile in its own window | See [Profiles](../browser/profiles.md) |
| A web tab in its own window | Drag it out of the row of tabs. See [the browser](../browser/basics.md) |

A chat goes on working while you move it.

## What's kept

Your panes, their sizes and their folders come back when you open Shannon again, and so do the chats in them. So do your windows, in the same places, with the one you used last in front.

A program that ran in a terminal pane doesn't come back. The terminal opens in its folder, and you start the program again.

## Good to know

- You can't drag a pane to another place, or turn a pane into its own session. Close it and split again on the other side.
- A window's only chat can't get a window of its own. It has one already.
- A split is inside the chat's half. To see a chat beside a web page, use [Side by side](views.md#side-by-side).
- Files you open for editing are panes too. See [Files](../code/files.md).
