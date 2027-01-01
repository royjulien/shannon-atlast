---
title: The browser tools
description: Every tool your AI has in Shannon's browser, with its options, its limits and an example. For people who write prompts, skills and jobs.
---

You never need this page to use the web with your AI. It's for you if you write prompts, skills or scheduled jobs, and want to know what your AI can do in the browser and how to ask for it by name.

Claude, Codex and Grok get the same tools. In Claude Code's own lists, each name starts with `mcp__atlast__`, so `run` is `mcp__atlast__run`.

## All of them

| Tool | What it does |
| --- | --- |
| [`tab_open`](#open-pages) | Opens a new tab |
| [`tabs_list`](#open-pages) | Lists its tabs |
| [`tab_close`](#open-pages) | Closes one of its tabs |
| [`navigate`](#open-pages) | Goes to a page, back, forward, or reloads |
| [`snapshot`](#read-a-page) | Reads the page, with a name for each button and field |
| [`get_text`](#read-a-page) | Reads all the words you can see |
| [`screenshot`](#read-a-page) | Takes a picture of the page |
| [`console_read`](#read-a-page) | Reads the page's error messages |
| [`click`](#click-and-type) | Clicks one thing |
| [`type`](#click-and-type) | Types in a field, or picks from a list |
| [`scroll`](#click-and-type) | Moves up or down |
| [`wait_for`](#click-and-type) | Waits until some words show, or go |
| [`act`](#click-and-type) | Does several of these steps in one go |
| [`run`](#do-a-whole-job-at-once) | Runs a small program that does the whole job |
| [`eval_js`](#do-a-whole-job-at-once) | Runs JavaScript inside the page |
| [`request_user`](#ask-you) | Asks you something and waits |
| [`profiles_list`](#pick-the-account) | Lists your browser profiles |
| [`profile_set`](#pick-the-account) | Uses another profile for new tabs |
| [`chat_ask`](#ask-another-ai) | Asks another AI and waits for its answer *(next version)* |
| [`chat_wait`](#ask-another-ai) | Goes on waiting for that answer *(next version)* |
| [`chats_list`](#ask-another-ai) | Lists who it can ask *(next version)* |
| [`routine_create`](#do-it-again-later) | Adds a scheduled job |
| [`routine_change`](#do-it-again-later) | Pauses, changes or deletes a scheduled job |
| [`routines_list`](#do-it-again-later) | Lists the scheduled jobs |

## Two words to know

- A tab id is a short name like `t1`. Most tools take a `tab`. Without one, they use the tab used last.
- A ref is a short name like `e12` for one button, link or field. `snapshot` gives them out. They stay the same as long as the page isn't loaded again.

## Open pages

`tab_open` opens a new tab and gives back the page. `url` can be an address, a site name or words to search. The first time in a project, it may ask you which profile to use.

```json
{ "url": "news.ycombinator.com" }
```

`navigate` takes a tab somewhere else. `url` can also be `back`, `forward` or `reload`.

```json
{ "tab": "t1", "url": "back" }
```

`tabs_list` gives each tab's id, title, address and profile. It only lists the chat's own tabs, never yours.

`tab_close` closes a tab. It needs a `tab`.

```json
{ "tab": "t2" }
```

## Read a page

`snapshot` is how your AI sees a page: headings, text, prices, table rows, and every button and field with its ref. What's on the screen comes first, in full. The rest is cut short, at about 6,000 characters.

It skips pictures, videos, drawings and frames (a page inside the page). A password field only says that it's filled.

`get_text` gives the words on the whole page, up to 20,000 characters. Good for long articles.

`screenshot` takes a picture of what's on the screen in that tab, at most 1,280 pixels wide. Good for layouts, charts and pictures.

`console_read` gives the messages and errors the page wrote for developers, then empties the list. It keeps the last 200, and 500 characters of each. Good for fixing your own site.

All 4 take only a `tab`.

```json
{ "tab": "t1" }
```

## Click and type

`click` clicks a ref. `type` writes `text` in a field, or picks an option from a list. With `submit`, it presses Return after.

```json
{ "ref": "e14", "text": "blue sheets", "submit": true }
```

`scroll` moves about one screen `up` or `down`, and gives back the page.

`wait_for` waits until `text` shows on the page. With `gone`, it waits until it's no longer there. `timeout` is in seconds: 10 if you don't say, 60 at most.

```json
{ "text": "Order saved", "timeout": 30 }
```

`act` does several steps in one call, in order. If a step fails, it stops there and says which one. The steps it knows are `click`, `type`, `select`, `press`, `scroll`, `wait_for` and `navigate`.

```json
{ "steps": [
  { "action": "type", "ref": "e3", "text": "Ana" },
  { "action": "select", "ref": "e5", "text": "Canada" },
  { "action": "press", "key": "Enter" },
  { "action": "wait_for", "text": "Thank you" }
] }
```

`click`, `type`, `act` and `wait_for` don't send the whole page back, only what changed: lines with `+` are new, lines with `-` are gone.

You don't have to ask for pauses. After each step, Shannon waits until the page is quiet: up to 3 seconds after a click, and about 6 after a new page.

## Do a whole job at once

`run` is the one to ask for when there's a lot to do. Your AI writes a small JavaScript program, and Shannon runs it from start to end: fill 200 rows, go through 40 pages, copy a table. It's much faster than one call per click, and it keeps going when the page changes.

- `code`: the program. It can use `await`, `return` a result and `log(...)` along the way.
- `timeout`: how many seconds it may run. 120 if you don't say, 900 at most.
- `tab`: the tab to work in.

```js
const rows = await page.table()
for (const row of rows.slice(1)) {
  await page.type('Search', row[0], { submit: true })
  await page.waitFor('Total')
  log(row[0], await page.eval(() => document.querySelector('.total')?.innerText))
}
return rows.length - 1 + ' rows done'
```

What the program can use:

| | |
| --- | --- |
| `page.goto(url)`, `page.back()`, `page.reload()` | Go somewhere |
| `page.click(target)` | Click |
| `page.type(target, text, { submit })` | Type |
| `page.select(target, option)` | Pick from a list |
| `page.press(key, target)` | Press a key. The target can be left out |
| `page.scroll('down')` | Scroll, or `'up'` |
| `page.waitFor(text, { gone, timeout })` | Wait for words |
| `page.text()` | All the words on the page, up to 200,000 characters |
| `page.snapshot()` | The same as the `snapshot` tool |
| `page.table(css)` | A table as rows of cells. The first table if you leave `css` out |
| `page.eval(fn, arg)` | Run a function inside the page and get its answer |
| `page.info()` | The address and title |
| `page.close()` | Close the tab |
| `browser.open(url)` | Open another tab, with all of the above |
| `browser.tab('t2')` | Use another of its tabs |
| `sleep(ms)` | Wait, up to 60,000 (1 minute) at a time |
| `log(...)` | Write a line in the report |

A target is one of 3 things: a ref (`e12`), the words you'd read on it or beside it (`'Save'`, `'Email'`), or `css=` and a selector (`'css=.buy-button'`).

Add `{ settle: false }` to a step to skip the wait after it.

The answer comes back with the time it took, the result (up to 20,000 characters), the last 200 log lines, and the page. If something fails, your AI gets the error, the log so far and the page.

`eval_js` runs JavaScript inside the page and gives back what it returns. It stops when the page changes, so `run` is better for most jobs.

```json
{ "code": "return document.querySelectorAll('img:not([alt])').length" }
```

## Ask you

`request_user` shows you a question above the message field and waits for your answer, up to 10 minutes. Your AI is told to use it for sign-ins, codes, captchas, payments and unclear choices.

- `question`: 1 short question, for 1 task.
- `steps`: what you do there, in order, as short lines.
- `choices`: answers you can click. You can always type your own.
- `tab`: the tab where you're needed. It gives you the **Show the page** button.

```json
{ "question": "Which address should I ship to?", "choices": ["Home", "Office"] }
```

A chat can ask 1 question at a time. See [Signing in, codes and payments](signing-in.md).

## Pick the account

`profiles_list` gives the names of your profiles: which one new tabs use, which others are allowed, and which need your yes.

`profile_set` uses another `profile` for new tabs. You have to say yes first, unless you already did. Open tabs keep the one they have.

```json
{ "profile": "Work" }
```

See [The right account](right-account.md).

## Ask another AI *(next version)*

`chat_ask` sends a message to another AI, in a [linked chat](../ai/linked-chats.md), and gives back its answer. `to` is an AI, like `Codex`, or the name of a chat in the same project. For a new chat, `name` says what it's about. `new` makes one more chat with that AI, though one is linked already. You're asked the first time.

```json
{ "to": "Codex", "message": "Read src/checkout.ts. Is the total right?", "name": "Check the total" }
```

If the answer takes long, the tool says so, and `chat_wait` goes on waiting. `chats_list` lists the linked chats, the others in the project, and the AIs that are ready.

## Do it again later

`routine_create` adds a scheduled job: a new chat that starts by itself, with a prompt your AI wrote. You see the prompt and press **Add Routine** first.

- `name`: a short name.
- `prompt`: what the new chat is asked to do. It has to say everything, since the new chat doesn't know about this one.
- `every`: `hour`, `day`, `weekday` or `week`.
- `time`: like `08:30`, on a 24-hour clock. `09:00` if you don't say. For `hour`, only the minutes count.
- `weekday`: for `week`, like `monday`.

```json
{ "name": "Sales check", "every": "weekday", "time": "08:30",
  "prompt": "Open the shop's admin, read yesterday's sales and write them here in 3 lines." }
```

`routines_list` gives the jobs you have.

`routine_change` changes one of them. You're always asked first.

- `name`: its name, as in `routines_list`.
- `do`: `pause`, `resume`, `delete` or `edit`.
- For `edit`, only what should be different: `new_name`, `prompt`, `every`, `time` or `weekday`.

These 3 only work in chats inside Shannon. See [Scheduled](../places/scheduled.md).

## Write prompts that go fast

- For a job with many rows or pages, say "Do it in one `run`." Each call takes your AI a moment to think, and that's where the time goes.
- For a scheduled job, ask your AI to put the program that worked in the prompt. Then it doesn't have to find its way again each time.
- Say where to stop: "Fill it in, then ask me before you send it." It will use `request_user`.
- Say how you'll know it's done: "Wait until it says Published, then take a screenshot."

## What the tools refuse

- A tab that isn't the chat's own. There's no way to name one of yours.
- Another profile, until you say yes.
- Everything but `request_user`, while you've paused the chat's tabs. Scheduled jobs can still be added and listed.
- A tab you're signing in on, until you answer the question.
- A file outside the project, until you say yes. Files in the Mac's folders for temporary files open without asking.
- A program that uses too much memory. It's stopped, and your AI is told why.
- A second question while the first one waits.

There's no list of forbidden sites or buttons. If the page lets you do it, your AI can do it too.

## Good to know

- There is no tool for your saved passwords, your cards, your history or your bookmarks.
- There is no tool to send a file to a site. When a page asks for one, the Mac's window opens and you choose the file.
- There is no tool for pull requests. For those, your AI uses GitHub's `gh` in its terminal, or you use the [right panel](../code/pull-requests.md).
- These tools don't work in private tabs.
- Your AI's tabs run at full speed out of sight. No need to write "keep the tab in front".
