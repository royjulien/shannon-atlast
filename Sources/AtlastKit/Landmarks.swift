import AppKit
import SwiftUI

/// Places in a window that something can point at: the tour after the first steps (Shannon's Tour.swift). Each is an
/// empty view under what it stands for, so it knows its window, and where it is however that moved.
@MainActor
public enum Landmarks {
    public enum Name: String, Sendable { case views, profile, project, message }
    fileprivate static var marks: [Name: NSHashTable<NSView>] = [:]

    /// Where it is in the window's content, from its top left; nil when it isn't on show.
    public static func frame(_ name: Name, in window: NSWindow?) -> CGRect? {
        guard let window, let content = window.contentView else { return nil }
        for mark in marks[name]?.allObjects ?? [] where mark.window === window && !mark.isHiddenOrHasHiddenAncestor && mark.bounds.width > 1 {
            let frame = mark.convert(mark.bounds, to: content)
            let top = content.isFlipped ? frame.minY : content.bounds.height - frame.maxY
            let found = CGRect(x: frame.minX, y: top, width: frame.width, height: frame.height)
            if content.bounds.insetBy(dx: -1, dy: -1).contains(found) { return found }
        }
        return nil
    }
}

public extension View {
    func landmark(_ name: Landmarks.Name) -> some View { background(Mark(name: name).accessibilityHidden(true)) }
}

private struct Mark: NSViewRepresentable {
    let name: Landmarks.Name
    func makeNSView(context: Context) -> NSView {
        let view = Empty()
        let marks = Landmarks.marks[name] ?? .weakObjects()
        marks.add(view)
        Landmarks.marks[name] = marks
        return view
    }
    func updateNSView(_ view: NSView, context: Context) {}

    private final class Empty: NSView {
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }
}
