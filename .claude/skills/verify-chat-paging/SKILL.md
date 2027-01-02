---
name: verify-chat-paging
description: Model-check how Chat pages through a long conversation (which turns it keeps, reads and lets go) and measure what Chat and the terminal cost in CPU. Use before and after any change to TranscriptWindow, ConversationFeed, ReaderView's paging, scrolling or turn drawing, OtherAIWatcher's or ClaudeWatcher's reading, or the animations in the sidebar and Chat; or when Chat scrolls by itself, jumps up and down, can't reach earlier messages, or the app gets slow during a long AI session.
---

# Verify: Chat settles, keeps what you read, and stays light

**The promise.** Left alone, Chat stops loading and unloading: it never pages back and forth. It never lets go of the
turn you're reading. A view it doesn't fill means it reached the first message. And a long AI session costs little:
no freeze when a tab reads its session, a few % of a CPU while an AI works.

**The harm when it breaks.** On 2026-12-21 a ChatGPT session in persistent mode made one turn of 501 steps, over
Chat's limit on its own. Scrolled to its top, Chat read the earlier turns, let the long one (the one on screen) go to
get under the limit, read it back at the bottom of what was left, let the earlier ones go... about once a second, for
ever: "constantly scrolling up and down". Meanwhile drawing all 501 steps on each new one took 72% of a CPU, every
"working" animation laid the whole window out 8 to 20 times a second (35% with nothing new), and opening the tab froze
the app 2.3 s reading its 25 MB file. The terminal felt slow because all of that shared its thread.

## Run it

```
specs/check.sh ChatPaging          # a few seconds; every line must say "ok"
scripts/perf/run.sh <a long Codex rollout or Claude transcript .jsonl> <label> [--optimized]   # ~1 min (+1 min to build)
```

`ChatPaging.cfg` (the code as it is) must pass. Each `ChatPaging-*.cfg` is the code with one part of the fix taken
out and must fail: `before` (no protection, filling waits for room), `no-protect`, `keep-short` (keepMargin not past
pageMargin), `counts-hidden` (turns with nothing to see count towards a page). If a variant passes, the model no longer catches that bug: fix the model before trusting it.

The perf run replays a real session through a stand-in Codex or Claude (`scripts/perf/codex`, `scripts/perf/claude`) under a
stand-in home (Claude: a stand-in `CLAUDE_CONFIG_DIR`), with its session id changed, so the real CLI never starts and nothing
touches your sessions. Grok and Gemini share Codex's path (OtherAIWatcher, AIMirror, ConversationFeed): a Codex run covers
them. Its first line is the longest freeze while the tab opens the session (`scripts/perf/lag.swift`). Dev stays behind your apps.
Numbers on 2026-12-21, Apple silicon, optimized build. Codex (25 MB): idle 1%, working 2%, lines arriving 7%, steps shown 11%,
TUI redrawing 6%, ~320 MB. Claude (192 MB): opening 48 ms longest freeze, idle 2%, working 3%, lines arriving 7%, steps shown
12%, TUI 5%, ~510 MB. Debug builds read far more (Claude's transcript scan is byte loops): compare optimized only. Debug builds read about twice that. Before the fixes (debug): working 35%, steps shown 72%.

## What the model covers (specs/ChatPaging.tla)

| Model | Code |
|---|---|
| `lo..hi`, `Earlier`, `Later`, `Fill`, `Poll` | `TranscriptWindow` loadEarlier/loadLater/poll and its trims; `ConversationFeed`; `ReaderView.pageIfNeeded` |
| `Near`, `Keep` | `ReaderView.nearTurns` (from `Placed` section frames), `keepMargin` = 1000 pt |
| `Margin` | `pageMargin` = 600 pt |
| `PageT/PageW`, `MaxT/MaxW` | `pageTurns/pageSteps` (10/150), `maxTurns/maxSteps` (30/500), scaled down |
| `Scroll` | you, anywhere, any time |
| height 0, `Count` | turns with nothing to see (`QuietChat.rows` leaves them out), and `QuietChat.shown` |

Bounds: 4 turns, heights {0, 1, 4}, weights {0, 3, 6} (6 is one turn over the limit alone), view 3. Not modeled: the
150 ms between a page and its trim (taken as one step), line-sharing notices (`sameLineStart`; the trim gives up rather
than cut a protected turn), a file that shrinks.

Invariants: `Settles` (at most 8 paging steps without you scrolling), `NeverStuckShort`, `ShowsSomething`, and the action property
`KeepsWhatYouRead`.

## Changing the paging

Change the model with the code, in the same change. Read a failure's trace with `/statechart` if it isn't obvious.
Run `specs/check.sh` and, for anything that draws, `scripts/perf/run.sh` before and after: say both numbers.

A routine's earlier runs (`EarlierRunsView`) are drawn above the first turn, once it's reached, and aren't part of the window.

Synced with the code: 2026-12-28; the paging last changed on 2026-12-24, when a new answer began to hold the view at its first line (`Poll` away from the end).
