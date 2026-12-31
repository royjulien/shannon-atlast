import AppKit
import Observation
import AtlastKit
import ShannonCore

/// Linked chats: one asks another for help and gets its answer. The questions between them, kept in
/// `linked.json`; which chats are linked is in the windows' layout (`TerminalTab.helps`).
@MainActor
@Observable
final class LinkDesk {
    static let shared = LinkDesk()

    private(set) var asks = LinkedAsks()
    /// When you last wrote in a thread, or let its AIs go on: by the chat the others help.
    @ObservationIgnored fileprivate var freshSince: [UUID: Date] = [:]
    /// Threads where a chat is being started or you're being asked: the next question waits for that.
    @ObservationIgnored fileprivate var preparing: Set<UUID> = []
    @ObservationIgnored private let opened = Date()
    @ObservationIgnored private var file: URL?

    func start(folder: URL) {
        let file = folder.appending(path: "linked.json")
        self.file = file
        guard let data = try? Data(contentsOf: file), var kept = try? JSONDecoder().decode(LinkedAsks.self, from: data) else { return }
        kept.cutOff()
        asks = kept
    }

    fileprivate func change<T>(_ change: (inout LinkedAsks) -> T) -> T {
        let result = change(&asks)
        if let file, let data = try? JSONEncoder().encode(asks) {
            try? data.write(to: file, options: .atomic)
            try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
        }
        return result
    }

    fileprivate func since(_ lead: UUID) -> Date { freshSince[lead] ?? opened }

    /// What a chat's AI hasn't been told, for your next message to it.
    func takeNews(for pane: UUID) -> [LinkedAsk] {
        asks.all.contains { $0.from == pane && $0.state == .answered && !$0.known } ? change { $0.takeNews(for: pane) } : []
    }

    func move(_ pane: UUID, to new: UUID) {
        if asks.all.contains(where: { $0.from == pane || $0.to == pane }) { change { $0.move(pane, to: new) } }
    }
}

/// Someone to ask from a chat: one it's linked with, or an AI that would get a chat of its own.
struct LinkTarget: Identifiable, Equatable {
    /// What you type after @: "Codex", or "Codex 2" for the second one.
    let name: String
    let ai: AIProvider
    var pane: UUID?
    var title: String?
    var id: String { name }
}

extension AppModel {
    private var desk: LinkDesk { .shared }

    // MARK: - Who's linked

    /// The pane of a tab with its AI: the one you're on in a split, else the first.
    func chatPane(of tab: TerminalTab) -> UUID? {
        ai(ofPane: tab.focusedPaneID) != nil ? tab.focusedPaneID : tab.paneIDs.first { ai(ofPane: $0) != nil }
    }

    /// The chats linked with this one, in the sidebar's order.
    func linked(with tabID: UUID) -> [TerminalTab] {
        guard let home = windowID(containingTab: tabID) else { return [] }
        return (window(home)?.thread(of: tabID) ?? []).filter { $0.id != tabID }
    }

    /// Chats it could be linked with: of the same project, signed in as the same browser profile.
    func linkable(with tabID: UUID) -> [TerminalTab] {
        guard let home = windowID(containingTab: tabID), let w = window(home), let tab = w.tab(tabID), WindowLayout.canLink(tab) else { return [] }
        let own = Set(w.thread(of: tabID).map(\.id))
        return w.tabs.filter { !own.contains($0.id) && $0.projectID == tab.projectID && $0.browserProfile == tab.browserProfile && WindowLayout.canLink($0) && chatPane(of: $0) != nil }
    }

    func linkChat(_ tabID: UUID, to other: UUID) {
        guard let home = windowID(containingTab: tabID), windowID(containingTab: other) == home else { return }
        update(home) { $0.link(tabID, to: other) }
    }

    func unlinkChat(_ tabID: UUID) {
        guard let home = windowID(containingTab: tabID) else { return }
        update(home) { $0.unlink(tabID) }
    }

