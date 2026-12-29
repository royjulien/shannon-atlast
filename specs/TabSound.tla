------------------------------ MODULE TabSound ------------------------------
(* Sound in web tabs: what a page plays is heard, a film never runs without  *)
(* its sound, and the toolbar says which it is.                              *)
(*                                                                           *)
(* Two ways a page makes sound, and WebKit's and the sites' part in each:    *)
(*                                                                           *)
(* 1. Notes a page makes itself (chess, games, pings). They go through an    *)
(*    output shared by the tabs of one process. Whenever the page is late,   *)
(*    the output goes on without it and stays that much `behind`. More than  *)
(*    Hold behind, what it looks for is no longer there and it's silent for  *)
(*    good, though the page plays on. A page asleep is late all the time.    *)
(*    (WebKit: RemoteAudioDestination.render, RemoteAudioDestinationProxy,   *)
(*    CARingBuffer.fetchIfHasEnoughData, in 7624.5.1.)                       *)
(*    Making the output again isn't a way out: it can leave the page `cut`   *)
(*    off from it, playing notes that never sound nor end. (Seen on chess on *)
(*    2026-12-29; on a test page whose notes go through two volumes, almost  *)
(*    every time.)                                                           *)
(* 2. A film. Its site can shut its player at any time: the video stays, can *)
(*    still be played, and has no sound.                                     *)
(*                                                                           *)
(* The code: GameSounds, PlayerAnswers, MediaButton.                         *)
EXTENDS Naturals, FiniteSets

CONSTANTS
    Tabs, Process,      \* each tab, and the process its page runs in
    Notes, Films,       \* the tabs whose pages make notes, and those that have a film
    Hold,               \* how far behind an output can be and still sound
    StaysAwake,         \* a page whose output runs isn't put to sleep
    NewOutput,          \* an output is made again now and then, by asking for another number of speakers
    AsksTheSite,        \* a film whose player is shut is started by its site's button, not played as it is
    LooksForSound       \* the toolbar's green is for what is heard, not for what runs

VARIABLES
    shown,              \* the tab on screen
    running,            \* its page has a sound output running
    asleep,             \* its page sleeps
    behind,             \* of each process's output
    cut,                \* the page's notes no longer reach its output
    film,               \* "none", "plays", "paused"
    shut,               \* the site shut the film's player
    muted,              \* by you
    coming,             \* the site's button was pressed: the film is on its way back
    wanted,             \* you want the film to play
    lost                \* a note was played on screen, by a tab you hadn't muted, and not heard

\* For the checks: the first two tabs share a process.
Shares == <<1, 1, 2>>

vars == <<shown, running, asleep, behind, cut, film, shut, muted, coming, wanted, lost>>
Processes == {Process[t] : t \in Tabs}
Sharing(t) == {u \in Tabs : Process[u] = Process[t]}
Awake(p) == \E t \in Tabs : Process[t] = p /\ ~asleep[t]
Runs(p) == \E t \in Tabs : Process[t] = p /\ running[t]

Init ==
    /\ shown \in Tabs
    /\ running = [t \in Tabs |-> FALSE]
    /\ asleep = [t \in Tabs |-> FALSE]
    /\ cut = [t \in Tabs |-> FALSE]
    /\ behind = [p \in Processes |-> 0]
    /\ film = [t \in Tabs |-> "none"]
    /\ shut = [t \in Tabs |-> FALSE]
    /\ muted = [t \in Tabs |-> FALSE]
    /\ coming = [t \in Tabs |-> FALSE]
    /\ wanted = [t \in Tabs |-> FALSE]
    /\ lost = FALSE

films == <<film, shut, coming, wanted>>
output == <<behind, cut>>

-----------------------------------------------------------------------------
\* The output.

\* Made again: no longer behind, but any page on it may be cut off.
Fresh(p) ==
    /\ NewOutput /\ Runs(p) /\ Awake(p)
    /\ behind' = [behind EXCEPT ![p] = 0]
    /\ \E some \in SUBSET {t \in Tabs : Process[t] = p /\ running[t]} : cut' = [t \in Tabs |-> cut[t] \/ t \in some]
    /\ UNCHANGED <<shown, running, asleep, films, muted, lost>>

\* A while goes by. An output whose page sleeps falls behind. One whose page is awake may too, by moments on a busy Mac:
\* taken here for never enough to be heard.
Time ==
    /\ behind' = [p \in Processes |-> IF Runs(p) /\ ~Awake(p) /\ behind[p] <= Hold THEN behind[p] + 1 ELSE behind[p]]
    /\ UNCHANGED <<shown, running, asleep, cut, films, muted, lost>>

\* A first output is a new one.
Starts(t) ==
    /\ t \in Notes /\ ~asleep[t] /\ ~running[t]
    /\ running' = [running EXCEPT ![t] = TRUE]
    /\ behind' = IF Runs(Process[t]) THEN behind ELSE [behind EXCEPT ![Process[t]] = 0]
    /\ UNCHANGED <<shown, asleep, cut, films, muted, lost>>
Stops(t) ==
    /\ ~asleep[t] /\ running[t]
    /\ running' = [running EXCEPT ![t] = FALSE]
    /\ UNCHANGED <<shown, asleep, output, films, muted, lost>>

\* A whole process sleeps, with no tab of it on screen.
Sleep(t) ==
    /\ \A u \in Sharing(t) : u # shown /\ ~asleep[u] /\ (StaysAwake => ~running[u])
    /\ asleep' = [u \in Tabs |-> IF u \in Sharing(t) THEN TRUE ELSE asleep[u]]
    /\ UNCHANGED <<shown, running, output, films, muted, lost>>

\* One note, in the tab on screen, as it comes back or later.
Note ==
    /\ running[shown] /\ ~asleep[shown]
    /\ lost' = (lost \/ ((behind[Process[shown]] > Hold \/ cut[shown]) /\ ~muted[shown]))
    /\ UNCHANGED <<shown, running, asleep, output, films, muted>>

-----------------------------------------------------------------------------
\* You, and films.

Show(t) ==
    /\ t # shown
    /\ shown' = t
    /\ asleep' = [u \in Tabs |-> IF u \in Sharing(t) THEN FALSE ELSE asleep[u]]
    /\ UNCHANGED <<running, output, films, muted, lost>>
Mute(t) ==
    /\ muted' = [muted EXCEPT ![t] = ~@]
    /\ UNCHANGED <<shown, running, asleep, output, films, lost>>

Rest == <<shown, running, asleep, output, muted, lost>>
Play(t) ==  \* in the page, in the toolbar, with the Mac's own key: from any tab
    /\ t \in Films /\ film[t] # "plays" /\ ~coming[t]
    /\ wanted' = [wanted EXCEPT ![t] = TRUE]
    /\ IF shut[t] /\ AsksTheSite
       THEN coming' = [coming EXCEPT ![t] = TRUE] /\ UNCHANGED film
       ELSE film' = [film EXCEPT ![t] = "plays"] /\ UNCHANGED coming
    /\ UNCHANGED <<shut, Rest>>
Pause(t) ==
    /\ film[t] = "plays" /\ ~coming[t]
    /\ film' = [film EXCEPT ![t] = "paused"]
    /\ wanted' = [wanted EXCEPT ![t] = FALSE]
    /\ UNCHANGED <<shut, coming, Rest>>
\* The site shuts its player, paused or not. Running, it's started again; paused, it waits for you.
SiteShuts(t) ==
    /\ film[t] # "none" /\ ~shut[t]
    /\ shut' = [shut EXCEPT ![t] = TRUE]
    /\ coming' = [coming EXCEPT ![t] = film[t] = "plays" /\ AsksTheSite]
    /\ UNCHANGED <<film, wanted, Rest>>
Back(t) ==
    /\ coming[t]
    /\ coming' = [coming EXCEPT ![t] = FALSE]
    /\ shut' = [shut EXCEPT ![t] = FALSE]
    /\ film' = [film EXCEPT ![t] = "plays"]
    /\ UNCHANGED <<wanted, Rest>>

Next ==
    \/ Time \/ Note
    \/ \E p \in Processes : Fresh(p)
    \/ \E t \in Tabs : Starts(t) \/ Stops(t) \/ Sleep(t) \/ Show(t) \/ Mute(t) \/ Play(t) \/ Pause(t) \/ SiteShuts(t) \/ Back(t)
Spec == Init /\ [][Next]_vars /\ \A t \in Tabs : WF_vars(Back(t))

-----------------------------------------------------------------------------
TypeOK ==
    /\ shown \in Tabs
    /\ behind \in [Processes -> 0..Hold+1] /\ cut \in [Tabs -> BOOLEAN]
    /\ film \in [Tabs -> {"none", "plays", "paused"}]

\* A note played in the tab you're on is heard, unless you muted that tab.
NotesAreHeard == ~lost

\* A film running without its sound is on its way back with it.
NoSilentFilm == \A t \in Tabs : film[t] = "plays" /\ shut[t] => coming[t]

\* Nothing starts a film you paused.
PausedStaysPaused == \A t \in Tabs : film[t] = "plays" \/ coming[t] => wanted[t]

\* The toolbar is green only if you hear something, as WebKit tells (_isPlayingAudio).
Heard(t) == film[t] = "plays" /\ ~shut[t] /\ ~muted[t]
Green == \E t \in Tabs : film[t] = "plays" /\ (LooksForSound => ~shut[t] /\ ~muted[t])
GreenIsHeard == Green <=> \E t \in Tabs : Heard(t)

\* A film you want is heard in the end.
ComesBack == \A t \in Tabs : (coming[t] ~> (film[t] = "plays" /\ ~shut[t]))
=============================================================================
