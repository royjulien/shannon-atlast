---
title: Agents and commands at work
description: See what Claude started on the side, look inside each one, and know when it's all done.
---

For a big job, Claude gets help. It starts agents, which are other Claudes that each do one part. It leaves commands running, like a website it's building. Shannon lists them all, so you know what goes on. Claude only.

![3 agents at work, each with what it does now](../images/agents.webp)

## The list

A card sits at the end of the chat while something works. Its title says how many: "2 agents and 1 command". Next to it: "2 working, 1 done".

Each row has its name, what it does right now, and for how long. When it's done, the row says what it came back with.

| Mark | Meaning |
| --- | --- |
| Orange circle | At work, and the chat waits for it |
| Green circle | At work beside the chat. You can go on talking |
| ✓ | Done |
| ✗ | Failed |
| Clock | Planned, not started |

With more than 7, you see 6, the ones at work first. A button shows them all.

The card goes away once everything is done and Claude has answered.

## Look inside

Click an agent. You see the job it got, each step, and what it wrote. It follows along while the agent works. It also says which model it uses and how long it took.

Click a command to see what it is, how it's going, and the end of what it printed. **Open all of it** opens the whole text.

Claude can also start a workflow, which runs agents of its own, or a monitor, which waits for something to happen. Those have a row too, but you can't open them.

## The green circle

Sometimes Claude has answered, but what it started still runs. The chat then has a green circle that turns slowly, in the sidebar too.

- The chat is free. Write your next message.
- When an agent is done, Claude hears it and goes on by itself. You see a line that says it finished. Several at once are one line, like "3 agents finished". Rest the pointer on it to see which.
- Your Mac stays awake for it. A server alone, like a website you're previewing, doesn't count, and neither does a command that looks stuck. See [Long tasks](long-tasks.md).

## Stop one

- A command: click the square on its row *(next version)*. All of it stops, with everything it started. Commands an agent left running are in the list too.
- Or ask: "Stop the dev server." Claude does it.
- Type `/tasks` to see Claude's own list, and stop one there.

`esc` and the square button stop the answer Claude is writing. To stop everything, close the chat. Shannon asks you first.

## A command that looks stuck *(next version)*

Some commands wait for something that never comes. When one has printed nothing and done nothing for 30 minutes, the chat says **This looks stuck. Stop it?**

- **Stop it** stops the command and everything it started. Claude hears about it.
- **Keep waiting** leaves it alone. Shannon doesn't ask about it again.

Shannon never stops one by itself. It doesn't ask about a server, a command that's connected to something, or one that waits for a set time. Claude's commands only.

## In the terminal

When a chat shows its [terminal](terminal.md), the same list sits under it, side by side. Click its title to fold it.

## Follow a big plan

There's a free add-on for Claude called savvy-progress. With it, Claude first writes a plan, then works through it. The card then shows more:

- the plan's name and a bar,
- where it is, like "Tasks 3/8" or "Review 7/8",
- the tasks that wait, and which step they wait for,
- the step each agent is at, like "step 2 of 5".

To get it, type these in a Claude chat, one after the other:

```
/plugin marketplace add johnnyvizz/claude-kit
/plugin install savvy-progress@claude-kit
```

Then start a new chat. The × on the card says **Hide the plan**. It hides it until the next one. A plan is still there after you restart Shannon.

## Hide the list

Go to **Settings › Chat** and turn off **Show agents**. You then see one line with a green circle instead.

## Good to know

- ChatGPT, Grok and Gemini can start helpers too, but Shannon doesn't list them.
- If you quit Shannon, agents and commands stop. Claude's chat comes back, they don't.
- The steps of an old agent may be gone from your Mac. Then it says so.
