import AppKit
import AtlastKit
import SwiftTerm

// Which view may choose the pointer's shape: only the one you see under it.
//
// AppKit tells every text view, terminal and page that the pointer is over it, also when something covers it: a
// dialog, Search, a place like Scheduled, a card. Each then sets its own shape (the text one, mostly), while what's
// on top sets the hand, and the pointer flickers between the two at every move.

extension TerminalWindow {
    /// The text, terminal or page you see at a point of the window; nil over anything else, which SwiftUI looks after.
    func cursorOwner(at location: NSPoint) -> NSView? {
        contentView?.hitTest(location)?.upward.first { $0 is NSText || $0 is NSTextField || $0 is ShannonTerminalView || AtlastHost.isPage($0) }
    }

    /// The pointer moved: before the views hear of it.
    func pointerMoved(to location: NSPoint) {
        let now = cursorOwner(at: location)
        pointerAt = location
        AtlastHost.pointer(at: location, over: now, in: self)
        guard now !== underPointer else { return }
        let before = underPointer
        underPointer = now
        for view in [before, now].compactMap({ $0 }) where view.window === self { invalidateCursorRects(for: view) }
        // Off a text, the shape it chose goes too. What's there now then sets its own.
        if now == nil { NSCursor.arrow.set() } else if now is ShannonTerminalView { NSCursor.iBeam.set() }
    }

    func choosesCursor(_ view: NSView, _ event: NSEvent) -> Bool {
        let owner = event.type == .mouseMoved && event.locationInWindow == pointerAt ? underPointer : cursorOwner(at: event.locationInWindow)
        return owner === view
    }
}

private extension NSView {
    /// Not in a window of ours (a sheet, a popover): as the Mac does it.
    func choosesCursor(_ event: NSEvent) -> Bool { (window as? TerminalWindow)?.choosesCursor(self, event) ?? true }
    var isUnderPointer: Bool { (window as? TerminalWindow).map { $0.underPointer === self } ?? true }
}

/// A text view that leaves the pointer alone while it's covered.
class CoverableTextView: NSTextView {
    override func mouseMoved(with event: NSEvent) { if choosesCursor(event) { super.mouseMoved(with: event) } }
    override func mouseEntered(with event: NSEvent) { if choosesCursor(event) { super.mouseEntered(with: event) } }
    override func cursorUpdate(with event: NSEvent) { if choosesCursor(event) { super.cursorUpdate(with: event) } }
    override func resetCursorRects() { if isUnderPointer { super.resetCursorRects() } }
}

extension ShannonTerminalView {
    /// The same for the terminal. SwiftTerm doesn't let these two be overridden in Swift, so they're added as the
    /// app starts.
    static let leavesPointerWhenCovered: Void = {
        let kind: AnyClass = ShannonTerminalView.self
        let update = #selector(NSResponder.cursorUpdate(with:)), rects = #selector(NSView.resetCursorRects)
        guard let updates = class_getInstanceMethod(kind, update), let resets = class_getInstanceMethod(kind, rects) else { return }
        typealias Update = @convention(c) @Sendable (NSView, Selector, NSEvent) -> Void
        typealias Reset = @convention(c) @Sendable (NSView, Selector) -> Void
        let oldUpdate = unsafeBitCast(method_getImplementation(updates), to: Update.self)
        let oldReset = unsafeBitCast(method_getImplementation(resets), to: Reset.self)
        let newUpdate: @convention(block) @MainActor (NSView, NSEvent) -> Void = { view, event in if view.choosesCursor(event) { oldUpdate(view, update, event) } }
        let newReset: @convention(block) @MainActor (NSView) -> Void = { view in if view.isUnderPointer { oldReset(view, rects) } }
        class_addMethod(kind, update, imp_implementationWithBlock(newUpdate), method_getTypeEncoding(updates))
        class_addMethod(kind, rects, imp_implementationWithBlock(newReset), method_getTypeEncoding(resets))
    }()
}
