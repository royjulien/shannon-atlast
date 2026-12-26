----------------------------- MODULE TabWindows -----------------------------
(* Web tabs, the windows they're in, and one (or a group of them) held by the mouse (AtlastKit: TabWindows, TabPull; Shannon:
   AppModel+Atlast). One profile's tabs; windows can go to another profile and come back.

   A profile's first window shows the profile's own tabs ("own"), any other a set of its own (its space, named
   after the window here). Nothing in the sets changes while a tab is held: it moves when the button comes up. *)
EXTENDS Naturals, FiniteSets
CONSTANTS Windows, Tabs, Main,  \* Main: the window with sessions in it; the others only have web tabs
          Shares,               \* broken: a second window on the profile shows the same tabs as the first
          LosesParked,          \* broken: a space left for another profile isn't brought back when its window closes
          KeepsHolding,         \* broken: a tab or window that goes doesn't end the drag it's in
          MissesUp              \* broken: a release nobody told the app about isn't noticed
VARIABLES open,   \* windows on screen
          away,   \* those on another profile now, their space waiting
          set,    \* window -> the set it shows (or comes back to): "own", or itself
          at,     \* tab -> the set it's in, or "closed"
          held,   \* NoDrag, or the tabs in hand (one, or a group's): from which window, and over which row ("out": none)
          down    \* the mouse button
vars == <<open, away, set, at, held, down>>

NoDrag == [tabs |-> {}, from |-> "-", over |-> "-"]
In(s, a) == {t \in Tabs : a[t] = s}
Shown == {w \in open : w \notin away}          \* windows on the profile
OnOwn(o, a, s) == \E w \in o \ a : s[w] = "own"
Set(w, o, a, s) == IF Shares \/ ~OnOwn(o \ {w}, a, s) THEN "own" ELSE w
\* The sets as `a` puts them, without the windows that have nothing left: no session, no tab, not the only one.
Empty(w, a) == w # Main /\ w \notin away /\ In(set[w], a) = {}

Init == /\ open = {Main} /\ away = {} /\ set = [w \in Windows |-> "own"]
        /\ at = [t \in Tabs |-> "own"] /\ held = NoDrag /\ down = FALSE

PickUp(w, g) == /\ held = NoDrag /\ ~down /\ w \in Shown /\ g # {} /\ g \subseteq In(set[w], at)
                /\ held' = [tabs |-> g, from |-> w, over |-> w] /\ down' = TRUE
                /\ UNCHANGED <<open, away, set, at>>
Move(w) == /\ held # NoDrag /\ down /\ w \in Shown \cup {"out"} /\ held' = [held EXCEPT !.over = w]
           /\ UNCHANGED <<open, away, set, at, down>>
Esc == held # NoDrag /\ held' = NoDrag /\ UNCHANGED <<open, away, set, at, down>>

\* The button comes up. The app hears of it, or (another app took the mouse) sees it a moment later.
Up == /\ down /\ down' = FALSE /\ UNCHANGED <<open, away, set, at, held>>
Only == held.from # Main /\ In(set[held.from], at) = held.tabs   \* the window's all there is: it moves itself
Drop == /\ held # NoDrag /\ ~down /\ held' = NoDrag
        /\ \/ /\ held.over \in Shown
              /\ at' = [t \in Tabs |-> IF t \in held.tabs THEN set[held.over] ELSE at[t]]
              /\ open' = open \ (IF Cardinality(open) > 1 THEN {w \in {held.from} : Empty(w, at')} ELSE {})
              /\ UNCHANGED <<away, set>>
           \/ /\ held.over = "out"
              /\ IF Only THEN UNCHANGED <<open, away, set, at>>
                 ELSE \E n \in Windows \ (open \cup {Main}) :
                        /\ open' = open \cup {n} /\ set' = [set EXCEPT ![n] = n]
                        /\ at' = [t \in Tabs |-> IF t \in held.tabs THEN n ELSE at[t]] /\ UNCHANGED away
           \/ /\ held.over = "out" /\ ~Only /\ Windows \ (open \cup {Main}) = {} \* no room for another in this model
              /\ UNCHANGED <<open, away, set, at>>
        /\ UNCHANGED down

Ends(gone) == IF KeepsHolding THEN held
              ELSE IF held.tabs \subseteq gone \/ held.from \in gone THEN NoDrag
              ELSE [held EXCEPT !.tabs = @ \ gone, !.over = IF @ \in gone THEN "out" ELSE @]

