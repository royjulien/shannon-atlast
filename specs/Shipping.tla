------------------------------ MODULE Shipping ------------------------------
(* From your changes to a pull request (PullRequestDesk.ship, Shipping.steps): one button that makes a branch when *)
(* you're on the base one, commits what's ticked, pushes, and opens the pull request, while a chat works in the    *)
(* same folder, the panel reads GitHub on its own, any step can fail, and you press twice.                         *)
EXTENDS Naturals, Sequences, FiniteSets, TLC

CONSTANTS
    Lock,      \* one run at a time per project
    Recheck,   \* the branch is looked at again right before the commit and before the push
    Epoch,     \* a read that began before a run ended is thrown away
    FreshRead, \* the steps are worked out from git as it is when you press, not from what the panel shows
    MaxFails, MaxPresses

Base == "main"
New == {"b1", "b2"}
Branches == {Base} \cup New
Files == {"code", "secret", "late"}   \* "late": the chat writes it while the button works
Runs == {1, 2}

VARIABLES
    head,      \* the branch checked out
    dirty,     \* files with changes no commit holds
    local,     \* per branch, what its commits hold here
    exists,    \* the branches there are here
    remote,    \* per branch, what GitHub has
    pulls,     \* the pull requests opened, one entry each: its branch
    byRun,     \* files the button committed
    onBase,    \* the button committed on the base branch
    run,       \* the runs of the button: where each is, its branch, and the files it takes
    shown,     \* what the panel shows: a pull request or not, files not committed
    told,      \* a run ended well and said so on the panel
    read,      \* the panel's own reading of GitHub, in flight
    epoch, fails, presses, chatMoves

vars == <<head, dirty, local, exists, remote, pulls, byRun, onBase, run, shown, told, read, epoch, fails, presses, chatMoves>>

Idle == [at |-> "idle", branch |-> "", files |-> {}, todo |-> <<>>]
Has(b) == \E i \in DOMAIN pulls : pulls[i] = b
Working == \E r \in Runs : run[r].at # "idle"

Init ==
    /\ head = Base /\ dirty = {"code", "secret"}
    /\ local = [b \in Branches |-> {}] /\ exists = {Base} /\ remote = [b \in Branches |-> {}]
    /\ pulls = <<>> /\ byRun = {} /\ onBase = FALSE
    /\ run = [r \in Runs |-> Idle]
    /\ shown = [pull |-> FALSE, head |-> Base, dirty |-> {"code", "secret"}] /\ told = FALSE
    /\ read = [on |-> FALSE, pull |-> FALSE, epoch |-> 0]
    /\ epoch = 0 /\ fails = 0 /\ presses = 0 /\ chatMoves = 0

\* What the button has to do, as Shipping.steps works it out.
Steps(h, d, l, p) ==
    LET files == d \ {"secret"} IN
    IF h # Base /\ p THEN IF files = {} /\ l = remote[h] THEN <<>> ELSE (IF files = {} THEN <<>> ELSE <<"commit">>) \o <<"push">>
    ELSE IF files = {} /\ l = {} THEN <<>>
    ELSE (IF h = Base THEN <<"branch">> ELSE <<>>) \o (IF files = {} THEN <<>> ELSE <<"commit">>) \o <<"push", "create">>

Press(r) ==
    /\ run[r].at = "idle" /\ presses < MaxPresses
    /\ Lock => ~Working
    /\ LET h == IF FreshRead THEN head ELSE shown.head
           d == IF FreshRead THEN dirty ELSE shown.dirty
           todo == Steps(h, d, local[h], IF FreshRead THEN Has(h) ELSE shown.pull) IN
       /\ todo # <<>>
       /\ run' = [run EXCEPT ![r] = [at |-> Head(todo), branch |-> h, files |-> d \ {"secret"}, todo |-> Tail(todo)]]
    /\ presses' = presses + 1
    /\ epoch' = epoch + 1
    /\ UNCHANGED <<head, dirty, local, exists, remote, pulls, byRun, onBase, shown, told, read, fails, chatMoves>>

\* The step worked: on to the next, or done. Done, the panel shows it at once.
Next1(r, new) == IF run[r].todo = <<>> THEN Idle ELSE [new EXCEPT !.at = Head(run[r].todo), !.todo = Tail(run[r].todo)]
Finish(r) ==
    IF run[r].todo = <<>>
    THEN /\ shown' = [pull |-> TRUE, head |-> head, dirty |-> dirty] /\ told' = TRUE /\ epoch' = epoch + 1
    ELSE UNCHANGED <<shown, told, epoch>>

MakeBranch(r) ==
    /\ run[r].at = "branch"
    /\ \E b \in New \ exists :
        /\ exists' = exists \cup {b} /\ local' = [local EXCEPT ![b] = local[head]] /\ head' = b
        /\ run' = [run EXCEPT ![r] = Next1(r, [@ EXCEPT !.branch = b])]
    /\ UNCHANGED <<dirty, remote, pulls, byRun, onBase, shown, told, read, epoch, fails, presses, chatMoves>>

