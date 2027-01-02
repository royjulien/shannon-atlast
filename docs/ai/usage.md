---
title: How full, how much
description: See how full a chat's memory is, what fills it, and how much of your plan you have used.
---

Two things can run out. A chat's memory fills up as it gets longer. Your plan has limits for a few hours and for the week. Shannon shows both.

## The ring: how full this chat is

An AI can only keep so much in mind at once. The ring in the message field shows how much of that this chat uses. Rest the pointer on it to see the percent. It turns red at 90%.

Click it for the **This session** card. **Memory used** has a bar.

When it's full, nothing breaks. Your AI sums up the start of the chat and goes on. The line **Earlier messages summed up** shows where, but not when Claude did it by itself. It may forget small things you said early on, so repeat what matters.

### Make room yourself

In a Claude chat, type:

| Type | What it does |
| --- | --- |
| `/compact` | Sums up the chat now |
| `/clear` | Starts over, with nothing in mind |

For a new subject, start a new chat. It's nearly empty.

## What fills it

Click **What fills it** in the card. Each line has its share:

| Line | What it is |
| --- | --- |
| **This conversation** | What you both wrote, and what its tools found |
| **How Claude works, and its tools** | What Claude Code always tells Claude |
| **Connected tools** | Other apps Claude can use |
| **Memory files** | Notes Claude reads at the start, like `CLAUDE.md` |
| **Skills** | What you taught it |
| **Kept free to sum up** | Room Claude keeps to write its summary |
| **Free** | What's left |

Click **Connected tools**, **Memory files** or **Skills** to see which one takes the most. A line that ends with "when needed" takes no room until Claude uses it.

Asking for this costs nothing.

The list is made for Claude. For Codex, Grok and Antigravity, look only at the percent, and take it as a guess: Shannon doesn't know how much their models can hold.

### This session so far

Under the list are the totals of this chat: how much Claude wrote and read, how many messages you sent, how long the last answer took, and when the chat started. The amounts are in tokens. A token is a piece of a word.

## Your plan's limits

A line under the message field, at the right, says how much of your plan is used:

| The line says | It means |
| --- | --- |
| 12% used · resets in 3 days | All is well. That's your week's limit, and when it starts over: in days, then hours, then hours and minutes for the last three hours |
| 82% of 5-hour limit used · resets in 2h 10m | Another limit than the week's is close, so the line names it |
| 60% used · resets in 4 days · at this pace, runs out Friday | You use it faster than the week goes by |
| Weekly limit reached · resets in 5 hours | Your AI stops until then |
| Past the weekly limit · now on paid credits | You go on, and it costs extra |

The line is gray. It turns yellow when a limit gets close, and red when you're nearly there.

### See all your limits

Click the line. You see:

- Your plan, and the email of its account.
- A bar for each limit, and when it starts over.
- If you'll make it through the week. For example: **At this pace you're good for the week.**
- **Paid credits**: if you pay extra past a limit, and how much this month. **Change paid credits** opens the company's page for them.
- When Shannon last looked.
- A button that opens the company's page, to move to another plan. See [See and change your plan](which-ai.md#see-and-change-your-plan).

The same window opens with **Change plan** in **Settings › AI**.

If paid credits are off, your AI stops at the limit and nothing extra is charged. If they're on, it goes on and you pay.

### Which AIs show it

Claude and Codex, signed in with a plan. For Grok, click **Change plan** next to it in **Settings › AI**. Antigravity doesn't tell Shannon: type `/usage` in its terminal. With a key there's no limit to show: you pay for what you use.

Shannon asks Claude's app for the numbers after an answer, about every 5 minutes during a long one, and about every 15 minutes while Shannon is in front. That sends no message and costs nothing. Codex's numbers come with its answers.

To hide the line, go to **Settings › Chat** and turn off **Show how much of your plan is used**.

## When you reach a limit

- Wait until it starts over. Your chat stays where it is.
- Or go on with another AI, in the same project. See [When you hit your limit](../recipes/switch-at-the-limit.md).

## Good to know

- One of Claude's models can have a weekly limit of its own. It counts only in a chat that uses that model.
- The pace shows only after a day of the week has gone by and you've used 20%. Before that, it would be a guess.
- You can also type `/usage` in a Claude chat to see your limits.
