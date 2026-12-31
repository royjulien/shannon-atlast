------------------------------ MODULE AIChats ------------------------------
(* What Chat makes of the file another AI's app writes, as it writes it. The app (ChatGPT's Codex, the richest   *)
(* of the three) writes lines; AIMirror turns each into Claude Code's; Conversation puts those in turns. In      *)
(* between, the watcher may take a turn for done because the screen went quiet, and Chat may take your last      *)
(* message back to its field. Each step and message carries the number of the turn it truly is of, so the        *)
(* invariants can say where it went.                                                                             *)
EXTENDS Naturals, Sequences, FiniteSets

CONSTANTS
    Turns,            \* how many turns happen
    Steps,            \* how many steps each has, at most
    KnowsPictures,    \* a message with a picture is read as yours (Codex puts it in tags of its own)
    UsesAppsCopy,     \* the app's own note of what you typed counts too
    OwnTurns,         \* a turn nobody wrote for gets a turn in Chat
    KeepsFinal,       \* what comes after an answer, in the same turn of the app's, gets a turn in Chat
    UsesLast,         \* the answer the app gives with the end of a turn is shown if it never came
    GuardsTakenBack,  \* what the app still says of a message taken back isn't put on the turn before
    TrustsItsFile     \* a turn its file has open isn't over for a quiet screen, while its app runs

VARIABLES
    now,       \* the true turn going on, 0 before the first
    busy,      \* the app has a turn open
    kind,      \* who began it: "you" | "own"
    copies,    \* copies of your message still to be written
    pic,       \* your message has a picture
    n,         \* steps in this turn
    ended,     \* its answer: "no" | "said" | "kept" (only told with its end)
    unread,    \* lines written and not read yet
    sent,      \* true turns that a message of yours began, or that hold one: sent, both copies written
    answered,  \* true turns that ended with an answer
    back,      \* true turns whose message went back to the field
    returning, \* the message Chat is about to take back, 0 if none
    m,         \* the mirror: open, task, own, worked, said, begun, shown
    chat,      \* turns in Chat: [msg |-> true turn or 0, steps |-> Seq([t, k]), closed |-> BOOLEAN]
    taken      \* Chat took the last message back, and nothing began since

file == <<now, busy, kind, copies, pic, n, ended, sent, answered, back, returning>>
vars == <<file, unread, m, chat, taken>>

Init ==
    /\ now = 0 /\ busy = FALSE /\ kind = "you" /\ copies = {} /\ pic = FALSE /\ n = 0 /\ ended = "no"
    /\ unread = <<>> /\ sent = {} /\ answered = {} /\ back = {} /\ returning = 0
    /\ m = [open |-> FALSE, task |-> FALSE, own |-> FALSE, worked |-> FALSE, said |-> FALSE, begun |-> FALSE, shown |-> {}]
    /\ chat = <<>> /\ taken = FALSE

-----------------------------------------------------------------------------
(* The app writes                                                                                                *)

Write(line) == unread' = Append(unread, line)
Line(k) == [k |-> k, t |-> now, copy |-> "", pic |-> FALSE]
Room == Len(unread) < 3

StartAsked ==
    /\ ~busy /\ now < Turns /\ Room /\ returning = 0
    /\ now' = now + 1 /\ busy' = TRUE /\ kind' = "you" /\ copies' = {"ai", "app"} /\ pic' \in BOOLEAN
    /\ n' = 0 /\ ended' = "no" /\ Write(Line("started"))
    /\ UNCHANGED <<sent, answered, back, returning, m, chat, taken>>

StartOwn ==
    /\ ~busy /\ now \in 1..(Turns - 1) /\ Room /\ returning = 0
    /\ now' = now + 1 /\ busy' = TRUE /\ kind' = "own" /\ copies' = {} /\ pic' = FALSE
    /\ n' = 0 /\ ended' = "no" /\ Write(Line("started"))
    /\ UNCHANGED <<sent, answered, back, returning, m, chat, taken>>

