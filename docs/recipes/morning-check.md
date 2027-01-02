---
title: A check every morning
nav: A morning check
description: Your AI opens your sites at 8, reads what's new and has it ready when you sit down. A job you can copy, word for word.
---

Every morning you open the same 3 sites to see if something happened. Let your AI do it. When you sit down, there's one short answer to read.

## What you need

- A project for this, in the profile where you're signed in to those sites. See [Projects](../window/projects.md).
- Shannon open, and your Mac awake at that time. If it's asleep, the check runs when you're back.

## Step 1: Do it once by hand

Open a chat in the project and ask for the check, once:

```
Open my store's admin. Tell me yesterday's sales, the orders
that haven't been sent, and any message from a customer that
nobody answered. Change nothing. 5 lines at most.
```

Look at the answer. Too long? Missing something? Say so until it's what you want to read every day. If it asks to be allowed something, pick the answer that says always.

## Step 2: Make it a routine

In the same chat, type:

```
Do this every weekday at 8:00. Put the program that worked
in the prompt, so it's quick.
```

A card comes up: **Add a routine for Claude?** It shows the name, the time and the whole job. Read it, then press **Add Routine**.

Would you rather fill in a form? Click **Scheduled** in the sidebar, then **New routine**. Write the whole job there, because each run starts with no memory of your chats.

![What, where and how often](../images/routine.webp)

## Step 3: Try it now

1. Click **Scheduled** in the sidebar.
2. Right-click the routine and pick **Run Now**.
3. Find its run in the project, under **Scheduled**, and read it.

## Each morning

The run is in the sidebar, under **Scheduled** in its project. A dot means there's something new to read. If a site signed you out, the run is under **Needs you**: press **Show the page**, sign in, and it goes on.

You can answer it. It's a chat like any other: `Send the first 3 orders' labels to my downloads.`

## More checks to copy

- `Open our site on localhost:3000 and on the web. Click through buying something, but don't pay. Tell me what's broken.`
- `Read the new issues on our GitHub page. Group the ones about the same thing. Say which one to fix first and why.`
- `Look up the price of these 4 products at our 3 competitors. Put them in prices.csv with today's date.`
- `Go through my inbox. List the mails that wait for an answer from me, oldest first. Don't answer or delete anything.`

## Good to know

- Say what it must not do. "Change nothing" and "don't send" are worth the words.
- To have it done at 5 in the morning, the Mac must stay awake: see [Let it run at night](../places/scheduled.md#let-it-run-at-night).
- Each run uses some of your plan. Once a day is cheap. Every hour adds up.
- [Scheduled](../places/scheduled.md) has the rest: pause, change, and what a run may do alone.
