import AppKit
import SwiftUI
import AtlastKit
import ShannonCore

/// Hosts the active tab's terminal views, one per pane. The views themselves live
/// in the SessionRegistry; this container only reparents and lays them out, so
/// shells and scrollback survive tab switches and moves between windows.
struct TerminalContainer: NSViewRepresentable {
    let tab: TerminalTab?
    let model: AppModel

    func makeNSView(context: Context) -> ContainerView { ContainerView() }

    func updateNSView(_ container: ContainerView, context: Context) {
        container.marginColor = model.sessions.profile.background
        guard let tab else { container.show(nil); return }
        let views = Dictionary(uniqueKeysWithValues: tab.panes.map { pane in
            (pane.id, model.sessions.session(for: pane.id, cwd: pane.cwd).view as NSView)
        })
        let tabID = tab.id, windowID = model.windowID(containingTab: tab.id)
        container.onRatio = { [weak model] path, ratio in model?.setPaneRatio(ratio, at: path, inTab: tabID) }
        container.makeHeader = { paneID in NSHostingView(rootView: PaneHeader(paneID: paneID, model: model)) }
        container.makeAgentStrip = { paneID in NSHostingView(rootView: AgentStrip(paneID: paneID, model: model)) }
        container.makeReader = { paneID in NSHostingView(rootView: ReaderView(paneID: paneID, model: model)) }
        let editors = Dictionary(uniqueKeysWithValues: tab.panes.compactMap { pane in
            pane.filePath.map { (pane.id, model.fileEditor(pane.id, path: $0) as NSView) }
        })
        let agentCounts = Dictionary(uniqueKeysWithValues: tab.panes.map {
            // In the chat they show at the end of the conversation (AgentsCard).
            ($0.id, model.showAgentStrip && !model.isReading($0.id) ? Helper.all(of: model.agents[$0.id]).count : 0)
        })
        container.show(ContainerView.Content(tabID: tabID, tree: tab.paneTree, focused: tab.focusedPaneID, views: views,
                                             agentCounts: agentCounts, collapsedStrips: model.collapsedAgentStrips,
                                             reading: Set(tab.paneIDs.filter(model.isReading)), editors: editors,
                                             inUse: windowID.map { model.stage($0).chatInUse } ?? true,
                                             pageTypes: windowID.map(model.pageHasKeyboard(in:)) ?? false))
    }

    final class ContainerView: NSView {
        struct Content {
            let tabID: UUID
            let tree: PaneNode
            let focused: UUID
            let views: [UUID: NSView]
            /// Subagents shown under each pane; a pane with none has no strip.
            var agentCounts: [UUID: Int] = [:]
            var collapsedStrips: Set<UUID> = []
            /// Panes showing their Claude conversation in the Reader; their terminal hides.
            var reading: Set<UUID> = []
            /// Panes showing a file: its editor covers the terminal (AppModel+Files.swift).
            var editors: [UUID: NSView] = [:]
            /// The chat is the half of the window you're using, not the page.
            var inUse = true
            /// The keyboard is on a page.
            var pageTypes = false
        }

        private var content: Content?
        private var paneLayout = PaneLayout()
        private var dragging: PaneLayout.Divider? { didSet { needsDisplay = true } }
        /// The divider under the pointer, drawn blue: it can be dragged.
        private var hovered: PaneLayout.Divider? { didSet { if hovered != oldValue { needsDisplay = true } } }
        /// One bar per pane (name, split and close buttons), above its terminal.
        private var headers: [UUID: NSView] = [:]
        /// Agents strip under a pane's terminal, while its Claude has subagents to show.
        private var strips: [UUID: NSView] = [:]
        var onRatio: (([Int], Double) -> Void)?
        var makeHeader: ((UUID) -> NSView)?
        var makeAgentStrip: ((UUID) -> NSView)?
        /// The Reader over a pane's terminal (between its header and its agents strip).
        private var readers: [UUID: NSView] = [:]
        var makeReader: ((UUID) -> NSView)?

        /// Breathing room around each pane's grid, painted in the profile background.
        static let margin = NSEdgeInsets(top: 4, left: 6, bottom: 2, right: 2)
        /// Space between panes; the whole gap is the divider's grab area.
        static let divider = 5.0

        var marginColor: NSColor = .textBackgroundColor {
            didSet { if marginColor != oldValue { needsDisplay = true } }
        }

        override var isFlipped: Bool { true }

        /// Where a pane's terminal goes: below its header, above its agents strip, inside the margins.
        private static func terminalFrame(_ pane: NSRect, strip: CGFloat = 0) -> NSRect {
            let m = margin
            let top = pane.minY + PaneHeader.height + m.top
            return NSRect(x: pane.minX + m.left, y: top, width: max(0, pane.width - m.left - m.right),
                          height: max(0, pane.maxY - strip - m.bottom - top))
        }