    func setHelpersFolded(_ tabID: UUID, _ folded: Bool) {
        guard let home = windowID(containingTab: tabID) else { return }
        update(home) { $0.setHelpersFolded(tabID, folded) }
    }

    /// Who you can ask from here with @: the linked chats first, then the AIs that are ready.
    func linkTargets(from paneID: UUID) -> [LinkTarget] {
        guard let tab = layout.location(ofPane: paneID)?.tab, WindowLayout.canLink(tab), let own = ai(ofPane: paneID) else { return [] }
        var count: [AIProvider: Int] = [:]
        let there = linked(with: tab.id).compactMap { other -> LinkTarget? in
            guard let pane = chatPane(of: other), let ai = ai(ofPane: pane) else { return nil }
            count[ai, default: 0] += 1
            return LinkTarget(name: count[ai] == 1 ? ai.name : "\(ai.name) \(count[ai] ?? 0)", ai: ai, pane: pane, title: other.displayTitle)
        }
        return there + readyAIs.filter { $0 != own && count[$0] == nil }.map { LinkTarget(name: $0.name, ai: $0) }
    }

    /// The most chats under one: each uses its own plan, and the Mac's memory.
    static let mostLinked = 8

    /// A new chat linked with this one, in the same folder, without taking you there. With `message`, that's its first.
    @discardableResult
    func startLinked(_ ai: AIProvider, with paneID: UUID, message: String? = nil, name: String? = nil) -> UUID? {
        guard let (home, tab) = layout.location(ofPane: paneID), WindowLayout.canLink(tab), linked(with: tab.id).count < Self.mostLinked else { return nil }
        let project = project(ofTab: tab)
        let folders = [agents[paneID]?.cwd, sessions.currentDirectory(of: paneID), tab.pane(paneID)?.cwd, project?.folder]
        var made = TerminalTab(cwd: folders.compactMap { $0 }.first { FileManager.default.fileExists(atPath: $0) } ?? TerminalSession.homeDirectory)
        made.projectID = tab.projectID
        made.browserProfile = tab.browserProfile
        if let name = name?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty { made.customTitle = String(name.prefix(60)) }
        if ai != .claude { made.updatePane(made.focusedPaneID) { $0.ai = ai } }
        var command = ai == .claude ? project.flatMap(freshClaudeLauncher) ?? AIAccounts.shared.command(.claude) : AIAccounts.shared.command(ai)
        if ai == .google, message != nil { command += " -i" }
        let tabMade = made
        update(home) {
            $0.insert(tabMade, at: .afterTab(tab.id), select: false)
            $0.link(tabMade.id, to: tab.id)
        }
        let pane = tabMade.focusedPaneID
        if message != nil { askedAtStart.insert(pane) }
        enter(Self.start(command, with: message), in: pane)
        return pane
    }

    /// The chat the others of its thread help, by its tab.
    private func lead(of paneID: UUID) -> UUID? {
        guard let (home, tab) = layout.location(ofPane: paneID) else { return nil }
        return window(home)?.thread(of: tab.id).first?.id
    }

    /// You wrote in that chat: its thread's AIs may write to each other again.
    func wroteInThread(of paneID: UUID) { if let lead = lead(of: paneID) { desk.freshSince[lead] = Date() } }

    // MARK: - Asking

    /// "@Codex …", from the chat you're in: to that AI's chat, linked with this one, or a new one.
    func ask(_ target: LinkTarget, _ message: String, attaching files: [URL] = [], from paneID: UUID) {
        guard let tab = layout.location(ofPane: paneID)?.tab, let own = ai(ofPane: paneID) else { return NSSound.beep() }
        wroteInThread(of: paneID)
        var words = message
        if !files.isEmpty { words += (words.isEmpty ? "" : "\n\n") + "Attached files:\n" + files.map { "- " + $0.path }.joined(separator: "\n") }
        if deliver(words, to: target.pane, target.ai, name: nil, from: paneID, own, byUser: true, chat: tab.displayTitle) == nil { NSSound.beep() }
    }

