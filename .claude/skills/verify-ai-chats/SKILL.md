---
name: verify-ai-chats
description: Check that a ChatGPT (Codex), Grok or Gemini chat keeps the same promises in Chat as a Claude chat. Use before and after any change to AIMirror, Conversation (user, append, startTurn, takeBackLast), OtherAIWatcher.Reading, or when one of these apps changes what it writes in its session file; or when an answer disappears from Chat, a sent message stays gray or shows twice, or steps show under the wrong message.
---

# Verify: every AI's chat is the same conversation as its file

**The promises**, for Claude, ChatGPT, Grok and Gemini alike:

1. What you sent is in the conversation, once, with its pictures. (So its gray bubble settles.)
2. An answer that came stays the answer: nothing that happens later folds it in among the steps.
3. A turn that ended with an answer shows it; one that ended with an error says why.
4. What the AI did is under the message it did it for. Work nobody wrote for (a goal, an agent's report, your late
   answer to a question) is a turn of its own.
5. A turn that's over doesn't go on spinning.

**The harm when it breaks.** You lose what the AI told you. On 2026-12-27 a ChatGPT message with a picture was taken for
one of Codex's own tags: it stayed gray, its steps went to the turn before, and that turn's answer disappeared.

Chat reads only Claude Code's format, so `AIMirror` turns the others' files into it. Each promise depends on the order of
lines in files that Shannon doesn't write, on the screen going quiet, and on Chat taking a stopped message back.

## Run it

```bash
specs/check.sh AIChats
swift test --filter SamePromises
SHANNON_REAL_CHATS=1 swift test --filter RealChats   # only on a Mac with ChatGPT chats; prints counts, never words
```

**The model** (about a minute) looks at every order. `AIChats.cfg` is the code as it is and must pass. Each variant turns
one safeguard off and must fail:

- `AIChats-drops-pictures`: a message with a picture isn't known as yours, as it once was. `EachMessageOnce`.
- `AIChats-no-own-turn`: a turn nobody wrote for goes on in the one before. `AnswersStay`.
- `AIChats-goes-on-over-answer`: what follows an answer in the same turn of the app's goes on in it. `AnswersStay`.
- `AIChats-ignores-last`: an answer told only with the end of the turn isn't shown. `AnswersCome`.
- `AIChats-stop-hits-the-turn-before`: "You stopped it" for a message taken back lands on the turn before.
  `WorkIsWithItsMessage`.
- `AIChats-done-when-quiet`: a quiet screen ends a turn its file still has open, as it once was: "ChatGPT is done" again
  and again during one long task. `NotDoneYet`.

**The tests** hold the code to it: 2,000 made-up conversations, each written in all four apps' formats, must come out as
Claude's does. Then what only one app does, a test each.

**Your real chats** are held to what Codex itself notes: each message it says you typed, each turn's last answer. The
code that forgets pictures loses 5 messages there.

`WRONG` on any line of the first, or a failed test, means a promise is broken or the check no longer describes the code.

## What the model covers

| Model (specs/AIChats.tla) | Code |
| --- | --- |
| `StartAsked`, `StartOwn`, `Complete`, `Stop`, `Quit` | Codex's `task_started`, `task_complete`, `turn_aborted` + `thread_rolled_back`, and an app closed midway |
| `Copy`: your message twice in the file, in either order | `response_item` (role user) and `item_completed` (`UserMessage` with a `client_id`); `AIMirror.codexPrompt`, `forAI`, `forApp` |
| `pic`, `KnowsPictures`, `UsesAppsCopy` | `AIMirror.codexMessage`; the `item_completed` case |
| `m.own`, `OwnTurns`, `KeepsFinal` | `ownTurn`, `beginOwn`, `saidFinal` in `tool` |
| `UsesLast` | `AIMirror.answer`, from `last_agent_message` |
| `Step`, `Message`, `Read` | `AIMirror.codex`, `codexItem`, then `Conversation.ingest` |
| `Quiet` | `OtherAIWatcher.update`: `finishTurn` when the screen is quiet for 1.5 s; `reopen` |
| `TrustsItsFile` | `AIMirror.isUnderway(since:)` |
| `TakeBack`, `taken`, `GuardsTakenBack` | `AppModel.interrupt`, `Conversation.takeBackLast` and its `takenBack` |

**Bounds and assumptions.** Three turns, two steps each, three unread lines. Chat takes a message back only after it was
read from the file (it was written when you sent it). A message sent before the answer is there is a step of the turn;
the model leaves that to the tests, which cover it for Claude and ChatGPT. Not covered by any of the three: Gemini
copying old messages into its file again under new ids after it makes room (they'd show again); what an app never writes
down (its screen's notices are `AIScreen`'s). Grok's and Gemini's formats come from two real Grok files and from Gemini
CLI's source: there was no real Gemini file to hold the code to. Which file a tab follows is `verify-ai-sessions`.

## When the code or an app's format changes

1. Run all three before and after.
2. A new kind of line: add it to the writer of that app in `SamePromisesTests`, as the app really writes it.
3. A failure on `AIChats.cfg`: the code breaks a promise (fix the code), or the model no longer describes it (update it,
   citing the code, then check that each variant still fails).
4. A new safeguard gets a constant that turns it off and a variant that must fail. Also take it out of the code for a
   moment: a test must fail too.
5. Then move the sync line forward.

**Last confirmed in sync with the code:** 2026-12-28, with the commit that added this file.
