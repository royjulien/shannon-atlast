---
title: The sidebar
description: Your projects and chats, down the left of the window. What each part does, how to fold it, move things and right-click.
---

The sidebar is the list down the left of the window. It shows every project and chat in this window, and what each AI is doing right now.

## What's in it, from top to bottom

| Part | What it does |
| --- | --- |
| **New session** | Starts a chat in the project you're in. `⇧⌘N` does the same |
| **Search** | Finds a chat, a tab, a site or a command. `⌘K` does the same. See [Search](search.md) |
| **Needs you** | Chats with a question for you, with the question under the name. They're here only while they wait |
| Your projects | Each with its chats under its name. See [Projects](projects.md) |
| **Other sessions** | Chats that are in no project |
| **Scheduled** | What your scheduled jobs did, folded into one line. Open, it has one row for each job. A project's own jobs are listed under that project |
| **New project** | Picks a folder and makes a project of it |
| **Library**, **Videos**, **Design**, **Scheduled**, **Plugins** | Five pages that open where the chat was. See [Library](../places/library.md), [Videos](../places/videos.md), [Design](../places/design.md), [Scheduled](../places/scheduled.md) and [Plugins](../places/plugins.md) |
| Your name, the bell and the settings button | Your Claude account, your last notifications, and **Settings** |

A chat in another window can be done or have a question too. Then the picture of that window's profile shows near the foot.

It also tells you, like a notification: a card opens from the picture, with the chat's name and what it asks. After about 6 seconds the card folds back, and the picture pulses until you've noticed. Rest the pointer on the picture to open the card again.

- **Open chat** goes to that chat.
- A click anywhere else on the card, or on the picture, opens your notifications.

## See your last notifications

Click the bell beside **Settings**, at the foot of the sidebar. The list has your last 10 notifications, from every profile. Five show, and you scroll to the others.

- They're grouped by profile, then by project. Each project has its own color, the one you pick in its editor.
- What needs you comes first. What you've read is gray.
- Click one to go to its chat.
- **Sound off** means a chat that's done makes no sound. Click it for a soft one: it then says **Sound on**, and plays it once so you hear it.

Press `Esc`, or click beside the list, to close it. A schedule that's done isn't in it, because some run every few minutes. See [Scheduled](../places/scheduled.md).

![The sidebar, with one chat that needs you](../images/sidebar.webp)

## Read a row

Each chat has one row: its circle and its name.

- The circle says what the chat is doing. Orange works, yellow needs you, blue is done, grey is quiet. [Sessions](sessions.md) has them all.
- A logo inside the circle shows which AI it is, when it isn't the one your new sessions start with. You pick that one in **Settings › AI**, next to **Start with**.
- A pin means it stays at the top of its project.
- Small dots mean the chat is [split](split.md), one dot for each pane.
- Rest the pointer on a row to see what you last asked, and its folder.

Click a row to open the chat. Double-click it to rename it. Point at it and click the × to close it.

Click a project's name to fold it. Folded, it shows one circle for all of its chats: yellow when one needs you, else orange while any of them works, and blue once they're done and there's something to read.

## Fold the sidebar

Any of these folds it, and opens it again:

- The sidebar button at the start of the window's top row.
- A double click on the sidebar's edge.
- Dragging that edge far to the left.

Folded, each project is a small tile with 2 letters of its name. The circle in its corner is one for all of its chats, like a folded project's: yellow, then orange, then blue. Rest the pointer on a tile for the list of its chats. Click it to go straight back to the chat you were last on in that project. The tile with a number is for chats in no project. The four pages are the icons at the bottom: rest the pointer on one to see its name.

Each browser profile remembers its own sidebar: folded or open, and how wide.

## Make it bigger or smaller

- Drag its edge to make it wider.
- Point at it and press `⌘+` or `⌘-` to change the size of everything in it. `⌘0` goes back.
- Turn on **Smaller rows** in **Settings › Appearance** to fit more in.

## Move things by dragging

| Drag | Onto | What happens |
| --- | --- | --- |
| A chat | Another place in the list | It moves there. The rows make room to show where |
| A chat | A project, or its tile | It joins that project |
| A chat | A group's name | It joins the group |
| A chat | **Drop here to take it out of its project** | It's in no project |
| A chat or a group | The desktop | It gets a window of its own |
| A chat or a group | The sidebar of another window | It moves to that window |
| A project, by its name | Another place in the list | The project moves, with all its chats |

## Right-click menus

On a chat:

| Choice | What it does |
| --- | --- |
| **Mark as Unread** | Turns the circle blue, as if it had just finished, so you come back to it |
| **Pin to the Top of Its Project** | Keeps it first |
| **Unlink Its Page** | Lets go of the web page it's [kept together](views.md#keep-a-chat-and-its-page-together) with |
| **Rename…**, **Use Automatic Name** | Your own name, or the one it gives itself |
| **Add to New Group**, **Add to Group**, **Remove from Group** | See [Groups](sessions.md#put-chats-in-a-group) |
| **Move to Project** | Another project, or **No Project** |
| **Browser Profile** | Which website accounts this chat uses, if it's not its project's |
| **Split Right**, **Split Down** | A second pane beside it or under it |
| **Open in a New Window** | Moves it to a window of its own |
| **Close Session**, **Close Other Sessions** | Closes this one, or all the others in the window |

On a project, or behind its three dots: new chats with any of your AIs, its start buttons, **Edit Project…**, **Browser Profile**, **Show in Finder**, **Move Up**, **Move Down** and **Delete Project…**. [Projects](projects.md) explains them.

On **New session**: **New Session**, **New Web Tab** and **New Routine…**.

A double click on the empty space under your projects opens a new terminal.

## Put your chats at the top instead

Like a row of tabs better? Turn off **On the left** in **Settings › Appearance**, or pick **View › Sessions on the Left**.

The sidebar goes, and your chats sit in a row above the chat. The settings button moves to the right end of the top row. The five pages are in the **View** menu and in `⌘K`.

## The panel on the right

The button at the right end of the top row opens a second panel, on the right. It's about the project you're in: its pull requests, and its files and what changed in them. `⌃⌘S` opens and closes it. You can also drag the window's right edge, or double-click it.

Each browser profile remembers whether the panel is open. [What changed](../code/changes.md) and [Files](../code/files.md) go through what's in it.

## Good to know

- After your AIs have finished 3 jobs, a small card at the foot asks for a star on GitHub. **Star** adds it if GitHub's `gh` is signed in on your Mac, or else opens the page. Press **Not now** and it asks once more, 2 weeks later at the earliest, and then never again.
- A window shows the projects of its own browser profile, and those with a chat in it. A project that isn't in the list belongs to another profile. Go to that profile, or find its chats with `⌘K`.
- In a narrow window the sidebar folds by itself. Its button opens it over the page.
- Your name at the foot is your Claude account. Your other AIs are in **Settings › AI**.
- To rename a project, use **Edit Project…**.