    /// Hands a question over: to a chat that's there, or a new one started with it. Nil when it can't be.
    private func deliver(_ message: String, to pane: UUID?, _ ai: AIProvider, name: String?, from asker: UUID, _ own: AIProvider, byUser: Bool, chat: String) -> UUID? {
        let words = ChatLink.wrap(message, from: .init(name: byUser ? nil : own.name, chat: chat))
        guard let to = pane ?? startLinked(ai, with: asker, message: words, name: name) else { return nil }
        let ask = LinkedAsk(from: asker, to: to, fromAI: own, toAI: ai, byUser: byUser, text: message)
        guard desk.change({ $0.add(ask) }) != nil else { return nil }
        if pane == nil { desk.change { $0.sent(ask.id) } }
        Task { await carry(ask, words, started: pane == nil) }
        return ask.id
    }

    /// Whether a linked chat can take a question now: its AI has nothing else to do, and none of yours waits there.
    private func isFree(_ paneID: UUID) -> Bool {
        guard let agent = agents[paneID], agent.status == .idle, !asksSomething(paneID), !isHolding(paneID) else { return false }
        return (agent.usage?.runningAgents ?? 0) + (agent.usage?.running(.workflow) ?? 0) == 0
    }

    /// Brings a question to its chat once that's free, then waits for the answer.
    private func carry(_ ask: LinkedAsk, _ words: String, started: Bool) async {
        func end(_ state: LinkedAsk.State, _ answer: String) { finish(ask, state, answer) }
        func isOpen() -> Bool { desk.asks.ask(ask.id)?.isOpen == true }
        /// The pane it's in now: a split's first chat can close, and another take its place.
        func place() -> UUID? { desk.asks.ask(ask.id)?.to }
        let name = ask.toAI.name
        var since = ask.at, missing = 0
        if !started {
            while true {
                guard isOpen(), let to = place() else { return }
                guard let tab = layout.location(ofPane: to)?.tab else { return end(.failed, "Its chat was closed.") }
                if agents[to] == nil, !claudeAsking.contains(to) {
                    // One Shannon hasn't brought back yet, or whose AI has quit since: it goes on from where it was.
                    if missing == 0 {
                        resumeNow(tab.id)
                        if recovery(to) != nil { resumeAgent(to) }
                    }
                    missing += 1
                    if missing > 100 { return end(.failed, "\(name) isn’t running in that chat any more.") }
                } else { missing = 0 }
                if desk.asks.isNext(ask.id), isFree(to) { break }
                try? await Task.sleep(for: .milliseconds(300))
            }
            guard let to = place() else { return }
            desk.change { $0.sent(ask.id) }
            since = Date()
            send(words, toPane: to, pressReturn: true, focus: false)
        }
        var window: TranscriptWindow?, calm = 0, looks = 0
        missing = 0
        while isOpen(), let to = place() {
            try? await Task.sleep(for: .milliseconds(700))
            guard layout.location(ofPane: to) != nil else { return end(.failed, "Its chat was closed.") }
            guard let agent = agents[to] else {
                // Starting, or asking whether you trust the folder.
                missing = claudeAsking.contains(to) ? 0 : missing + 1
                if missing > (looks == 0 ? 130 : 15) { return end(.failed, looks == 0 ? "\(name) didn’t start." : "\(name) was closed before it answered.") }
                continue
            }
            missing = 0
            looks += 1
            calm = isFree(to) ? calm + 1 : 0
            guard let path = agent.transcriptPath, calm >= 2 || looks % 6 == 0 else {
                if calm > 170 { return end(.failed, "\(name) didn’t get the message.") }
                continue
            }
            let before = window?.path == path ? window : nil
            let now = await Task.detached(priority: .utility) {
                var w = before ?? TranscriptWindow(path: path)
                if before == nil { w.loadLatest() } else { w.poll() }
                return w
            }.value
            window = now
            let turns = now.conversation.turns
            switch LinkedAsk.outcome(of: words, in: turns, since: since, free: calm >= 2) {
            case .answered(let answer): return end(.answered, answer)
            case .failed(let why): return end(.failed, why)
            case nil:
                let taken = LinkedAsk.place(of: words, in: turns, since: since) != nil
                if calm > (taken ? 30 : 170) { return end(.failed, taken ? "\(name) stopped without an answer." : "\(name) didn’t get the message.") }
            }
        }
    }

