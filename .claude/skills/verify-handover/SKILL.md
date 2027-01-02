---
name: verify-handover
description: Model-check that an AI never gets a saved password you fill in one of its tabs. Use before and after any change to TabHands.swift (GuestCode, the gate, isYours), Autofill's show, choose, mayFill, fill or claudeGoesOn, Session.ask or answer, takeOver, or Session.watchPage, or any new way for an AI to read or run something in a tab.
---

# Verify: signing in, in an AI's tab

**The promise.** An AI never gets a password Shannon fills in one of its tabs: not by reading the field, not with code of
its own left in the page, whatever it does at the same time, however the page moves on or comes back, and whenever you
answer it or take the tab over. Nor does it see what you type by hand, from page to page, until you're through. And you
can still sign in there.

**The harm when it breaks.** An AI led astray by a page has your password, and you never see it happen.

The app and the page are two programs, and word between them takes a moment. The AI, you, the page and Touch ID all go at
their own pace. Tests can't reach every order of those, so it's a TLA+ model.

## Run it

```bash
specs/check.sh Handover
```

- `Handover.cfg`: the code as it is. Must pass.
- `-acts-while-yours`: the AI isn't kept out while the tab is yours.
- `-forgets-running-code`: a new page counts as clean though code was on its way to it.
- `-forgets-old-pages`: a page you go back to counts as clean.
- `-fills-without-looking`: nothing is looked at again once Touch ID says yes.
- `-fills-another-page`: what you picked in one page goes in the next.
- `-leaves-it-there`, `-leaves-it-behind`: it isn't taken out when you answer; when its page goes.
- `-answers-midway`: the question counts as answered as soon as the page moves on, though it asks for the next thing.
- `-can-sign-in`: must fail `NeverFilled`; it shows that the promise isn't kept by never filling anything.

All but the first must fail. `WRONG` on any line means the check no longer says what it should; the exit code is 1.

## What the model covers

| Model (specs/Handover.tla) | Code (Sources/AtlastKit) |
| --- | --- |
| `Yours`, `MayAct` | `Session.isYours`, `ClaudeTools.gate` (TabHands.swift), asked by every tool and every step of `run` |
| `Ask`, `Answer` | `Session.ask`, `answer` (Session.swift); `clear`: `Autofill.claudeGoesOn`, `clearPasswords` |
| `AnswersItself`, `Asks` | `Session.watchPage`, `Autofill.asksForMore` and its script; `cards-here` for card fields in frames |
| `Type`, `held` | `PageView.used`, `TabDelegate.used`: a click or key in the tab; `BrowserQuestion.hold` for **Show the page** |
| `Eval`, `running`, `inPage`, `ever` | `ClaudeTools.pageCode`, `GuestCode` |
| `Read` | `ClaudeTools.value`, `screenshot` |
| `Click`, `show` in `Told` | the page's script `report`, `Autofill.show` |
| `Choose`, `Checked`, `chosen` | `Autofill.choose`, `verify`, `mayFill`, `Field.page` and `pages`; `stillAt` in the page's script |
| `Moves`, `ComesBack`, `page` in `Told` | `TabDelegate.didCommit`, `GuestCode.newPage` |
| `Leaves` | `pagehide` in the page's script |
| `TakeOver` | `Browser.takeOver` |

**Bounds and assumptions.** One tab, 3 pages, 2 pieces of code, 1 read, 2 questions, 2 returns, 2 clicks. What the app and
one page tell each other arrives in order. Shannon's own scripts read a page at once: one that takes its time (`settle`)
returns nothing from a field. Not modeled: another tab of the same site that can reach into this one (`GuestCode.Family`,
tested in `HandoverTests`), pop-ups (yours when the page they came from is), fields in frames of another site, a sign-in
page `asksForMore` doesn't know as one, and what you type by hand in a page that already holds the AI's code, or leave in
it when you press Done.

## When the code changes

1. If the change touches something in the table, run the check before and after.
2. A failure on `Handover.cfg`: either the code breaks the promise (fix the code, not the model), or the model no longer
   describes it (update the model, then check that the broken variants still fail).
3. A new safeguard gets a constant that turns it off, and a variant that must fail.
4. A new tool, or a new step of `run`, goes through `ClaudeTools.gate`; if it runs the AI's code in the page, through
   `pageCode`.
5. Then move the sync line below forward.

**Last confirmed in sync with the code:** 2026-12-29, with the commit that added this file.
