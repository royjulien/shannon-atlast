---
title: Model, effort and permissions
description: Pick which model answers, how hard it thinks, and what it may do without asking you.
---

The message field shows which model answers and at which effort, from the moment a chat starts. Click them, or the ring next to them. A card opens: **This session**. Everything about how this chat answers is there. Close it with `esc`, the ×, or a click next to it.

![Everything about this chat, in one card](../images/session.webp)

## Change the model

Open the **Model** list and pick one.

For Claude, Shannon lists each version by name, the newest first:

| Family | What it's for |
| --- | --- |
| Fable | **Claude's most capable** |
| Opus | **Deep work** |
| Sonnet | **Fast and capable** |
| Haiku | **Fastest** |

For Codex, Grok and Antigravity, the list comes from their app, for your account. It can take a moment to show.

You can also type it. In a Claude chat, type `/model` and a space, then pick.

## Change the effort

Effort is how long the AI thinks before it answers. Click a dot, from least on the left to most on the right. More effort takes longer.

The message field shows the effort next to the model. Its color gets warmer as it goes up, from grey at **Low** to violet, pink and orange together at **Max**.

Claude has **Low**, **Medium**, **High**, **Extra high** and **Max**. Some models have fewer. Codex, Grok and Antigravity models have their own. A model without any shows no dots.

In a Claude chat, you can type `/effort` too.

## Choose what it may do alone

**Permissions** says when your AI must ask you first. Each AI has its own choices, the most careful at the top.

### Claude

| Pick | What happens |
| --- | --- |
| **Ask first** | Asks before it edits files or runs commands |
| **Accept edits** | Edits files on its own; asks before commands |
| **Plan first** | Reads and makes a plan; changes nothing |
| **Auto** | Goes ahead with what's safe; asks about the rest |
| **Never ask** | Does everything without asking |

### Codex

| Pick | What happens |
| --- | --- |
| **Read only** | Reads your files; asks before any change |
| **Ask first** | Works in this folder; asks before going outside it |
| **Approve for me** | A reviewer approves what's safe; asks about the rest |
| **Full access** | Edits anything and uses the internet without asking |

### Grok

| Pick | What happens |
| --- | --- |
| **Ask first** | Asks before it edits files or runs commands |
| **Auto-review** | Goes ahead with what's safe; asks about the rest |
| **Always approve** | Does everything without asking |

### Antigravity

| Pick | What happens |
| --- | --- |
| **Ask first** | Edits files in this folder; asks before commands |
| **Accept edits** | Edits files on its own; asks before commands |
| **Plan first** | Reads and makes a plan; changes nothing |

There's no **Never ask** for Antigravity. And even with **Ask first**, it changes files in the project's folder without asking. Pick **Plan first** if you want to look before anything changes.

### Gemini

Only if you still use [Gemini](which-ai.md#gemini).


| Pick | What happens |
| --- | --- |
| **Ask first** | Asks before it edits files or runs commands |
| **Accept edits** | Edits files on its own; asks before commands |
| **Plan first** | Reads and makes a plan; changes nothing |
| **Never ask** | Does everything without asking |

**Never ask**, **Full access** and **Always approve** are red. With them, nobody checks before a file is deleted or a command runs. A red line under the message field reminds you: "Claude never asks before acting". While an AI only plans, a gray line says that it changes nothing yet.

## When a change starts to count

| You change | Your AI is idle | Your AI is working |
| --- | --- | --- |
| Model or effort | Right away, for your next message | When this answer is done |
| Permissions, Claude and Antigravity | Right away | Right away, unless it's asking you something |
| Permissions, Codex and Grok | Right away | When this answer is done |

While a change waits, the card says that the AI switches as soon as it's done with this answer. The new model remembers the whole chat.

## Switch to another AI

Open the **AI** list in the same card. Another AI starts a new chat in the same project. This chat stays as it is.

The new AI doesn't see what you wrote here. Tell it in a few words, or ask your first AI for a summary and paste that.

If the AI isn't set up yet, **Settings › AI** opens. See [Which AI](which-ai.md).

## Good to know

- Your pick is for this chat only. Other chats keep theirs.
- The AI has to be running in the chat. If it isn't, the card asks you to start it first.
- Some choices aren't in every session. If one isn't, such as **Never ask**, the card says so and nothing changes.
- There's no switch for Claude's fast mode in this card.
- The rest of the card, **Memory used** and your limits, is in [How full, how much](usage.md).