Copy == \E c \in copies:
    /\ busy /\ Room
    /\ copies' = copies \ {c}
    /\ sent' = IF copies' = {} THEN sent \cup {now} ELSE sent
    /\ Write([Line("message") EXCEPT !.copy = c, !.pic = pic])
    /\ UNCHANGED <<now, busy, kind, pic, n, ended, answered, back, returning, m, chat, taken>>

Work == \E k \in {"tool", "words"}:
    /\ busy /\ copies = {} /\ ended = "no" /\ n < Steps /\ Room
    /\ n' = n + 1 /\ Write(Line(k))
    /\ UNCHANGED <<now, busy, kind, copies, pic, ended, sent, answered, back, returning, m, chat, taken>>

(* Told right away, or only with the end of the turn.                                                            *)
Answer ==
    /\ busy /\ copies = {} /\ ended = "no" /\ Room
    /\ \/ ended' = "said" /\ Write(Line("answer"))
       \/ ended' = "kept" /\ UNCHANGED unread
    /\ answered' = answered \cup {now}
    /\ UNCHANGED <<now, busy, kind, copies, pic, n, sent, back, returning, m, chat, taken>>

(* Your answer to a question comes after its answer, or another message of yours, with the app's turn still      *)
(* open: truly something new.                                                                                    *)
GoesOn == \E by \in {"you", "own"}:
    /\ busy /\ ended = "said" /\ now < Turns /\ Room
    /\ now' = now + 1 /\ kind' = by /\ n' = (IF by = "own" THEN 1 ELSE 0) /\ ended' = "no"
    /\ copies' = (IF by = "you" THEN {"ai", "app"} ELSE {}) /\ pic' \in (IF by = "you" THEN BOOLEAN ELSE {FALSE})
    /\ IF by = "own" THEN unread' = Append(unread, [Line("tool") EXCEPT !.t = now + 1]) ELSE UNCHANGED unread
    /\ UNCHANGED <<busy, sent, answered, back, returning, m, chat, taken>>

Complete ==
    /\ busy /\ copies = {} /\ ended # "no" /\ Room
    /\ busy' = FALSE /\ Write(Line("completed"))
    /\ UNCHANGED <<now, kind, copies, pic, n, ended, sent, answered, back, returning, m, chat, taken>>

(* You stop it. Before anything came of it, your message goes back to the field: the app says so a line later,   *)
(* and Chat does it by itself when it sees the message in the app's field.                                       *)
Stop ==
    /\ busy /\ copies = {} /\ ended = "no" /\ Len(unread) < 2
    /\ busy' = FALSE
    /\ IF kind = "you" /\ n = 0
       THEN /\ unread' = unread \o <<Line("stopped"), Line("rolledback")>>
            /\ back' = back \cup {now} /\ returning' = now
       ELSE Write(Line("stopped")) /\ UNCHANGED <<back, returning>>
    /\ UNCHANGED <<now, kind, copies, pic, n, ended, sent, answered, m, chat, taken>>

(* The app is closed in the middle: nothing ends the turn.                                                       *)
Quit ==
    /\ busy /\ copies = {} /\ ended = "no" /\ busy' = FALSE
    /\ UNCHANGED <<now, kind, copies, pic, n, ended, sent, answered, back, returning, unread, m, chat, taken>>

-----------------------------------------------------------------------------
(* Conversation                                                                                                  *)

Last == Len(chat)
Closed(c) == IF Len(c) = 0 THEN c ELSE [c EXCEPT ![Len(c)].closed = TRUE]
Begin(c, msg) == Append(c, [msg |-> msg, steps |-> <<>>, closed |-> FALSE])
Add(c, step) == IF Len(c) = 0 THEN <<[msg |-> 0, steps |-> <<step>>, closed |-> FALSE]>>
                ELSE [c EXCEPT ![Len(c)].steps = Append(@, step)]
OnlyStopped(turn) == \A i \in 1..Len(turn.steps): turn.steps[i].k = "stop"
CanTakeBack(c) == Len(c) > 0 /\ c[Len(c)].msg # 0 /\ OnlyStopped(c[Len(c)])
TakeBackLast(c) == IF CanTakeBack(c) THEN SubSeq(c, 1, Len(c) - 1) ELSE c

(* The end of a turn, unless it's the end of one that isn't there any more.                                      *)
End(c, tk) == IF tk /\ GuardsTakenBack THEN c ELSE Closed(c)

-----------------------------------------------------------------------------
(* AIMirror, a line at a time                                                                                    *)

Step(line, k) ==
    LET own == m.own \/ (KeepsFinal /\ m.said /\ k = "tool")
        new == own /\ OwnTurns
        before == IF new THEN (IF m.open THEN End(chat, taken) ELSE chat) ELSE chat
    IN  /\ chat' = Add(IF new THEN Begin(before, 0) ELSE before, [t |-> line.t, k |-> k])
        /\ m' = [m EXCEPT !.open = TRUE, !.worked = TRUE, !.said = (k = "answer"), !.own = FALSE, !.begun = TRUE]
        /\ taken' = (taken /\ ~new)

Message(line) ==
    LET knows == IF line.copy = "ai" THEN KnowsPictures \/ ~line.pic ELSE UsesAppsCopy
        midTurn == m.task /\ m.open /\ ~m.own /\ ~m.said
    IN  IF ~knows \/ line.t \in m.shown THEN UNCHANGED <<m, chat, taken>>
        ELSE IF midTurn
        THEN /\ chat' = Add(chat, [t |-> line.t, k |-> "message"])
             /\ m' = [m EXCEPT !.shown = @ \cup {line.t}] /\ UNCHANGED taken
        ELSE /\ chat' = Begin(IF m.open THEN End(chat, taken) ELSE chat, line.t)
             /\ m' = [m EXCEPT !.open = TRUE, !.worked = FALSE, !.said = FALSE, !.own = FALSE, !.begun = TRUE, !.shown = @ \cup {line.t}]
             /\ taken' = FALSE

Read ==
    /\ unread # <<>>
    /\ unread' = Tail(unread)
    /\ LET line == Head(unread) IN
       CASE line.k = "started" ->
              /\ chat' = (IF m.open THEN End(chat, taken) ELSE chat)
              /\ m' = [m EXCEPT !.open = FALSE, !.task = TRUE, !.own = TRUE, !.said = FALSE, !.shown = {}]
              /\ UNCHANGED taken
         [] line.k = "message" -> Message(line)
         [] line.k \in {"tool", "words", "answer"} -> Step(line, line.k)
         [] line.k = "completed" ->
              (* What it said last is its answer, if it hasn't been shown. *)
              LET missing == UsesLast /\ line.t \in answered /\ ~m.said
                  new == missing /\ m.own /\ OwnTurns
                  c == IF missing THEN Add(IF new THEN Begin(chat, 0) ELSE chat, [t |-> line.t, k |-> "answer"]) ELSE chat
              IN  /\ chat' = (IF m.open \/ missing THEN End(c, taken /\ ~missing) ELSE c)
                  /\ m' = [m EXCEPT !.open = FALSE, !.task = FALSE, !.own = FALSE, !.worked = @ \/ missing, !.said = @ \/ missing]
                  /\ taken' = (taken /\ ~missing)
         [] line.k = "stopped" ->
              LET shows == (m.open \/ m.task) /\ ~m.own /\ ~(taken /\ GuardsTakenBack)
                  c == IF shows THEN Add(chat, [t |-> line.t, k |-> "stop"]) ELSE chat
              IN  /\ chat' = (IF m.open THEN End(c, taken) ELSE c)
                  /\ m' = [m EXCEPT !.open = FALSE, !.task = FALSE, !.own = FALSE]
                  /\ UNCHANGED taken
         [] line.k = "rolledback" ->
              /\ IF ~m.worked /\ m.begun /\ ~m.own /\ ~taken
                 THEN chat' = TakeBackLast(chat) /\ taken' = CanTakeBack(chat)
                 ELSE UNCHANGED <<chat, taken>>
              /\ m' = [m EXCEPT !.open = FALSE, !.begun = FALSE]
    /\ UNCHANGED file

(* The screen says nothing of work for a moment, whether or not it's over: the turn is taken for done, unless    *)
(* its file has it open. An app that quit in the middle (task still TRUE) was closed: AIMirror.isUnderway says    *)
(* no to a task from before the app was started, or silent for half an hour.                                     *)
Quiet ==
    /\ m.open /\ unread = <<>>
    /\ TrustsItsFile => ~(m.task /\ busy)
    /\ m' = [m EXCEPT !.open = FALSE]
    /\ chat' = End(chat, taken)
    /\ UNCHANGED <<file, unread, taken>>

(* Chat sees your message in the app's field again. The message itself was read long before.                     *)
TakeBack ==
    /\ returning # 0
    /\ \A i \in 1..Len(unread): unread[i].k # "message"
    /\ returning' = 0
    /\ IF ~taken /\ Last > 0 /\ chat[Last].msg = returning
       THEN chat' = TakeBackLast(chat) /\ taken' = CanTakeBack(chat)
       ELSE UNCHANGED <<chat, taken>>
    /\ UNCHANGED <<now, busy, kind, copies, pic, n, ended, sent, answered, back, unread, m>>

Next == StartAsked \/ StartOwn \/ Copy \/ Work \/ Answer \/ GoesOn \/ Complete \/ Stop \/ Quit \/ Read \/ Quiet \/ TakeBack
Spec == Init /\ [][Next]_vars /\ WF_vars(Read) /\ WF_vars(Quiet /\ ~busy) /\ WF_vars(TakeBack)

-----------------------------------------------------------------------------
(* The promises                                                                                                  *)

Shown(t) == Cardinality({i \in 1..Last: chat[i].msg = t})
            + Cardinality({p \in (1..Last) \X (1..(Steps + 4)): p[2] <= Len(chat[p[1]].steps)
                                                              /\ chat[p[1]].steps[p[2]] = [t |-> t, k |-> "message"]})

(* What you sent is in the conversation, once; so its gray bubble settles.                                       *)
EachMessageOnce ==
    /\ \A t \in 1..now: Shown(t) <= 1
    /\ unread = <<>> => \A t \in sent \ back: Shown(t) = 1

(* An answer that came stays the answer: no step after it puts it away.                                          *)
AnswersStay ==
    \A i \in 1..Last: \A a \in 1..Len(chat[i].steps): chat[i].steps[a].k = "answer" =>
        \A b \in (a + 1)..Len(chat[i].steps): chat[i].steps[b].k \notin {"tool", "stop"}

(* Each turn that ended with an answer shows it.                                                                 *)
AnswersCome ==
    (unread = <<>> /\ ~busy) => \A t \in answered: \E i \in 1..Last: \E a \in 1..Len(chat[i].steps): chat[i].steps[a] = [t |-> t, k |-> "answer"]

(* What it did is under what it did it for, and nothing else.                                                    *)
WorkIsWithItsMessage ==
    \A i \in 1..Last: \A a \in 1..Len(chat[i].steps):
        /\ chat[i].msg # 0 => chat[i].steps[a].t = chat[i].msg
        /\ chat[i].steps[a].t = chat[i].steps[1].t

(* One still going isn't called done: each time it was, you were told "ChatGPT is done".                         *)
NotDoneYet == [][~(busy /\ unread = <<>> /\ unread' = <<>> /\ m.open /\ ~m'.open)]_vars

(* One that's over doesn't go on spinning.                                                                       *)
TurnsEnd == [](~busy /\ unread = <<>> => <>(busy \/ unread # <<>> \/ ~m.open))
=============================================================================