    private func finish(_ ask: LinkedAsk, _ state: LinkedAsk.State, _ answer: String) {
        DebugLog.write("linked: \(ask.toAI.rawValue) \(state.rawValue)")
        desk.change { $0.end(ask.id, state, answer.trimmingCharacters(in: .whitespacesAndNewlines)) }
        // Read where you asked: it isn't new in its own chat too.
        if isVisibleToUser(pane: ask.from), let to = desk.asks.ask(ask.id)?.to { markSeen(pane: to) }
    }

    /// The chat a message in this one came from.
    func openSender(_ sender: ChatLink.Sender, of paneID: UUID) {
        let from = desk.asks.all.last { $0.to == paneID && $0.byUser == (sender.name == nil) && $0.fromAI.name == (sender.name ?? $0.fromAI.name) && layout.location(ofPane: $0.from) != nil }
        guard let tab = from.flatMap({ layout.location(ofPane: $0.from)?.tab }) else { return NSSound.beep() }
        goTo(chat: tab.id)
    }

    /// What its circle says in the chat that asked.
    func status(of ask: LinkedAsk) -> PaneStatus {
        guard ask.isOpen else { return .finished }
        guard let tab = layout.location(ofPane: ask.to)?.tab else { return .none }
        return status(ofPane: ask.to, in: tab) == .needsYou ? .needsYou : .working
    }
}

// MARK: - What an AI can do (the chats_list, chat_ask and chat_wait tools)

extension AppModel {
    private func said(_ text: String) -> ChatReply { ChatReply(text: text) }
    private func refused(_ text: String) -> ChatReply { ChatReply(text: text, isError: true) }
    private static let outside = "Only a chat in Shannon can ask another one."

    /// The chat that calls, when it can be linked.
    private func asking(_ caller: ClaudeCaller) -> (pane: UUID, tab: TerminalTab, ai: AIProvider)? {
        guard let pane = sessions.pane(ofProcess: caller.pid), let tab = layout.location(ofPane: pane)?.tab else { return nil }
        return (pane, tab, ai(ofPane: pane) ?? .claude)
    }

    func listChats(for caller: ClaudeCaller) -> ChatReply {
        guard let me = asking(caller) else { return refused(Self.outside) }
        guard WindowLayout.canLink(me.tab) else { return refused("This chat runs on a schedule or in the cloud, so it can’t be linked with others.") }
        func line(_ tab: TerminalTab) -> String {
            let pane = chatPane(of: tab), status = status(ofTab: tab)
            return "- “\(tab.displayTitle)” (\(pane.flatMap(ai(ofPane:))?.name ?? "AI")), \(status == .needsYou ? "waiting for the user" : status == .working ? "working" : "free")"
        }
        let linked = linked(with: me.tab.id), open = linkable(with: me.tab.id), new = readyAIs
        return said([
            linked.isEmpty ? "No chat is linked with this one yet." : "Linked with this chat:\n" + linked.map(line).joined(separator: "\n"),
            open.isEmpty ? nil : "Open in this project (the user is asked before the first message to one):\n" + open.map(line).joined(separator: "\n"),
            new.isEmpty ? nil : "Ready for a new chat of their own: " + new.map(\.name).joined(separator: ", ") + ".",
        ].compactMap { $0 }.joined(separator: "\n\n"))
    }

