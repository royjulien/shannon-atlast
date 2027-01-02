---
title: Which AI
description: Claude, Codex, Grok and Antigravity: what each one needs, how to add it, and what works with which.
---

Shannon Atlast runs 4 AIs: Claude, Codex, Grok and Antigravity. Each one runs through its maker's own app, with the plan or the key you already have. Shannon adds nothing to the price.

You can use one, or all 4 at once, each in its own chat.

## What each one needs

| AI | Its app | A plan that works | Or a key from |
| --- | --- | --- | --- |
| Claude | Claude Code, by Anthropic | Pro, Max or Ultra | console.anthropic.com |
| Codex | Codex, by OpenAI | ChatGPT Plus, Pro or Business | platform.openai.com |
| Grok | Grok Build, by xAI | SuperGrok or X Premium+ | console.x.ai |
| Antigravity | Antigravity CLI, by Google | Your Google account | aistudio.google.com |

A plan is what you pay each month. A key is a long password that charges you for what you use. Pick one or the other.

### Antigravity

Antigravity is Google's own app for its AI. You sign in with your Google account. Which models you get, and how much you can use them, is up to Google.

![Google's warning and its question, the first time Antigravity starts](../images/antigravity.webp)

The first time, it asks if Google may use your chats, and whether you trust the folder. Nothing is picked for you. See [Antigravity's first start](questions.md#antigravitys-first-start).

Two things are different from the other AIs:

- It asks before each new kind of step in the browser, until you pick the answer that always allows it.
- It doesn't tell Shannon which plan you have, or how much is used. Type `/usage` in its terminal to see it.

### Gemini

Gemini CLI is Google's older app. Google no longer lets personal accounts use it, not even with Google AI Pro or Ultra. So Shannon only lists Gemini if you already use it there, gave it a key, or have a work account with Gemini Code Assist Standard or Enterprise. For everyone else, Google's AI is Antigravity.

Gemini can chat, run commands and answer in linked chats. It can't use the browser. If a Gemini chat asks how to sign in, paste your key right there and click **Use this key**: the chat starts again with it.

## Add an AI

1. Open **Settings › AI**. Your 4 AIs are listed under **Your AIs**.
2. Click **Install** next to the one you want. A bar shows how far it is. You need no password and no terminal.
3. Click **Sign in**. The AI's own page opens in Shannon's browser. Sign in there and come back.
4. The row says which plan you have, and the button turns into **Change plan**. With a key, it says **Ready**.

Do you have the app on your Mac already? Then Shannon uses that one. If it's signed in too, click **Use it here** and you're done.

You can also start from a chat: click the model's name in the message field, open the **AI** list, and pick **Add Another AI…**

### Use a key

Open the ⋯ menu next to the AI and pick **Use an API Key…** Paste the key and click **Save**. **Get one** opens the page where you make a key.

The key stays in a file on your Mac that only you can read. Shannon gives it to that AI's app and to nothing else. **Remove the API Key** in the same menu takes it away.

### When it doesn't work

The row says what went wrong. **Try again** starts over. The ⋯ next to it has **Copy Details**, to paste in a problem report. A sign-in can take a while; **Stop** ends it, and **Open the page** brings its page back if you closed it.

## See and change your plan

**Settings › AI** says which plan each AI runs on, and whose account it is. For example: "Max plan, ana@home.example".

1. Click **Change plan** next to the AI. A small window shows the plan, how much of it is used, and if you pay for more past a limit.
2. Do you have 2 or more [browser profiles](../browser/profiles.md)? Next to **Opens in**, pick the one where you're signed in with that same account.
3. Click the button at the bottom. It opens the company's own page: claude.ai, chatgpt.com, grok.com or Google One.
4. Pick a bigger or smaller plan there, and confirm. Nothing changes before that. Shannon never changes a plan itself.

Not every AI tells the same:

| You have | You see |
| --- | --- |
| Claude or Codex | The plan and the email |
| Grok | The plan, without an email |
| Antigravity | Only that you're signed in with your Google account |
| A team's plan | **See plan**. Its admin changes it. If Claude says that's you, the button is **Change plan** |
| A Claude plan you pay for through Apple or Google Play | **See plan**. You change it there, in your subscriptions |
| A key | **Ready**. There's no plan to change |

Shannon doesn't know what your plan costs or when it renews. The company's page does.

## Start a chat with the one you want

| For | Do this |
| --- | --- |
| Every new chat | When more than one AI is ready, pick it next to **Start with** in **Settings › AI** |
| Every new chat in one project | Give the project its own AI. See [Projects](../window/projects.md) |
| One chat | Right-click a project, then **New Session with** and the AI |
| The project you're in | Click the model's name in the message field, then pick another AI |

Another AI always opens a new chat. The old one stays. The new AI doesn't know what you said there, but it sees the same files. See [When you hit your limit](../recipes/switch-at-the-limit.md).

## What works with which

Claude gets the most. This is where the others stand.

| | Claude | Codex | Grok | Antigravity |
| --- | :---: | :---: | :---: | :---: |
| [Chat you can read](chat.md) | Yes | Yes | Yes | Yes |
| [Run a command it gives you](run-commands.md) | Yes | Yes | Yes | Yes |
| [Answer its questions in the chat](questions.md) | Yes | Yes | Yes | Yes |
| [Pick the model](model-and-effort.md) | Yes | Yes | Yes | Yes |
| [Pick the effort](model-and-effort.md) | Yes | If the model has it | If the model has it | If the model has it |
| [Pick what it may do alone](model-and-effort.md) | Yes | Yes | Yes | Yes |
| [Chat comes back after a restart](long-tasks.md) | Yes | Yes | Yes | Yes |
| [Uses Shannon's browser](../web-for-ai/how-it-works.md) | Yes | Yes | If Claude Code is on your Mac | Yes, it asks first |
| Reads a message while it works | Yes | After its answer | After its answer | After its answer |
| [How full its memory is](usage.md) | Yes | A guess | A guess | A guess |
| [How much of your plan is used](usage.md) | Yes | Yes | In **Settings › AI** | No |
| [List of agents and commands at work](helpers.md) | Yes | No | No | No |
| Guesses your next message | Yes | No | No | No |
| [Scheduled jobs](../places/scheduled.md) | Yes | Yes | Yes | Yes |
| [Videos](../places/videos.md) | Yes | Yes | Yes | Yes |
| [Library](../places/library.md), [Design](../places/design.md), [Plugins](../places/plugins.md) | Yes | No | No | No |

Another AI that runs in a terminal works too. Open a plain terminal with `⌥⌘T` and start it there. Shannon shows it as a terminal, not as a chat.

## Sign out, or stop using one

The ⋯ menu next to each AI has:

- **Sign In Again**, when you changed plans or accounts.
- **Sign Out**, for Codex, Grok and Antigravity.
- **Stop Using It Here**, for all but Claude. It leaves Shannon's lists. Its app and its sign-in stay on your Mac.

## Your Claude sign-in runs out

Claude signs you out after about 4 weeks. Shannon warns you a few days before with **Renew your Claude sign-in**. Click **Renew**, or **Later** to be asked again the next day.

If it ran out while a chat was working, you see **Pick up where Claude stopped** after you sign in. **Continue** tells those chats to go on.

You can renew any time in **Settings › Get started**, next to **Your Claude account**.

## Good to know

- One sign-in per AI. You can't have 2 Claude plans or 2 ChatGPT accounts in Shannon at the same time. Website accounts are different: you can have as many [profiles](../browser/profiles.md) as you like.
- The models you see come from each AI's own app, for your account. If one is missing, your plan may not have it.
- Codex updates itself now and then and has to start again. Shannon starts it again in the same chat, and says why if the update failed.
- Shannon never reads the files where the AIs keep your sign-in. It only looks if they're there.
