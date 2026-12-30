---
title: Scheduled
description: Routines are jobs your AI does by itself, every hour, day or week. Make one, watch it, pause it, and see what it did.
---

Some jobs come back every day: look at the new orders, read the news, check that your site is up. Write the job down once as a routine. Shannon starts it on time, in your browser, signed in as you.

## Make a routine

1. Click **Scheduled** at the foot of the sidebar. Or pick **File › New Routine…** and go to step 3.
2. Press **New routine**.
3. Fill in the form.
4. Press **Add routine**.

| In the form | What to put |
| --- | --- |
| **Name** | A short name. Its session gets this name too |
| **AI** | Which AI does it. This only shows if you use more than one |
| **What should Claude do?** | The whole job, in your own words |
| **Project** | Where it works. **None** means your home folder |
| **Profile** | Which browser profile it runs in. This only shows if you have more than one |
| **Repeat** | **Every hour**, **Every day**, **Weekdays** or **Every week**, and the time |
| **Show it in the sidebar** | On: it's on the left, in its project. Off: it's only on the **Scheduled** page, and comes up when it needs you |

Under **Repeat**, a line tells you when the first run is.

Write the job so that someone who knows nothing about it could do it. Each run starts fresh. It doesn't remember your other chats, or the run before.

![What, where and how often](../images/routine.webp)

## Or ask in a chat

Say it: `Every weekday at 8, look at last night's orders and tell me which to send first`.

Your AI writes the routine, and Shannon asks you first: **Add a routine for Claude?** You see the name, the times, the project and the whole job. Press **Add Routine** if it's right.

The routine goes in the project of that chat, and runs in that chat's browser profile. Claude does the runs, whichever AI you asked. To give the runs to another AI, change it after. Gemini can't make routines, because it can't use Shannon's tools yet.

## See what it did

Each routine is one session, however often it runs. You find it on the left, in its project, under **Scheduled**. That row is folded: click it to see your routines, one row each. A blue circle means there's something new to read.

Click a routine's row. You see its latest run, like any chat. Above it are the earlier runs, a line each, with the time and how it ended:

- Click a line to read that run right there.
- Press **Open as a chat** under it to go on with that run, in a session of its own.
- The last 5 show. A link beside their number brings the ones before, up to 100. Older ones are in [Search](../window/search.md).

You can answer the latest run and go on with it.

- A run that's done sends no notification, since some run every few minutes. Its circle turns blue.
- A run that needs you moves up to **Needs you**, and you do get a notification: it waits for your answer.
- A run that still works, needs you, is on your screen, or has a message you haven't sent keeps its own session beside the new one. A number after the routine's name says so: click it to see them.
- The × on a routine's row closes its session. Its runs are still in [Search](../window/search.md), like any chat.
- A run is listed in a window of its own profile, never in another profile's. If that profile has no window open, one opens behind what you're doing.
- A run never takes you away from what you're doing.

## Hide one from the sidebar

Right-click a routine in the sidebar and pick **Hide from the Sidebar**. To hide all of a project's routines, right-click the **Scheduled** line in that project.

A hidden routine still runs on time. It's no longer listed in its project, and never turns the project blue. If a run needs you, it still comes up under **Needs you**.

You find it on the **Scheduled** page, with its last run. Right-click it there and pick **Show in the Sidebar** to bring it back.

## Run, pause, change or remove one

Open **Scheduled**. Right-click a routine, or press the `⋯` button on its row.

| Pick | What happens |
| --- | --- |
| **Run Now** | It runs right away. Its usual time stays |
| **Go to Its Last Run** | Opens its session, at the last run |
| **Pause** | It stops running until you pick **Turn Back On** |
| **Hide from the Sidebar** | It keeps running, but only shows here. **Show in the Sidebar** brings it back |
| **Change…** | Opens the form again. A click on the row does the same |
| **Delete…** | It's gone. Its session stays |

You can also ask in a chat: `Pause the morning check`, `Run it at 9 instead`, or `Delete the old one`. Shannon asks you before anything changes.

Each row also says how it's going: when it runs next, **Running now**, **Paused**, or **Didn’t run**. Point at **Didn’t run** to see why.

## When it runs

A routine runs while Shannon is open. It doesn't matter which app is in front.

- If Shannon was closed, or your Mac was asleep, the missed run starts when you're back. It runs once, not once for each time it missed.
- If you paused it, nothing is made up later. It goes on from the next time.
- Changed the time? It counts from the new one.
- A run can start up to half a minute late.

## Let it run at night

A sleeping Mac runs nothing. To have a job done at 4 in the morning:

1. Open **Settings › General**.
2. Set **Keep this Mac awake** to **Always**.
3. Leave the lid open and the Mac plugged in.

The screen still turns off. **While AI works** isn't enough here: it keeps the Mac awake during a job, but it doesn't wake it for one. More in [Long tasks](../ai/long-tasks.md).

## What a run may do without you

A run has the same rights as a chat you start yourself in that project. When it wants to do something it must ask for, it stops and waits for you.

So a job that should finish alone needs its permissions up front:

- Run it once with **Run Now** while you're there. When it asks, pick the answer that says always. Next time it won't ask that again.
- Or give the project a Claude start button that allows more. Routines start Claude the same way that button does: see [Projects](../window/projects.md).

In the browser it's signed in as the routine's profile: see [The right account](../web-for-ai/right-account.md). If a site signed you out, the run asks you to sign in and waits.

## Claude's own cloud tasks

Claude Code has a schedule of its own: you type `/schedule` in a chat. Those tasks run on Anthropic's computers, even with your Mac off. But they can't use Shannon's browser or your sign-ins.

You see them under **On Claude’s servers**, with their times. Click one to change it on claude.ai. Shannon shows them as they were in your chats, so a change you make on claude.ai doesn't show here.

## Good to know

- Nothing runs while Shannon is closed.
- There's no "every 15 minutes", no "once a month", and no one-time run.
- If the project is gone, its folder is gone, or the AI isn't signed in, the row says **Didn’t run** with the reason.
- Each run counts toward your plan, like a chat you start yourself.
- Want a job to copy? See [A morning check](../recipes/morning-check.md).
