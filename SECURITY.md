# Security Policy

## Supported versions

Only the latest release is supported.

## Reporting a vulnerability

Please report privately rather than opening a public issue:

- GitHub: [private vulnerability reporting](https://github.com/royjulien/shannon-atlast/security/advisories/new)

Expect an acknowledgement within a few days. Please include what you did, what
happened, and what you expected.

## What Shannon touches

Useful context if you are assessing risk.

**It reads:**
- When you import a Chrome profile, and only after macOS asks you for Chrome's key: that profile's
  cookies, passwords, cards, history, bookmarks, open tabs, site storage and icons. Chrome's files are
  copied before they are read and never changed. For a profile that came from Chrome, the sites and
  usernames Chrome has passwords for are also listed when you fill one.
- Once, the first time a layout without projects loads: whether your tabs' folders (and
  the folders above them) hold a `.git`, and the first line of a worktree's `.git` file,
  to group the tabs into projects by repository.
- The names of the files under a Claude session's folder (hidden and build folders
  skipped; at most 60,000; never your home folder), listed in the background when Chat
  shows that session, and again at most once a minute, so file names in Claude's
  answers can be opened. Kept in memory only.
- Claude Code's per-process session files (`<claude-config>/sessions/<pid>.json`) and
  the transcripts of sessions running in its own tabs
  (`<claude-config>/projects/…/<session-id>.jsonl`). That data is personal: it holds
  your folder paths and your prompts. It is only read, never modified. Each transcript is read once
  in full to total its token usage. Pointing at a subagent reads its transcript (`<session>/subagents/agent-<id>.jsonl`) while the popover is open.
- The chats of the other AIs that run in its tabs: Codex's (`~/.codex/sessions/`, `archived_sessions/`, `config.toml` and
  its list of models), Grok's (`~/.grok/sessions/` and its list of models), Antigravity's (`~/.gemini/antigravity-cli/`, and
  `~/.gemini/config/mcp_config.json` for whether Shannon's browser is in it) and Gemini's (`~/.gemini/tmp/` and `settings.json`).
  Only read, never modified.
- For Library, Design and Scheduled: every Claude Code transcript under `<claude-config>/projects/`, read in the
  background when one of those opens (only what was added since the last time). Shannon keeps only the calls
  that made, changed or deleted a page, design or doc on claude.ai (its title, link and when), the tasks
  scheduled with `/schedule` (name, schedule, on or off), and each session's name and folder. Other lines are
  skipped without being parsed. Nothing is sent anywhere.
- Claude Code's `~/.claude.json`, only each project's `lastModelUsage`, to tell whether a
  folder last used the 1M-context model, at most once a minute per Claude tab, and whether you told Claude you trust the folder.
- Terminal.app's preferences (`com.apple.Terminal`), to copy your default profile's
  font and colors.
- Process information for processes in its own tabs, and, during an import, in
  Terminal.app's tabs: working folder, command line and foreground process group,
  via `libproc`, `sysctl` and `ps`.
- The general clipboard (text, images and Finder file references), polled every 0.4 s for the clipboard history, and the
  name of the frontmost app at the time of a copy. It's kept in memory (last 50
  entries). Files copied in Finder are read only to draw a Quick Look thumbnail. Copies with the nspasteboard.org concealed or
  transient markers are skipped.
- While the right panel or the changes page is open: the names of the project's files, and the text of those that
  changed or that you click. It's shown to you and kept nowhere.

**It writes:**
- The browser's data, in `~/Library/Application Support/Atlast/`: profiles, open tabs, history, bookmarks,
  icons, the sites and usernames of saved passwords, and a summary of saved cards. Cookies and site data
  are in WebKit's own store, one per profile.
- With an iPhone connected: the cookies of a site you open on it go to it, that site's only, sealed with the key the two
  share. Not from a private window, and never a password or card. The phone keeps them in WebKit's store, one per profile,
  until it's disconnected. A switch in Settings › iPhone turns this off.
- With an iPhone connected and you away: a chat's name, its question or how its answer starts, in your own iCloud, sealed with that
  key, for the iPhone's notification. Apple's own notification only says that a chat needs you or is done.
- What you type in forms (names, addresses, emails, phone numbers), in a file per profile, to fill the next one.
- Passwords and cards, in the macOS keychain, one item per profile and kind. When you sign in or pay, what you typed is
  held in memory until you answer the offer to keep it. The code on the back of a card isn't read, only whether it's filled in.
- An API key you add in Settings › AI, in `~/Library/Application Support/Shannon/keys/`, a file only your account can read.
  It isn't in the keychain: the shell that starts the AI reads it from there.
- Copies of your Codex, Grok, Antigravity and Gemini chats, in `~/Library/Caches/Shannon/`, so Chat can show them.
- What the app was doing when it froze, in `~/Library/Logs/Shannon/`, the last 10 kept. It's sent to nobody.
- The list of ad servers, `adservers.txt`, in the browser's folder.
- `load-failures.log` in the same folder: for a page that didn't load, the site's name, the error and the time;
  at most 200 KB.
