import AppKit
import ShannonCore

/// The menu bar, written as it reads: each row is its words, what it does, and its keys spelled the way
/// the menu draws them ("⇧⌘N").
@MainActor
enum MainMenu {
    enum Row {
        case line
        /// Something Shannon does itself.
        case app(String, Selector, String = "", also: [String] = [], tag: Int = 0)
        /// Something whatever has the keyboard does: a field, a terminal, a page, the window.
        case focused(String, Selector, String = "", tag: Int = 0)
    }

    private typealias Do = AppDelegate

    static func build(target: AppDelegate) -> NSMenu {
        let bar = NSMenu()
        for (title, rows) in menus {
            let menu = NSMenu(title: title)
            for row in rows { items(for: row, target: target).forEach(menu.addItem) }
            bar.addItem(withTitle: title, action: nil, keyEquivalent: "").submenu = menu
            // macOS adds its own rows to these two: the open windows, and the search field.
            if title == "Window" { NSApp.windowsMenu = menu }
            if title == "Help" { NSApp.helpMenu = menu }
        }
        #if DEBUG
        if FirstRunCopy.on { bar.addItem(FirstRunCopy.menu()) }
        #endif
        return bar
    }

    private static var menus: [(String, [Row])] {
        let name = Bundle.main.object(forInfoDictionaryKey: "CFBundleName") as? String ?? "Shannon"
        return [(name, shannon(name)), ("File", file), ("Edit", edit), ("View", view), ("Web", web),
                ("Session", session), ("Pane", pane), ("Window", window), ("Help", help(name))]
    }

