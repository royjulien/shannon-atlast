import AppKit
import ShannonCore

/// The windows on screen, which AppKit has: the model says what to do with them.
@MainActor
protocol WindowKeeper: AnyObject {
    func open(_ window: UUID)
    /// Behind the other apps' windows and without the keyboard: a routine's run, while you do something else.
    func openBehind(_ window: UUID)
    func isOpen(_ window: UUID) -> Bool
    func bringForward(_ window: UUID)
    func move(_ window: UUID, to frame: WindowFrame)
    func close(_ window: UUID)
}

// MARK: - Finding

extension AppModel {
    func window(_ id: UUID) -> WindowLayout? { layout.window(id) }
    func windowID(ofTab tab: UUID) -> UUID? { layout.window(with: .tab(tab))?.id }

    /// Where a chat works: its shell's own word for it, while it has one.
    func currentDirectory(of tab: TerminalTab) -> String? {
        let pane = tab.focusedPaneID
        return sessions.currentDirectory(of: pane) ?? tab.pane(pane)?.cwd
    }

    /// The AI to show for a chat: of its panes', the one you're in, unless another is more in need of you.
    func agent(inTab tab: TerminalTab) -> AgentSnapshot? {
        let panes = [tab.focusedPaneID] + tab.paneIDs.filter { $0 != tab.focusedPaneID }
        let all = panes.compactMap { agents[$0] }
        return [.waiting, .busy, .idle].lazy.compactMap { status in all.first { $0.status == status } }.first
    }
}

// MARK: - Changing

extension AppModel {
    /// Changes the window that has a chat or a group.
    func change(_ thing: Movable, _ how: (inout WindowLayout) -> Void) {
        if let home = layout.window(with: thing)?.id { update(home, how) }
    }

    func updateTab(_ tab: UUID, _ how: (inout TerminalTab) -> Void) { change(.tab(tab)) { $0.updateTab(tab, how) } }

    func updatePane(_ pane: UUID, _ how: (inout TerminalPane) -> Void) {
        guard let tab = layout.location(ofPane: pane)?.tab.id else { return }
        updateTab(tab) { $0.updatePane(pane, how) }
    }

    func rename(tab: UUID, to name: String?) { change(.tab(tab)) { $0.rename(tab: tab, to: name) } }

    // MARK: Groups

    func createGroup(with tab: UUID) {
        change(.tab(tab)) { editingGroupID = $0.createGroup(with: tab)?.id } // its name is asked for at once
    }

    func put(_ tab: UUID, inGroup group: UUID) {
        if let home = layout.window(with: .group(group))?.id { move(.tab(tab), to: home, at: .inGroup(group)) }
    }

    func removeFromGroup(_ tab: UUID) { change(.tab(tab)) { $0.removeFromGroup(tab: tab) } }
    func updateGroup(_ group: UUID, _ how: (inout TabGroup) -> Void) { change(.group(group)) { $0.updateGroup(group, how) } }
    func toggleCollapsed(_ group: UUID) { change(.group(group)) { $0.toggleCollapsed(group) } }
    func ungroup(_ group: UUID) { change(.group(group)) { $0.ungroup(group) } }

    /// Closes all its chats, once you've said yes to those with something running.
    func closeGroup(_ group: UUID) {
        guard let home = layout.window(with: .group(group)) else { return }
        let chats = home.tabs(in: group)
        requestClose(chats, in: home.id, title: chats.count == 1 ? "Close this session?" : "Close these \(chats.count) sessions?")
    }

    // MARK: From one window to another

    private func move(_ thing: Movable, to window: UUID, at spot: DropSpot) {
        closeIfEmptied(mutate { $0.move(thing, toWindow: window, at: spot) })
    }

    /// A chat or a group in a window of its own, a bit lower than the one it leaves. Not when it's all there is in it.
    func openInNewWindow(_ thing: Movable) {
        guard let home = layout.window(with: thing), !isAll(thing, of: home) else { return }
        detach(thing, frame: home.frame.map { WindowFrame(x: $0.x + 28, y: $0.y - 28, width: $0.width, height: $0.height) })
    }

    private func isAll(_ thing: Movable, of window: WindowLayout) -> Bool {
        switch thing {
        case .tab(let id): window.tabs.count == 1 + window.helpers(of: id).count
        case .group(let id): window.tabs.allSatisfy { $0.groupID == id }
        }
    }

    private func detach(_ thing: Movable, frame: WindowFrame?) {
        guard let new = mutate({ $0.detach(thing, frame: frame) }) else { return }
        windows?.open(new.window)
        closeIfEmptied(new.emptied)
    }

    // MARK: Dragged there

    func pickUp(_ thing: Movable) {
        dragging.start(thing) { [weak self] thing in
            let pointer = NSEvent.mouseLocation
            // Let go over Shannon, where nothing takes it: as if it had never been picked up.
            if NSApp.windows.contains(where: { $0.isVisible && NSMouseInRect(pointer, $0.frame, false) }) { return }
            self?.tearOff(thing, at: pointer)
        }
    }

    /// Dropped outside, it gets a window there, held by its tab as in Chrome. If it's all its window has, that window
    /// goes there.
    private func tearOff(_ thing: Movable, at pointer: NSPoint) {
        guard let home = layout.window(with: thing) else { return }
        let (width, height) = home.frame.map { ($0.width, $0.height) } ?? (820, 520)
        let frame = WindowFrame(x: pointer.x - 80, y: pointer.y + 30 - height, width: width, height: height)
        guard isAll(thing, of: home) else { return detach(thing, frame: frame) }
        update(home.id) { $0.frame = frame }
        windows?.move(home.id, to: frame)
    }

    /// Puts down what's being dragged. Whether there was something.
    func drop(in window: UUID, at spot: DropSpot) -> Bool {
        guard let thing = dragging.take() else { return false }
        move(thing, to: window, at: spot)
        windows?.bringForward(window)
        return true
    }
}
