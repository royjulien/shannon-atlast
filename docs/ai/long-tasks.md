---
title: Long tasks
description: Let your AI work through the night, quit without losing your chats, and pick up where you were.
---

Some jobs take an hour, or all night. Give your AI the job, leave your Mac on, and look at it in the morning.

## Leave it working overnight

1. Give your AI the whole job in one message. Say what "done" means.
2. Choose what it may do alone, so it doesn't stop at 1 AM to ask you. See [Model, effort and permissions](model-and-effort.md).
3. Leave the lid open. Plug your Mac in if you can.
4. Go to bed. The screen turns off, the work goes on.

In the morning, chats that are done have a blue circle. A chat that got stuck on a question is under **Needs you**.

To have the work done on another computer than yours, see [Work in the cloud](cloud.md).

For a job you want every day or every week, use [Scheduled](../places/scheduled.md).

## Keep your Mac awake

A Mac that goes to sleep stops everything. Shannon keeps it awake while an AI works. You set nothing up.

To change it, go to **Settings › General** and look for **Keep this Mac awake**:

| Pick | What it does |
| --- | --- |
| **While AI works** | Awake while a chat or a command works. This is how it comes |
| **Always** | Awake as long as Shannon is open. Good for scheduled jobs at night. Uses more battery |
| **Never** | Your Mac sleeps as usual, and work stops until it wakes |

The line under it says if your Mac is held awake now, and by what: "Awake now: 3 chats are working."

What counts as work:

- An AI that's answering, in any chat.
- Agents and commands Claude left at work.
- A command you started with **Run in terminal**.
- A Claude chat that wakes itself up later, as with `/loop`.

What doesn't: a chat that waits for your answer, a server that only runs, a command that [looks stuck](helpers.md), or a plain terminal. About 2 minutes after the last work ends, your Mac can sleep again.

It works on battery too. Two things still put your Mac to sleep: closing the lid, and an empty battery.

## Play a game while they work

Your AIs can go on while you play. When a game or another heavy app is in front, Shannon makes your AIs use the Mac's slower, power-saving cores, called efficiency cores. The game keeps the fast ones.

- Nothing stops. Your AIs, the commands they run and the pages they have open only take longer.
- It starts about 15 seconds after the game gets busy. Come back to Shannon, and all goes at full speed again at once. When the game ends, that takes up to 20 seconds.
- A page of theirs that you can see, as in a window you watch, isn't slowed down.
- A game on a web page inside Shannon doesn't count. It has to be another app.

You set nothing up. To turn it off, go to **Settings › General** and turn off **Make room for games**.

Turn it off when your AI works in the heavy app itself, like Claude in Blender. Otherwise it gets slower just when you want it fast.

Shannon knows a heavy app by how busy it keeps the graphics chip. On a Mac with an Intel chip it can't tell, so nothing changes there.

## Quit

Hold `⌘Q` until the ring is full, or press it twice. Pressed once, Shannon only says **Hold ⌘Q to quit**. So you can't quit by mistake when you wanted `⌘W`.

- To quit with one press, turn off **Shannon › Warn Before Quitting (⌘Q)**.
- **Quit** in the menu or in the Dock needs no holding.

If an AI is still working, a command still runs, or a file isn't saved, Shannon asks first and says what would stop.

## Your chats come back

Quit, restart your Mac, or have a crash. When you open Shannon again, you get back:

- your windows, in the same places,
- your chats, each going on from where it was,
- your web tabs.

This works for Claude, Codex, Grok and Antigravity. The chats you see come first, the others follow in the background. A chat you click goes next.

An answer that was cut off doesn't go on by itself. Open the chat and write "continue".

### Bring them back yourself

Do you want to choose? Go to **Settings › General** and turn off **Pick up where you left off**. It's also **File › Resume Sessions on Launch**.

Each chat then has a bar that says what was running here. Click **Resume** to go on, or **Not now** to forget it and have a plain terminal. **File › Resume All Sessions** brings them all back at once.

### If an AI stops

An AI can stop by itself, for example when you're signed out of it, or because you typed `/exit`. A bar above the chat then says so, and that your conversation is saved. Click **Continue** to go on with it. If you hadn't written anything yet, the button is called Start and the AI's name, and opens a new chat. The bar is still there after you quit Shannon.

**Not now** makes it a plain terminal. The conversation stays in `⌘K`, under **Earlier sessions**.

## If you're signed out in the middle

Claude's sign-in ends after about 4 weeks. If that happens while chats work, sign in again and click **Continue**. The chats that got no answer go on. See [Which AI](which-ai.md).

## Good to know

- Programs don't come back, only chats. Start your servers again after you reopen Shannon. To keep one running while Shannon is closed, use [tmux](terminal.md).
- Agents that were at work stop when you quit. Ask Claude to start them again.
- Shannon has to be open for work to go on. Closing a window stops the chats in it. Hide Shannon with `⌘H` instead.
- A long job can reach your plan's limit. See [How full, how much](usage.md).