    func askChat(_ request: ChatRequest, for caller: ClaudeCaller, approve: @MainActor (_ question: String, _ detail: String, _ choices: [String]) async -> String) async -> ChatReply {
        let message = request.message.trimmingCharacters(in: .whitespacesAndNewlines), wanted = request.to.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !message.isEmpty, !wanted.isEmpty else { return refused("Say who to ask (`to`) and what (`message`).") }
        guard let first = asking(caller) else { return refused(Self.outside) }
        guard WindowLayout.canLink(first.tab) else { return refused("This chat runs on a schedule or in the cloud, so it can’t ask others.") }
        // One at a time in a thread: two at once asked you twice, and started two chats of the same AI.
        guard let lead = lead(of: first.pane) else { return refused(Self.outside) }
        while desk.preparing.contains(lead) {
            try? await Task.sleep(for: .milliseconds(100))
            guard !Task.isCancelled else { return refused("Stopped.") }
        }
        desk.preparing.insert(lead)
        let asked = await prepare(message, wanted, request, caller, lead, approve)
        desk.preparing.remove(lead)
        switch asked {
        case .failure(let no): return refused(no.message)
        case .success(let id): return await wait(for: id, first.ai)
        }
    }

    private struct No: Error { let message: String }

    private func prepare(_ message: String, _ wanted: String, _ request: ChatRequest, _ caller: ClaudeCaller, _ lead: UUID,
                         _ approve: @MainActor (String, String, [String]) async -> String) async -> Result<UUID, No> {
        func no(_ words: String) -> Result<UUID, No> { .failure(No(message: words)) }
        guard let me = asking(caller) else { return no(Self.outside) }
        let name = me.ai.name, there = linked(with: me.tab.id)
        func has(_ tab: TerminalTab) -> Bool { tab.displayTitle.localizedCaseInsensitiveCompare(wanted) == .orderedSame }
        let ai = AIProvider.named(wanted)
        var pane: UUID?, helper = ai
        if let tab = there.first(where: has) ?? (request.isNew ? nil : there.first { tab in ai != nil && chatPane(of: tab).flatMap(self.ai(ofPane:)) == ai }) {
            pane = chatPane(of: tab)
            helper = pane.flatMap(self.ai(ofPane:))
            guard pane != nil else { return no("No AI runs in “\(tab.displayTitle)” any more.") }
        } else if let tab = linkable(with: me.tab.id).first(where: has), let its = chatPane(of: tab), let one = self.ai(ofPane: its) {
            let answer = await approve("Let \(name) ask “\(tab.displayTitle)” for help?",
                                       "The two chats are linked from then on, and \(one.name) answers there. Only you can say yes when it needs permission.", [Self.letIt, Self.dont])
            guard answer == Self.letIt else { return no("The user didn’t allow it. Go on without that chat, and don’t ask again unless they bring it up.") }
            guard layout.location(ofPane: its) != nil else { return no("That chat was closed.") }
            linkChat(tab.id, to: me.tab.id)
            pane = its
            helper = one
        } else if let ai {
            guard AIAccounts.shared.ready(ai) else {
                return no("\(ai.name) isn’t set up in Shannon. The user can do that in Settings › AI. Ready now: \(readyAIs.map(\.name).joined(separator: ", ")).")
            }
            guard there.count < Self.mostLinked else { return no("There are \(there.count) chats linked with this one already. Ask one of those.") }
            // You linked them once: another of the same AI needs no new yes.
            if !there.contains(where: { chatPane(of: $0).flatMap(self.ai(ofPane:)) == ai }) {
                let answer = await approve("Let \(name) ask \(ai == me.ai ? "another \(ai.name)" : ai.name) for help?",
                                           "\(ai.name) gets a chat of its own under this one, in the same folder, and uses your \(ai.name) plan. Only you can say yes when it needs permission.", [Self.letIt, Self.dont])
                guard answer == Self.letIt else { return no("The user didn’t allow it. Go on without \(ai.name), and don’t ask again unless they bring it up.") }
            }
        } else {
            return no("There’s no chat or AI called “\(wanted)”. chats_list says who there is.")
        }
        guard !Task.isCancelled, let me = asking(caller), let helper else { return no("Stopped.") }
        if let pane, desk.asks.waits(pane, for: me.pane) {
            return no("\(helper.name) is waiting for your answer, so it can’t be asked now. Put what you need to know in your answer to it.")
        }
        // The AIs on their own for a while: you say whether it's worth more of your plans.
        let panes = Set((windowID(containingTab: me.tab.id).flatMap { window($0)?.thread(of: me.tab.id) } ?? []).flatMap(\.paneIDs))
        let count = desk.asks.count(among: panes, since: desk.since(lead))
        if count >= LinkedAsks.limit {
            let answer = await approve("Let them go on?", "The chats here have written to each other \(count) times since you last wrote. Each message uses some of your plans.", [Self.goOn, Self.stop])
            guard answer == Self.goOn else { return no("The user wants the chats to stop writing to each other. Finish with what you have, and tell them where it stands.") }
            desk.freshSince[lead] = Date()
        }
        guard !Task.isCancelled else { return no("Stopped.") }
        guard let id = deliver(message, to: pane, helper, name: request.name, from: me.pane, me.ai, byUser: false, chat: me.tab.displayTitle) else {
            return no("\(helper.name) can’t be asked right now.")
        }
        return .success(id)
    }

