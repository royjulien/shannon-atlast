---
name: verify-tab-sound
description: Model-check that what a web tab plays is heard, that a film never runs without its sound, and that the toolbar's player says which it is. Use before and after any change to GameSounds, PlayerAnswers, TabSound, or how Offscreen lets pages sleep; or when a tab has no sound though it plays (chess, games, Netflix), a film goes silent, or the green play icon is wrong.
---

# Verify: a tab that plays is heard

**The promise.** What a page plays in the tab you're on is heard, unless you muted that tab. A film never runs on
without its sound. The green icon beside the address is for something you hear.

**The harm when it breaks.** No sound, nothing that says why, and only closing the tab helps. It happened on
2026-12-28: chess had been silent since its page slept in the background, for as long as its tab stayed open, even
loaded again; Netflix had shut its player during a pause, and play ran the video it left behind, muted, under a green icon.

Two orders of events tests can't reach: a page that sleeps, wakes, shares its sound output with another tab and is late
now and then; and a site that shuts its player at any moment. So it's a TLA+ model.

## Run it

```bash
specs/check.sh TabSound
```

- `TabSound.cfg`: the code as it is. Must pass.
- `TabSound-sleeps.cfg`: as before 0.2.41. Must fail `NotesAreHeard`.
- `TabSound-only-awake.cfg`: pages with an output don't sleep, but it's never made again: small delays add up. Must fail
  `NotesAreHeard`.
- `TabSound-only-new-output.cfg`: made again as you come back, but the page still sleeps: a sound it plays at once is
  lost. Must fail `NotesAreHeard`.
- `TabSound-one-tab.cfg`: made again for one of the tabs that share it. Must fail `NotesAreHeard`.
- `TabSound-plays-what-is-left.cfg`: play runs the video of a shut player. Must fail `NoSilentFilm`.
- `TabSound-green-when-running.cfg`: green for what runs, heard or not. Must fail `GreenIsHeard`.

`WRONG` on any line means the check no longer says what it should; the exit code is 1.

## What the model covers

| Model (specs/TabSound.tla) | Code |
| --- | --- |
| `behind`, `Hold`, a sleeping page | WebKit: `RemoteAudioDestination::render` never moves on when it misses; its buffer holds 3 seconds (`RemoteAudioDestinationProxy`, `CARingBuffer::fetchIfHasEnoughData`), read in tag WebKit-7624.5.1.11.3 |
| `Sleep`, `StaysAwake` | `GameSounds.keepAwake`: a script that answers once the output stops. WebKit holds a process awake while a script is running in it (`WebPageProxy::runJavaScriptInFrameInScriptWorld`), and otherwise sleeps it 8 minutes after it's hidden |
| `Fresh`, `Due`, `Old`, `AllOfThem` | `GameSounds.refresh`, `keepLooking`, `needsNewOutput`; `atlastsoundsnew` in its page script |
| `Starts`, `Stops` | `atlastsoundson`, `atlastsoundsoff` |
| `SiteShuts`, `Play`, `coming`, `Back` | `isShut`, `restart` in `PlayerAnswers.script`; `SoundWatch.play` |
| `Green` | `MediaButton`, `BrowserTab.isSoundless` (Sources/AtlastKit/TabSound.swift) |

**Bounds and assumptions.** Three tabs, two of them in one process, two with notes, two with a film. A page tells the app
its output runs long before the 8 minutes are up. A page awake is late for less than 3 seconds in all in the 10 minutes an
output lives. An output is made again in one step: 200 ms in the code, in mono. Not modeled: music a page makes itself for
hours without a pause (an output is never made again in the middle of a sound), and a site with no button to press.

## When the code changes

1. Run the check before and after a change to a file in the table.
2. A failure on `TabSound.cfg`: fix the code, or the model if it no longer describes it, then check the variants still fail.
3. Try it in Shannon Dev, with pages whose sound is a millionth as loud: `sounds? <path> [old|js]` says what each tab,
   WebKit and the page think. Start it with `SHANNON_PAGES_SLEEP=1`, or its pages never sleep. Leave a page with an
   `AudioContext` and one without out of sight for 10 minutes, asking nothing (each question wakes them): only the
   second sleeps (`processWillSuspend` in the log). "old" lets the tabs whose title ends in "Old" sleep as before 0.2.41.
   Don't rely on `inactiveSchedulingPolicy` for a page already there: WebKit reads it as the process starts. Come back to the first after 30 seconds:
   `log show --predicate 'eventMessage CONTAINS "RemoteAudioDestination::"'` shows its old output go and two new ones come.
4. When someone says a tab has no sound, `log show` with subsystem `com.apple.WebKit`, category `Media`, tells what each
   page did (`WebContent[pid]`): `setMutedInternal`, `setVolume`, `processWillSuspend`, `beginInterruption`. And
   `~/Library/Application Support/Atlast/player-answers.log` has the times a site shut its player.
5. After a macOS update, read the WebKit files above again: once an output catches up by itself, GameSounds can go.
6. Then move the sync line below forward.

**Last confirmed in sync with the code:** 2026-12-28, with the commit that added this file.