- Nothing for private tabs: their history, tabs, icons and permissions are kept in memory only. Files you download
  stay in Downloads.
- Your routines (name, prompt, schedule), in `routines.json` next to the layout file.
- What the Library found (above), in `made.json` next to the layout file, so it doesn't read everything again.
- **Claude Code's user settings**: when Shannon starts and its browser isn't registered, it adds an MCP
  server named `atlast` (`claude mcp add --scope user`, or the same entry in `~/.claude.json`, after saving a
  copy as `.claude.json.atlast-backup`), and updates the path if the app moves. The same entry goes into
  Claude desktop's settings only when you turn that on in Settings.
- **Antigravity's tools**, once you add Antigravity in Settings › AI: the same `atlast` entry in `~/.gemini/config/mcp_config.json`, with
  Antigravity's own command (`agy mcp add`). **Stop Using It Here** removes it (`agy mcp remove`).
- What your AIs asked each other in linked chats, and the answers, in `linked.json` next to the layout file.
- Its layout file, `~/Library/Application Support/Shannon/layout.json`: window
  frames, group names and colors, tab names, working folders, and the id, title and
  command-line flags and folder of Claude sessions so they can be resumed, and the
  name (and `-L`/`-S` socket) of the tmux session a tab was attached to, and your
  projects (name, folder, color, launcher commands).
- The font-size preference, whether the sidebar is open, whether the left sidebar is a
  rail and whether Needs you first is on, in its own user defaults.
- The clipboard, when you click a clipboard history entry or copy something, and when a program in a terminal asks to (OSC 52). A
  program that asks to read it that way gets no answer.
- A PNG in `$TMPDIR/Shannon Clips/`, only when you paste an image entry into a tab.
  The folder is deleted at launch.
- When you click **Run** on a command in Chat: a small script in
  `$TMPDIR/shannon-runs/` (the command, then a line that saves its exit code next to
  it), removed when the run ends; and a log of the run (the command, how it ended, its
  output) in `~/Library/Logs/Shannon/runs/`, the last 50 kept.

**It runs:**
- Your routines, when they're due while Shannon is open: a new Claude session in the routine's project.
- `claude plugin list --json --available` when you open Plugins, and `claude plugin enable`, `disable`,
  `install` or `uninstall` for the plugin you turn on or off, add or remove there. An install the marketplace
  wants you to approve is typed into a new tab instead, where Claude Code asks you.
- Your login shell (`$SHELL`) in each tab.
- While the right panel is open, to show the project: `git` (`status`, `diff`, `log`, `ls-files` and
  the like, told to take no lock, to fetch nothing, and to leave out the programs the project's own settings name: filters,
  external diffs, hooks and file watchers; git-lfs stays) every few seconds, and GitHub's `gh pr list`, `gh pr view` and
  `gh repo view` every minute and after each turn (`gh auth status` when those fail, `gh pr diff` for a pull request you open
  there). None of them changes anything.
- When you press that panel's buttons, and only then, in the project's folder:
  - **Create pull request** and **Add to pull request**: `git fetch`, `git switch -c`, `git update-index`, `git commit`, `git push`
    (never with force, and never to the branch pull requests go into) and `gh pr create`. The project's git hooks run, as they
    would in a terminal, with your login shell's `PATH`, which Shannon asks that shell for once. If git doesn't know who you
    are, the commit has your GitHub name and GitHub's no-reply address (`gh api user`). When git has no
    sign-in of its own for github.com, it uses `gh`'s.
  - **Get them and send mine**: `git fetch` and `git merge`, undone if they conflict.
  - A new name or description: `gh api` on that pull request. **Merge** (after asking) and **Say it’s ready**:
    `gh pr merge` and `gh pr ready`.
  - **Go back to main**: `git fetch`, `git switch`, `git merge --ff-only`, and `git reset --keep` when your own copy of
    the main branch holds only commits that were in the merged pull request.
  - New files whose names usually hold passwords or keys (`.env`, `*.pem`, `id_ed25519`, `credentials.json`, …) aren't committed unless
    you tick them. It goes by the name alone: a key inside another file isn't noticed.
- A command Claude gave you, only when you click its **Run** (or **▶ run**) in Chat. The button is Shannon's: a link in
  an answer can't be one, and a command with hidden characters has none.
  `. <script>` is typed into a terminal below Claude. When it ends (or is still running
  after 20 s), Shannon types into that Claude session how it went, with the output and
  the log's path, and presses Return.
- When you press **Install** for an AI: its maker's own installer or download. Codex, Grok and Antigravity come from their makers (Antigravity's file is
  checked against the SHA-512 sum Google gives for it); Gemini
  needs Node.js, from nodejs.org, and comes from npm. They go in `~/Library/Application Support/Shannon/ai/` or where the
  installer puts them.
