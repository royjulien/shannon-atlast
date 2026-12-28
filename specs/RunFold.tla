------------------------------ MODULE RunFold ------------------------------
(* One session per routine (AppModel.foldRuns and canFold, Sources/Shannon/Model/Routines.swift): when a routine runs
   again, or you leave one of its runs, the runs that are done give way to the latest one. Their sessions close, and
   their conversations are listed above the latest one's, in its chat (TerminalTab.earlierRuns).

   What can go wrong: a run closed at work, while it asks you something, while you read it or with words of yours in
   its field; or a conversation that is in no chat any more. *)
EXTENDS Naturals

CONSTANTS
    N,          \* runs
    KeepBusy,   \* a run at work, or waiting for you, stays
    KeepScreen, \* so does the one you're reading
    KeepWords,  \* and one with words in its field
    TakeTheirs  \* the latest run also takes the earlier runs the closed one had

VARIABLES
    state,  \* of each run: none, work, asks, done, closed
    above,  \* the runs listed above each run's own conversation
    on,     \* the run its window is on (0: another chat)
    here,   \* you're in front of that window
    words   \* runs with words of yours in the field
vars == <<state, above, on, here, words>>

Runs == 1..N
IsOpen(s, i) == s[i] \in {"work", "asks", "done"}
Latest(s) == IF \E i \in Runs : IsOpen(s, i) THEN CHOOSE i \in Runs : IsOpen(s, i) /\ \A j \in Runs : IsOpen(s, j) => j <= i ELSE 0

CanFold(s, a, i) ==
    /\ IsOpen(s, i) /\ i # Latest(s)
    /\ KeepBusy => s[i] = "done"
    /\ KeepScreen => ~(here /\ a = i)
    /\ KeepWords => i \notin words

\* The runs as `s`, with the window on `a`, folded.
Fold(s, a) ==
    LET gone == {i \in Runs : CanFold(s, a, i)}
        last == Latest(s)
        theirs == IF TakeTheirs THEN UNION {above[i] : i \in gone} ELSE {}
    IN /\ state' = [i \in Runs |-> IF i \in gone THEN "closed" ELSE s[i]]
       /\ above' = [i \in Runs |-> IF i = last THEN above[i] \cup gone \cup theirs ELSE IF i \in gone THEN {} ELSE above[i]]
       /\ on' = IF a \in gone THEN last ELSE a
       /\ words' = words \ gone

Init == state = [i \in Runs |-> "none"] /\ above = [i \in Runs |-> {}] /\ on = 0 /\ here = TRUE /\ words = {}

\* The routine's time comes (or Run Now).
Start(i) == /\ state[i] = "none" /\ \A j \in Runs : j < i => state[j] # "none"
            /\ Fold([state EXCEPT ![i] = "work"], on) /\ UNCHANGED here
Goes(i, from, to) == state[i] = from /\ state' = [state EXCEPT ![i] = to] /\ UNCHANGED <<above, on, here, words>>
\* You go to a run, or to another chat: what you leave can fold.
Go(a) == a # on /\ here /\ (IF a = 0 THEN TRUE ELSE IsOpen(state, a)) /\ Fold(state, a) /\ UNCHANGED here
Come == here' = ~here /\ UNCHANGED <<state, above, on, words>>
Write == here /\ on # 0 /\ words' = words \cup {on} /\ UNCHANGED <<state, above, on, here>>
Send == here /\ on \in words /\ state[on] = "done" /\ words' = words \ {on} /\ state' = [state EXCEPT ![on] = "work"]
        /\ UNCHANGED <<above, on, here>>

Next == \/ \E i \in Runs : Start(i) \/ Goes(i, "work", "done") \/ Goes(i, "work", "asks") \/ Goes(i, "asks", "work")
        \/ \E a \in 0..N : Go(a)
        \/ Come \/ Write \/ Send
Spec == Init /\ [][Next]_vars

\* Each run is a session, or listed above one: once, in one place.
NothingLost == \A i \in Runs : state[i] = "closed" => \E j \in Runs : IsOpen(state, j) /\ i \in above[j]
ListedOnce == \A i, j \in Runs : i # j => above[i] \cap above[j] = {}
\* The window is never on a session that's gone.
OnSomething == IF on = 0 THEN TRUE ELSE IsOpen(state, on)
\* Nothing of yours, or still going on, is closed; nor what you're reading, unless you leave it yourself.
RunsAgain == \E n \in Runs : state[n] = "none" /\ state'[n] # "none"
NeverUnderYou == [][\A i \in Runs : IsOpen(state, i) /\ state'[i] = "closed" =>
                        state[i] = "done" /\ i \notin words /\ ~(RunsAgain /\ here /\ on = i)]_vars
\* Once it has run again, what's left beside the latest has a reason to be.
OneSession == [][\A n \in Runs : state[n] = "none" /\ state'[n] # "none" =>
                    \A i \in Runs : IsOpen(state', i) /\ i # n => state'[i] # "done" \/ i \in words' \/ (here' /\ on' = i)]_vars
=============================================================================
