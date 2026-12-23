---- MODULE Window ----
\* One Shannon window, as the code does it: what it shows (Sources/ShannonCore/WindowStage.swift), the line
\* above the message field (Sources/Shannon/Views/AttentionLine.swift), Claude's tabs by profile
\* (Browser.focusClaudeTab) and pages a chat opens for you (AppModel.openPage).
\* Two chats, each in a project bound to a profile of its own, both able to use the browser at once.
\* And where the keyboard is (TerminalContainer.focus, ReaderView.mayTakeKeyboard, AppModel.send).
\* And the sidebar's places (Library, Design, Scheduled, Plugins: WindowStage.place), which cover the chat and the
\* page without changing them, until something shows one of them.
\* Two ways to show both: side by side, or stacked as two cards, the one you're using on top at nearly the
\* window's width and the other peeking out at its edge; hovering the other brings it up, with the keyboard.
EXTENDS Naturals
CONSTANT HoverTakesKeys   \* stacked, the card that comes up on hover takes the keyboard (the fix)
Chats == {"a", "b"}
Bound == [c \in Chats |-> IF c = "a" THEN "work" ELSE "home"]
None == "none"

VARIABLES wanted, side, narrow,   \* WindowStage
          pair,                   \* the way to show both you picked last: side by side or stacked
          hidden, beside,         \* the chat on pages; what hiding it from side by side left behind
          active, profile,        \* the session you're on, the browser profile the window is in
          watching,               \* the chat whose tab the page shows, if it's one of Claude's
          working, asks, waits,   \* chats busy in their tab, asking in the browser, waiting in their own dialog
          done,                   \* chats that finished while you weren't reading them
          library,                \* the browser's history and bookmarks are open
          place,                  \* a place from the sidebar covers the window
          opened, back,           \* the chat that opened the page shown, and where "Go back" goes
          ghost, late,            \* the last command showed nothing; something showed up unasked
          keys, put,              \* the half with the keyboard, and the half you last put it in
          typed, mid,             \* a message in the chat's field; begun before Claude's box opened
          accident                \* a Return answered Claude's box with words meant as a message
vars == <<wanted, side, narrow, pair, hidden, beside, active, profile, watching, working, asks, waits, done, library, place, opened, back, ghost, late, keys, put, typed, mid, accident>>
kb == <<keys, put, typed, mid, accident>>
stage == <<wanted, side, narrow, beside, pair>>
Pair == {"both", "stack"}
claudes == <<working, asks, waits>>

