---------------------------- MODULE ChatPaging ----------------------------
(* Chat's window on a long conversation (Sources/ShannonCore/TranscriptWindow.swift, driven by
   ConversationFeed and ReaderView.pageIfNeeded in Sources/Shannon/Views/ReaderView.swift).

   Chat keeps a few turns of the transcript, lo..hi-1, not the whole file. Near the top it reads the page
   before (and lets the newest go if over the limit), near the bottom the page after (letting the oldest
   go), and while it doesn't fill the view it reads earlier pages to fill it. At the end of the file, sat
   at the bottom, each poll lets go of the oldest turns over the limit. A turn has a height on screen and
   a weight (its steps), and the limits are in turns and steps.

   The bug (Dec 2026): a ChatGPT turn of 501 steps, over the limit alone. Scrolled to its top, Chat read
   the earlier turns, then let the long turn go to get under the limit (the one on screen); now at the
   bottom of what was left, it read the long turn again and let the earlier ones go; at its top again...
   about once a second, for ever. Steps hidden, a short window could also never fill the view: filling
   waited for room under the limit, so the earlier messages could not be reached.

   The fix: no trim lets go of a turn within Keep of the screen (Keep > Margin, where pages are read),
   and filling the view doesn't wait for room.

   Some turns have nothing to see (QuietChat: Claude Code making room by itself, dozens in a night): height 0,
   no steps. They don't count as turns of a page, or a chat would open on nothing at all. *)
EXTENDS Naturals, FiniteSets

CONSTANTS
    N,          \* turns in the conversation
    V,          \* height of the view
    Margin,     \* how close to an end of the window the next page is read (pageMargin)
    Keep,       \* how far past the screen no trim lets a turn go (keepMargin)
    PageT, PageW, \* a page ends with this many turns or steps (pageTurns, pageSteps)
    MaxT, MaxW, \* the most turns and steps kept (maxTurns, maxSteps)
    Heights, Weights, \* the sizes a turn can have
    Protect,    \* trims spare the turns near the screen (the fix)
    CountHidden, \* turns with nothing to see count as the others do (before QuietChat.shown)
    RoomGuard,  \* filling the view waits for room under the limit (before the fix)
    IdleBound   \* paging steps in a row, with no scroll from you, before it counts as never settling

VARIABLES H, W, lo, hi, y, idle
vars == <<H, W, lo, hi, y, idle>>

RECURSIVE Sum(_, _, _)
Sum(f, a, b) == IF a >= b THEN 0 ELSE f[a] + Sum(f, a + 1, b)
Max(a, b) == IF a > b THEN a ELSE b

Content == Sum(H, lo, hi)
AtBottom == y + V >= Content
Clamp(c, yy) == IF c <= V \/ yy < 0 THEN 0 ELSE IF yy > c - V THEN c - V ELSE yy

Count(a, b) == Cardinality({i \in a..b - 1 : CountHidden \/ H[i] > 0})
Over(a, b) == Count(a, b) > MaxT \/ Sum(W, a, b) > MaxW
Whole(a, b) == Count(a, b) >= PageT \/ Sum(W, a, b) >= PageW
RECURSIVE Back(_, _), Fwd(_, _)
Back(s, e) == IF s = 0 \/ Whole(s, e) THEN s ELSE Back(s - 1, e)
Fwd(s, e) == IF e = N \/ Whole(s, e) THEN e ELSE Fwd(s, e + 1)
PageBefore(e) == Back(e - 1, e)   \* where the page ending at e starts (e > 0)
PageAfter(s) == Fwd(s, s + 1)     \* where the page starting at s ends (s < N)

\* Turn i of window l..h is within Keep of a screen at yy.
Near(l, i, yy) == LET top == Sum(H, l, i) IN top + H[i] > yy - Keep /\ top < yy + V + Keep
\* The turn at the top of the screen: the one you are reading.
Reading == IF Content = 0 THEN hi - 1 ELSE CHOOSE i \in lo..hi - 1 : Sum(H, lo, i) <= y /\ y < Sum(H, lo, i + 1)

\* trimNewest(keeping:protecting:) on window l..h: how many turns stay.
RECURSIVE CutNewest(_, _, _)
CutNewest(l, c, floor) == IF c > floor /\ Over(l, l + c) THEN CutNewest(l, c - 1, floor) ELSE c
\* trimOldest(keeping:protecting:) on window f..h: the first turn that stays.
RECURSIVE CutOldest(_, _, _, _)
CutOldest(f, h, kept, ceiling) == IF f < ceiling /\ h - f > Max(kept, 1) /\ Over(f, h) THEN CutOldest(f + 1, h, kept, ceiling) ELSE f

