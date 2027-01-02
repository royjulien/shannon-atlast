import AppKit

/// The menu of a link to a file, in Chat and in the terminal: what a click does, and the other ways.
@MainActor
enum FileLinkMenu {
    /// `path`: the file, when known, to leave out what doesn't apply (editing an app).
    static func make(_ reference: String, path: String?, act: @escaping (String, AppModel.FileOpening) -> Void) -> NSMenu {
        let menu = NSMenu()
        func add(_ title: String, _ symbol: String, _ how: AppModel.FileOpening) {
            let item = NSMenuItem(title: title, action: #selector(Target.run(_:)), keyEquivalent: "")
            let target = Target { act(reference, how) }
            item.target = target
            item.representedObject = target // the item keeps it
            item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
            menu.addItem(item)
        }
        let opening = path.map(AppModel.opening(for:))
        add(openTitle(opening), "arrow.up.forward.app", .open)
        if path.map(AppModel.editable) ?? true, opening != .editor { add("Edit in Shannon", "pencil", .edit) }
        menu.addItem(.separator())
        add("Show in Finder", "folder", .finder)
        if opening != .download { add("Save a Copy to Downloads", "arrow.down.circle", .downloads) }
        add("Copy Path", "doc.on.doc", .copyPath)
        return menu
    }

    private static func openTitle(_ opening: AppModel.Opening?) -> String {
        switch opening {
        case .editor: "Open Below"
        case .browser: "Open in Browser"
        case .download: "Download"
        case .app, nil: "Open"
        }
    }

    private final class Target: NSObject {
        let action: () -> Void
        init(_ action: @escaping () -> Void) { self.action = action }
        @objc func run(_ sender: Any?) { action() }
    }
}
