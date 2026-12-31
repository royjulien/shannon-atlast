---
title: Sessions
description: Start a chat, read its circle, name it, group it, get told when it's done, and find it back after you quit.
---

A session is one chat with an AI, or one terminal. You can have as many as you like, and they all go on working while you look at another one.

## Start one

| You want | Do this |
| --- | --- |
| A chat in the project you're in | Click **New session**, or press `⇧⌘N` |
| A chat in another project | Point at the project in the sidebar and click `+` |
| A chat with another AI | Right-click that `+`, or click the model's name in the message field |
| A plain terminal in the same folder | Press `⌥⌘T` |
| A new window with a terminal | Press `⌘N` |

The `+` beside a project starts that project's AI. If the project has none of its own, it's the one beside **Start with** in **Settings › AI**. **New session** and `⇧⌘N` do the same in the project you're in. A chat outside any project starts in the same folder as the one you were in.

## Read the circle

The circle beside a chat's name says what it's doing. The colors mean the same everywhere: in the sidebar, in `⌘K`, and on the folded sidebar's tiles.

| Circle | What it means | What to do |
| --- | --- | --- |
| Orange, moving | The AI works | Nothing |
| Yellow, growing and shrinking | It needs you: a question, or a yes. In a terminal: something rang | Click it and answer |
| Blue, still | It's done, and you haven't read it yet. In a terminal: new text | Click it and read |
| Blue, turning | It answered, and something it started still runs | Read it when you like |
| Green, turning | You can talk to it. Its helpers or commands still run | Nothing |
| Grey | Nothing is going on | Nothing |

A yellow chat also moves up under **Needs you**, with its question in the sidebar. It goes back to its place once you answer.

Blue goes away when you open the chat. If you quit before you read it, it's still blue when Shannon opens again. To keep a chat blue so you come back to it, right-click it and pick **Mark as Unread**.

![What each circle means](../images/circles.webp)

## Get told when it's done

When you can't see a chat, Shannon tells you two things with a notification:

- It's done. This one makes no sound, unless you turn on a soft one: click the bell at the foot of the sidebar, then **Sound off**.
- It has a question. This one has a sound, and shows the question.

Under it are the chat's name and what you had asked. Click it to go to that chat. A chat has one notification at a time: the new one takes the place of the old.

While you're in another window of Shannon, a card at the foot of its sidebar tells you instead. The bell there lists your last 10. See [The sidebar](sidebar.md).

You get none for the chat in front of you, nor for a schedule that's done. The number on Shannon's icon in the Dock is how many chats are waiting for you.

No notifications? Turn them on in **Settings › Permissions**.

## Name it

A chat names itself after what you talk about. Want your own name?

1. Double-click it in the sidebar. Or press `⇧⌘I` in the chat.
2. Type the name and press Return.

Your name stays, even if the chat would call itself something else later. To go back, right-click it and pick **Use Automatic Name**.

To keep a chat at the top of its project, right-click it and pick **Pin to the Top of Its Project**.

## Go from one to another

- Click it in the sidebar.
- `⌘1` to `⌘8` go to the first 8 in the sidebar, from top to bottom. `⌘9` goes to the last one. Chats in a folded project don't count.
- `⇧⌘]` and `⇧⌘[` go to the next and the one before. So do `⌃Tab` and `⌃⇧Tab`.
- `⌘K`, then a few letters of its name. This finds chats in other windows too.

If you used the web page last, these number keys and arrows switch web tabs instead. Click in the chat first.

## Put chats in a group

A group holds a few chats of one project under a colored name.

1. In a chat, press `⌥⌘G`. Or right-click it and pick **Add to New Group**.
2. Type a name and pick a color.
3. Drag other chats onto the group's name.

Click the group's name to fold it, or press `⌥⌘C`. Double-click it to change its name or color, or for these:

| Choice | What it does |
| --- | --- |
| **New session in it** | Starts a chat in the group, with the project's AI. The `+` beside the group's name does the same |
| **Ungroup** | Takes the group away. The chats stay |
| **Move it to a new window** | All of it goes |
| **Close its sessions** | Closes every chat in it |

`⌃⌥←` and `⌃⌥→` move a chat up and down in its group.

## Close one, and find it back

Click the × on its row, or press `⌘W` in the chat. If the AI is working or a command runs, Shannon asks first.

Your AI keeps its conversations on your Mac, so you can get one back:

1. Press `⌘K` and type a few letters of its name, of its project or of its AI.
2. Pick it under **Earlier sessions**. It opens with everything that was said.

For the ones of one project, right-click the project and pick **Earlier Sessions…**.

Had you written something you didn't send? It's in the field again. You also find it in `⌘K`, under **Not sent yet**.

Closed a whole window by mistake? **File › Reopen Closed Window** brings it back with its chats. It remembers the last 10.

Close the last chat, and the window stays with your web tabs. It says **No sessions in this window**, with a button to start one.

## After you quit

Open Shannon again, and your windows, chats and web pages are where you left them. The chats on the screen come back first, and the others follow. Each AI remembers the whole conversation.

Don't want that? Turn off **Pick up where you left off** in **Settings › General**. Your chats are still listed. A bar above each one says what was running, with **Resume** and **Not now**. **File › Resume All Sessions** starts them all.

What doesn't come back:

- An answer that was still being written when you quit. Ask again.
- Programs you ran in a terminal, like a dev server. Start them again.
- A chat whose AI had stopped, for example with `/exit`. It has a bar with **Continue**.

## Quit without losing anything

Hold `⌘Q`, or press it twice. One press only shows a reminder, so a slip doesn't close everything. Turn this off with **Shannon › Warn Before Quitting (⌘Q)**.

If an AI is still working, Shannon asks before it quits.

For a long job, your Mac stays awake while an AI works. **Settings › General** has the choice beside **Keep this Mac awake**. [Long tasks](../ai/long-tasks.md) explains it.

## Good to know

- Shannon must be open for your AIs to work. Closing a window or quitting stops the chats in it.
- `⌃←` and `⌃→` are in the menu for moving in a group too, but your Mac often keeps those keys for switching desktops.
- A chat in no project has no account set for it. If you have several browser profiles, you're asked which one it should use the first time it opens a website.
- `⇧⌘T` reopens web tabs, not chats.