CloseTab(t) == /\ at[t] # "closed" /\ at' = [at EXCEPT ![t] = "closed"]
               /\ LET last == {w \in Shown : set[w] = at[t] /\ Empty(w, at')}
                  IN open' = IF Cardinality(open) > 1 THEN open \ last ELSE open
               /\ held' = Ends({t} \cup (open \ open')) /\ UNCHANGED <<away, set, down>>
\* A space's tabs close with its window; the profile's own stay with it; a space left waiting goes back to them.
CloseWindow(w) == /\ w \in open /\ Cardinality(open) > 1 /\ open' = open \ {w} /\ away' = away \ {w}
                  /\ at' = [t \in Tabs |-> IF at[t] # w THEN at[t] ELSE IF w \notin away THEN "closed"
                                           ELSE IF LosesParked THEN w ELSE "own"]
                  /\ held' = Ends({w}) /\ UNCHANGED <<set, down>>
NewTab(w, t) == /\ w \in Shown /\ at[t] = "closed" /\ at' = [at EXCEPT ![t] = set[w]] /\ UNCHANGED <<open, away, set, held, down>>
\* A window with a tab in it: Command-N, or the tabs of a closed window coming back.
NewWindow(w, t) == /\ w \notin open /\ at[t] = "closed" /\ held = NoDrag /\ open' = open \cup {w}
                   /\ set' = [set EXCEPT ![w] = Set(w, open, away, set)]
                   /\ at' = [at EXCEPT ![t] = set'[w]] /\ UNCHANGED <<away, held, down>>

\* To another profile: a space with tabs waits for its window, the profile's own are free for another one.
Leave(w) == /\ w \in Shown /\ held = NoDrag /\ away' = away \cup {w} /\ UNCHANGED <<open, set, at, held, down>>
Return(w) == /\ w \in open \cap away /\ held = NoDrag /\ away' = away \ {w}
             /\ set' = [set EXCEPT ![w] = IF In(w, at) # {} THEN w ELSE Set(w, open, away, set)]
             /\ UNCHANGED <<open, at, held, down>>

\* Quit and opened again: each window on its tabs; spaces whose window is elsewhere go back to the profile, and
\* with no window on the profile's own, one that has a space takes its tabs there.
Relaunch == /\ held = NoDrag /\ ~down
            /\ LET back == [t \in Tabs |-> IF at[t] \in away THEN "own" ELSE at[t]]
               IN IF Shown # {} /\ ~OnOwn(open, away, set)
                  THEN \E w \in Shown : /\ set' = [set EXCEPT ![w] = "own"]
                                        /\ at' = [t \in Tabs |-> IF back[t] = w THEN "own" ELSE back[t]]
                  ELSE at' = back /\ UNCHANGED set
            /\ UNCHANGED <<open, away, held, down>>

Next == \/ \E w \in Windows, t \in Tabs : NewTab(w, t) \/ NewWindow(w, t)
        \/ \E w \in Windows, g \in SUBSET Tabs : PickUp(w, g)
        \/ \E w \in Windows \cup {"out"} : Move(w)
        \/ \E w \in Windows : CloseWindow(w) \/ Leave(w) \/ Return(w)
        \/ \E t \in Tabs : CloseTab(t)
        \/ Esc \/ Up \/ Drop \/ Relaunch
Spec == Init /\ [][Next]_vars /\ WF_vars(Up) /\ (IF MissesUp THEN TRUE ELSE WF_vars(Drop))

-----------------------------------------------------------------------------
\* No two windows show the same tabs: one could never be merged into the other, or taken from it.
NoneShared == \A v, w \in Shown : v # w => set[v] # set[w]
\* Every open tab is in a window, waits for one that's open, or is the profile's own (its next window has them).
NoneLost == \A t \in Tabs : at[t] \in {"closed", "own"} \/ at[t] \in open
\* What's in hand is still there to be dropped, and so are the window it's from and the one it's over.
HeldIsThere == held # NoDrag => /\ \A t \in held.tabs : at[t] = set[held.from] /\ held.from \in open
                                /\ held.over \in open \cup {"out"}
\* A window whose last tab goes, by a drag or its X, goes with it, unless it's the only one or has sessions.
NoneLeftEmpty == [][\A w \in Shown \ {Main} : (Cardinality(open) > 1 /\ w \in open' /\ w \notin away' /\ In(set[w], at) # {})
                       => In(set'[w], at') # {}]_vars
\* Every drag ends.
Ending == held # NoDrag ~> held = NoDrag
=============================================================================
