------------------------------- MODULE PhoneJoin -------------------------------
\* An iPhone's first connection: it scans the Mac's code, says so, and waits for the Mac's first page.
\* The Mac takes a code once. iOS may ask about the Wi-Fi in the middle, and any line may drop with its answer.
\* Phone: MacLink.connect, wake, rest, hello (Phone/App/MacLink.swift). Mac: PhoneDesk.greet, welcome.
EXTENDS Naturals
CONSTANTS MaxDrops,       \* lines lost with the Mac's answer
          MaxQuestions,   \* times the app is left while it connects: iOS's question, or you
          GoesOn,         \* FALSE: coming back starts nothing until a Mac is connected (0.1's first build)
          SaysBoth        \* FALSE: it only ever says the code
VARIABLES phone,    \* "connecting", "connected"
          active, looks,       \* the app is in front; its search runs
          line,     \* "none", or what was said on it: "join", "here"
          hellos, macKnows, drops, questions
vars == <<phone, active, looks, line, hellos, macKnows, drops, questions>>

Init == /\ phone = "connecting" /\ active = TRUE /\ looks = TRUE /\ line = "none"
        /\ hellos = 0 /\ macKnows = FALSE /\ drops = 0 /\ questions = 0

\* iOS's question comes up, or you leave.
Leave == /\ active /\ phone = "connecting" /\ questions < MaxQuestions
         /\ active' = FALSE /\ questions' = questions + 1
         /\ looks' = FALSE /\ line' = "none"   \* what was tried comes to nothing, whichever end stops it
         /\ UNCHANGED <<phone, hellos, macKnows, drops>>
Back == /\ ~active /\ active' = TRUE /\ looks' = GoesOn
        /\ UNCHANGED <<phone, line, hellos, macKnows, drops, questions>>

Say == /\ active /\ looks /\ phone = "connecting" /\ line = "none"
       /\ line' = IF SaysBoth /\ hellos = 1 THEN "here" ELSE "join"
       /\ hellos' = 1 - hellos
       /\ UNCHANGED <<phone, active, looks, macKnows, drops, questions>>

\* The Mac takes the code if nobody has, and greets a phone it knows. Anyone else is let go.
Takes == (line = "join" /\ ~macKnows) \/ (line = "here" /\ macKnows)
Answer == /\ line # "none"
          /\ macKnows' = (macKnows \/ line = "join")
          /\ line' = "none"
          /\ \/ /\ Takes /\ phone' = "connected" /\ UNCHANGED drops
             \/ /\ Takes /\ drops < MaxDrops /\ drops' = drops + 1 /\ UNCHANGED phone
             \/ /\ ~Takes /\ UNCHANGED <<phone, drops>>
          /\ UNCHANGED <<active, looks, hellos, questions>>

Next == Leave \/ Back \/ Say \/ Answer
Spec == Init /\ [][Next]_vars /\ WF_vars(Back) /\ WF_vars(Say) /\ WF_vars(Answer)

OnlyKnown == phone = "connected" => macKnows
Connects == <>(phone = "connected")
================================================================================
