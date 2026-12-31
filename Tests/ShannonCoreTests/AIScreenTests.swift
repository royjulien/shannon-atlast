import Foundation
import Testing
@testable import ShannonCore

/// Codex's screens are from its own recorded ones (codex-rs/tui, 0.180.0).
@Suite struct AIScreenTests {
    let update = [
        "", "  Update available · 0.179.0 → 0.180.0",
        "  Release notes: https://github.com/openai/codex/releases/latest", "",
        "› 1. Update now (runs `npm install -g @openai/codex`)", "  2. Skip", "  3. Skip until next version", "",
        "  enter continue · esc skip", "", "",
    ]
    let command = [
        "", "  Would you like to run the following command?", "", "  Environment: remote", "",
        "  Reason: this is a test reason such as one that would be produced by the", "  model", "",
        "  $ echo hello world", "", "",
        "› 1. Yes, proceed (y)", "  2. No, and tell Codex what to do differently (esc)", "",
        "  Press enter to confirm or esc to cancel",
    ]

    private func asked(_ rows: [String], _ ai: AIProvider = .openai) -> ClaudeAsk? {
        ClaudeAsk(rows: Array(rows[AIScreen.read(rows, by: ai).rows]), by: ai)
    }

    // MARK: Questions

    @Test func anUpdateToInstall() throws {
        let screen = AIScreen.read(update, by: .openai)
        #expect(screen.state == .question && screen.rows == 1..<9)
        #expect(screen.keys.map(\.label) == ["Continue", "Skip"] && screen.keys.map(\.key) == ["\r", "\u{1B}"])
        let ask = try #require(asked(update))
        #expect(ask.title == "Update available · 0.179.0 → 0.180.0")
        #expect(ask.options.map(\.label) == ["Update now", "Skip", "Skip until next version"])
        #expect(ask.isSimple && !ask.isPermission && ask.current == 1)
        #expect(AIProvider.openai.question(onScreen: update) == ask.title)
    }

    @Test func aNarrowOne() {
        let rows = ["  Update available · 0.0.0", "  → 9.9.9", "  Release notes:", "  https://github.com/opena", "  i/codex/releases/latest", "↑",
                    "› 3. Skip until next version", "", "  enter continue · esc", "  skip"]
        let screen = AIScreen.read(rows, by: .openai)
        #expect(screen.state == .question)
        #expect(screen.keys.map(\.label) == ["Continue", "Skip"])
    }

    @Test func aCommandToAllow() throws {
        let ask = try #require(asked(command))
        #expect(ask.isPermission && ask.runs && ask.isSimple)
        #expect(ask.title == "ChatGPT wants to run" && ask.subject == "echo hello world")
        #expect(ask.reason == "this is a test reason such as one that would be produced by the model\nEnvironment: remote")
        #expect(ask.allow?.number == 1 && ask.refuse?.number == 2)
        #expect(ask.options.map(\.label) == ["Yes, proceed", "No, and tell Codex what to do differently"])
    }

