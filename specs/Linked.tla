------------------------------- MODULE Linked -------------------------------
(* Linked chats (LinkedAsks in ChatLinks.swift, AppModel.carry and askChat in LinkedChats.swift): AIs of one     *)
(* thread ask each other, you ask them with @, and you write in any of their chats yourself. Each question waits *)
(* for its chat to be free, is sent, and its answer read from that chat's conversation. A chat can close at any  *)
(* moment.                                                                                                       *)
EXTENDS Naturals, Sequences, FiniteSets, TLC

CONSTANTS
    Chats,
    NoCircle,   \* a chat that waits for your answer, itself or through others, can't be asked
    Queue,      \* one question at a time in a chat, and only while its AI has nothing to do
    ByMessage,  \* the answer is the one to that very message, not the last thing the AI said
    OneAsks,    \* one question at a time is being prepared in a thread (you may be asked whether it may)
    Limit, MaxAsks, MaxYours, MaxCloses

None == 0
Yours == 99     \* what an AI does when you wrote to it yourself

VARIABLES
    asks,       \* every question: from, to, byUser, state, and which message its answer is the answer to
    doing,      \* per chat, what its AI works on: a question's number, Yours, or nothing
    inbox,      \* per chat, messages typed in it that its AI hasn't begun
    waits,      \* per chat, the question whose answer its AI waits for (chat_ask, chat_wait)
    said,       \* per chat, what its AI has answered, in order
    preparing,  \* per chat, who its AI is about to ask
    count,      \* questions between AIs since you last wrote, or let them go on
    open,       \* the chats still there
    yours, closes

vars == <<asks, doing, inbox, waits, said, preparing, count, open, yours, closes>>

Ids == DOMAIN asks
IsOpen(i) == asks[i].state \in {"waiting", "sent"}

Init ==
    /\ asks = <<>> /\ doing = [c \in Chats |-> None] /\ inbox = [c \in Chats |-> <<>>] /\ waits = [c \in Chats |-> None]
    /\ said = [c \in Chats |-> <<>>] /\ preparing = [c \in Chats |-> None] /\ count = 0 /\ open = Chats
    /\ yours = 0 /\ closes = 0

\* LinkedAsks.waits: that chat's AI waits for `other`, itself or through the ones it asked.
RECURSIVE Reach(_, _)
Reach(from, seen) ==
    LET next == {asks[i].to : i \in {k \in Ids : IsOpen(k) /\ ~asks[k].byUser /\ asks[k].from \in from}} \ seen
    IN IF next = {} THEN seen ELSE Reach(next, seen \cup next)
WaitsFor(chat, other) == other \in Reach({chat}, {chat})

\* You write in a chat yourself: its AI takes it when it's done with what it does.
YouWrite(c) ==
    /\ c \in open /\ yours < MaxYours /\ yours' = yours + 1 /\ count' = 0
    /\ inbox' = [inbox EXCEPT ![c] = Append(@, Yours)]
    /\ UNCHANGED <<asks, doing, waits, said, preparing, open, closes>>

\* "@Codex …": no AI waits for that answer.
YouAsk(c, d) ==
    /\ c # d /\ {c, d} \subseteq open /\ yours < MaxYours /\ Len(asks) < MaxAsks /\ yours' = yours + 1 /\ count' = 0
    /\ asks' = Append(asks, [from |-> c, to |-> d, byUser |-> TRUE, state |-> "waiting", got |-> None])
    /\ UNCHANGED <<doing, inbox, waits, said, preparing, open, closes>>

\* An AI at work calls chat_ask. What it may is looked at first; you may be asked, so time goes by.
Prepare(c, d) ==
    /\ c # d /\ {c, d} \subseteq open /\ doing[c] # None /\ waits[c] = None /\ preparing[c] = None
    /\ OneAsks => \A e \in Chats : preparing[e] = None
    /\ NoCircle => ~WaitsFor(d, c)
    /\ count < Limit /\ Len(asks) < MaxAsks
    /\ preparing' = [preparing EXCEPT ![c] = d]
    /\ UNCHANGED <<asks, doing, inbox, waits, said, count, open, yours, closes>>

\* LinkedAsks.add looks at the circle once more: refused, the AI goes on without.
Ask(c) ==
    /\ preparing[c] # None /\ preparing' = [preparing EXCEPT ![c] = None]
    /\ IF Len(asks) < MaxAsks /\ preparing[c] \in open /\ (NoCircle => ~WaitsFor(preparing[c], c))
       THEN /\ asks' = Append(asks, [from |-> c, to |-> preparing[c], byUser |-> FALSE, state |-> "waiting", got |-> None])
            /\ waits' = [waits EXCEPT ![c] = Len(asks) + 1] /\ count' = count + 1
       ELSE UNCHANGED <<asks, waits, count>>
    /\ UNCHANGED <<doing, inbox, said, open, yours, closes>>

\* AppModel.carry: isNext, and isFree.
Send(i) ==
    LET d == asks[i].to IN
    /\ asks[i].state = "waiting" /\ d \in open
    /\ Queue => /\ doing[d] = None /\ inbox[d] = <<>>
                /\ \A k \in Ids : k < i /\ asks[k].to = d => ~IsOpen(k)
    /\ asks' = [asks EXCEPT ![i].state = "sent"]
    /\ inbox' = [inbox EXCEPT ![d] = Append(@, i)]
    /\ UNCHANGED <<doing, waits, said, preparing, count, open, yours, closes>>

\* The AI begins a message.
Take(c) ==
    /\ c \in open /\ doing[c] = None /\ inbox[c] # <<>>
    /\ doing' = [doing EXCEPT ![c] = Head(inbox[c])] /\ inbox' = [inbox EXCEPT ![c] = Tail(@)]
    /\ UNCHANGED <<asks, waits, said, preparing, count, open, yours, closes>>

\* It answers it.
Finish(c) ==
    /\ doing[c] # None /\ waits[c] = None /\ preparing[c] = None
    /\ said' = [said EXCEPT ![c] = Append(@, doing[c])] /\ doing' = [doing EXCEPT ![c] = None]
    /\ UNCHANGED <<asks, inbox, waits, preparing, count, open, yours, closes>>

\* LinkedAsk.outcome: the chat is free, and what it said is there to read.
Read(i) ==
    LET d == asks[i].to IN
    /\ asks[i].state = "sent" /\ d \in open /\ doing[d] = None /\ said[d] # <<>>
    /\ ByMessage => \E k \in DOMAIN said[d] : said[d][k] = i
    /\ asks' = [asks EXCEPT ![i].state = "answered", ![i].got = IF ByMessage THEN i ELSE said[d][Len(said[d])]]
    /\ UNCHANGED <<doing, inbox, waits, said, preparing, count, open, yours, closes>>

\* The tool gives its AI the answer, or why there's none.
Told(c) ==
    /\ waits[c] # None /\ ~IsOpen(waits[c]) /\ waits' = [waits EXCEPT ![c] = None]
    /\ UNCHANGED <<asks, doing, inbox, said, preparing, count, open, yours, closes>>

\* A chat is closed, or its AI quits: what it was asked fails.
Close(c) ==
    /\ c \in open /\ closes < MaxCloses /\ closes' = closes + 1 /\ open' = open \ {c}
    /\ doing' = [doing EXCEPT ![c] = None] /\ inbox' = [inbox EXCEPT ![c] = <<>>] /\ waits' = [waits EXCEPT ![c] = None]
    /\ preparing' = [preparing EXCEPT ![c] = None]
    /\ asks' = [i \in Ids |-> IF asks[i].to = c /\ IsOpen(i) THEN [asks[i] EXCEPT !.state = "failed"] ELSE asks[i]]
    /\ UNCHANGED <<said, count, yours>>

Next ==
    \/ \E c, d \in Chats : YouAsk(c, d) \/ Prepare(c, d)
    \/ \E c \in Chats : YouWrite(c) \/ Ask(c) \/ Take(c) \/ Finish(c) \/ Told(c) \/ Close(c)
    \/ \E i \in Ids : Send(i) \/ Read(i)

Fair ==
    /\ \A c \in Chats : WF_vars(Ask(c)) /\ WF_vars(Take(c)) /\ WF_vars(Finish(c)) /\ WF_vars(Told(c))
    /\ \A i \in 1..MaxAsks : WF_vars(i \in Ids /\ Send(i)) /\ WF_vars(i \in Ids /\ Read(i))

Spec == Init /\ [][Next]_vars /\ Fair

\* An answer is the answer to what was asked.
RightAnswer == \A i \in Ids : asks[i].state = "answered" => asks[i].got = i
\* A chat never holds two questions, nor one behind something you gave it before.
OneAtATime == \A c \in Chats : Cardinality({i \in Ids : asks[i].state = "sent" /\ asks[i].to = c /\ ~\E k \in DOMAIN said[c] : said[c][k] = i}) <= 1
\* The AIs don't go on by themselves past the limit.
YouAreAsked == count <= Limit
\* Nobody waits for ever: every question ends, and every AI gets to finish.
Ends == \A i \in 1..MaxAsks : (i \in Ids /\ IsOpen(i)) ~> (i \in Ids /\ ~IsOpen(i))
NobodyStuck == \A c \in Chats : (waits[c] # None) ~> (waits[c] = None)
=============================================================================
