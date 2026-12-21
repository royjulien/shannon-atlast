---- MODULE Windows ----
\* Command-` : every window in turn (Sources/Shannon/App/AppDelegate.swift, WindowCycle). A web page with
\* the keyboard takes every command key it gets, so the app has to look at the key first.
EXTENDS Naturals
CONSTANT AppFirst              \* TRUE: as it is now. FALSE: as it was, macOS's own "next window" after the page
N == 3
VARIABLES key, page, presses, stuck
vars == <<key, page, presses, stuck>>
Init == key \in 1..N /\ page \in [1..N -> BOOLEAN] /\ presses = 0 /\ stuck = FALSE
Press == /\ presses < 2 * N /\ presses' = presses + 1 /\ UNCHANGED page
         /\ LET moves == AppFirst \/ ~page[key]
            IN key' = (IF moves THEN (key % N) + 1 ELSE key) /\ stuck' = ~moves
\* You click into the page, or out of it, in the window you're in.
Focus == /\ page' = [page EXCEPT ![key] = ~@] /\ UNCHANGED <<key, presses, stuck>>
Next == Press \/ Focus
Spec == Init /\ [][Next]_vars
EveryPressMoves == ~stuck
====
