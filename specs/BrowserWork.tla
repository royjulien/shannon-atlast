---------------------------- MODULE BrowserWork ----------------------------
(* When an AI is said to be using the browser (the orange circle on its tabs): Session.ask and answer
   (Sources/AtlastKit/Session.swift), ClaudeTools.call, and BrowserScript, whose steps are tasks of their own.

   What went wrong: a program asked you something (may it open this file?), its two minutes were up before you
   answered, and your answer later put the AI back to work on nothing, for good. The step went on too, and opened a
   tab nobody was waiting for. *)
EXTENDS Naturals

CONSTANTS
    Calls,       \* calls the AI makes, each a program with one step that asks you something
    CountsCalls, \* once answered, it's at work only if a call still runs
    StopsSteps   \* a program that's stopped takes its step, and its question, with it

VARIABLES
    call,     \* of each call: new, runs, over, stopped
    step,     \* of its step: none, waits (for its turn to ask), asks, goes (you said yes), done
    state,    \* what the circle says: idle, working, needsYou
    stray     \* a step did something after its program was stopped
vars == <<call, step, state, stray>>

Running(c) == {i \in Calls : c[i] = "runs"}
Asking == {i \in Calls : step[i] = "asks"}

Init == call = [i \in Calls |-> "new"] /\ step = [i \in Calls |-> "none"] /\ state = "idle" /\ stray = FALSE

Begin(i) == /\ call[i] = "new" /\ call' = [call EXCEPT ![i] = "runs"] /\ step' = [step EXCEPT ![i] = "waits"]
            /\ state' = (IF state = "needsYou" THEN state ELSE "working")
            /\ UNCHANGED stray
\* One question at a time.
Ask(i) == /\ step[i] = "waits" /\ Asking = {} /\ step' = [step EXCEPT ![i] = "asks"] /\ state' = "needsYou" /\ UNCHANGED <<call, stray>>

Answered(c) == IF state # "needsYou" THEN state ELSE IF CountsCalls /\ Running(c) = {} THEN "idle" ELSE "working"
\* You say yes, or ten minutes go by.
Answer(i) == /\ step[i] = "asks" /\ \E s \in {"goes", "done"} : step' = [step EXCEPT ![i] = s]
             /\ state' = Answered(call) /\ UNCHANGED <<call, stray>>
Does(i) == /\ step[i] = "goes" /\ step' = [step EXCEPT ![i] = "done"] /\ stray' = (stray \/ call[i] = "stopped") /\ UNCHANGED <<call, state>>

After(c, s) == IF Running(c) = {} /\ s = "working" THEN "idle" ELSE s
\* A program can end by itself without waiting for its step (a last click): that one goes on.
Finish(i) == /\ call[i] = "runs" /\ call' = [call EXCEPT ![i] = "over"] /\ state' = After(call', state) /\ UNCHANGED <<step, stray>>
\* Its time is up, you paused it, or Esc in the chat.
Stop(i) == /\ call[i] = "runs" /\ call' = [call EXCEPT ![i] = "stopped"] /\ UNCHANGED stray
           /\ step' = (IF StopsSteps THEN [step EXCEPT ![i] = "done"] ELSE step)
           /\ state' = After(call', IF StopsSteps /\ step[i] = "asks" THEN Answered(call) ELSE state)

Next == \E i \in Calls : Begin(i) \/ Ask(i) \/ Answer(i) \/ Does(i) \/ Finish(i) \/ Stop(i)
Spec == Init /\ [][Next]_vars /\ \A i \in Calls : WF_vars(Ask(i)) /\ WF_vars(Answer(i)) /\ WF_vars(Does(i)) /\ WF_vars(Finish(i))

\* The circle says what's so.
OrangeMeansWork == state = "working" => Running(call) # {}
NeedsYouMeansAsked == state = "needsYou" <=> Asking # {}
NothingAfterTheEnd == ~stray
\* It comes to rest once its calls are over.
Rests == []((\A i \in Calls : call[i] # "runs") => <>(state = "idle" \/ \E i \in Calls : call[i] = "runs"))
=============================================================================