    @Test func filesToEdit() throws {
        let ask = try #require(asked([
            "", "  Would you like to make the following edits?", "", "  Description: The model wants to apply changes",
            "  Destination: /tmp/project/README.md", "", "", "› 1. Yes, proceed (y)",
            "  2. Yes, and don't ask again for these files (a)", "  3. No, and tell Codex what to do differently (esc)", "",
            "  Press enter to confirm or esc to cancel",
        ]))
        #expect(!ask.runs && ask.options.count == 3)
        #expect((ask.note ?? "").contains("/tmp/project/README.md"))
    }

    /// A folder to trust, in a window so narrow nothing separates the parts.
    @Test func aFolderToTrust() throws {
        let ask = try #require(asked([
            "  Folder access", "  workspace/…/repository", "  Trust this folder? Codex can read,", "  edit, and run files here, subject to",
            "  your permission settings.", "› 1. Trust and continue", "  2. Quit", "  enter continue · esc quit",
        ]))
        #expect(ask.options.map(\.label) == ["Trust and continue", "Quit"])
    }

    @Test func itsOwnQuestion() throws {
        let ask = try #require(asked([
            "", "  Question 1/1 (1 unanswered)", "  Choose an option.", "",
            "  › 1. Option 1           First choice.", "    2. Option 2           Second choice.", "    3. Option 3           Third choice.",
            "    4. None of the above  Optionally, add details in notes (tab)", "",
            "  tab to add notes | enter to submit answer | esc to interrupt",
        ]))
        #expect(ask.options.map(\.label) == ["Option 1", "Option 2", "Option 3", "None of the above"])
        #expect(ask.details[2] == "Second choice.")
    }

    /// A box to write in takes your words; a list without numbers, or a panel with letters for keys, takes all keys.
    @Test func questionsWithoutNumbers() {
        let freeform = ["", "  Question 1/1 (1 unanswered)", "  Share details.", "", "  › Type your answer (optional)", "", "", "",
                        "  enter to submit answer | esc to interrupt"]
        let gateway = ["  Use a custom provider or gateway", "", "", "  ○ Office                             office",
                       "› ○ Team gateway                       team-gateway", "", "  Press enter to use as default or esc to go back"]
        let hook = ["", "  PreToolUse hooks", "  1 hook needs review before it can run.", "", "› [!]  1  Unnamed hook · new", "",
                    "  Event     PreToolUse", "  Trust     New hook - review required", "", "", "  t trust · esc back"]
        for rows in [freeform, gateway, hook] {
            #expect(AIScreen.read(rows, by: .openai).state == .question)
        }
        #expect(asked(freeform)?.title == "Share details." && asked(freeform)?.wordsOnly == true)
        #expect(asked(gateway) == nil && asked(hook) == nil)
        #expect(AIScreen.read(gateway, by: .openai).keys.map(\.label) == ["Use as default", "Go back"])
        #expect(AIScreen.read(hook, by: .openai).keys == [KeyHint(key: "t", label: "Trust"), KeyHint(key: "\u{1B}", label: "Back")])
    }

    /// Gemini draws a box around it and says nothing about keys.
    @Test func inABox() throws {
        let rows = ["╭──────────────────────────────────────╮", "│ Allow execution of: 'ls'?            │", "│                                      │",
                    "│ ● 1. Allow once                      │", "│   2. Allow for this session          │", "│   3. No, suggest changes (esc)       │",
                    "╰──────────────────────────────────────╯"]
        #expect(AIScreen.read(rows, by: .google).state == .question)
        let ask = try #require(asked(rows, .google))
        #expect(ask.options.map(\.label) == ["Allow once", "Allow for this session", "No, suggest changes"] && ask.current == 1)
    }

    // MARK: Not questions

    @Test func theMessageField() {
        let below = ["", "  gpt-5.5-codex high · ~/Documents · 97% context left"]
        #expect(AIScreen.read(["• Done.", "", "› Ask Codex to do anything"] + below, by: .openai).state == .field)
        #expect(AIScreen.read(["• Done.", "", "›"] + below, by: .openai).state == .field)
        // A list being written in it.
        #expect(AIScreen.read(["• Done.", "", "› 1. one thing", "  2. another", "", "  ⏎ send   ⌃J newline"], by: .openai).state == .field)
        #expect(AIScreen.read(["◦ Working (12s • esc to interrupt)", "", "› 1. fix it", "  2. test it", "", "  tab to queue message"], by: .openai).state == .field)
        #expect(AIScreen.read(Array(repeating: "", count: 30), by: .openai).state == .blank)
    }

    /// Whatever else stands there is shown too, never dropped.
    @Test func anythingElseCounts() {
        let installing = ["Updating Codex via `npm install -g @openai/codex`...", "", "npm warn deprecated something@1.0", "added 2 packages in 14s"]
        let screen = AIScreen.read(installing, by: .openai)
        #expect(screen.state == .other && screen.rows == 0..<4)
        // An old message of yours with the conversation under it isn't the field.
        #expect(AIScreen.read(["› hello", "", "• Hi.", "", "Something it never drew before", "and stopped"], by: .openai).state == .other)
        #expect(AIScreen.read([" Do you trust the files in this folder?", "", "  something new"], by: .claude).state == .other)
    }

    @Test func claudesOwn() {
        let rule = String(repeating: "─", count: 60)
        #expect(AIScreen.read(["⏺ Done.", "", rule, "❯ ", rule, "  ? for shortcuts"], by: .claude).state == .field)
        // At the start of a session, near the top of a tall terminal with nothing under it.
        let tall = ["✻ Welcome", "", rule, "❯ ", rule, "  ⏵⏵ auto mode on"] + Array(repeating: "", count: 50)
        #expect(AIScreen.read(tall, by: .claude).state == .field)
        #expect(AIScreen.read(["⏺ Done.", "", rule, "! ls", rule], by: .claude).state == .field)
        let resume = ["", rule, " This session is 3d old and 812k tokens.", "", " ❯ 1. Resume from summary (recommended)", "   2. Resume full session as-is",
                      "   3. Don't ask me again", "", " Enter to confirm · Esc to cancel"]
        let screen = AIScreen.read(resume, by: .claude)
        #expect(screen.state == .question && screen.rows.lowerBound == 2)
        #expect(asked(resume, .claude)?.options.count == 3)
        #expect(AIScreen.read(["▔▔▔▔▔▔▔▔▔▔▔▔", "  Settings", "  Theme"], by: .claude).state == .panel)
    }

    // MARK: Keys

    @Test func keysALineNames() {
        #expect(KeyHint.parse("  enter continue · esc skip").map(\.label) == ["Continue", "Skip"])
        #expect(KeyHint.parse("  Press enter to confirm or esc to cancel").map(\.label) == ["Confirm", "Cancel"])
        #expect(KeyHint.parse("  enter to submit | esc to cancel").map(\.key) == ["\r", "\u{1B}"])
        #expect(KeyHint.parse("  Press any key to continue").map(\.key) == ["\r"])
        #expect(KeyHint.parse("The tests pass and the build is clean.").isEmpty)
        #expect(KeyHint.parse("").isEmpty)
    }

    // MARK: What it said

    @Test func errorsItsFileLeavesOut() {
        let field = ["", "› Ask Codex to do anything", "", "  gpt-5.5-codex high · ~/Documents"]
        let limit = ["› fix the parser", "", "■ You've hit your usage limit. Upgrade to Pro or try again at 3:14", "PM.", "",
                     "⚠ Running without the shared background server", "", "⚠ MCP server figma failed to start"] + field
        #expect(AIScreen.notices(limit, by: .openai) == [
            AIScreen.Notice("You've hit your usage limit. Upgrade to Pro or try again at 3:14 PM.", isError: true),
            AIScreen.Notice("MCP server figma failed to start", isError: false),
        ])
        #expect(AIScreen.said(limit, by: .openai) == 2..<8)
        // Still in the field, not sent: nothing answered it.
        #expect(AIScreen.said(["• Hi.", "", "› look at this again", "", "  ⏎ send"], by: .openai, sent: "look at this again") == nil)
        // Before your last message: said already.
        #expect(AIScreen.notices(["■ An old error", "", "› try again", "", "• Done."] + field, by: .openai).isEmpty)
        #expect(AIScreen.said(update, by: .openai) == nil)
    }

    /// Codex's row over the field of a new chat, with where it runs, isn't something it said.
    @Test func aNewChatsOwnRow() {
        let field = ["", "› Ask Codex to do anything", "", "  gpt-6.3-astra high · ~/Documents"], welcome = ["╭────────────╮", "│ >_ OpenAI Codex │", "╰────────────╯", ""]
        for row in ["  Local  ⌃x b cycle", "  Local  ^x b cycle", "  Local  ctrl-x b cycle", "  Cloud  ⌃x b cycle - Default  ⌃x e change",
                    "  Cloud  ⌃x b cycle - Team Rust…  ⌃x e change", "  Local  ctrl + x b cycle"] {
            let new = welcome + [row] + field
            #expect(AIScreen.read(new, by: .openai).state == .field && AIScreen.isNewChat(new, by: .openai), "\(row)")
            #expect(AIScreen.said(new, by: .openai, sent: "is this true and") == nil, "\(row)")
            #expect(AIScreen.said(welcome + ["⚠ MCP server figma failed to start", "", row] + field, by: .openai) == 4..<5)
            #expect(AIScreen.notices(welcome + ["⚠ MCP server figma failed to start", row] + field, by: .openai).map(\.text) == ["MCP server figma failed to start"])
        }
        // Words of its own that end alike, and a chat that has begun.
        for row in ["  Run it once per cycle", "• Local  ⌃x b cycle", "  I left  the rest of the change"] {
            #expect(!AIScreen.isNewChat(["› hello", "", row] + field, by: .openai), "\(row)")
            #expect(AIScreen.said(["› hello", "", row] + field, by: .openai) == 2..<3)
        }
    }

    /// Grok 1.0.116's and 1.0.121's first screen in a folder it doesn't know, as drawn (110 wide).
    private static let trust = [
        "", "   master ~/shop", "", "",
        "                                                ⠀⠀⠀⠀⠀⠀⣀⣀⡀⠀⠀⠀⢀⠄", "                                                ⠐⠁⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀", "",
        "                                 Do you trust the contents of this directory?", "                                              ~/shop", "",
        "                           Grok Build may run or modify contents in this directory,", "                                            posing security risks.", "",
        "                                        Yes, proceed                 y", "                                        No, quit                     n", "", "",
        "                                                                                Grok Build  1.0.116 [stable]",
    ]
    /// Its start screen, with its field.
    private static let grokStart = [
        "", "   ╭────────────────────────────────────────────────────────────────────────────╮",
        "   │  ⠀⠀⠀⠀⠀⠀⣀⣀⡀⠀⠀⠀⢀⠄   Grok Build  1.0.116                                      │",
        "   │  ⠐⠁⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀⠀   Resume session                                   ctrl+r  │",
        "   │                   New worktree                                     ctrl+w  │",
        "   │                   Quit                                             ctrl+q  │",
        "   ╰────────────────────────────────────────────────────────────────────────────╯", "", "",
        "  Help improve Grok                                              [Opt out] [Opt in]",
        "  Off by default. Opt-in to allow SpaceXSI to retain coding data, e.g., prompts, traces,", "",
        "  ╭──────────────────────────────────────────────────────────────────────────────╮",
        "  │ ❯                                                                            │",
        "  ╰──────────────────────────────────────────────────────────── Grok 4.7 (high) ─╯", "",
        "                                                                          [stable]",
    ]

    /// A message sent from Chat to a new Grok was typed over this: lost, and its Return trusted the folder.
    @Test func grokAsksWhetherYouTrustTheFolder() throws {
        let screen = AIScreen.read(Self.trust, by: .grok)
        #expect(screen.state == .question && screen.rows == 7..<15)
        let ask = try #require(ClaudeAsk(rows: Array(Self.trust[screen.rows]), by: .grok))
        #expect(ask.title == "Do you trust the contents of this directory?" && ask.question == ask.title)
        #expect(ask.note == "~/shop\n\nGrok Build may run or modify contents in this directory, posing security risks.")
        #expect(ask.options.map(\.label) == ["Yes, proceed", "No, quit"] && ask.options.map(\.key) == ["y", "n"])
        // Its answers only: words would go to "No, quit", and nothing is picked for Return to take.
        #expect(ask.isSimple && ask.isKeyed && !ask.takesWords && ask.current == 0 && ask.details.isEmpty)
        #expect(AIProvider.grok.question(onScreen: Self.trust) == ask.title)
        #expect(!AIScreen.isNewChat(Self.trust, by: .grok))
    }

    @Test func grokReadyForItsFirstMessage() {
        #expect(AIScreen.read(Self.grokStart, by: .grok).state == .field && AIScreen.isNewChat(Self.grokStart, by: .grok))
        var typed = Self.grokStart
        typed[13] = "  │ ❯ fix the checkout                                                           │"
        #expect(AIScreen.holds(typed, by: .grok, "fix the checkout"))
        // Sent: its menu is gone, and what it writes with a letter at the end of a line asks nothing.
        let sent = ["", "     ❯ which keys?", "", "     Which one do you want?", "", "       Go on          y", "       Stop           n", ""] + Self.grokStart.suffix(5)
        #expect(AIScreen.read(sent, by: .grok).state == .field && !AIScreen.isNewChat(sent, by: .grok))
    }

    /// At effort Ultra, Codex's field starts with "»": still its field, empty, written in or after an answer.
    @Test func theFieldAtUltra() {
        let foot = ["", "  GPT-6.3 Astra ultra · ~/Documents/websites/red & blue", "  design/shop", "", "  ← for agents   ⚠ 3 warnings · f2 to view"]
        let new = ["", "  Local  ⌃x b cycle", "", "» Ask Codex to do anything"] + foot
        #expect(AIScreen.read(new, by: .openai).state == .field && AIScreen.isNewChat(new, by: .openai))
        #expect(AIScreen.said(new, by: .openai) == nil)
        #expect(AIScreen.holds(["  Local  ⌃x b cycle", "", "» make the best video"] + foot, by: .openai, "make the best video"))
        let answered = ["› hello", "", "• Hi.", "", "» Ask Codex to do anything"] + foot
        #expect(AIScreen.read(answered, by: .openai).state == .field && !AIScreen.isNewChat(answered, by: .openai))
        #expect(AIScreen.said(answered, by: .openai) == 2..<3 && AIScreen.shows(answered, by: .openai, "hello"))
        // Working, with its own words quoted.
        #expect(AIScreen.read(["» hello", "", "Working (3s • esc to interrupt)", "", "» Ask Codex to do anything"] + foot, by: .openai).state == .field)
    }

    /// Its terminal scrolled up, with text selected or a step opened: the line under its field says how to get
    /// back, not how to answer. (The first is a screen from a chat that turned yellow while it worked.)
    @Test func scrolledUp() {
        let above = ["■ An error from before.", "", "• Older words.", "", "Estimating wing pitch (14m 28s • esc to interrupt)", "  └ Tip: Use /archive to archive the current session.", "             New activity · ↓ Back to bottom · esc", "", "› Ask Codex to do anything", "",
                     "  GPT-6.3 Astra max · ~/Documents/apps/video · on this mac i have installed a game.", "  make the g…"]
        let scrolled = above + ["  New activity · enter/esc latest · ? shortcuts          ⚠ 4 warnings · f2 to view"]
        #expect(AIScreen.read(scrolled, by: .openai) == AIScreen(.field))
        #expect(AIScreen.said(scrolled, by: .openai) == nil && AIScreen.notices(scrolled, by: .openai).isEmpty)
        for line in ["enter/esc latest", "esc latest", "New · enter/esc latest", "Retry history: ⌥</⌃home.  esc latest", "↑ Loading earlier messages… · New activity · enter/esc latest",
                     "Selecting text · esc cancel", "⌃c copy · enter copy & follow · esc clear", "enter copy & follow · esc clear", "enter copy+↓ · esc", "esc clear",
                     "New activity · ⌃c copy · enter copy & follow · esc clear", "↑ previous · ↓ next · enter expand · esc back", "enter collapse · esc back"] {
            for text in ["Ask Codex to do anything", "1. look at the prices", "write this"] {
                let screen = ["• Older words.", "", "› " + text, "", "  gpt-6.3 high · ~/shop", "  " + line]
                #expect(AIScreen.read(screen, by: .openai).state == .field, "\(line) under \(text)")
            }
        }
        // It still asks what it asks.
        #expect(AIScreen.read(["  Trust this folder?", "", "› 1. Yes", "  2. No", "", "  enter continue · esc back"], by: .openai).state == .question)
    }

    /// Codex's last line has the conversation's name: your first words, though the message was taken.
    @Test func namedUnderTheField() {
        let sent = "make the best video to go viral for our product, " + String(repeating: "and more ", count: 60)
        let foot = ["", "  GPT-6.3 Astra xhigh · ~/Documents/apps/video · make the best video to go viral"]
        let taken = ["› make the best video to go viral", "  for our product", "", "• I'll look.", "", "Planning (11m 08s • esc to interrupt)", "", "› Ask Codex to do anything"] + foot
        #expect(!AIScreen.holds(taken, by: .openai, sent) && AIScreen.shows(taken, by: .openai, sent))
        #expect(!AIScreen.holds(["› Ask Codex to do anything"] + foot, by: .openai, sent))
        // Still in the field, in paragraphs too.
        #expect(AIScreen.holds(["› make the best video to go viral"] + foot, by: .openai, sent))
        #expect(AIScreen.holds(["› hi", "", "  make the best video", ""] + foot, by: .openai, "hi\n\nmake the best video"))
        #expect(AIScreen.holds(["› [Pasted Content 4314 chars]"] + foot, by: .openai, sent))
        // A name that reads like a key isn't a question.
        for name in ["enter the new prices", "esc doesn't close it"] {
            #expect(AIScreen.read(["• Done.", "", "› Ask Codex to do anything", "", "  gpt-6.3 high · ~/shop · " + name], by: .openai).state == .field, "\(name)")
        }
    }

    @Test func wasItTaken() {
        let foot = ["", "  gpt-6.3 high · ~/Documents"], long = "We haven't built the device yet, so\n" + String(repeating: "more of it ", count: 60)
        let old = ["1. Does he realize he has forgotten something?", "For example, when she reminds him, is he frustrated?", "", "Worked for 1m 2s · 3:08 PM", ""]
        // The Return was lost: the message, or what stands for a long one, is still in the field.
        #expect(AIScreen.holds(old + ["› look at this again"] + foot, by: .openai, "look at this again"))
        #expect(AIScreen.holds(old + ["› [Pasted Content 4314 chars]"] + foot, by: .openai, long))
        #expect(!AIScreen.holds(old + ["› [Pasted Content 4314 chars]"] + foot, by: .openai, "yes"))
        #expect(!AIScreen.holds(old + ["› Ask Codex to do anything"] + foot, by: .openai, long))
        let rule = String(repeating: "─", count: 40)
        #expect(AIScreen.holds(["⏺ Hi.", rule, "❯ [Pasted text #1 +17 lines]", rule, "  ? for shortcuts"], by: .claude, long))
        #expect(!AIScreen.holds(["❯ look at this again", "", rule, "❯ ", rule, "  ? for shortcuts"], by: .claude, "look at this again"))
        // Taken: above the field.
        #expect(AIScreen.shows(["› look at this again", "", "› Ask Codex to do anything"] + foot, by: .openai, "look at this again"))
        #expect(!AIScreen.shows(old + ["› Ask Codex to do anything"] + foot, by: .openai, "look at this again"))
        // An answer the conversation has isn't a word on a new message.
        #expect(AIScreen.repeats(old, ["**1. Does he realize he has forgotten something?**\nFor example, when she reminds him, is he frustrated?"]))
        #expect(!AIScreen.repeats(["■ You've hit your usage limit. Upgrade to Pro"], ["All done with the parser."]))
        #expect(AIScreen.isSame("look at  this again\n\nAttached files:", "look at this again") && !AIScreen.isSame("something else", "look at this again"))
    }

    /// What's written down of a screen has none of your words.
    @Test func blotted() {
        let screen = ["› make me an offer, José 42", "", "  Local  ⌃x b cycle", "", "  gpt-6.3 high · ~/shop", "", ""]
        #expect(MissedMessage.masked(screen) == ["› aaaa aa aa aaaaa, aaaa 00", "", "  Local  ⌃a a cycle", "", "  aaa-0.0 aaaa · ~/aaaa"])
        let line = MissedMessage.line(.openai, version: "1", returns: 3, pasted: 0, taken: 9, screen: ["› a"], at: Date(timeIntervalSince1970: 0))
        #expect(line == "1970-01-01T00:00:00Z Shannon 1, ChatGPT: taken after 9 s, 3 more returns\n  | › a\n")
    }

    @Test func itUpdates() {
        let rows = ["Updating Codex via `npm install -g @openai/codex`...", "npm warn deprecated something@1.0"]
        #expect(AIProvider.openai.isUpdating(onScreen: rows) && !AIProvider.openai.quitToUpdate(onScreen: rows))
        #expect(!AIProvider.openai.isUpdating(onScreen: rows + ["🎉 Update ran successfully! Please restart Codex."]))
        #expect(!AIProvider.openai.isUpdating(onScreen: update))
    }

    @Test func itQuitToUpdate() {
        #expect(AIProvider.openai.quitToUpdate(onScreen: ["added 2 packages", "", "🎉 Update ran successfully! Please restart Codex.", "me@mac ~ % ", ""]))
        #expect(AIProvider.openai.quitToUpdate(onScreen: ["Error: `npm install -g @openai/codex` failed with status exit status: 243", "me@mac ~ %"]))
        #expect(!AIProvider.openai.quitToUpdate(onScreen: ["To continue this session, run codex resume 01a2", "me@mac ~ %"]))
        #expect(!AIProvider.claude.quitToUpdate(onScreen: ["Please restart Codex."]))
    }

    @Test func whyItsUpdateFailed() {
        let shell = ["me@mac ~ % codex resume 01a2", "Updating Codex via `npm install -g @openai/codex`..."]
        let failed = ["Error: `npm install -g @openai/codex` failed with status exit status: 243", "me@mac ~ %"]
        let npm = ["npm error code EACCES", "npm error syscall mkdir", "npm error path /opt/homebrew/lib",
                   "npm error [Error: EACCES: permission denied, mkdir '/opt/homebrew/lib'] {", "npm error A complete log of this run can be found in: /x"]
        #expect(AIProvider.openai.updateFailure(onScreen: shell + npm + failed)
            == .init("ChatGPT couldn’t update: EACCES: permission denied, mkdir '/opt/homebrew/lib'", isError: true))
        #expect(AIProvider.openai.updateFailure(onScreen: shell + ["curl: (6) Could not resolve host: chatgpt.com", ""] + failed)?.text
            == "ChatGPT couldn’t update: Could not resolve host: chatgpt.com")
        #expect(AIProvider.openai.updateFailure(onScreen: shell + failed)?.text == "ChatGPT couldn’t update")
        // It worked, or it never tried.
        #expect(AIProvider.openai.updateFailure(onScreen: shell + ["🎉 Update ran successfully! Please restart Codex.", "me@mac ~ %"]) == nil)
        #expect(AIProvider.openai.updateFailure(onScreen: ["me@mac ~ %"]) == nil)
    }

    // MARK: In time

    @Test func aMomentWithoutTheFieldIsNothing() {
        var covered = CoveredField()
        let start = Date(timeIntervalSince1970: 1_000_000)
        func at(_ s: Double) -> Date { start.addingTimeInterval(s) }
        covered.note(.other, ["Loading"], at: at(0))
        #expect(!covered.shows(at: at(1)) && covered.shows(at: at(2)) && !covered.waits(at: at(3)))
        // Still changing: it works, it doesn't wait.
        covered.note(.other, ["Loading 50%"], at: at(3))
        #expect(covered.shows(at: at(5)) && !covered.waits(at: at(5)))
        // It hasn't had its field yet: many chats opening at once are slow to draw it.
        #expect(!covered.waits(at: at(8)) && covered.waits(at: at(13)))
        #expect(!covered.fieldSeen)
        covered.note(.field, [], at: at(14))
        #expect(!covered.shows(at: at(20)) && covered.fieldSeen)
        // Once it had it, what stands in its place waits sooner.
        covered.note(.other, ["Sign in again"], at: at(20))
        #expect(!covered.waits(at: at(23)) && covered.waits(at: at(24)))
    }

    /// A chat that opens again asks nothing while its terminal only has the command that started it.
    @Test func startingIsNotAsking() {
        let id = "00fb1093-1057-4fca-840b-d15aa0c1b2c3"
        #expect(AIScreen.isOnlyStarted(["", ""], arguments: ["claude"]))
        #expect(AIScreen.isOnlyStarted(["Last login: Sun Dec 27", "me@mac shop % claude --resume \(id)", "", ""], arguments: ["claude", "--resume", id]))
        // Over two rows in a narrow window, with a folder in quotes and what the shell puts before it.
        #expect(AIScreen.isOnlyStarted(["me@mac % CLAUDE_CONFIG_DIR=/x claude --add-dir 'My", " Shop' --resume 00fb1093-1057-", "4fca-840b-d15aa0c1b2c3"],
                                       arguments: ["/usr/local/bin/claude", "--add-dir", "My Shop", "--resume", id]))
        #expect(AIScreen.isOnlyStarted(["me@mac % codex resume \(id)"], arguments: ["node", "/opt/bin/codex", "resume", id]))
        // It has drawn something of its own.
        #expect(!AIScreen.isOnlyStarted(["me@mac % claude --resume \(id)", "", "Sign in to go on"], arguments: ["claude", "--resume", id]))
        #expect(!AIScreen.isOnlyStarted(["Sign in to go on"], arguments: []))
    }
}

