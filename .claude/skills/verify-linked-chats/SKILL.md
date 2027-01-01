---
name: verify-linked-chats
description: Model-check linked chats, where one AI asks another for help and gets its answer. Use before and after any change to ChatLinks.swift (LinkedAsk, LinkedAsks), LinkedChats.swift (carry, askChat, wait, startLinked) or the chat_ask and chat_wait tools; or when an AI waits for ever, gets the wrong answer, two AIs go on writing to each other, or a question never arrives.
---

# Verify: AIs that ask each other for help

**The promise.** Every question between linked chats ends: with the answer to that very question, or with why there's
none. A chat gets one at a time, never in the middle of something else. The AIs don't go on by themselves past 6 messages.

**The harm when it breaks.** Two AIs that wait for each other until you notice. An answer to another question, taken for
the one asked for. Two plans used up overnight.

You write in any of the chats while they ask each other, and a chat can close at any moment. Tests can't reach every order
of those, so it's a TLA+ model.

## Run it

```bash
specs/check.sh Linked
```

It prints one line per config:

- `Linked.cfg`: the code as it is. Must pass.
- `Linked-asks-in-circles.cfg`: a chat that waits for your answer can be asked. Must fail `Ends` or `NobodyStuck`.
- `Linked-sends-at-once.cfg`: a question doesn't wait for its chat to be free. Must fail `OneAtATime`.
- `Linked-takes-the-last-words.cfg`: the answer is the last thing that AI said. Must fail `RightAnswer`.
- `Linked-two-prepare-at-once.cfg`: two chats of a thread ask while you're being asked about the first. Must fail
  `YouAreAsked`.

`WRONG` on any line means the check no longer says what it should; the exit code is 1. Read a counterexample with the
pstack `/statechart` skill.

## What the model covers

| Model (specs/Linked.tla) | Code |
| --- | --- |
| `asks`, `WaitsFor` | `LinkedAsks`, `waits(_:for:)` (Sources/ShannonCore/ChatLinks.swift), tested in `ChatLinksTests` |
| `YouAsk` | `AppModel.ask(_:_:attaching:from:)` (Sources/Shannon/Model/LinkedChats.swift) |
| `Prepare`, `preparing`, `OneAsks` | `askChat`, `prepare` and `LinkDesk.preparing` |
| `Ask` | `deliver` and `LinkedAsks.add` |
| `Send`, `Queue` | `carry`: `isNext` and `isFree` |
| `Read`, `ByMessage` | `carry` and `LinkedAsk.outcome`, `place` |
| `Told` | `wait` |
| `Close` | the chat is gone or its AI quit, in `carry` |
| `count`, `Limit` | `LinkedAsks.count(among:since:)`, `LinkDesk.freshSince` |

**Bounds and assumptions.** One thread of three chats, three questions, a limit of 2, two messages of yours, one chat that
closes. An AI finishes what it does, and what's typed in its field gets there. Not modeled: a chat brought back to answer,
Shannon that quits (`cutOff`), a split whose first chat closes (`move`), the 45 seconds Codex gives a tool. Those are
covered by `ChatLinksTests` and by trying them in the app.

Which chats are linked, and that they stay together when you move, group or close them, is in `LinkedLayoutTests`.

## When the code changes

1. If the change touches a file in the table, run the check before and after.
2. A failure on `Linked.cfg`: either the code breaks the promise (fix the code, not the model), or the model no longer
   describes it (update the model, citing the code, then check that the four broken variants still fail).
3. A new safeguard gets a constant that turns it off, and a variant `Linked-<what>.cfg` that must fail.
4. Try it in a test copy of the app (`scripts/dev-run.sh`) with stand-ins for the AIs in `$SHANNON_AI_HOME/bin` and as the
   project's start button. Never with the real ones: they use your plans.
5. Then move the sync line below forward.

**Last confirmed in sync with the code:** 2026-12-31, with the commit that added this file.