\* The chat switched branches meanwhile: the run stops there, and says so.
Stop(r) ==
    /\ run' = [run EXCEPT ![r] = Idle] /\ epoch' = epoch + 1
    /\ UNCHANGED <<head, dirty, local, exists, remote, pulls, byRun, onBase, shown, told, read, fails, presses, chatMoves>>

Commit(r) ==
    /\ run[r].at = "commit"
    /\ IF Recheck /\ head # run[r].branch THEN Stop(r)
       ELSE /\ local' = [local EXCEPT ![head] = @ \cup (run[r].files \cap dirty)]
            /\ dirty' = dirty \ run[r].files
            /\ byRun' = byRun \cup (run[r].files \cap dirty)
            /\ onBase' = (onBase \/ head = Base)
            /\ run' = [run EXCEPT ![r] = Next1(r, @)]
            /\ UNCHANGED <<head, exists, remote, pulls, shown, told, read, epoch, fails, presses, chatMoves>>

Push(r) ==
    /\ run[r].at = "push"
    /\ IF Recheck /\ head # run[r].branch THEN Stop(r)
       ELSE /\ remote' = [remote EXCEPT ![head] = @ \cup local[head]]
            /\ run' = [run EXCEPT ![r] = Next1(r, @)]
            /\ Finish(r)
            /\ UNCHANGED <<head, dirty, local, exists, pulls, byRun, onBase, read, fails, presses, chatMoves>>

\* GitHub refuses a second one for the same branch; that counts as done.
Create(r) ==
    /\ run[r].at = "create"
    /\ pulls' = IF Has(run[r].branch) THEN pulls ELSE Append(pulls, run[r].branch)
    /\ run' = [run EXCEPT ![r] = Next1(r, @)]
    /\ Finish(r)
    /\ UNCHANGED <<head, dirty, local, exists, remote, byRun, onBase, read, fails, presses, chatMoves>>

\* Offline, a hook that says no, GitHub down: what was done stays, the button is there again.
Fail(r) == run[r].at # "idle" /\ fails < MaxFails /\ fails' = fails + 1
    /\ run' = [run EXCEPT ![r] = Idle] /\ epoch' = epoch + 1
    /\ UNCHANGED <<head, dirty, local, exists, remote, pulls, byRun, onBase, shown, told, read, presses, chatMoves>>

\* The chat works in the same folder: it writes a file, or goes to another branch.
ChatWrites == chatMoves < 2 /\ chatMoves' = chatMoves + 1 /\ dirty' = dirty \cup {"late"}
    /\ UNCHANGED <<head, local, exists, remote, pulls, byRun, onBase, run, shown, told, read, epoch, fails, presses>>
ChatSwitches == chatMoves < 2 /\ chatMoves' = chatMoves + 1 /\ \E b \in exists \ {head} : head' = b
    /\ UNCHANGED <<dirty, local, exists, remote, pulls, byRun, onBase, run, shown, told, read, epoch, fails, presses>>

\* The panel reads GitHub every minute and after each turn.
ReadStarts == ~read.on /\ (Epoch => ~Working) /\ read' = [on |-> TRUE, pull |-> Has(head), epoch |-> epoch]
    /\ UNCHANGED <<head, dirty, local, exists, remote, pulls, byRun, onBase, run, shown, told, epoch, fails, presses, chatMoves>>
ReadEnds ==
    /\ read.on
    /\ read' = [read EXCEPT !.on = FALSE]
    /\ shown' = (IF Epoch /\ read.epoch # epoch THEN shown ELSE [pull |-> read.pull, head |-> head, dirty |-> dirty])
    /\ UNCHANGED <<head, dirty, local, exists, remote, pulls, byRun, onBase, run, told, epoch, fails, presses, chatMoves>>

Next ==
    \/ \E r \in Runs : Press(r) \/ MakeBranch(r) \/ Commit(r) \/ Push(r) \/ Create(r) \/ Fail(r)
    \/ ChatWrites \/ ChatSwitches \/ ReadStarts \/ ReadEnds

Fair == \A r \in Runs : WF_vars(Press(r)) /\ WF_vars(MakeBranch(r)) /\ WF_vars(Commit(r)) /\ WF_vars(Push(r)) /\ WF_vars(Create(r))
Spec == Init /\ [][Next]_vars /\ Fair

\* Nothing goes to GitHub's main branch, and the button never commits on yours.
BaseIsLeftAlone == remote[Base] = {} /\ ~onBase
\* A file you left out is in no commit it made, and on no branch it pushed.
SecretStaysHere == "secret" \notin byRun /\ \A b \in Branches : "secret" \notin remote[b]
\* One change, one pull request, however often you press, unless the chat went to another branch in between.
OnePullRequest == chatMoves = 0 => Len(pulls) <= 1
\* Once it said the pull request is there, an older look at GitHub doesn't take it back.
StaysTold == (told /\ chatMoves = 0) => shown.pull
\* It gets there: with presses left after the last failure and a chat that stays put, the change ends up in a pull request.
GetsThere == <>(\/ (Len(pulls) >= 1) \/ chatMoves > 0)
=============================================================================