- The app a file or link belongs to, when you click its name in a chat or a terminal. Shannon asks first for apps, for files that
  can run a program or lead elsewhere (`.command`, `.shortcut`, `.webloc`, …), and for links to other apps, except email addresses
  and phone numbers. What you paste or send is cleaned of the control characters a terminal would take for keys.
- A project's launcher command, typed into a new tab's shell in the project's folder,
  only when you click that launcher.
- `claude --resume <id> [original flags]`, typed into a tab's shell, only when you press
  **Resume** or during an import you started.
- `tmux list-clients -F …`, at most once a second while a tmux client is
  in front of a tab, to learn which pane it shows; `tmux has-session` once for a tab
  whose saved tmux session it offers to re-attach.
- `tmux attach`, or `tmux new-session` + `tmux send-keys` (with the resume command)
  + `tmux attach`, typed into a tab's shell, only when you press **Reattach** or
  **Resume in tmux**.
- `claude -p --no-session-persistence --output-format json /context` in a Claude
  session's folder, only if you told Claude you trust it, at most every 10 minutes per folder, for the left sidebar's Context
  panel. `/context` is a local command: it sends no prompt and leaves no session behind,
  though Claude starts your MCP servers to count their tools.
- `claude -p … /usage`, now and then while a Claude chat is on screen, for the line that shows how much of your plan is used.
  `/usage` is a local command too: no message is sent. Settings › Chat turns the line off. For Codex the numbers come from
  Codex's own chat files.
- `claude -p --model haiku --no-session-persistence …`, with no tools, when you press **Write It for Me** on a new pull request:
  through your own Claude Code, and counted toward your usage: the names of the changed files, up to about
  60,000 characters of the changes, and your commits' messages. The text of files whose names usually hold passwords or keys is left out.
- During an import, and only for the tabs you checked: AppleScript that lists
  Terminal.app's tabs and types `/exit` into the Claude sessions being handed over,
  and `tmux detach-client` for tmux clients being moved.

**It never:**
- sends analytics or crash reports, or contacts a server of ours: there isn't one;
- changes Claude Code's transcripts or session files;
- sends anything to a Terminal.app tab you did not select in the import sheet.

**Over the network:** the pages you and your AIs open in the browser (a search goes to Google), those sites'
icons, a first contact with a site whose name you type or whose link you point at (Settings turns it off), the list of ad
servers from pgl.yoyo.org once a week while the ad blocker is on, the downloads of AIs you install, a check for a new version on GitHub once a day, `git`'s and `gh`'s requests to GitHub for pull requests, and whatever
your AIs and your shells do themselves.

**What an AI can do in the browser:** it works in its own tabs, signed in as the profile its project is
bound to, so it can do what you could do on those sites. It can't see your tabs, and never works in private ones. Another profile needs your approval. It has no tool
that reads saved passwords or cards, and page snapshots show a filled password field only as "filled". It can
run JavaScript in its own tabs, so treat anything on a page open there as visible to it. Pages can contain
text meant to mislead an AI (prompt injection): keep sensitive accounts in a profile you don't bind.

- While its question sends you to a tab, and in any of its tabs you click or type in while it waits, it can neither read nor act
  there until you answer. When the page moves on, that counts as your answer only once it no longer asks for a password, a code or a card. Taking a tab over, or pausing, stops what it was running there.
- A saved password or card goes into a page only after a real click or key of yours there, into the page and site you picked it for,
  and never into one where the AI's own code ran since it loaded. What Shannon filled is emptied before the AI goes on. A password
  you type by hand in a page where its code already ran is not protected.
- Files from this Mac open in its tabs without asking only from its project's folder and the Mac's temporary folders, and a page
  from there can show other files only from the same folder.
- Its programs run apart from the app, with a limit on memory, and can be stopped.
- Camera, microphone and location are asked each time in its tabs, whatever you allowed that site in yours.

## Things we already think about

- The resume command is built from the recorded argv. Session-selecting flags and
  positional prompts are dropped, and every argument is shell-quoted
  (`AgentSessionRef.resumeCommand`, unit-tested).
- Claude sessions that are working are unchecked by default in the import sheet, so
  a hand-over never interrupts a running turn by accident.
- The development remote-control channel (`DebugChannel`) is compiled only into
  DEBUG builds, and even there it needs `SHANNON_DEBUG=1`. Release builds do
  not contain it.
- Release builds use the hardened runtime, with four entitlements:
  `com.apple.security.automation.apple-events`, for the Terminal.app import, and camera, microphone and
  location, for websites you allow to use them.
- The socket your AI reaches the browser through is a Unix socket, not a network port. Which chat is calling comes from macOS (the
  process on the other end), not from what the caller says.
- What must hold when several things happen at once is written down as TLA+ models in `specs/`, checked with `specs/check.sh`: among
  them who has an AI's tab while you sign in (`Handover`).

If you find a way around any of these, that is exactly the kind of report we want.