    private static func shannon(_ name: String) -> [Row] {
        var rows: [Row] = [.app("About \(name)", #selector(Do.showAbout))]
        if Updater.available { rows.append(.app("Check for Updates…", #selector(Do.checkForUpdates))) }
        return rows + [
            .app("Settings…", #selector(Do.showSettings), "⌘,"),
            .app("Set Up \(name)…", #selector(Do.showSetup)),
            .line,
            .focused("Hide \(name)", #selector(NSApplication.hide), "⌘H"),
            .focused("Hide Others", #selector(NSApplication.hideOtherApplications), "⌥⌘H"),
            .focused("Show All", #selector(NSApplication.unhideAllApplications)),
            .line,
            .app("Warn Before Quitting (⌘Q)", #selector(Do.toggleQuitWarning)),
            .focused("Quit \(name)", #selector(NSApplication.terminate), "⌘Q"),
        ]
    }

    private static var file: [Row] { [
        .app("New Web Tab", #selector(Do.newPage), "⌘T"),
        .app("New Private Window", #selector(Do.newPrivatePage), "⌥⌘N"),
        .app("New Session", #selector(Do.newSession), "⇧⌘N"),
        .app("New Terminal", #selector(Do.newTab), "⌥⌘T"),
        .app("New Window", #selector(Do.newWindow), "⌘N"),
        .app("New Routine…", #selector(Do.newRoutine)),
        .line,
        .app("Search…", #selector(Do.search), "⌘K"),
        .line,
        .app("Reopen Closed Window", #selector(Do.reopenClosedWindow)),
        .app("Resume All Sessions", #selector(Do.resumeAllSessions)),
        .app("Resume Sessions on Launch", #selector(Do.toggleResumeOnLaunch)),
        .line,
        .app("Bring Over Terminal.app’s Tabs…", #selector(Do.importFromTerminal)),
        .line,
        .app("Split Pane Right", #selector(Do.splitRight), "⌘D"),
        .app("Split Pane Down", #selector(Do.splitDown), "⇧⌘D"),
        .line,
        .focused("Save File", #selector(CodeTextView.saveFile), "⌘S"),
        .line,
        .app("Close Session", #selector(Do.closeTab), "⌘W"),
        .app("Close Window", #selector(Do.closeWindow), "⇧⌘W"),
    ] }

    private static var edit: [Row] {
        func find(_ title: String, _ what: NSFindPanelAction, _ keys: String) -> Row {
            .focused(title, #selector(NSTextView.performFindPanelAction), keys, tag: Int(what.rawValue))
        }
        return [
            .focused("Undo", Selector(("undo:")), "⌘Z"),
            .focused("Redo", Selector(("redo:")), "⇧⌘Z"),
            .line,
            .focused("Cut", #selector(NSText.cut), "⌘X"),
            .focused("Copy", #selector(NSText.copy(_:)), "⌘C"),
            .focused("Paste", #selector(NSText.paste), "⌘V"),
            .focused("Select All", #selector(NSText.selectAll), "⌘A"),
            .line,
            .app("Clear Terminal", #selector(Do.clearScrollback), "⌥⌘K"),
            .line,
            find("Find…", .showFindPanel, "⌘F"),
            find("Find Next", .next, "⌘G"),
            find("Find Previous", .previous, "⇧⌘G"),
        ]
    }

    private static var view: [Row] {
        [
            .app("Bigger", #selector(Do.biggerFont), "⌘+", also: ["⌘="]),
            .app("Smaller", #selector(Do.smallerFont), "⌘-"),
            .app("Default Size", #selector(Do.resetFont), "⌘0"),
            .line,
            .app("Chat", #selector(Do.pickView), "⌃⌘1", tag: 0),
            .app("Side by Side", #selector(Do.pickView), "⌃⌘2", tag: 1),
            .app("Stacked", #selector(Do.pickView), "⌃⌘3", tag: 2),
            .app("Web", #selector(Do.pickView), "⌃⌘4", tag: 3),
            .app("Switch Back to the Last View", #selector(Do.flipView), "⌘\\"),
            .app("Show Chat Beside the Page", #selector(Do.toggleChat), "⌘J"),
            .app("Show Right Panel", #selector(Do.toggleSidebar), "⌃⌘S"),
            .app("Sessions on the Left", #selector(Do.toggleTabPlacement)),
            .line,
        ] + WindowStage.Place.allCases.enumerated().map { .app($1.title, #selector(Do.showPlace), tag: $0) } + [
            .line,
            .focused("Enter Full Screen", #selector(NSWindow.toggleFullScreen), "⌃⌘F"),
        ]
    }

    private static var web: [Row] { [
        .app("Open Location…", #selector(Do.openLocation), "⌘L"),
        .app("Reload Page", #selector(Do.reloadPage), "⌘R"),
        .app("Back", #selector(Do.goBackPage)),
        .app("Forward", #selector(Do.goForwardPage)),
        .app("Find on Page…", #selector(Do.findOnPage), "⌥⌘F"),
        .app("Print…", #selector(Do.printPage), "⌘P"),
        .app("Reopen Closed Tab", #selector(Do.reopenClosedPage), "⇧⌘T"),
        .line,
        .app("History", #selector(Do.showBrowserHistory), "⌘Y"),
        .app("Bookmarks", #selector(Do.showBookmarks), "⌥⌘B"),
        .app("Downloads", #selector(Do.showDownloads)),
        .app("See It on Other Screens", #selector(Do.toggleDevices), "⌥⌘R"),
        .line,
        .app("Web Inspector", #selector(Do.toggleInspector), "⌥⌘I"),
        .app("Inspect an Element", #selector(Do.inspectElement), "⇧⌘C"),
        .app("Console", #selector(Do.showConsole), "⌥⌘J"),
        .line,
        .app("Show Claude’s Web Tab", #selector(Do.showClaudesTab), "⇧⌘K"),
    ] }

    private static var session: [Row] {
        [
            .app("Rename Session…", #selector(Do.renameTab), "⇧⌘I"),
            .line,
            .app("Add to New Group / Edit Group", #selector(Do.groupActiveTab), "⌥⌘G"),
            .app("Collapse or Expand Group", #selector(Do.toggleActiveGroup), "⌥⌘C"),
            .app("Remove from Group", #selector(Do.removeActiveTabFromGroup)),
            .line,
            // Mission Control has ⌃← and ⌃→ unless you turned them off: ⌥ makes them work anyway.
            .app("Move Up in Group", #selector(Do.shiftTabLeft), "⌃←", also: ["⌃⌥←"]),
            .app("Move Down in Group", #selector(Do.shiftTabRight), "⌃→", also: ["⌃⌥→"]),
            .app("Move to New Window", #selector(Do.moveTabToNewWindow)),
            .line,
            .app("Next", #selector(Do.selectNextTab), "⇧⌘]", also: ["⌃⇥"]),
            .app("Previous", #selector(Do.selectPreviousTab), "⇧⌘[", also: ["⌃⇧⇥"]),
            .line,
        ] + (1...8).map { .app("Number \($0)", #selector(Do.selectTabByNumber), "⌘\($0)", tag: $0) } + [
            .app("Last", #selector(Do.selectTabByNumber), "⌘9", tag: 9),
        ]
    }

    private static var pane: [Row] { [
        .app("Split Pane Left", #selector(Do.splitLeft)),
        .app("Split Pane Up", #selector(Do.splitUp)),
        .line,
        .app("Select Next Pane", #selector(Do.selectNextPane), "⌘]"),
        .app("Select Previous Pane", #selector(Do.selectPreviousPane), "⌘["),
        .app("Select Pane Left", #selector(Do.selectPaneLeft), "⌥⌘←"),
        .app("Select Pane Right", #selector(Do.selectPaneRight), "⌥⌘→"),
        .app("Select Pane Above", #selector(Do.selectPaneUp), "⌥⌘↑"),
        .app("Select Pane Below", #selector(Do.selectPaneDown), "⌥⌘↓"),
        .line,
        .app("Show as Chat", #selector(Do.toggleReader), "⇧⌘R"),
    ] }

    private static var window: [Row] { [
        .focused("Minimize", #selector(NSWindow.performMiniaturize), "⌘M"),
        .focused("Zoom", #selector(NSWindow.performZoom)),
        .line,
        .app("Next Window", #selector(Do.nextWindow), "⌘`"),
        .app("Previous Window", #selector(Do.previousWindow), "⇧⌘`"),
        .line,
        .focused("Bring All to Front", #selector(NSApplication.arrangeInFront)),
    ] }

    private static func help(_ name: String) -> [Row] { [
        .app("What Shannon Can Do", #selector(Do.showFeatures)),
        .app("Show Me Around", #selector(Do.showAround)),
        .app("The First Steps", #selector(Do.showFirstSteps)),
        .app("Set Up \(name)…", #selector(Do.showSetup)),
    ] }

    // MARK: - From rows to menu items

    private static func items(for row: Row, target: AppDelegate) -> [NSMenuItem] {
        func make(_ title: String, _ action: Selector, _ keys: String, _ tag: Int) -> NSMenuItem {
            let (key, held) = shortcut(keys), made = NSMenuItem(title: title, action: action, keyEquivalent: key)
            made.keyEquivalentModifierMask = held
            made.tag = tag
            return made
        }
        switch row {
        case .line: return [.separator()]
        case .focused(let title, let action, let keys, let tag): return [make(title, action, keys, tag)]
        case .app(let title, let action, let keys, let also, let tag):
            return ([keys] + also).enumerated().map { place, keys in
                let made = make(title, action, keys, tag)
                made.target = target
                // Other keys for the same thing work without a second row in the menu.
                made.isHidden = place > 0
                made.allowsKeyEquivalentWhenHidden = place > 0
                return made
            }
        }
    }

    /// "⌃⌥←" as AppKit wants it: the key, and what's held with it.
    private static func shortcut(_ keys: String) -> (String, NSEvent.ModifierFlags) {
        let held: [Character: NSEvent.ModifierFlags] = ["⌘": .command, "⇧": .shift, "⌥": .option, "⌃": .control]
        let named: [Character: Int] = ["←": NSLeftArrowFunctionKey, "→": NSRightArrowFunctionKey,
                                       "↑": NSUpArrowFunctionKey, "↓": NSDownArrowFunctionKey, "⇥": NSTabCharacter]
        guard let key = keys.last else { return ("", []) }
        let flags = keys.dropLast().reduce(into: NSEvent.ModifierFlags()) { $0.formUnion(held[$1] ?? []) }
        return (named[key].flatMap(UnicodeScalar.init).map(String.init) ?? key.lowercased(), flags)
    }
}
