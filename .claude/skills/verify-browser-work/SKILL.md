---
name: verify-browser-work
description: Model-check when an AI is said to be using the browser (the orange circle on its tabs), and what stops with a call. Use before and after any change to Session.ask, Session.answer, Session.state or isDone, ClaudeTools.call, BrowserScript, PageAnswer, or how ClaudeServer handles a cancelled call; or when an AI's tabs stay orange with no chat at work, or a tab opens after its chat is done.
---

# Verify: orange only while an AI works

**The promise.** An AI's tabs are orange only while a call of its runs, and yellow only while it asks you something.
What's stopped (time limit, pause, Esc in the chat) does nothing more, and takes its question back.

**The harm when it breaks.** Tabs that look busy for hours: you don't dare to quit. Or a tab that opens by itself.

## Run it

```bash
specs/check.sh BrowserWork
swift test --filter BrowserWorkTests
```

`BrowserWork.cfg` is the code as it is and must pass. `answer-means-work` (your answer always puts it back to work) and
`step-outlives-program` (a stopped program's step goes on) must fail.

## What the model covers

| Model (specs/BrowserWork.tla) | Code |
| --- | --- |
| `Begin`, `After` | `ClaudeTools.call`, its `calls` count (Sources/AtlastKit/ClaudeTools.swift) |
| `Ask`, `Answer`, `Answered` | `Session.ask`, `Session.answer` (Sources/AtlastKit/Session.swift) |
| `Does`, `Finish`, `Stop` | `BrowserScript.call`, `end` (Sources/AtlastKit/BrowserScript.swift) |

Not modeled: a page that never answers (`PageAnswer` gives up on it), the time limit that stands still while a question
waits, and a chat that's still in its turn between two calls (`Session.isDone`).

## When the code changes

Change the model with it. Then try it in a test copy (`scripts/dev-run.sh`): connect to its `atlast.sock`, `run` a
program that opens a file outside its folder with a 2 second `timeout`, wait 6 seconds, press **Allow**. It goes on, and
its tabs then say it's done. Cancel a `request_user` and an `eval_js` that never settles with `notifications/cancelled`.

**Last confirmed in sync with the code:** 2026-12-30, with the commit that added this file.
