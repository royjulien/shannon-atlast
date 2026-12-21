---- MODULE AISessions ----
\* Which conversation each ChatGPT, Grok or Gemini tab follows and saves, as the code does it.
\* Two tabs of one AI in one folder. Their apps don't say which session file is theirs: Shannon works it out
\* (Sources/Shannon/Terminal/OtherAIWatcher.swift: attach, sessionFile; Sources/ShannonCore/AISessionMatch.swift: pick)
\* and saves the session it found as the tab's own, to resume next launch (AppModel.swift, where it saves agentSession).
\*
\* What happened on 2026-12-20: Echo was resumed with nothing new to write, a new tab started next to it, and the
\* new tab's file went to Echo. Echo showed and saved the new conversation; the new tab showed nothing.
EXTENDS Naturals, FiniteSets

Tabs == {"A", "B"}
None == "none"
\* "s0" is A's conversation from before; "nA", "nB" are the ones a tab's app begins when started new.
Ids == {"s0", "nA", "nB"}
Owner == [i \in Ids |-> IF i = "nB" THEN "B" ELSE "A"]
NewId(t) == IF t = "A" THEN "nA" ELSE "nB"
MaxTime == 4

CONSTANTS ByID,     \* a resumed session's file is the one with its id (AISessionMatch.resumed); else found like a new one's
          Rivals,   \* a file begun after another new session started is that one's (OtherAIWatcher.waiting)
          OpenFiles, \* the file an app has open is its own, and never another's (ProcessInspector.openFiles, OtherAIWatcher.ownFile)
          Fallback  \* a new session with no file begun since it started follows one only written to since, for now
\* (the code now does that only for a session resumed without naming it, `codex resume --last`, not modeled here)

VARIABLES now,        \* a clock, in steps
          saved,      \* the session each tab keeps to resume (layout.json, agentSession.sessionID)
          running,    \* its app runs
          resumed,    \* the session id its command line resumes (None: a new session)
          start,      \* when its app started
          exists, made, written,  \* each session's file: there yet, when it began (Codex: its name), last written
          holds,      \* the tab whose app has the file open (Codex keeps its rollout open from its first message)
          source, prov,           \* the file its watcher follows; picked for being written to, not made, since
          claimed,    \* OtherAIWatcher.claimed: files a watcher follows
          waiting,    \* OtherAIWatcher.waiting: new sessions that asked and have no file of their own yet
          launches    \* Shannon quit and reopened this many times

vars == <<now, saved, running, resumed, start, exists, made, written, holds, source, prov, claimed, waiting, launches>>
files == <<exists, made, written, holds>>

Init == /\ now = 1
        \* A has a conversation to resume (Echo), or is a new tab too.
        /\ saved \in {[t \in Tabs |-> IF t = "A" THEN "s0" ELSE None], [t \in Tabs |-> None]}
        /\ running = [t \in Tabs |-> FALSE] /\ resumed = [t \in Tabs |-> None] /\ start = [t \in Tabs |-> 0]
        /\ exists = [i \in Ids |-> i = "s0"] /\ made = [i \in Ids |-> 0] /\ written = [i \in Ids |-> 0] /\ holds = [i \in Ids |-> None]
        /\ source = [t \in Tabs |-> None] /\ prov = [t \in Tabs |-> FALSE]
        /\ claimed = {} /\ waiting = {} /\ launches = 0

\* The session the tab's app is really in.
Truth(t) == IF resumed[t] # None THEN resumed[t] ELSE NewId(t)

Tick == /\ now < MaxTime /\ now' = now + 1 /\ UNCHANGED <<saved, running, resumed, start, files, source, prov, claimed, waiting, launches>>

\* Shannon opens the tab's AI: `codex resume <id>` for a saved session (ClaudeCode.swift, resumeCommand), else a new one.
\* A resumed Codex opens its file at once (lsof on a resumed `codex resume <id>`), even with nothing new to write.
Start(t) == /\ ~running[t] /\ running' = [running EXCEPT ![t] = TRUE]
            /\ resumed' = [resumed EXCEPT ![t] = saved[t]] /\ start' = [start EXCEPT ![t] = now]
            /\ holds' = IF saved[t] # None /\ exists[saved[t]] THEN [holds EXCEPT ![saved[t]] = t] ELSE holds
            /\ UNCHANGED <<now, saved, exists, made, written, source, prov, claimed, waiting, launches>>

\* You send a message: a new session's app writes its file then, dated when it began; a resumed one adds to its own.
Write(t) == /\ running[t]
            /\ LET i == Truth(t) IN
               /\ exists' = [exists EXCEPT ![i] = TRUE]
               /\ made' = [made EXCEPT ![i] = IF exists[i] THEN made[i] ELSE start[t]]
               /\ written' = [written EXCEPT ![i] = now]
               /\ holds' = [holds EXCEPT ![i] = t]
            /\ UNCHANGED <<now, saved, running, resumed, start, source, prov, claimed, waiting, launches>>