    private static let letIt = "Let it ask", dont = "Don’t allow", goOn = "Let them go on", stop = "Stop here"

    func waitForChat(_ name: String?, for caller: ClaudeCaller) async -> ChatReply {
        guard let me = asking(caller) else { return refused(Self.outside) }
        let mine = desk.asks.all.filter { $0.from == me.pane && !$0.byUser && ($0.isOpen || !$0.known) }
        let wanted = name?.lowercased() ?? ""
        let some = wanted.isEmpty ? mine : mine.filter { ask in
            ask.toAI == AIProvider.named(wanted) || layout.location(ofPane: ask.to)?.tab.displayTitle.lowercased() == wanted
        }
        // One that's there already, else the oldest.
        guard let ask = some.first(where: { !$0.isOpen }) ?? some.first else { return refused("No answer is on its way to this chat.") }
        return await wait(for: ask.id, me.ai)
    }

    /// Until it answers. Codex and Grok give a tool a minute, so they come back for the rest with chat_wait.
    private func wait(for id: UUID, _ asker: AIProvider) async -> ChatReply {
        let until = Date().addingTimeInterval(asker == .claude ? 480 : 45)
        while let ask = desk.asks.ask(id) {
            let chat = layout.location(ofPane: ask.to)?.tab.displayTitle ?? ask.toAI.name
            if !ask.isOpen {
                desk.change { $0.told(id) }
                let words = ask.answer ?? ""
                return ask.state == .answered ? said("\(ask.toAI.name) answered, in the chat “\(chat)”:\n\n\(ChatLink.short(words, 40_000))")
                    : refused("No answer from \(ask.toAI.name), in the chat “\(chat)”: \(words)")
            }
            if Task.isCancelled { return refused("Stopped.") }
            if Date() > until {
                let asks = status(of: ask) == .needsYou
                return said("\(ask.toAI.name) \(asks ? "is waiting for the user to answer it in" : ask.state == .waiting ? "is still busy with something else in" : "is still working on it, in") the chat “\(chat)”. Call chat_wait to go on waiting for its answer, or do something else first.")
            }
            try? await Task.sleep(for: .milliseconds(200))
        }
        return refused("No answer is on its way to this chat.")
    }
}
