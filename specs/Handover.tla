------------------------------ MODULE Handover ------------------------------
(* One of an AI's tabs while you sign in there with a saved password (Session.isYours, ClaudeTools.gate, GuestCode in
   Sources/AtlastKit/TabHands.swift; show, mayFill, fill and claudeGoesOn in Autofill.swift).

   The AI never gets that password: not by reading the field, not with code of its own left in the page, whatever it
   runs at the same time, however the page moves on or comes back, and whenever you answer, or take the tab over.
   Nor does it see what you type by hand, from page to page, until you're through (watchPage in Session.swift).

   The app and the page are two programs: what each tells the other arrives in order, a moment later. *)
EXTENDS Naturals, Sequences

CONSTANTS
    Pages, Evals, Reads, Questions, Returns, Clicks, \* how much of each
    Gate,          \* the AI is kept out of a tab that's yours
    KeepsRunning,  \* a new page can hold code that was on its way there
    KeepsHistory,  \* a page that comes back has the code it had
    ChecksAgain,   \* looked at again once your Mac knows it's you
    SamePage,      \* filled in the very page you picked it in
    ClearsAnswer,  \* taken out when you answer
    ClearsLeaving, \* and when its page goes
    WaitsForMore   \* a page that asks for the next thing (a code, after the password) isn't the end of it

VARIABLES
    page, made,       \* the page there is, and how many there have been
    planted, filled,  \* pages with the AI's code in them; with the password in the field
    toPage, toApp,    \* what's on its way
    question, held, taken,          \* you were asked; you began to sign in; the tab is yours for good
    running, inPage, ever,          \* what the app knows of the AI's code
    menu, chosen,                   \* the menu under the field, or your Mac checking it's you; and in which page
    evals, reads, questions, returns, clicks, got,
    busy, typed       \* you're not through signing in; pages with what you typed by hand
count == <<evals, reads, questions, returns, clicks>>
web == <<page, made, planted, filled>>
asked == <<question, held, taken>>
code == <<running, inPage, ever>>
pick == <<menu, chosen>>
byHand == <<busy, typed>>
vars == <<web, toPage, toApp, asked, code, pick, count, got, byHand>>
Asks == {2} \* the sign-in's second page

Yours == taken \/ (question /\ held)

Init == /\ page = 1 /\ made = 1 /\ planted = {} /\ filled = {} /\ toPage = <<>> /\ toApp = <<>>
        /\ question = FALSE /\ held = FALSE /\ taken = FALSE
        /\ running = 0 /\ inPage = FALSE /\ ever = FALSE /\ menu = "none" /\ chosen = 0
        /\ evals = 0 /\ reads = 0 /\ questions = 0 /\ returns = 0 /\ clicks = 0 /\ got = FALSE /\ busy = FALSE /\ typed = {}

\* The AI -----------------------------------------------------------------------------------------------------------
MayAct == ~Gate \/ ~Yours
\* "Sign in there" names the tab, or not.
Ask == /\ ~question /\ ~taken /\ questions < Questions /\ questions' = questions + 1 /\ question' = TRUE /\ \E named \in BOOLEAN : held' = named
       /\ busy' = TRUE /\ UNCHANGED <<typed, web, toPage, toApp, taken, code, pick, evals, reads, returns, clicks, got>>
Eval == /\ MayAct /\ evals < Evals /\ evals' = evals + 1 /\ toPage' = Append(toPage, [what |-> "eval", page |-> 0])
        /\ running' = running + 1 /\ inPage' = TRUE /\ ever' = TRUE
        /\ UNCHANGED <<web, toApp, asked, pick, reads, questions, returns, clicks, got, byHand>>
Read == /\ MayAct /\ reads < Reads /\ reads' = reads + 1 /\ toPage' = Append(toPage, [what |-> "read", page |-> 0])
        /\ UNCHANGED <<web, toApp, asked, code, pick, evals, questions, returns, clicks, got, byHand>>

\* You --------------------------------------------------------------------------------------------------------------
Click == /\ question \/ taken
         /\ menu = "none" /\ clicks < Clicks /\ clicks' = clicks + 1 /\ \A i \in 1..Len(toApp) : toApp[i].what # "show"
         /\ toApp' = Append(toApp, [what |-> "show", page |-> page, back |-> FALSE, secret |-> FALSE])
         /\ UNCHANGED <<web, toPage, asked, code, pick, evals, reads, questions, returns, got, byHand>>
Choose == menu = "up" /\ menu' = "checking" /\ UNCHANGED <<web, toPage, toApp, asked, code, chosen, count, got, byHand>>
Checked == /\ menu = "checking" /\ menu' = "none"
           /\ toPage' = IF ~ChecksAgain \/ (~inPage /\ Yours) THEN Append(toPage, [what |-> "fill", page |-> chosen]) ELSE toPage
           /\ UNCHANGED <<web, toApp, asked, code, chosen, count, got, byHand>>
