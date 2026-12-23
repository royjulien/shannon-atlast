# Shannon Atlast guide

Everything the app does, with its shortcuts, settings and limits. New here? Start with the [README](../README.md).

## The four views and what goes with them

- **Four views**, at the start of the window's top row: **Chat**, **Side by side**, **Stacked** and **Web**. In
  Stacked the chat and the page are two cards, one over the other; rest the pointer on the edge of the one underneath
  and it comes up. `⌘\` goes back to the view you were in before. Drag the line between the chat and the page to give
  one more room.
- **Every button sits with what it belongs to.** Your chats are on the left. A chat's own buttons are in its header.
  The tabs, the address, the page's buttons, downloads and what's playing are the browser's. The right panel is the
  project: its files, its changes and its pull requests.
- **The chat on a page.** In Web the message field floats on the page, sits below it, or stays away (`⌘J`). Whatever
  Claude needs comes up right above it: a question, a permission, what it's doing, or that it's done. With the chat
  away, that line still shows. *Settings → Appearance → Chat on a page* has the three.
- **Kept together.** Side by side, the link between the chat and the page keeps the two together: open one, the other
  comes too, and the page reloads when Claude finishes.
- **Claude's own tabs.** Claude drives the browser in tabs of its own, a group per session,
  in the profile its project is signed in as. Watch one, take it over, or ignore it. Several
  Claudes can work at once, in one profile or in several.
- **Pages a session opens for you**, to sign in for example, say which session asked, and
  **Go back** returns you to what you were doing.
- **One app.** Shannon signs you in to Claude in its own browser, renews the sign-in before
  it ends, and goes on with chats it interrupted; nobody types `/login`.
- **Three browser styles** (Settings → Appearance): *Cards*, *Safari-like*, the page running on
  under the sidebar, and *Chrome-like*, with the web tabs on top.
- **What's playing.** A tab that plays sound puts a button beside the address: pause it, mute it or go to it from any
  tab. Space, a click and the Mac's play key always work on a video: when a site's own player stops answering, the
  browser plays or pauses the video itself.

Sessions **name themselves**, show whether Claude is working or waiting, and **notify you**
when one you can't see needs an answer.

## Install

Download the latest **Shannon DMG** from
[Releases](https://github.com/royjulien/shannon-atlast/releases/latest), open it, and
drag Shannon to Applications. It checks for a new version once a day and installs it when you quit. It is a signed and notarized universal build
(Apple silicon + Intel) that needs **macOS 26 (Tahoe)** or later.

macOS may ask for two permissions, each the first time it is needed:

- **Notifications**, so you can hear when a Claude session you're not looking at finishes or needs you.
- **Control Terminal**, only when you use *Bring Over Terminal.app's Tabs*.

Coming from Terminal.app? Use **File → Bring Over Terminal.app's Tabs…** to bring your
open tabs over (see [below](#import-from-terminalapp)).

## Usage

### Shortcuts

| Action | How |
| --- | --- |
| Search sessions, web tabs, history, commands and settings, or hand what you typed to Claude | `⌘K` |
| Back to the view you were in before (chat ↔ web), as `⌘Tab` does with apps | `⌘\` |
| Chat, Side by side, Stacked, Web | `⌃⌘1`, `⌃⌘2`, `⌃⌘3`, `⌃⌘4` |
| Show or hide the chat with a page | `⌘J` |
| New web tab, from anywhere | `⌘T`, then type an address, a search, or a task for Claude (`⇧Return`) |
| Reopen the web tab, or window of tabs, you closed last (again for the one before) | `⇧⌘T` |
| Move a web tab to a window of its own | drag it out of the row, or right-click → *Move Tab to New Window* |
| Move a web tab to another window of the same profile | drag it onto that window's tabs (Esc puts it back) |
| New Claude session in the project you're in | `⇧⌘N` |
| New terminal, same project and folder | `⌥⌘T` |
| Next and previous window | `` ⌘` `` `` ⇧⌘` `` |
| History, bookmarks | `⌘Y`, `⌥⌘B` |
| Reload, find on the page, see it on several devices | `⌘R`, `⌥⌘F`, `⌥⌘R` |
| Claude's web tab | `⇧⌘K` |
| Open a web address from Chat | click it, wherever it's written (`localhost:3000` too) |
| Private tab: no history, nothing saved, gone when the last one closes | `⌥⌘N` |
| Web Inspector, pick an element, console | `⌥⌘I`, `⇧⌘C`, `⌥⌘J` |
| Rename a session | double-click it, or `⇧⌘I` |
| Switch sessions (or web tabs, while you use the page) | `⌘1`…`⌘8`, `⌘9` for the last, `⌃Tab` / `⌃⇧Tab`, `⇧⌘]` / `⇧⌘[` |
| Put a session in a group, collapse the group | `⌥⌘G`, `⌥⌘C` |
| Move a session or group to a new window | drag it onto the desktop, or right-click → *Move to New Window* |
| New window, close session, close window | `⌘N`, `⌘W`, `⇧⌘W` |
| Text size | `⌘+` `⌘-` `⌘0` |
| Clear the terminal, find in it | `⌥⌘K`, `⌘F` |

### Split panes

Split a tab into several terminals side by side, for example to run two Claude Code
sessions next to each other. A new pane starts in the folder of the pane you split.

| Action | How |
| --- | --- |
| Split a pane right / down | the dots in its header, or `⌘D` / `⌘⇧D` for the focused one |
| Split a pane left / up | the dots in its header, or **Pane → Split Pane Left / Up** |
| Close a pane | the `×` in its header, `⌘W` for the focused one, or `exit` in it |
| Move between panes | click one, or its segment in the tab; `⌘⌥←` `⌘⌥→` `⌘⌥↑` `⌘⌥↓`, or `⌘]` / `⌘[` |
| Resize | drag the line between two panes |

Every pane has its session's header: its circle, its name and its project, a button for the terminal under the chat
(or back to the chat), and the rest behind the dots: **Show Steps** (Claude's work along with its answers), splitting,
renaming, pinning. In a split, the pane you're in has a line under its header. Each pane runs its own shell and is followed
on its own: a Claude in any pane names, marks and notifies like a Claude tab does, and
the tab shows the most urgent one (needs you, then working). The tab's name, the window
title and the sidebar follow the focused pane. Splits, sizes and each pane's folder and
Claude session are saved, so after a restart every pane offers its own Resume.

**Dragging.** Where you drop a tab decides its group, the same way Chrome does:

- between two tabs of a group, it joins that group;
- onto a group's chip, it goes to the end of that group;
- onto the left edge of a chip, or next to an ungrouped tab, it is ungrouped;
- drag a chip to move the whole group, including into another window.

Every drop is backed by a model with invariant checks (groups stay contiguous, no
empty groups, no lost tabs). The tests include a randomized run of 8,000 operations
across two windows.

### Projects

The sidebar lists your sessions by **project**: a folder you work in, the commands that start
work there (its **start buttons**), and who Claude browses as there. `+` on a project is a new
session in its folder. Right-click it, or hover it for the sliders, to change its name, folder,
profile, color and start buttons, like *New session* (`claude`) or a dev server.

A session that waits for you moves to **Needs you**, at the top, until you answer. A pinned one
stays at the top of its project. Drag sessions to reorder or regroup them, onto another project
to move them, or onto the desktop for a new window; drag a project by its name to move it.

The button at the top folds the sidebar to a tile per project, with a circle when a session in it
needs you (yellow), is done (blue), is working (orange) or left something running (green). In a narrow window it's
folded by itself, and the button opens it over the page. **View → Sessions on the Left** off puts the sessions along the top instead.

### Sessions

When a session runs Claude Code and you haven't renamed it, it takes Claude's
name: your `/rename`, otherwise Claude's own AI title, otherwise "Claude · folder".
Rename it yourself and your name wins.

A circle in front of the name says what the session is doing:

| Circle | Meaning |
| --- | --- |
| yellow | Needs you: Claude asks something or waits for a permission, or a bell rang |
| blue, name in bold | Done while you weren't looking at it. Gone once you've seen it |
| orange, moving | Claude is working |
| green, turning slowly | The chat is free, but agents, shells or a workflow Claude started still run beside it |
| grey | Nothing going on |

Each color means only that, everywhere in the app. It stays until you go to the session. When
a Claude you can't see finishes or needs you, you also get a macOS notification; click it to go
there. The Dock badge counts the panes waiting for you.

The **ring** by the message field shows how full Claude's context is. Click it for the model,
your limits, the branch, the permission mode, and what fills the context.

**How much of your plan is used** is written under the message field, at the right: the limit
you're nearest to ("40% of weekly limit used"). It turns yellow when a limit is close, or when
you'd run out before it resets at this pace, and red once it's reached, with when it resets, or
that you're now on paid credits. Click it for every limit, whether extra use is paid, and
**Manage…**, which opens your plan's page. It shows for Claude and ChatGPT plans, not for API
keys. Grok and Gemini don't tell Shannon what's used. Settings › Chat turns it off.

**Resume after a restart.** Quit the app, or let it crash, and every tab that was
running Claude comes back with a bar: *Claude session "…" was running here.*
**Resume** runs `claude --resume <id>` with the flags the session was started
with. If you exit Claude yourself, the tab forgets the session.

**Quitting.** Hold `⌘Q`, or press it twice, as in Chrome. Pressed once, by mistake, it only
says so. Shannon › Warn Before Quitting (⌘Q) turns that off. Quit in the menu or the Dock
goes at once. If an AI is still working, or a file isn't saved, Shannon asks first.

**Claude inside tmux** works the same way. Shannon asks tmux which pane the
tab's client is showing and follows the Claude running there: the tab's name and
status, notifications and the sidebar all work. After a restart the tab offers to get
back into its tmux session:

- **Reattach** if the tmux server still has the session. Claude never stopped, so
  nothing is resumed.
- **Resume in tmux** if the session is gone (after a reboot, say). The session is
  recreated in Claude's folder, `claude --resume <id>` is typed into it, and the tab
  attaches.

Detach (`prefix d`) yourself and the tab forgets the tmux session.

**Long conversations.** Chat keeps only the latest turns. Scroll up and earlier
messages load a few at a time; the down arrow above the send button returns to the end.
Each conversation keeps its place when you switch tabs.

**Unread and pinned.** Right-click a session to mark it unread (it waits for you like a
finished one) or to pin it to the top of its project.

**Long tasks.** The Mac stays awake while an AI works, on battery too, so
work goes on through the night. The screen still turns off, and once nothing
works the Mac sleeps as usual. Settings › General › Keep this Mac awake has
Always (for scheduled tasks at night) and Never. Closing the lid, or an empty
battery, still puts the Mac to sleep.

**Files from the conversation.** In Chat, click a file's name (on a Read or Edit step, or a path Claude writes in its answer, like
`Sources/App.swift:12`, or just a name like `synonyms.json` for a file somewhere under
Claude's folder) to open it in a pane below Claude:

- The file is colored by language and has line numbers. A path ending in `:12` opens
  at line 12.
- You can edit it. ⌘S saves, ⌘F finds, ⌘Z undoes. The tab key indents the way the
  file already does (a tab, or 2 or 4 spaces), and Return keeps the line's indentation.
- When Claude (or anything) changes the file on disk, the pane reloads it. If you
  have unsaved edits, the pane asks whether to reload or keep yours.
- Another file opens in the same pane, unless it has unsaved edits. Closing a pane,
  tab, window or the app with unsaved edits asks you to save first.
- The pane stays open across restarts.

What you type in Chat's message field, and the files you attach, stay there when
you switch tabs and come back.

### Library, Design, Scheduled and Plugins

At the foot of the sidebar are four places of their own (also in the View menu). Each covers the window until you
pick a session or a page again (or press ⌘W); the chat and the page stay as they were underneath.

| Place | What it does |
| --- | --- |
| **Library** | Every page, design and doc Claude made on claude.ai from a chat on this Mac, newest first, with the chat it came from. A click opens it in Shannon's browser; **Open chat** goes back to that chat, or resumes it if it's closed. |
| **Design** | Describe something to design; Claude starts on it in a new session. The designs it made are listed under the field. |
| **Scheduled** | Routines: something Claude does every hour, day, weekday or week, in one of your projects, signed in to the web as that project's profile. They run while Shannon is open, and one missed while it was closed runs when it opens. Each run is a session of its own in the sidebar. Tasks your chats scheduled on Claude's servers with `/schedule` are listed too. |
| **Plugins** | Claude Code's plugins: turn one on or off, add one, remove one. A change counts for the sessions you start after it. |

The Library reads the chats' own files in `~/.claude/projects`, so it lists only what was made from this
Mac, and asks nothing of claude.ai. In a chat, you can also ask Claude for a routine ("every weekday at 8,
check yesterday's orders"): it makes one with Shannon's `routine_create` tool, and it shows under Scheduled.

### savvy-progress

With the [savvy-progress](https://github.com/johnnyvizz/claude-kit/tree/main/plugins/savvy-progress)
mod installed (`/plugin marketplace add johnnyvizz/claude-kit`, then
`/plugin install savvy-progress@claude-kit`), Claude reports its plan and progress to a
bar, and savvy-flow's workers report their steps:

- **Terminal:** the mod draws its own bar above Claude Code's prompt, and `/agents-info`
  opens its agents panel.
- **Chat** hides Claude Code's screen, so the card that lists Claude's agents shows the same: the
  flow's title, a bar of accepted tasks out of planned, the phase and the percent. `×` hides the
  plan until the next flow.
- **Each worker** that reports its steps says which one it's at ("step 2/5"). Tasks planned but not
  started are listed with what they wait for.

Shannon reads all of this from the transcript, where every call Claude makes to the
mod's tools is logged. A flow is still there after a restart.

### Your commands and what you copied

The **+** in the message field adds a file or a picture, something you copied before, or one of your **commands**: what
you often type, sent with a click (`⌘K` finds them too). Make them in *Settings → Commands*.

Every copy is remembered: text (including `pbcopy` from a shell, a script or Claude Code), images (screenshots, *Copy
Image*) and files copied in Finder, each with where it came from: the tab you were in if the copy happened in Shannon,
otherwise the app you were using. Right-click one to copy it again or to forget it.

The last 50 copies are kept (images up to 200 MB in total), in memory only, and are gone when you quit. Images you add
to a message are saved as temporary PNGs, removed at the next launch. Copies that password managers mark as concealed or
transient (the [nspasteboard.org](http://nspasteboard.org) markers, which 1Password uses) are never recorded.

### From your changes to a pull request

`⌃⌘S`, or the button at the right end of the window's top row, opens the right panel: the project of the chat on
screen, with its branch, what changed in it and all its files. Whether it's open is kept per profile, as the left sidebar
is. Reading what changed works in any git project; pull requests need it to be on GitHub, and GitHub's own tool, `gh`,
signed in (the panel helps with both).

1. **Name these changes.** Shannon suggests the chat's name. Change it, add a description, or press **Write it for me**:
   Claude reads the changes and writes both, for you to edit.
2. **Look at what goes in.** Every changed file has a box to tick. One that usually holds
   passwords or keys (`.env`, `*.pem`, …), or is over GitHub's 100 MB, is left out unless you tick it. Click a file to
   see its changes beside the chat, with the lines that differ marked; **Whole file** shows it from top to bottom.
3. **Create pull request.** On the main branch, Shannon first makes a new one, named after your title: nothing is
   committed to the main branch. Then it commits, pushes and opens the pull request. If a step fails, the panel says why in
   words, everything done so far stays, and the button goes on from there. The project's own commit hooks run, and are
   never skipped. Nothing is ever force-pushed.

Once it's open, the panel shows its checks and reviews; its menu changes the name or the description, or copies its link.
What you or Claude change next goes in with **Add to pull request**. **Say it's ready** ends a
draft, **Merge** asks first and merges the way the repository does, and after a merge **Go back to main** brings the project
there. When a check fails, someone asks for changes or it clashes with its base, one button asks the chat's AI to fix it.

**All files** lists all of the project's files, the changed ones marked, with a search. **Waiting for a look** lists the
repository's other pull requests: click one to read its description and what it changes.

In the changes, `⌘F` finds, the arrows at the top go from file to file, and `Esc` or `⌘W` closes them. Very long files and ones
written by a program (lock files) wait for a click.

Pull requests go from a branch of the repository itself into its main branch. For a fork, another base branch or
line comments, use GitHub's page: **Open on GitHub** opens it beside the chat.

### The title bar

The title bar follows Terminal.app's format and updates live, spinner included:

```
API — acme-storefront — ◐ Add Stripe webhook retries — caffeinate ◂ claude — 132×38
group  folder            what the program set as title   newest process ◂ command   size
```

### Import from Terminal.app

**File → Bring Over Terminal.app's Tabs…** lists your open Terminal.app tabs, grouped
by project folder, with a checkbox each:

- **Claude sessions are handed over.** Shannon types `/exit` into the session
  in Terminal.app, waits for it to stop, and resumes it here with the same flags. A
  session is never running in two places at once.
- **tmux sessions are re-attached here**, and Terminal.app's client is detached.
  Nothing inside tmux restarts.
- **Plain shells** reopen in the same folder.

Claude sessions that are **working right now start unchecked**, because handing one
over stops it mid-turn.

### Look and feel

Shannon is black and white, light or dark as your Mac is. Color is kept for what a session is doing: orange works, yellow
needs you, blue is done, green runs beside the chat. Terminals have text in SF Mono, a block cursor and a bright 16-color
palette, so Claude Code's grey and dim text stays readable. *Settings → Appearance* has light or dark, the text size, the
color of switches and the browser style.

To use your **Terminal.app default profile** instead (its font, colors, ANSI palette,
opacity and blur, and "Use Option as Meta key"):

```bash
defaults write com.julienroy.shannon useTerminalAppProfile -bool true
```

Your windows, projects (name, folder, start buttons), groups (name, color, collapsed
state), tab order, custom names and each tab's working folder are saved and restored
at launch. Shells restart in the folder
they were in. A window you close is kept too (the last 10): *File → Reopen Closed Window* reopens it, and if
you quit with no window open, the last one you closed comes back at the next launch.
A save that drops a window first copies the previous layout to `layout.json.prev`.

## How it works

Claude Code writes two things Shannon reads, and it never asks Claude for
anything:

- **`~/.claude/sessions/<pid>.json`**, one small file per running Claude process, with
  the session id, folder and a status of `busy`, `idle` or `waiting` (plus
  `waitingFor`, such as a permission prompt). The process group in the foreground of a
  tab's terminal *is* that pid, so detection is exact. The file is read about once a
  second, and only while a program other than the shell is in front.
- **tmux**, when a tmux client is in front of a tab: `tmux list-clients`, matched by the tab's tty, says which
  pane the client shows, and that pane's foreground process group is followed instead,
  with the title its program set. A wrapper such as `zsh -c 'claude …'` leads that
  group, so Claude is looked for among the leader's children too.
- **The session transcript** (`~/.claude/projects/…/<session-id>.jsonl`), for the
  `custom-title`, `ai-title`, `last-prompt` and `pr-link` entries. Transcripts reach
  tens of megabytes, so they are never read whole. The app scans backwards from the end
  in growing windows until it finds a title, then reads only newly appended bytes.

The working/idle animation comes straight from the title Claude sets (`◐`/`◑` while
busy, `✳` when idle). The working folder, command line and newest child process come
from the kernel (`libproc`, `sysctl`), so no shell integration or rc-file changes are
needed.

Import uses AppleScript to list Terminal.app's windows and tabs and their ttys, `ps`
to find each tab's shell and foreground job, the Claude session file to recognise
Claude, and `tmux list-clients` to map a tty to a tmux session.

### Privacy

**No analytics, no account with us, and no server of ours.** What goes over the network is what you'd
expect: the pages you and Claude open, their icons, and Claude Code talking to Anthropic as it does in any
terminal, the check for a new version and pull requests on GitHub,
plus two short Haiku requests of Shannon's own, on your Claude plan: one to sum up a finished turn, and one to write a pull
request's name and description, only when you press **Write It for Me**. Passwords and cards you save or import are in your Mac's keychain; filling one takes Touch ID or
your Mac password, and Claude has no tool that reads the saved ones. Notifications are local. The clipboard
history is kept in memory. An image is written to a temporary file only when you paste
it into a tab. What it reads,
writes and runs is listed in [SECURITY.md](../SECURITY.md).

## Configuration

| Variable | Meaning |
| --- | --- |
| `CLAUDE_CONFIG_DIR` | Where Claude Code keeps its data. Defaults to `~/.claude`. |
| `SHANNON_SUPPORT_DIR` | Where the layout is saved. Defaults to `~/Library/Application Support/Shannon`. |

## Development

```bash
swift test                   # core model tests (tabs, groups, drops, Claude parsing, import planning)
scripts/bundle.sh --open     # debug build of "Shannon.app", then launch it
scripts/dev-run.sh           # dev instance with its own layout file and a debug control channel
scripts/test-run.sh          # throwaway test instance for automated checks
scripts/demo-screenshot.sh   # take a screenshot of the app with invented data, for the README (see CONTRIBUTING)
scripts/release.sh           # universal build, Developer ID signing, notarization, DMG in dist/
```

Swift 6.2 and Xcode 26. `ShannonCore` is the UI-free model (tabs, groups, drop
targets, persistence, Claude parsing) and holds almost all of the logic, all of it
unit-tested. `AtlastKit` is Atlast, the browser: tabs, profiles, passwords and Claude's
browser tools. `Shannon` is the AppKit/SwiftUI app that hosts both, and `atlast-mcp`
is the small connector Claude apps use to reach Atlast. Licences of the open-source
parts are in [`Resources/THIRD_PARTY_NOTICES.txt`](../Resources/THIRD_PARTY_NOTICES.txt).

See [CONTRIBUTING.md](../CONTRIBUTING.md).

## Limitations

- **`⌃←` `⌃→` are taken by macOS** for switching Spaces by default. Turn off *Move
  left/right a space* in System Settings → Keyboard → Keyboard Shortcuts → Mission
  Control, or use `⌃⌥←` `⌃⌥→`.
- **Processes don't survive quitting the app.** Only the layout (panes included) and
  Claude sessions (via resume) come back.
- **Clipboard sources are a best guess.** macOS doesn't say who wrote to the
  clipboard, so a `pbcopy` in a background tab shows up under the tab or app that
  was in front at the time.
- **macOS 26 or later only.**
- **The browser is WebKit**, the engine in Safari. It brings your Chrome profiles over, but it doesn't run
  Chrome extensions, and passkeys don't work in it yet.
- **Claude gets the most.** Chat shows ChatGPT (Codex), Grok and Gemini too, with what they ask, but some of their
  screens show there as their terminal draws them, and Gemini has no browser tools yet.

## License

Shannon Atlast is an independent project, not made or endorsed by Anthropic or Google. Claude is a trademark
of Anthropic, and Chrome of Google.

[MIT](../LICENSE). Terminal emulation by [SwiftTerm](https://github.com/migueldeicaza/SwiftTerm) (MIT).
