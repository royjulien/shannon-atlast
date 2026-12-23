---
name: verify-ai-sessions
description: Model-check which conversation each ChatGPT (Codex), Grok or Gemini tab follows and saves. Use before and after any change to OtherAIWatcher, AISessionMatch, ProcessInspector.openFiles, AIMirror's session id, or how AppModel saves a pane's agentSession; or when a tab shows, resumes or saves another tab's conversation.
---

# Verify: each AI tab keeps to its own conversation

**The promise.** A ChatGPT, Grok or Gemini tab's chat shows only its own conversation, two tabs never follow one
session file, and what a tab saves to reopen is its own conversation.

**The harm when it breaks.** You read and answer the wrong conversation in a tab; on the next launch a tab reopens
another tab's conversation and its own is lost from Shannon (it happened on 2026-12-20: "Echo" took a new tab's file,
showed it and saved it as its own).

Their apps don't say which session file is theirs; Shannon works it out. Tests can't reach the cases that break it:
two watchers looking every 2 seconds, apps that write their file only at the first message, and a relaunch in between.
So it's a TLA+ model, checked over every order of those steps.

## Run it

```bash
specs/check.sh AISessions
```

About 5 seconds. It prints one line per config:

- `AISessions.cfg`: the code as it is. Must pass.
- `AISessions-before.cfg`: the code before the fix (no resume by id, no open-file check). Must fail `ShowsItsOwn`.
- `AISessions-no-open.cfg`: without the open-file check, as for an app that keeps no file open. Must fail
  `ShowsItsOwn`: two new sessions started within seconds of each other can't be told apart by dates.

`WRONG` on any line means the check no longer says what it should; the exit code is 1. `specs/check.sh` with no
argument checks every spec in `specs/`. Read any result (a counterexample's shortest path, or a chart of the states
when it passes) with the pstack `/statechart` skill.

## What the model covers

| Model (specs/AISessions.tla) | Code |
| --- | --- |
| `Start`: `codex resume <id>` for a saved session, else new; a resumed app opens its file at once | `AgentSessionRef.resumeCommand` (Sources/ShannonCore/ClaudeCode.swift); what `lsof` shows for a resumed Codex |
| `Write`: a new session's file appears at its first message, dated when it began; its app keeps it open | Codex rollout files, `AISessionMatch.codexStarted` (Sources/ShannonCore/AISessionMatch.swift) |
| `Watch` / `Pick`: the open file first, else by id (for Codex in the folder of the day its id says it began, then everywhere: `codexFile(id:)`), else a file begun since it started and not after a later new session started | `OtherAIWatcher.attach`, `switchTo`, `ownFile`, `sessionFile` (Sources/Shannon/Terminal/OtherAIWatcher.swift); `AISessionMatch.pick`, `resumed`, `resumesUnnamed`; `ProcessInspector.openFiles(ofTree:)` |
| `claimed`, `waiting` | `OtherAIWatcher.claimed`, `.waiting`, `.processes`, `.resuming` |
| `Save`: the followed session becomes the tab's saved one, unless another tab has it saved | `AppModel` where a pane's `agentSession` is updated from the watcher (Sources/Shannon/Model/AppModel.swift, `if let ref, ref.ai != nil` guard) |
| `Relaunch`: every app and watcher starts over, saved sessions stay; takes longer than the 5-second date tolerance | Quitting and reopening Shannon |

Each `Watch` is one call of `attach()`, which runs on the main actor, so it is one step in the code too.

**Bounds and assumptions.** Two tabs of one AI in one folder, three session ids, one relaunch, a clock of 4 steps.
One step of the clock is longer than the 5-second tolerance in `AISessionMatch.pick`. Not modeled: sessions resumed
without an id (`codex resume --last`, which may follow a file only written to), more than two tabs, other folders
(their files fail `belongs`), Gemini's whole-file JSON, and whether Grok and Gemini keep their file open (if they
don't, `AISessions-no-open` is their case, and its counterexample is a known limit, not a regression).

**Findings so far.** The model found two bugs the tests missed, both fixed: a resumed session took a new tab's file
(the Echo bug), and the first fix still let a new tab follow a resumed tab's file for a moment before that tab's
watcher looked. Both are now prevented by asking which file each app has open.

## When the code changes

1. If the change touches a file in the table, run the check before and after.
2. A failure on `AISessions.cfg` after your change: read the trace with `/statechart`, and tell whether the code
   now breaks the promise (a real bug: fix the code, not the model) or the model no longer describes the code
   (update the model to match, citing the code, then check that both broken variants still fail).
3. An intended change in behavior: change the model the same way, keep every invariant, and add a broken variant
   `AISessions-<what>.cfg` (constants switched to the old behavior) if the change adds a new safeguard.
4. Then move the sync line below forward.

**Last confirmed in sync with the code:** 2026-12-20, uncommitted working tree (the repo has no commits yet).
When there are commits, replace this with the commit hash at which you confirmed the model describes the files above.
