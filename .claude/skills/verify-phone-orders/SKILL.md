---
name: verify-phone-orders
description: Model-check what the iPhone app asks the Mac to do (messages, answers, Stop, Run, new chats) over the Wi-Fi and iCloud. Use before and after any change to Orders.swift, PhoneAtDesk, MacLink or CloudRoad; or when something asked on the phone is done twice, not at all, out of order, or answers another question; or when a phone that scans the code doesn't connect.
---

# Verify: from a tap on the iPhone to the Mac doing it

**The promise.** What you ask for on the phone is done once at most, in the order you asked, and an answer goes only to the
question you saw. Nothing is passed over in silence: the phone hears of each, or says it wasn't done.

**The harm when it breaks.** A message sent twice, a command run twice, "Yes" to a question you never read.

An order can go over the Wi-Fi, through iCloud, or both. iCloud can keep one for hours and show it again. The Mac can
stop halfway, and questions change while an answer is on its way.

## Run it

```bash
specs/check.sh PhoneOrders
specs/check.sh PhoneJoin
```

- `PhoneOrders.cfg`: the code as it is. Must pass.
- `PhoneOrders-writes-after.cfg`: an order is written down after it's done. Must fail `OnceAtMost`.
- `PhoneOrders-all-at-once.cfg`: the phone sends all it has, not one at a time. Must fail `PassesNoneOver`.
- `PhoneOrders-no-number.cfg`: one from before the last isn't left. Must fail `InYourOrder`.
- `PhoneOrders-any-question.cfg`: an answer goes to whatever is asked. Must fail `AnswersItsQuestion`.

`PhoneJoin` is the first connection: a phone that scanned a good code gets there, whatever iOS asks in the middle and
whichever line drops.

- `PhoneJoin.cfg`: the code as it is. Must pass.
- `PhoneJoin-stays-stopped.cfg`: coming back to the app starts nothing while it connects. iOS's question about the Wi-Fi
  takes the app out of front, so the first scan on a new phone always failed. Must fail `Connects`.
- `PhoneJoin-code-only.cfg`: it only ever says the code, which the Mac takes once: with the Mac's answer lost, it never
  gets there. Must fail `Connects`.

## What the model covers

| Model (specs/PhoneOrders.tla) | Code |
| --- | --- |
| `Give`, `Sendable`, `Hear`, `LetGo` | `OrderQueue` (Sources/PhoneLink/Orders.swift), `MacLink.give`, `heard`, `expire` (Phone/App/MacLink.swift) |
| `SendNear`, `SendCloud`, `LoseLine` | `MacLink.pushOrders`; `NearLine`, `CloudRoad.send` |
| `Take`, `last`, `book` | `OrderBook.verdict` and `take`, called by `PhoneAtDesk.take` |
| `TakeCloud` keeping a copy | `CloudRoad.look` and `clear`: clearing can fail, and a Mac that starts reads everything |
| `Do`, `question`, `about` | `PhoneAtDesk.carryOut` and `questions` |
| `Crash` | Shannon quits between `take` and `carryOut`: that order isn't done, and isn't done later |
| `PhoneJoin`: `Leave`, `Back`, `Say` | `MacLink.rest`, `wake`, `hello`; `NearFinder` |
| `PhoneJoin`: `Answer`, `Takes` | `PhoneDesk.greet`, `welcome` |

**Bounds and assumptions.** Three orders, two questions, one crash, a book of two. Not modeled: how long an order lasts
(`Order.lasts`, tested in `PhoneLinkTests`), a chat's messages waiting for one another (`PhoneAtDesk.saying`), and the
seals (tested in `PhoneLinkTests`).

## When the code changes

1. Run the check before and after. If `PhoneOrders.cfg` fails, fix the code, or the model when it no longer says what
   the code does; the broken variants must still fail.
2. Run `swift test --filter "PhoneLinkTests|PhoneTalkTests"`.
3. Try it: `SHANNON_PHONE_PORT=<port> scripts/dev-run.sh`, and the iPhone app in a simulator with the same
   `SHANNON_PHONE_PORT` and `SHANNON_NO_CLOUD=1`. The debug command `phoneCode <path>` writes the link to open there;
   `phoneCloud <path>` plays a phone that's out, through iCloud, and says how long each thing took. `kill -STOP` on the
   test copy is a Mac that sleeps. A simulator never asks about the Wi-Fi: leaving the app and coming back while it
   says "Connecting to your Mac" does the same to it.

**Last confirmed in sync with the code:** 2026-12-31, with version 0.2.57 (answers from a notification or the Dynamic Island: the same queue, over the Wi-Fi and iCloud, with the app closed).
