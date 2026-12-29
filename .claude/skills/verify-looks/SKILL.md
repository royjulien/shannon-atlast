---
name: verify-looks
description: Model-check that a tab says what really runs in it, now that Shannon looks in the background. Use before and after any change to TerminalSession's poll, look or take, LookGate, ProcessLook, or how ClaudeWatcher and OtherAIWatcher learn which process runs; or when a tab stays "working", keeps an old name, or a closed shell still shows something.
---

# Verify: what a tab says runs in it

**The promise.** Once nothing changes any more, a tab says what runs in it. It never goes back to something older, and a
shell that ended says nothing more.

**The harm when it breaks.** A tab that stays "working" when its AI is done, or one that says it's done while it works.

Shannon asks the Mac what runs in each tab on a background thread, so an answer comes later than its question: the
program, or the shell, can be another by then.

## Run it

```bash
specs/check.sh Looks
```

- `Looks.cfg`: the code as it is. Must pass.
- `Looks-forgets-to-look-again.cfg`: something asked for while a look is out is dropped.
- `Looks-several-at-once.cfg`: looks overtake each other.
- `Looks-any-shell.cfg`: a look about a shell that's gone still counts.

The last three must fail. `WRONG` on any line means the check no longer says what it should; the exit code is 1.

## What the model covers

| Model (specs/Looks.tla) | Code |
| --- | --- |
| `Ask`, `again`, `out` | `LookGate` (Sources/ShannonCore/LookGate.swift), tested in `LookGateTests`; `TerminalSession.look` |
| `Read` | `ProcessLook.take` (Sources/Shannon/Terminal/ProcessLook.swift) |
| `Back` | `TerminalSession.take` |
| `End`, `Restart` | the shell's exit, and another started in its place |

**Bounds and assumptions.** One tab, 3 changes, 3 shells. A look reads everything at once here, in a few milliseconds in
the code. The look taken every second isn't in the model: what holds here holds without it.

## When the code changes

1. If the change touches something in the table, run the check before and after.
2. A failure on `Looks.cfg`: fix the code, or bring the model back to what the code does, then check that the broken
   variants still fail.
3. Then move the sync line below forward.

**Last confirmed in sync with the code:** 2026-12-29, with the commit that added this file.
