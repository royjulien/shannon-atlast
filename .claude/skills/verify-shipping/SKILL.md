---
name: verify-shipping
description: Model-check the right panel's button that commits, pushes and opens a pull request. Use before and after any change to ProjectDesk (PullRequestDesk.swift), Shipping.steps, ChangedFile.mayHoldSecrets' use, or how the panel reads git and GitHub; or when the button commits or pushes to the wrong branch, makes two pull requests, or the panel forgets one it just made.
---

# Verify: from your changes to one pull request

**The promise.** The button never commits on the main branch and never pushes to it, never sends a file you left out,
makes one pull request however often you press, and gets there after any step has failed.

**The harm when it breaks.** Work in progress or a password on GitHub, where a push can't be taken back; commits on
someone's main branch; two pull requests for one change.

A chat works in the same folder while the button runs: it writes files and goes to other branches. The panel reads GitHub
by itself, and any step can fail. Tests can't reach every order of those, so it's a TLA+ model.

## Run it

```bash
specs/check.sh Shipping
```

It prints one line per config:

- `Shipping.cfg`: the code as it is. Must pass.
- `Shipping-two-at-once.cfg`: two runs at a time in one project. Must fail `OnePullRequest`.
- `Shipping-no-recheck.cfg`: the branch isn't looked at again before the commit and the push. Must fail `BaseIsLeftAlone`.
- `Shipping-old-read-wins.cfg`: a look at GitHub from before the run ended is believed. Must fail `StaysTold`.
- `Shipping-trusts-the-panel.cfg`: the steps come from what the panel shows, not from git at that moment. Must fail
  `GetsThere`.

`WRONG` on any line means the check no longer says what it should; the exit code is 1. Read a counterexample with the
pstack `/statechart` skill.

## What the model covers

| Model (specs/Shipping.tla) | Code |
| --- | --- |
| `Steps` | `Shipping.steps` (Sources/ShannonCore/ProjectChanges.swift), tested in `ProjectChangesTests` |
| `Press`: git and GitHub are read again first; `Lock` | `ProjectDesk.ship` and its `working` (Sources/Shannon/Model/PullRequestDesk.swift) |
| `MakeBranch`, `Commit`, `Push`, `Create` | `ProjectDesk.take`, `commit` |
| `Recheck`, `Stop` | `moved()` in `take` |
| `Fail` | any `Problem`; what was done stays, and `Steps` goes on from there |
| `ReadStarts`, `ReadEnds`, `Epoch` | `readLocal`, `readGitHub` and `epoch` |
| `secret` | a file `ProjectDesk.isTicked` says no to (`ChangedFile.mayHoldSecrets`, or unticked by hand) |

**Bounds and assumptions.** One project, two new branches, two runs, four presses, two failures, two moves by the chat.
Looking at the branch and committing is one step here, and two git commands in the code: a chat that switches in the
few milliseconds between them isn't covered (the second `moved()` then stops the push). Not modeled: a branch whose pull request was merged
(`branchFromBase`, `pastMerge`), newer commits on GitHub (`getNewer`), renaming, merging, and going back to main. Those are
covered by `ProjectChangesTests` as far as the choice of steps goes, and by trying them in the app.

## When the code changes

1. If the change touches a file in the table, run the check before and after.
2. A failure on `Shipping.cfg`: either the code breaks the promise (fix the code, not the model), or the model no longer
   describes it (update the model, citing the code, then check that the four broken variants still fail).
3. A new safeguard gets a constant that turns it off, and a variant `Shipping-<what>.cfg` that must fail.
4. Try the change in a test copy of the app (`scripts/dev-run.sh`) with `SHANNON_GH` set to a stand-in for `gh`, on a
   throwaway project whose remote is a local bare repository (`git config url.<folder>.insteadOf https://github.com/…`).
   Never against a real repository.
5. Then move the sync line below forward.

**Last confirmed in sync with the code:** 2026-12-23, when the panel began to follow an AI to its copy of the project.
