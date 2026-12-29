------------------------------- MODULE Looks -------------------------------
(* What a tab says runs in it (TerminalSession.poll, look and take; LookGate, Sources/ShannonCore/LookGate.swift).
   It's looked at in the background (ProcessLook), so the answer comes back later: the program may have changed since,
   the shell may have ended, another may run in its place.

   What can go wrong: a tab that stays "working" when its AI is done, one that goes back to what it said before, or a
   closed shell that still reports. The look taken every second isn't in the model: what holds here holds without it. *)
EXTENDS Naturals

CONSTANTS
    Changes,   \* how often what runs there changes
    Shells,    \* shells, one after the other
    AskAgain,  \* asked while a look is out: another follows it
    OneAtATime,
    SameShell  \* a look about a shell that's gone is dropped

VARIABLES
    now,    \* what runs, as a count of changes
    shell,  \* the shell in the tab (0: ended), and how many there have been
    count,
    untold, \* it changed, and the tab hasn't been told to look yet (its title comes a moment later)
    out,    \* looks on their way
    again,
    shown   \* what the tab says: of which shell, and what
vars == <<now, shell, count, untold, out, again, shown>>

None == [shell |-> 0, value |-> 0]
Look(s) == [shell |-> s, value |-> 0, read |-> FALSE]
Asked(outs, s) == IF outs = {} \/ ~OneAtATime THEN outs \cup {Look(s)} ELSE outs

Init == /\ now = 0 /\ shell = 1 /\ count = 1 /\ untold = FALSE /\ again = FALSE /\ shown = None
        /\ out = {Look(1)}

Change == now < Changes /\ shell # 0 /\ now' = now + 1 /\ untold' = TRUE /\ UNCHANGED <<shell, count, out, again, shown>>
Ask == /\ untold /\ shell # 0 /\ untold' = FALSE
       /\ out' = Asked(out, shell)
       /\ again' = (again \/ (OneAtATime /\ AskAgain /\ out # {}))
       /\ UNCHANGED <<now, shell, count, shown>>
\* In the background: all of it is read at once here, and in a few milliseconds in the code.
Read(l) == /\ ~l.read /\ out' = (out \ {l}) \cup {[l EXCEPT !.read = TRUE, !.value = now]}
           /\ UNCHANGED <<now, shell, count, untold, again, shown>>
Back(l) == /\ l.read
           /\ shown' = IF ~SameShell \/ (shell # 0 /\ l.shell = shell) THEN [shell |-> l.shell, value |-> l.value] ELSE shown
           /\ out' = IF again /\ shell # 0 THEN (out \ {l}) \cup {Look(shell)} ELSE out \ {l}
           /\ again' = FALSE
           /\ UNCHANGED <<now, shell, count, untold>>
End == shell # 0 /\ shell' = 0 /\ untold' = FALSE /\ UNCHANGED <<now, count, out, again, shown>>
Restart == /\ shell = 0 /\ count < Shells /\ count' = count + 1 /\ shell' = count + 1
           /\ out' = Asked(out, count + 1)
           /\ again' = (again \/ (OneAtATime /\ AskAgain /\ out # {}))
           /\ UNCHANGED <<now, untold, shown>>

Looking == \E l \in out : Read(l) \/ Back(l)
Next == Change \/ Ask \/ Looking \/ End \/ Restart
Spec == Init /\ [][Next]_vars /\ WF_vars(Ask) /\ WF_vars(Looking)

\* Once nothing changes any more, the tab says what runs there.
Settles == <>[](shell # 0 => shown = [shell |-> shell, value |-> now])
NeverBack == [][shown'.shell = shown.shell => shown'.value >= shown.value]_shown
\* A shell that ended says nothing more.
QuietAfterEnd == [][shell # 0 /\ shown'.shell = shell]_shown
=============================================================================