ViewOf(w, s, n) == IF w = "both" /\ n THEN (IF s = "page" THEN "web" ELSE "chat") ELSE w
View == ViewOf(wanted, side, narrow)
NextV == ViewOf(wanted', side', narrow')
PageShows == View # "chat"
ChatShows == View # "web"
NoBack == [wanted |-> None, side |-> None, active |-> None, profile |-> None, place |-> FALSE]

\* The chat came into view, or you went to another one on screen: what it finished is read. Not under a place.
Read(v, c) == IF v # "web" /\ ~place' THEN done \ {c} ELSE done
\* A command meant to show something left it under a place, or showed nothing.
Hidden(shows) == ~shows \/ place'

Init == /\ wanted = "chat" /\ side = "chat" /\ narrow \in BOOLEAN /\ pair \in Pair /\ hidden \in BOOLEAN /\ beside = None
        /\ active = "a" /\ profile = "work" /\ watching = None /\ working = {} /\ asks = {} /\ waits = {} /\ done = {}
        /\ library = FALSE /\ place = FALSE /\ opened = None /\ back = NoBack /\ ghost = FALSE /\ late = FALSE
        /\ keys = "chat" /\ put = "chat" /\ typed = FALSE /\ mid = FALSE /\ accident = FALSE

\* The view changed under the keyboard: a half that went away gives it to the one that shows.
\* Coming out from under a place, it goes where you are now: the page's half or the chat's.
\* Stacked, it goes with the card on top.
Settle(to) == /\ keys' = (IF NextV = "web" THEN "page" ELSE IF NextV = "chat" THEN "chat" ELSE IF NextV = "stack" THEN side'
                         ELSE IF to = "none" THEN (IF side' = "page" THEN "page" ELSE "chat") ELSE to) /\ put' = keys'
              /\ UNCHANGED <<typed, mid, accident>>

\* ---- what you do to the view
Show(w, s) == /\ wanted' = w /\ side' = s /\ beside' = None /\ UNCHANGED narrow
              /\ done' = Read(ViewOf(w, s, narrow), active)
Pick(v) == /\ ~library /\ v # View /\ (v = "both" => ~narrow) /\ place' = FALSE
           /\ Show(v, IF v = "chat" THEN "chat" ELSE IF v = "web" THEN "page" ELSE side)
           /\ pair' = (IF v \in Pair THEN v ELSE pair)
           /\ ghost' = Hidden(NextV # View) /\ late' = FALSE /\ Settle(keys)
           /\ UNCHANGED <<hidden, active, profile, watching, claudes, library, opened, back>>
Resize == /\ narrow' = ~narrow /\ UNCHANGED <<wanted, side, beside, place, pair>>
          /\ done' = Read(ViewOf(wanted, side, ~narrow), active) /\ ghost' = FALSE /\ late' = FALSE
          /\ IF place THEN UNCHANGED kb ELSE Settle(keys)
          /\ UNCHANGED <<hidden, active, profile, watching, claudes, library, opened, back>>
ToggleChat == /\ ~library /\ ~place /\ PageShows /\ UNCHANGED <<place, pair>>
              /\ CASE View \in Pair -> /\ wanted' = "web" /\ side' = "page" /\ beside' = (IF hidden THEN "hidden" ELSE "shown") /\ hidden' = TRUE
                   [] View = "web" /\ ~hidden -> /\ beside' = None /\ hidden' = TRUE /\ UNCHANGED <<wanted, side>>
                   [] View = "web" /\ hidden /\ beside = None -> /\ hidden' = FALSE /\ UNCHANGED <<wanted, side, beside>>
                   [] OTHER -> /\ wanted' = pair /\ side' = "chat" /\ beside' = None /\ hidden' = (beside = "hidden")
              /\ UNCHANGED narrow /\ done' = Read(NextV, active)
              /\ ghost' = (NextV = View /\ hidden' = hidden) /\ late' = FALSE /\ Settle(keys)
              /\ UNCHANGED <<active, profile, watching, claudes, library, opened, back>>

\* ---- pages and chats
OpenPage == Show(IF wanted = "chat" THEN pair ELSE wanted, "page") /\ UNCHANGED pair
NewTab == /\ ~library /\ place' = FALSE /\ OpenPage /\ watching' = None /\ opened' = None /\ back' = NoBack
          /\ ghost' = Hidden(NextV # "chat") /\ late' = FALSE /\ Settle("page")   \* its field takes the keyboard
          /\ UNCHANGED <<hidden, active, profile, claudes, library>>
PageCommand == /\ ~library /\ ~place /\ PageShows /\ ghost' = ~PageShows /\ late' = FALSE    \* reload, find, devices
               /\ UNCHANGED <<stage, hidden, active, profile, watching, claudes, done, library, place, opened, back>> /\ UNCHANGED kb
GoToChat(c) == /\ ~library /\ place' = FALSE /\ wanted' = (IF wanted = "web" THEN "chat" ELSE wanted) /\ side' = "chat" /\ beside' = None /\ UNCHANGED <<narrow, pair>>
               /\ active' = c /\ done' = Read(NextV, c) /\ ghost' = Hidden(NextV # "web") /\ late' = FALSE /\ Settle("chat")
               /\ UNCHANGED <<hidden, profile, watching, claudes, library, opened, back>>
SwitchProfile(p) == /\ ~library /\ ~place /\ UNCHANGED place /\ p # profile /\ PageShows /\ profile' = p /\ watching' = None /\ opened' = None /\ back' = NoBack
                    /\ ghost' = FALSE /\ late' = FALSE
                    /\ UNCHANGED <<stage, hidden, active, claudes, done, library>> /\ UNCHANGED kb
OpenLibrary == /\ ~library /\ library' = TRUE /\ ghost' = FALSE /\ late' = FALSE
               /\ UNCHANGED <<stage, hidden, active, profile, watching, claudes, done, place, opened, back>> /\ UNCHANGED kb
CloseLibrary == /\ library /\ library' = FALSE /\ ghost' = FALSE /\ late' = FALSE
                /\ UNCHANGED <<stage, hidden, active, profile, watching, claudes, done, place, opened, back>> /\ UNCHANGED kb
\* ---- the sidebar's places: one covers the window; the chat and the page wait under it as they were
GoPlace == /\ ~place /\ place' = TRUE /\ library' = FALSE /\ ghost' = FALSE /\ late' = FALSE
           /\ keys' = "none" /\ put' = "none" /\ UNCHANGED <<typed, mid, accident>>   \* its own field, or nothing
           /\ UNCHANGED <<stage, hidden, active, profile, watching, claudes, done, opened, back>>
\* ⌘W, ⌘\\, the place's row again: back to what was under it, the keyboard where you are there.
LeavePlace == /\ place /\ place' = FALSE /\ ghost' = FALSE /\ late' = FALSE /\ done' = Read(View, active)
              /\ keys' = (IF View = "web" \/ (View \in Pair /\ side = "page") THEN "page" ELSE "chat") /\ put' = keys'
              /\ UNCHANGED <<typed, mid, accident>>
              /\ UNCHANGED <<stage, hidden, active, profile, watching, claudes, library, opened, back>>
\* "Watch", a tab of Claude's, "Show the page": the window goes to that tab's profile.
Watch(c) == /\ ~library /\ place' = FALSE /\ c \in working \cup asks /\ watching # c /\ OpenPage
            /\ watching' = c /\ profile' = Bound[c] /\ opened' = None /\ back' = NoBack
            /\ ghost' = Hidden(NextV # "chat") /\ late' = FALSE /\ Settle(keys)
            /\ UNCHANGED <<hidden, active, claudes, library>>

\* ---- a program in a chat opens a page (to sign in): unasked, so it says who, and the way back is kept
ChatOpensPage(c) ==
    /\ opened = None /\ place' = FALSE
    /\ back' = [wanted |-> wanted, side |-> side, active |-> active, profile |-> profile, place |-> place]
    /\ wanted' = (IF wanted = "chat" THEN pair ELSE wanted) /\ side' = "page" /\ beside' = None /\ UNCHANGED <<narrow, pair>>
    /\ active' = c /\ done' = Read(NextV, c) /\ profile' = Bound[c] /\ watching' = None /\ opened' = c
    /\ ghost' = Hidden(TRUE) /\ late' = (opened' = None) /\ Settle(keys)
    /\ UNCHANGED <<hidden, claudes, library>>
\* Back to where you were, a place too (AppModel.openPage's way back, through AppModel.restore).
GoBack == /\ ~library /\ ~place /\ opened # None /\ back # NoBack /\ PageShows
          /\ wanted' = back.wanted /\ side' = back.side /\ beside' = None /\ UNCHANGED <<narrow, pair>> /\ place' = back.place
          /\ active' = back.active /\ profile' = back.profile /\ done' = Read(NextV, back.active)
          /\ opened' = None /\ back' = NoBack /\ ghost' = FALSE /\ late' = FALSE
          /\ IF back.place THEN /\ keys' = "none" /\ put' = "none" /\ UNCHANGED <<typed, mid, accident>> ELSE Settle(keys)
          /\ UNCHANGED <<hidden, watching, claudes, library>>

\* ---- what the Claudes do, both at once
Starts(c) == /\ c \notin working \cup asks \cup waits /\ working' = working \cup {c} /\ done' = done \ {c} /\ UNCHANGED <<asks, waits>> /\ UNCHANGED mid
Asks(c) == /\ c \in working /\ asks' = asks \cup {c} /\ working' = working \ {c} /\ UNCHANGED <<waits, done>> /\ UNCHANGED mid
Waits(c) == /\ c \in working /\ waits' = waits \cup {c} /\ working' = working \ {c} /\ UNCHANGED <<asks, done>>
            /\ mid' = (IF c = active THEN typed ELSE mid)
Finishes(c) == /\ c \in working /\ working' = working \ {c} /\ UNCHANGED <<asks, waits>> /\ UNCHANGED mid
               /\ done' = (IF c = active /\ ChatShows /\ ~place THEN done ELSE done \cup {c})
Claude(c) == /\ (Starts(c) \/ Asks(c) \/ Waits(c) \/ Finishes(c)) /\ ghost' = FALSE /\ late' = FALSE
             /\ UNCHANGED <<stage, hidden, active, profile, watching, library, place, opened, back>>
             /\ UNCHANGED <<keys, put, typed, accident>>   \* Claude never moves the keyboard

\* ---- the line above the message field (AppModel.attention) and Claude's own box in the chat
Kind == IF asks # {} THEN "question"
        ELSE IF ~ChatShows /\ active \in waits THEN "waiting"
        ELSE IF active \in working /\ ~(PageShows /\ watching = active) THEN "working"
        ELSE IF ~ChatShows /\ active \in done THEN "done" ELSE "nothing"
OwnBox == ChatShows /\ ~place /\ active \in waits
Answer == /\ ~library /\ ~place /\ ghost' = FALSE /\ late' = FALSE
          /\ \/ /\ Kind = "question" /\ \E c \in asks : asks' = asks \ {c} /\ working' = working \cup {c}
                /\ UNCHANGED <<waits, done>>
             \/ /\ Kind = "waiting" \/ OwnBox
                /\ waits' = waits \ {active} /\ working' = working \cup {active} /\ UNCHANGED <<asks, done>>
             \/ /\ Kind = "done" /\ done' = done \ {active} /\ UNCHANGED claudes
          /\ UNCHANGED <<stage, hidden, active, profile, watching, library, place, opened, back>>
          /\ mid' = FALSE /\ UNCHANGED <<keys, put, typed, accident>>

\* ---- the keyboard: you click a half, type in the chat, press Return there
Click(h) == /\ ~library /\ ~place /\ (IF h = "chat" THEN ChatShows ELSE PageShows) /\ keys' = h /\ put' = h
            /\ side' = (IF View \in Pair THEN (IF h = "chat" THEN "chat" ELSE "page") ELSE side)
            /\ ghost' = FALSE /\ late' = FALSE
            /\ UNCHANGED <<wanted, narrow, beside, pair, hidden, active, profile, watching, claudes, done, library, place, opened, back, typed, mid, accident>>
\* Stacked, the pointer resting on the card underneath brings it up, with the keyboard (WindowContentView's
\* StackedPanes, then AppModel.putKeyboardBack).
Hover(h) == /\ View = "stack" /\ ~library /\ ~place /\ side # h /\ side' = h
            /\ keys' = (IF HoverTakesKeys THEN h ELSE keys) /\ put' = keys'
            /\ ghost' = FALSE /\ late' = FALSE
            /\ UNCHANGED <<wanted, narrow, beside, pair, hidden, active, profile, watching, claudes, done, library, place, opened, back, typed, mid, accident>>
Type == /\ ~library /\ keys = "chat" /\ ~typed /\ typed' = TRUE /\ ghost' = FALSE /\ late' = FALSE
        /\ UNCHANGED <<stage, hidden, active, profile, watching, claudes, done, library, place, opened, back, keys, put, mid, accident>>
\* With Claude's box open, words begun before it are a message for later; words begun after are your answer.
MidAnswers == FALSE
Return == /\ ~library /\ keys = "chat" /\ typed /\ typed' = FALSE /\ mid' = FALSE /\ ghost' = FALSE /\ late' = FALSE
          /\ LET answers == OwnBox /\ (~mid \/ MidAnswers) IN
               /\ waits' = (IF answers THEN waits \ {active} ELSE waits)
               /\ working' = (IF answers THEN working \cup {active} ELSE working)
               /\ accident' = (answers /\ mid)
          /\ UNCHANGED <<stage, hidden, active, profile, watching, asks, done, library, place, opened, back, keys, put>>

YouPickView == \E v \in {"chat", "both", "stack", "web"} : Pick(v)
YouPickChat == \E c \in Chats : GoToChat(c)
YouSwitchProfile == \E p \in {"work", "home"} : SwitchProfile(p)
YouWatch == \E c \in Chats : Watch(c)
PageOpens == \E c \in Chats : ChatOpensPage(c)
ClaudeActs == \E c \in Chats : Claude(c)
Next == YouPickView \/ Resize \/ ToggleChat \/ NewTab \/ PageCommand \/ YouPickChat \/ YouSwitchProfile \/ OpenLibrary \/ CloseLibrary
        \/ GoPlace \/ LeavePlace
        \/ YouWatch \/ PageOpens \/ GoBack \/ ClaudeActs \/ Answer \/ Click("chat") \/ Click("page") \/ Hover("chat") \/ Hover("page") \/ Type \/ Return
Spec == Init /\ [][Next]_vars

\* ---- what's always true
CommandsShowTheirEffect == ~ghost
NothingAppearsUnasked   == ~late
NeverTwoInNarrow        == narrow => View # "both"
\* Whatever the view, with the chat hidden or not. Under a place there's no line: the sidebar says it, a dot on
\* every session and "Needs you" at the top (SidebarTabRow), so the place is what makes it visible there.
QuestionsAreShown       == asks # {} => (Kind = "question" \/ place)
WaitingIsVisible        == active \in waits => (OwnBox \/ Kind \in {"waiting", "question"} \/ place)
BackgroundWorkIsVisible == (active \in working /\ ~(PageShows /\ watching = active)) => (Kind \in {"working", "question"} \/ place)
DoneIsVisible           == active \in done => (Kind # "nothing" \/ place)
\* A page of Claude's is only ever shown in the profile it's signed in as.
TabsStayInTheirProfile  == watching # None => profile = Bound[watching]
\* A page a chat opened shows with that chat's name, in that chat's profile.
OpenedPagesSayWho       == opened # None => profile = Bound[opened]
\* The keyboard is in a half you can see, and only where you put it: nothing Claude does moves it.
KeysWhereYouLook        == (keys = "chat" => ChatShows /\ ~place) /\ (keys = "page" => PageShows /\ ~place)
\* Under a place, nothing you can't see takes what you type.
PlacesKeepTheKeys       == place => keys = "none"
\* Out from under one, the keyboard is back in a half you can see.
KeysComeBack            == ~place => keys # "none"
\* A chat that finishes where you can't see it (behind the page, under a place, another session) is news until you look.
NewsKept == [][\A c \in Chats : (c \in working /\ c \notin working' \cup asks' \cup waits' /\ ~(c = active /\ ChatShows /\ ~place)) => c \in done']_vars
KeysStayWhereYouPut     == keys = put
\* Stacked, what you type goes to the card on top, never to the one underneath.
KeysOnTheTopCard        == (View = "stack" /\ ~place) => keys = side
\* A Return never answers Claude with words you began before it asked.
NoAccidentalAnswer      == ~accident
====