        /// The agents strip's height under a pane: at most 40% of it, so the terminal stays usable.
        private func stripHeight(_ id: UUID, in pane: NSRect) -> CGFloat {
            guard let content, let count = content.agentCounts[id], count > 0 else { return 0 }
            let h = AgentStrip.height(count: count, width: pane.width, collapsed: content.collapsedStrips.contains(id))
            return min(h, max(AgentStrip.headerHeight, (pane.height * 0.4).rounded()))
        }

        override func layout() {
            super.layout()
            placePanes()
        }

        private func placePanes() {
            guard let content else { paneLayout = PaneLayout(); return }
            paneLayout = content.tree.layout(in: PaneRect(x: 0, y: 0, width: bounds.width, height: bounds.height),
                                             divider: Self.divider)
            for p in paneLayout.panes {
                let frame = NSRect(p.frame)
                let strip = stripHeight(p.id, in: frame)
                headers[p.id]?.frame = NSRect(x: frame.minX, y: frame.minY, width: frame.width, height: PaneHeader.height)
                let terminal = Self.terminalFrame(frame, strip: strip)
                // Behind its chat nobody sees it: it keeps its size, so dragging an edge or switching views
                // doesn't make Claude draw its screen over and over (and leave scraps of the old one).
                if let view = content.views[p.id], content.reading.contains(p.id), view.frame.width > 400, view.frame.height > 300 {
                    view.setFrameOrigin(terminal.origin)
                } else {
                    content.views[p.id]?.frame = terminal
                }
                strips[p.id]?.frame = NSRect(x: frame.minX, y: frame.maxY - strip, width: frame.width, height: strip)
                readers[p.id]?.frame = NSRect(x: frame.minX, y: frame.minY + PaneHeader.height, width: frame.width,
                                              height: max(0, frame.height - PaneHeader.height - strip))
                content.editors[p.id]?.frame = NSRect(x: frame.minX, y: frame.minY + PaneHeader.height, width: frame.width,
                                                      height: max(0, frame.height - PaneHeader.height))
            }
            window?.invalidateCursorRects(for: self)
            needsDisplay = true
        }

        /// Fills everything but the terminals (margins and gaps), so translucent profiles
        /// are not painted twice, then draws a hairline down each gap. The pane you're in
        /// is marked by its header; nothing is drawn over a terminal.
        override func draw(_ dirtyRect: NSRect) {
            marginColor.setFill()
            let path = NSBezierPath(rect: bounds)
            paneLayout.panes.forEach { p in
                let frame = NSRect(p.frame)
                path.append(NSBezierPath(rect: Self.terminalFrame(frame, strip: stripHeight(p.id, in: frame))))
            }
            path.windingRule = .evenOdd
            path.fill()
            marginColor.setFill()
            paneLayout.dividers.forEach { NSRect($0.frame).fill() }
            for d in paneLayout.dividers {
                let f = NSRect(d.frame)
                var on = d.path == (dragging ?? hovered)?.path
                #if DEBUG
                on = on || DebugUI.shared.edges
                #endif
                let width: CGFloat = on ? EdgeResizer.line : 1
                (on ? Theme.blue : Theme.hairline).setFill()
                (d.axis == .horizontal
                    ? NSRect(x: f.midX - width / 2, y: f.minY, width: width, height: f.height)
                    : NSRect(x: f.minX, y: f.midY - width / 2, width: f.width, height: width)).fill()
            }
        }

        func show(_ new: Content?) {
            let old = content
            content = new
            let keep = Set((new?.views ?? [:]).values.map(ObjectIdentifier.init))
            for v in (old?.views ?? [:]).values where !keep.contains(ObjectIdentifier(v)) && v.superview === self {
                v.removeFromSuperview()
            }
            for v in (new?.views ?? [:]).values where v.superview !== self {
                v.removeFromSuperview()
                v.autoresizingMask = []
                addSubview(v)
            }
            let ids = Set((new?.views ?? [:]).keys)
            for (id, h) in headers where !ids.contains(id) {
                h.removeFromSuperview()
                headers[id] = nil
            }
            for id in ids where headers[id] == nil {
                guard let h = makeHeader?(id) else { continue }
                addSubview(h)
                headers[id] = h
            }
            let withAgents = Set(ids.filter { (new?.agentCounts[$0] ?? 0) > 0 })
            for (id, s) in strips where !withAgents.contains(id) {
                s.removeFromSuperview()
                strips[id] = nil
            }
            for id in withAgents where strips[id] == nil {
                guard let s = makeAgentStrip?(id) else { continue }
                addSubview(s)
                strips[id] = s
            }
            let reading = new?.reading ?? []
            // A pane switched to its terminal keeps its Chat, hidden: made again on the way
            // back, a long conversation came up blank (rows only estimated, none drawn) until
            // you scrolled, after seconds of rebuilding. Gone with its pane or tab.
            let panes = Set(new.map { Array($0.views.keys) } ?? [])
            for (id, r) in readers where !panes.contains(id) || (new?.tabID != old?.tabID && !reading.contains(id)) {
                r.removeFromSuperview()
                readers[id] = nil
            }
            for id in reading where readers[id] == nil {
                guard let r = makeReader?(id) else { continue }
                addSubview(r)
                readers[id] = r
            }
            for (id, r) in readers { r.isHidden = !reading.contains(id) }
            // Editors live in the model (unsaved edits outlast a tab switch); only placed here.
            let editors = new?.editors ?? [:]
            let keepEditors = Set(editors.values.map(ObjectIdentifier.init))
            for v in (old?.editors ?? [:]).values where !keepEditors.contains(ObjectIdentifier(v)) && v.superview === self {
                v.removeFromSuperview()
            }
            for v in editors.values where v.superview !== self {
                v.removeFromSuperview()
                v.autoresizingMask = []
                addSubview(v)
            }
            for (id, v) in new?.views ?? [:] { v.isHidden = reading.contains(id) || editors[id] != nil }
            placePanes()
            // Focus follows the model when the tab, the focused pane, or the set of views changed.
            // Never while you use the page: what you type there must not land here (a Return would answer Claude).
            let moved = old?.tabID != new?.tabID || old?.focused != new?.focused || old?.inUse != new?.inUse
            let changed = old?.views.keys != new?.views.keys || old?.reading != new?.reading || old?.editors.keys != new?.editors.keys
            if new?.inUse == true, moved || (changed && new?.pageTypes == false) { focus() }
        }