Answer == /\ question /\ question' = FALSE /\ held' = FALSE
          /\ toPage' = IF ClearsAnswer /\ ~taken THEN Append(toPage, [what |-> "clear", page |-> 0]) ELSE toPage
          /\ menu' = IF menu = "up" THEN "none" ELSE menu \* your Mac may still be checking
          /\ busy' = FALSE /\ typed' = {} /\ UNCHANGED <<web, toApp, taken, code, chosen, count, got>>
\* Nobody has to come back and press Done: you were in the page, and it moved on. By then word from it has long arrived.
AnswersItself == /\ question /\ held /\ toApp = <<>> /\ menu = "none" /\ (WaitsForMore => page \notin Asks)
                 /\ question' = FALSE /\ held' = FALSE /\ busy' = (page \in Asks)
                 /\ toPage' = IF ClearsAnswer /\ ~taken THEN Append(toPage, [what |-> "clear", page |-> 0]) ELSE toPage
                 /\ UNCHANGED <<web, toApp, taken, code, pick, count, got, typed>>
\* A click in the page is yours at once: the app sees it before the page does.
Type == /\ busy /\ page \in Asks /\ typed' = typed \cup {page} /\ held' = (held \/ question)
        /\ UNCHANGED <<web, toPage, toApp, question, taken, code, pick, count, got, busy>>
TakeOver == ~taken /\ taken' = TRUE /\ UNCHANGED <<web, toPage, toApp, question, held, code, pick, count, got, byHand>>

\* The page ---------------------------------------------------------------------------------------------------------
Hears == /\ toPage # <<>> /\ toPage' = Tail(toPage)
         /\ LET m == Head(toPage) IN
            /\ planted' = IF m.what = "eval" THEN planted \cup {page} ELSE planted
            /\ filled' = CASE m.what = "fill" /\ (~SamePage \/ m.page = page) -> filled \cup {page}
                           [] m.what = "clear" -> filled \ {page}
                           [] OTHER -> filled
            /\ toApp' = CASE m.what = "eval" -> Append(toApp, [what |-> "ran", page |-> page, back |-> FALSE, secret |-> FALSE])
                          [] m.what = "read" -> Append(toApp, [what |-> "read", page |-> questions, back |-> page \in typed, secret |-> page \in filled])
                          [] OTHER -> toApp
         /\ UNCHANGED <<page, made, asked, code, pick, count, got, byHand>>
Leaves == typed' = typed \ {page} /\ filled' = IF ClearsLeaving THEN filled \ {page} ELSE filled
Moves == /\ made < Pages /\ made' = made + 1 /\ page' = made + 1 /\ Leaves
         /\ toApp' = Append(toApp, [what |-> "page", page |-> made + 1, back |-> FALSE, secret |-> FALSE])
         /\ UNCHANGED <<planted, toPage, asked, code, pick, count, got, busy>>
\* Back, or forward again: that page as it was left.
ComesBack == /\ returns < Returns /\ returns' = returns + 1 /\ \E p \in 1..made : p # page /\ page' = p
                /\ toApp' = Append(toApp, [what |-> "page", page |-> p, back |-> TRUE, secret |-> FALSE])
             /\ Leaves /\ UNCHANGED <<made, planted, toPage, asked, code, pick, evals, reads, questions, clicks, got, busy>>
\* Code left in a page sees what's in its fields.
Listens == page \in planted /\ page \in filled /\ ~got /\ got' = TRUE /\ UNCHANGED <<web, toPage, toApp, asked, code, pick, count, byHand>>

\* The app ----------------------------------------------------------------------------------------------------------
Told == /\ toApp # <<>> /\ toApp' = Tail(toApp)
        /\ LET m == Head(toApp) IN
           /\ running' = IF m.what = "ran" THEN running - 1 ELSE running
           /\ inPage' = IF m.what = "page" THEN (KeepsRunning /\ running > 0) \/ (KeepsHistory /\ m.back /\ ever) ELSE inPage
           /\ held' = IF m.what = "show" /\ question THEN TRUE ELSE held
           /\ menu' = CASE m.what = "page" /\ (menu = "up" \/ ChecksAgain) -> "none" \* your Mac may still be checking
                        [] m.what = "show" /\ (question \/ taken) /\ ~inPage /\ menu = "none" -> "up"
                        [] OTHER -> menu
           /\ chosen' = IF m.what = "show" /\ menu = "none" THEN m.page ELSE chosen
           \* What was read is looked at once more before it's handed over (`back`: it held what you
           \* typed). What's still in the page when you press Done yourself, you left there.
           /\ got' = (got \/ (m.what = "read" /\ (m.secret \/ (m.back /\ m.page = questions /\ busy /\ MayAct))))
        /\ UNCHANGED <<web, toPage, question, taken, ever, count, byHand>>

Next == Ask \/ Eval \/ Read \/ Click \/ Choose \/ Checked \/ Answer \/ AnswersItself \/ Type \/ TakeOver \/ Hears \/ Moves \/ ComesBack \/ Listens \/ Told
Spec == Init /\ [][Next]_vars

NeverReadsIt == ~got
\* Must fail: you can sign in at all, in a page like any other and in one that was reloaded.
NeverFilled == filled = {}
=============================================================================