\* ---- OtherAIWatcher.attach, every 2 seconds while it has no file of its own
Later(t) == IF Rivals THEN {start[u] : u \in {w \in waiting : w # t /\ start[w] > start[t]}} ELSE {}
OthersLater(t, i) == \E r \in Later(t) : r <= made[i]
\* AISessionMatch.pick, over the files no other watcher follows (taken: claimed, its own included).
Cands(t) == {i \in Ids : exists[i] /\ i \notin claimed /\ ~(OpenFiles /\ holds[i] \notin {None, t})}
Held(t) == {i \in Ids : OpenFiles /\ holds[i] = t}
Begun(t) == {i \in Cands(t) : written[i] >= start[t] /\ made[i] >= start[t] /\ ~OthersLater(t, i)}
Recent(t) == {i \in Cands(t) : written[i] >= start[t] /\ ~OthersLater(t, i)}
Closest(S, t) == CHOOSE i \in S : \A j \in S : made[i] - start[t] <= made[j] - start[t]
Newest(S) == CHOOSE i \in S : \A j \in S : written[i] >= written[j]
\* <<file, made>> or None
Pick(t) == IF Held(t) # {} THEN <<CHOOSE i \in Held(t) : TRUE, TRUE>>
           ELSE IF ByID /\ resumed[t] # None
           THEN (IF resumed[t] \in Cands(t) THEN <<resumed[t], TRUE>> ELSE None)
           ELSE IF Begun(t) # {} THEN <<Closest(Begun(t), t), TRUE>>
           ELSE IF Fallback /\ Recent(t) # {} THEN <<Newest(Recent(t)), FALSE>>
           ELSE None

Watch(t) == /\ running[t] /\ (source[t] = None \/ prov[t] \/ (Held(t) # {} /\ source[t] \notin Held(t)))
            /\ LET p == Pick(t)
                   w == IF resumed[t] = None \/ ~ByID THEN waiting \cup {t} ELSE waiting IN
               IF p = None \/ p[1] = source[t]
               THEN /\ waiting' = w /\ UNCHANGED <<source, prov, claimed>>
               ELSE /\ source' = [source EXCEPT ![t] = p[1]] /\ prov' = [prov EXCEPT ![t] = ~p[2]]
                    /\ claimed' = (claimed \ {source[t]}) \cup {p[1]}
                    /\ waiting' = IF p[2] THEN w \ {t} ELSE w
            /\ UNCHANGED <<now, saved, running, resumed, start, files, launches>>

\* ---- AppModel: the session the tab follows is saved as the tab's, unless another tab has it saved.
Save(t) == /\ source[t] # None /\ saved[t] # source[t]
           /\ ~\E u \in Tabs \ {t} : saved[u] = source[t]
           /\ saved' = [saved EXCEPT ![t] = source[t]]
           /\ UNCHANGED <<now, running, resumed, start, files, source, prov, claimed, waiting, launches>>

\* Quit and reopen: every app and watcher starts over; what was saved stays.
\* It takes longer than the few seconds a file's dates are allowed to be off by (AISessionMatch.pick: start - 5s).
Relaunch == /\ launches < 1 /\ launches' = launches + 1 /\ now < MaxTime /\ now' = now + 1
            /\ running' = [t \in Tabs |-> FALSE] /\ source' = [t \in Tabs |-> None] /\ prov' = [t \in Tabs |-> FALSE]
            /\ claimed' = {} /\ waiting' = {}
            /\ holds' = [i \in Ids |-> None]
            /\ UNCHANGED <<saved, resumed, start, exists, made, written>>

Next == Tick \/ Relaunch \/ \E t \in Tabs : Start(t) \/ Write(t) \/ Watch(t) \/ Save(t)
Spec == Init /\ [][Next]_vars

\* ---- What must hold
TypeOK == /\ saved \in [Tabs -> Ids \cup {None}] /\ source \in [Tabs -> Ids \cup {None}]
\* A tab's chat never shows another tab's conversation, not even for a moment.
ShowsItsOwn == \A t \in Tabs : source[t] # None => Owner[source[t]] = t
\* Two tabs never follow one file.
NeverShared == \A t, u \in Tabs : t # u /\ source[t] # None => source[t] # source[u]
\* What a tab saves to reopen is its own conversation: reopening never brings back another tab's, or loses its own.
SavesItsOwn == \A t \in Tabs : saved[t] # None => Owner[saved[t]] = t
\* A tab whose conversation has a file is shown it once its watcher looks (checked as: following a file it made is right).
MadeIsTrue == \A t \in Tabs : source[t] # None /\ ~prov[t] => source[t] = Truth(t)
====