@Suite struct EmptyChatTests {
    private func agent(_ ai: AIProvider? = .openai, resumed: Bool = false, path: String? = nil, age: TimeInterval = 5, reading: Bool = false) -> AgentSnapshot {
        var a = AgentSnapshot(status: .idle)
        a.startedAt = Date().addingTimeInterval(-age); a.resumed = resumed; a.ai = ai; a.transcriptPath = path; a.readingBack = reading
        return a
    }

    @Test func saysWhy() {
        #expect(EmptyChat.of(nil, asks: false, fieldUp: false) == .starting)
        #expect(EmptyChat.of(agent(), asks: false, fieldUp: false) == .starting)
        #expect(EmptyChat.of(agent(), asks: false, fieldUp: true) == .new)
        #expect(EmptyChat.of(agent(age: 60), asks: false, fieldUp: false) == .new)
        #expect(EmptyChat.of(agent(resumed: true, reading: true), asks: false, fieldUp: true) == .reading)
        #expect(EmptyChat.of(agent(resumed: true, reading: true), asks: true, fieldUp: false) == .asking)
        #expect(EmptyChat.of(agent(resumed: true), asks: false, fieldUp: true) == .lost)
        #expect(EmptyChat.of(agent(nil, resumed: true, path: "/x.jsonl"), asks: false, fieldUp: true) == .new)
    }
}
