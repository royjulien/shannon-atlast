import AppKit
import ShannonCore

/// Shannon's windows on screen, by the window of the layout each one shows.
@MainActor
final class OpenWindows: WindowKeeper {
    private let model: AppModel
    private var shown: [UUID: WindowController] = [:]

    init(model: AppModel) { self.model = model }

    private func controller(_ id: UUID) -> WindowController {
        if let there = shown[id] { return there }
        let new = WindowController(windowID: id, model: model) { [weak self] in
            // Taken out by `close` when the model asked: nothing to tell it then.
            self?.shown.removeValue(forKey: id) != nil
        }
        shown[id] = new
        return new
    }

    func open(_ window: UUID) {
        let isNew = shown[window] == nil
        controller(window).showWindow(nil)
        if isNew { bringForward(window) }
    }

    func openBehind(_ window: UUID) { controller(window).window?.orderBack(nil) }
    func isOpen(_ window: UUID) -> Bool { shown[window]?.window?.isVisible ?? false }
    /// Opened if it isn't, and out of the Dock if it's there.
    func bringForward(_ window: UUID) {
        let its = controller(window).window
        if its?.isMiniaturized == true { its?.deminiaturize(nil) }
        its?.makeKeyAndOrderFront(nil)
    }

    func close(_ window: UUID) { shown.removeValue(forKey: window)?.close() }

    func move(_ window: UUID, to frame: WindowFrame) {
        shown[window]?.window?.setFrame(NSRect(frame), display: true, animate: true)
    }
}

extension NSRect {
    init(_ frame: WindowFrame) { self.init(x: frame.x, y: frame.y, width: frame.width, height: frame.height) }
}

extension WindowFrame {
    init(_ rect: NSRect) { self.init(x: rect.minX, y: rect.minY, width: rect.width, height: rect.height) }
}