Fills == Content < V
HasRoom == Count(lo, hi) + PageT <= MaxT /\ Sum(W, lo, hi) + PageW <= MaxW

Init ==
    /\ H \in [0..N - 1 -> Heights]
    /\ W \in [0..N - 1 -> Weights]
    /\ \A i \in 0..N - 1 : H[i] = 0 => W[i] = 0
    /\ hi = N
    /\ lo = PageBefore(N)
    /\ y = Clamp(Sum(H, lo, hi), Sum(H, lo, hi) - V)   \* opens at the end
    /\ idle = 0

\* You scroll anywhere in what's loaded.
Scroll ==
    /\ \E to \in 0..Max(0, Content - V) : y' = to
    /\ idle' = 0
    /\ UNCHANGED <<H, W, lo, hi>>

\* Doesn't fill the view: the page before, nothing let go.
Fill ==
    /\ Fills /\ lo > 0
    /\ RoomGuard => HasRoom
    /\ LET nl == PageBefore(lo) IN
        /\ lo' = nl
        /\ y' = Clamp(Sum(H, nl, hi), y + Sum(H, nl, lo))
    /\ idle' = idle + 1
    /\ UNCHANGED <<H, W, hi>>

\* Near the top: the page before (the list keeps your place), then the newest over the limit go.
Earlier ==
    /\ lo > 0 /\ ~Fills /\ ~AtBottom /\ y < Margin
    /\ LET nl == PageBefore(lo)
           y1 == y + Sum(H, nl, lo)
           floor == IF Protect /\ \E i \in nl..hi - 1 : Near(nl, i, y1)
                    THEN (CHOOSE i \in nl..hi - 1 : Near(nl, i, y1) /\ \A j \in nl..hi - 1 : Near(nl, j, y1) => j <= i) - nl + 1
                    ELSE 0
           c == CutNewest(nl, hi - nl, Max(Max(lo - nl, 1), floor))
       IN /\ lo' = nl
          /\ hi' = nl + c
          /\ y' = Clamp(Sum(H, nl, nl + c), y1)
    /\ idle' = idle + 1
    /\ UNCHANGED <<H, W>>

\* Near the bottom of a window that doesn't reach the end: the page after, then the oldest over the limit go.
Later ==
    /\ hi < N /\ y + V > Content - Margin
    /\ LET nh == PageAfter(hi)
           ceiling == IF Protect /\ \E i \in lo..nh - 1 : Near(lo, i, y)
                      THEN CHOOSE i \in lo..nh - 1 : Near(lo, i, y) /\ \A j \in lo..nh - 1 : Near(lo, j, y) => i <= j
                      ELSE nh
           f == CutOldest(lo, nh, nh - hi, ceiling)
       IN /\ hi' = nh
          /\ lo' = f
          /\ y' = Clamp(Sum(H, f, nh), y - Sum(H, lo, f))
    /\ idle' = idle + 1
    /\ UNCHANGED <<H, W>>

\* Following the file: each poll lets the oldest over the limit go (trimToLatest). Anywhere, not only at the end:
\* a long answer holds the view at its first line (ReaderView.answerPlace), with the rest of it below. (There the code reads no
\* earlier page until you scroll; the model lets it, which is more than it does.)
Poll ==
    /\ hi = N
    /\ LET ceiling == IF Protect /\ \E i \in lo..hi - 1 : Near(lo, i, y)
                      THEN CHOOSE i \in lo..hi - 1 : Near(lo, i, y) /\ \A j \in lo..hi - 1 : Near(lo, j, y) => i <= j
                      ELSE hi
           f == CutOldest(lo, hi, hi - Max(lo, PageBefore(hi)), ceiling)
       IN /\ f > lo
          /\ lo' = f
          /\ y' = Clamp(Sum(H, f, hi), y - Sum(H, lo, f))
    /\ idle' = idle + 1
    /\ UNCHANGED <<H, W, hi>>

Paging == Fill \/ Earlier \/ Later \/ Poll
Next == Scroll \/ Paging
Spec == Init /\ [][Next]_vars

TypeOK == 0 <= lo /\ lo < hi /\ hi <= N /\ y \in 0..Max(0, Content - V)

\* Left alone, Chat settles: it never pages back and forth for as long as you look.
Settles == idle <= IdleBound

\* It never lets go of the turn you are reading.
KeepsWhatYouRead == [][Paging => Reading \in lo'..hi' - 1]_vars

\* A view it doesn't fill means it reached the first message: the earlier ones can always be scrolled to.
NeverStuckShort == (Fills /\ lo > 0) => ENABLED Fill

\* There's always something to see, unless there's nothing in the whole conversation up to there.
ShowsSomething == Content = 0 => lo = 0
=============================================================================
