---
name: verify-routine-runs
description: Model-check how a routine's runs become one session (when an earlier run's session closes and its conversation goes above the latest one's). Use before and after any change to foldRuns, canFold, startRoutine, RoutineRuns or EarlierRun; or when a run vanishes, closes while it works or while you read it, or a routine has several rows in the sidebar.
---

# Verify: one session per routine

**The promise.** However often a routine runs, it has one session. Its earlier runs are read above the latest one, none is
lost, and no session closes while it works, asks you something, holds words you wrote, or is what you're reading.

**The harm when it breaks.** An hourly job fills the sidebar and keeps an AI running for each run; or a result, or what
you were typing, is gone.

## Run it

```bash
specs/check.sh RunFold
```

`RunFold.cfg` is the code as it is and must pass. Each variant has one guard taken out and must fail: `closes-busy`,
`closes-on-screen`, `closes-with-words`, `drops-theirs` (the earlier runs of the one that closes aren't taken along).

## What the model covers

| Model (specs/RunFold.tla) | Code |
| --- | --- |
| `CanFold` | `AppModel.canFold` (Sources/Shannon/Model/Routines.swift) |
| `Fold` | `AppModel.foldRuns` |
| `Start` | `AppModel.startRoutine` |
| `Go` | `AppModel.update(_:_:)`, when its window goes off a run |
| `above` | `TerminalTab.earlierRuns`, `EarlierRun.kept` (tested in `RoutineTests`) |
| `here` and `on` | `AppModel.isTabVisible` |

Not modeled: the 100 most kept (`EarlierRun.most`), a run you split or put in a group (yours from then on), a second window,
blue and gray, the two minutes an AI has to start, and what Shannon folds as it opens. An earlier run that ends after the
next one began stays until the routine runs again or you leave it.

## When the code changes

Change the model with it. Then try it in a test copy (`scripts/dev-run.sh`) with a stand-in for `claude` as the project's
start button and the debug command `routineRun <n>`: never with a real AI.

**Last confirmed in sync with the code:** 2026-12-28, with the commit that added this file.
