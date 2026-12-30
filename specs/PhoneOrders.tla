---------------------------- MODULE PhoneOrders ----------------------------
(* What you ask for on the phone, and the Mac doing it. An order goes over the Wi-Fi, through iCloud, or both. iCloud  *)
(* can keep one for as long as it likes, and show it again. The Mac can stop halfway, and the phone can let go of one. *)
(* Orders are 1..Orders, in the order you gave them. The first Picks of them answer the question that was open when    *)
(* you pressed.                                                                                                        *)
EXTENDS Naturals, Sequences, FiniteSets

CONSTANTS Orders, Picks, Questions, MaxCrashes,
    Most,          \* how many outcomes the Mac keeps
    WritesFirst,   \* an order is written down before it's done
    OneAtATime,    \* the phone sends one only once the Mac has the one before
    LooksAtNumber, \* one from before the last taken isn't done
    AsksWhich      \* an answer names its question

VARIABLES given, waiting, let, near, cloud, book, last, doing, done, crashes, question, seen, about, answered
vars == <<given, waiting, let, near, cloud, book, last, doing, done, crashes, question, seen, about, answered>>

Init == /\ given = 0 /\ waiting = <<>> /\ let = {} /\ near = <<>> /\ cloud = {} /\ book = <<>> /\ last = 0
        /\ doing = 0 /\ done = <<>> /\ crashes = 0 /\ question = 1 /\ seen = 1 /\ about = [o \in 1..Orders |-> 0] /\ answered = {}

In(s, x) == \E i \in 1..Len(s) : s[i] = x
Without(s, x) == SelectSeq(s, LAMBDA y : y # x)
Max(a, b) == IF a > b THEN a ELSE b
Kept(s) == IF Len(s) > Most THEN SubSeq(s, Len(s) - Most + 1, Len(s)) ELSE s

(* The phone *)
Give == /\ given < Orders
        /\ given' = given + 1 /\ waiting' = Append(waiting, given + 1)
        /\ about' = [about EXCEPT ![given + 1] = IF given + 1 <= Picks THEN seen ELSE 0]
        /\ UNCHANGED <<let, near, cloud, book, last, doing, done, crashes, question, seen, answered>>
Sendable == IF waiting = <<>> THEN {} ELSE IF OneAtATime THEN {waiting[1]} ELSE {waiting[i] : i \in 1..Len(waiting)}
SendNear == \E o \in Sendable : /\ ~In(near, o) /\ near' = Append(near, o)
            /\ UNCHANGED <<given, waiting, let, cloud, book, last, doing, done, crashes, question, seen, about, answered>>
SendCloud == \E o \in Sendable : /\ o \notin cloud /\ cloud' = cloud \cup {o}
             /\ UNCHANGED <<given, waiting, let, near, book, last, doing, done, crashes, question, seen, about, answered>>
(* It learns what the Mac took, and sees the question that's open now. *)
Hear == /\ \E i \in 1..Len(waiting) : In(book, waiting[i])
        /\ waiting' = SelectSeq(waiting, LAMBDA o : ~In(book, o))
        /\ UNCHANGED <<given, let, near, cloud, book, last, doing, done, crashes, question, seen, about, answered>>
See == /\ seen # question /\ seen' = question
       /\ UNCHANGED <<given, waiting, let, near, cloud, book, last, doing, done, crashes, question, about, answered>>
(* The Mac was away too long: it means nothing any more. A copy can still lie in iCloud. *)
LetGo == /\ waiting # <<>> /\ let = {} /\ let' = {waiting[1]} /\ waiting' = Tail(waiting)
         /\ UNCHANGED <<given, near, cloud, book, last, doing, done, crashes, question, seen, about, answered>>
LoseLine == /\ near # <<>> /\ near' = <<>>
            /\ UNCHANGED <<given, waiting, let, cloud, book, last, doing, done, crashes, question, seen, about, answered>>

(* The Mac *)
Take(o) == IF In(book, o) \/ (LooksAtNumber /\ o <= last) THEN UNCHANGED <<book, last, doing>>
           ELSE /\ doing' = o
                /\ IF WritesFirst THEN book' = Kept(Append(book, o)) /\ last' = Max(last, o) ELSE UNCHANGED <<book, last>>
TakeNear == /\ near # <<>> /\ doing = 0 /\ Take(near[1]) /\ near' = Tail(near)
            /\ UNCHANGED <<given, waiting, let, cloud, done, crashes, question, seen, about, answered>>
(* Read again and again: clearing it can fail, and a Mac that starts reads everything that's there. *)
TakeCloud == \E o \in cloud : /\ doing = 0 /\ Take(o) /\ \E gone \in BOOLEAN : cloud' = IF gone THEN cloud \ {o} ELSE cloud
             /\ UNCHANGED <<given, waiting, let, near, done, crashes, question, seen, about, answered>>
Do == /\ doing # 0 /\ done' = Append(done, doing) /\ doing' = 0
      /\ IF about[doing] # 0 /\ question # 0 /\ (~AsksWhich \/ about[doing] = question)
         THEN /\ answered' = answered \cup {<<about[doing], question>>}
              /\ question' = IF question < Questions THEN question + 1 ELSE 0
         ELSE UNCHANGED <<answered, question>>
      /\ UNCHANGED <<given, waiting, let, near, cloud, book, last, crashes, seen, about>>
(* Without WritesFirst it's written down afterwards. *)
Note == /\ ~WritesFirst /\ done # <<>> /\ ~In(book, done[Len(done)])
        /\ book' = Kept(Append(book, done[Len(done)])) /\ last' = Max(last, done[Len(done)])
        /\ UNCHANGED <<given, waiting, let, near, cloud, doing, done, crashes, question, seen, about, answered>>
Crash == /\ crashes < MaxCrashes /\ crashes' = crashes + 1 /\ doing' = 0 /\ near' = <<>>
         /\ UNCHANGED <<given, waiting, let, cloud, book, last, done, question, seen, about, answered>>
(* Answered on the Mac, or it asks something else. *)
AskNext == /\ question # 0 /\ question < Questions /\ doing = 0 /\ question' = question + 1
           /\ UNCHANGED <<given, waiting, let, near, cloud, book, last, doing, done, crashes, seen, about, answered>>

Next == Give \/ SendNear \/ SendCloud \/ Hear \/ See \/ LetGo \/ LoseLine \/ TakeNear \/ TakeCloud \/ Do \/ Note \/ Crash \/ AskNext
Spec == Init /\ [][Next]_vars /\ WF_vars(SendCloud) /\ SF_vars(TakeCloud) /\ WF_vars(Do) /\ WF_vars(Hear)

OnceAtMost == \A i, j \in 1..Len(done) : done[i] = done[j] => i = j
InYourOrder == \A i, j \in 1..Len(done) : i < j => done[i] <= done[j]
AnswersItsQuestion == \A a \in answered : a[1] = a[2]
(* The Mac passes one over only when the phone had let go of it, or it stopped halfway. *)
PassesNoneOver == crashes = 0 => \A o \in 1..last : In(done, o) \/ doing = o \/ o \in let
(* The phone never waits for ever: each one is heard of, or let go. *)
Settles == \A o \in 1..Orders : (given >= o) ~> ~In(waiting, o)
=============================================================================