        func focus() {
            guard let content else { return }
            // A Reader takes the keyboard for its prompt field; never leave it with a hidden terminal.
            if content.reading.contains(content.focused), let reader = readers[content.focused] {
                DispatchQueue.main.async { [weak self, weak reader] in
                    guard let self, let reader, reader.superview === self else { return }
                    let now = self.window?.firstResponder
                    // A small field (the address bar) gives it up too: you picked this chat.
                    if now === self.window || (now as? NSView).map({ $0.isHidden || $0 is ShannonTerminalView || AtlastHost.isPage($0) || ($0 as? NSTextView)?.isFieldEditor == true }) == true {
                        // Straight to its message field when it has one up.
                        func field(in v: NSView) -> NSView? { v is BlockCursorTextView ? v : v.subviews.lazy.compactMap(field).first }
                        self.window?.makeFirstResponder(field(in: reader) ?? reader)
                    }
                }
                return
            }
            if let editor = content.editors[content.focused] as? FileEditorView {
                DispatchQueue.main.async { [weak self, weak editor] in
                    guard let self, let editor, editor.superview === self,
                          self.window?.firstResponder !== editor.textView else { return }
                    self.window?.makeFirstResponder(editor.textView)
                }
                return
            }
            guard let target = content.views[content.focused] else { return }
            // Defer until the view is in a window (first show happens mid-layout).
            DispatchQueue.main.async { [weak self, weak target] in
                guard let self, let target, target.superview === self, self.window?.firstResponder !== target else { return }
                self.window?.makeFirstResponder(target)
            }
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            focus()
        }

        // MARK: - Dragging dividers

        override func resetCursorRects() {
            for d in paneLayout.dividers {
                addCursorRect(NSRect(d.frame), cursor: d.axis == .horizontal ? .resizeLeftRight : .resizeUpDown)
            }
        }

        override func updateTrackingAreas() {
            super.updateTrackingAreas()
            trackingAreas.filter { $0.owner === self }.forEach(removeTrackingArea)
            addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect], owner: self))
        }

        override func mouseMoved(with event: NSEvent) {
            super.mouseMoved(with: event)
            let p = convert(event.locationInWindow, from: nil)
            hovered = paneLayout.dividers.last { NSRect($0.frame).insetBy(dx: -1, dy: -1).contains(p) }
        }

        override func mouseExited(with event: NSEvent) {
            super.mouseExited(with: event)
            hovered = nil
        }

        override func mouseDown(with event: NSEvent) {
            let p = convert(event.locationInWindow, from: nil)
            // Innermost first: a nested split's divider is listed after its parent's.
            dragging = paneLayout.dividers.last { NSRect($0.frame).insetBy(dx: -1, dy: -1).contains(p) }
            if event.clickCount == 2, let d = dragging { onRatio?(d.path, 0.5) } // even again
            if dragging == nil { super.mouseDown(with: event) }
        }

        override func mouseDragged(with event: NSEvent) {
            guard let d = dragging else { return super.mouseDragged(with: event) }
            let p = convert(event.locationInWindow, from: nil)
            onRatio?(d.path, d.ratio(at: d.axis == .horizontal ? p.x : p.y, divider: Self.divider))
        }

        override func mouseUp(with event: NSEvent) {
            if dragging == nil { super.mouseUp(with: event) }
            dragging = nil
        }
    }
}

private extension NSRect {
    init(_ r: PaneRect) { self.init(x: r.x, y: r.y, width: r.width, height: r.height) }
}
