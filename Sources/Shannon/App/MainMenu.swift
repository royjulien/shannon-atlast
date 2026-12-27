import AppKit
import ShannonCore

@MainActor
enum MainMenu {
    static func build(target: AppDelegate) -> NSMenu {
        let main = NSMenu()
        let appName = Bundle.main.object(forInfoDictionaryKey: "CFBundleName") as? String ?? "Shannon"

        func item(_ title: String, _ action: Selector?, _ key: String = "",
                  _ mods: NSEvent.ModifierFlags = .command, tag: Int = 0, to t: AnyObject? = target) -> NSMenuItem {
            let i = NSMenuItem(title: title, action: action, keyEquivalent: key)
            i.keyEquivalentModifierMask = mods
            i.target = t
            i.tag = tag
            return i
        }

        func submenu(_ title: String, _ items: [NSMenuItem]) -> NSMenuItem {
            let m = NSMenu(title: title)
            items.forEach(m.addItem)
            let top = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            top.submenu = m
            main.addItem(top)
            return top
        }

        // App
        _ = submenu(appName, [
            item("About \(appName)", #selector(AppDelegate.showAbout(_:))),
        ] + (Updater.available ? [item("Check for Updates…", #selector(AppDelegate.checkForUpdates(_:)))] : []) + [
            item("Settings…", #selector(AppDelegate.showSettings(_:)), ","),
            item("Set Up \(appName)…", #selector(AppDelegate.showSetup(_:))),
            .separator(),
            item("Hide \(appName)", #selector(NSApplication.hide(_:)), "h", to: nil),
            item("Hide Others", #selector(NSApplication.hideOtherApplications(_:)), "h", [.command, .option], to: nil),
            item("Show All", #selector(NSApplication.unhideAllApplications(_:)), to: nil),
            .separator(),
            item("Warn Before Quitting (⌘Q)", #selector(AppDelegate.toggleQuitWarning(_:))),
            item("Quit \(appName)", #selector(NSApplication.terminate(_:)), "q", to: nil),
        ])

        // File
        _ = submenu("File", [
            item("New Web Tab", #selector(AppDelegate.newPage(_:)), "t"),
            item("New Private Window", #selector(AppDelegate.newPrivatePage(_:)), "n", [.command, .option]),
            item("New Session", #selector(AppDelegate.newSession(_:)), "n", [.command, .shift]),
            item("New Terminal", #selector(AppDelegate.newTab(_:)), "t", [.command, .option]),
            item("New Window", #selector(AppDelegate.newWindow(_:)), "n"),
            item("New Routine…", #selector(AppDelegate.newRoutine(_:))),
            .separator(),
            item("Search…", #selector(AppDelegate.search(_:)), "k"),
            .separator(),
            item("Reopen Closed Window", #selector(AppDelegate.reopenClosedWindow(_:))),
            item("Resume All Sessions", #selector(AppDelegate.resumeAllSessions(_:))),
            item("Resume Sessions on Launch", #selector(AppDelegate.toggleResumeOnLaunch(_:))),
            .separator(),
            item("Bring Over Terminal.app’s Tabs…", #selector(AppDelegate.importFromTerminal(_:))),
            .separator(),
            item("Split Pane Right", #selector(AppDelegate.splitRight(_:)), "d"),
            item("Split Pane Down", #selector(AppDelegate.splitDown(_:)), "d", [.command, .shift]),
            .separator(),
            item("Save File", #selector(CodeTextView.saveFile(_:)), "s", to: nil),
            .separator(),
            item("Close Session", #selector(AppDelegate.closeTab(_:)), "w"),
            item("Close Window", #selector(AppDelegate.closeWindow(_:)), "w", [.command, .shift]),
        ])

        // Edit: nil targets so the terminal view handles them via the responder chain.
        let findItem = { (title: String, key: String, tag: NSFindPanelAction, mods: NSEvent.ModifierFlags) in
            item(title, #selector(NSTextView.performFindPanelAction(_:)), key, mods, tag: Int(tag.rawValue), to: nil)
        }
        _ = submenu("Edit", [
            item("Undo", Selector(("undo:")), "z", to: nil),
            item("Redo", Selector(("redo:")), "z", [.command, .shift], to: nil),
            .separator(),
            item("Cut", #selector(NSText.cut(_:)), "x", to: nil),
            item("Copy", #selector(NSText.copy(_:)), "c", to: nil),
            item("Paste", #selector(NSText.paste(_:)), "v", to: nil),
            item("Select All", #selector(NSText.selectAll(_:)), "a", to: nil),
            .separator(),
            item("Clear Terminal", #selector(AppDelegate.clearScrollback(_:)), "k", [.command, .option]),
            .separator(),
            findItem("Find…", "f", .showFindPanel, .command),
            findItem("Find Next", "g", .next, .command),
            findItem("Find Previous", "g", .previous, [.command, .shift]),
        ])

        // View
        _ = submenu("View", [
            item("Bigger", #selector(AppDelegate.biggerFont(_:)), "+"),
            item("Bigger", #selector(AppDelegate.biggerFont(_:)), "=", .command).hiddenAlternate(),
            item("Smaller", #selector(AppDelegate.smallerFont(_:)), "-"),
            item("Default Size", #selector(AppDelegate.resetFont(_:)), "0"),
            .separator(),
            item("Chat", #selector(AppDelegate.pickView(_:)), "1", [.command, .control], tag: 0),
            item("Side by Side", #selector(AppDelegate.pickView(_:)), "2", [.command, .control], tag: 1),
            item("Stacked", #selector(AppDelegate.pickView(_:)), "3", [.command, .control], tag: 2),
            item("Web", #selector(AppDelegate.pickView(_:)), "4", [.command, .control], tag: 3),
            item("Switch Back to the Last View", #selector(AppDelegate.flipView(_:)), "\\"),
            item("Show Chat Beside the Page", #selector(AppDelegate.toggleChat(_:)), "j"),
            item("Show Right Panel", #selector(AppDelegate.toggleSidebar(_:)), "s", [.command, .control]),
            item("Sessions on the Left", #selector(AppDelegate.toggleTabPlacement(_:))),
            .separator(),
        ] + WindowStage.Place.allCases.enumerated().map { i, place in
            item(place.title, #selector(AppDelegate.showPlace(_:)), tag: i)
        } + [
            .separator(),
            item("Enter Full Screen", #selector(NSWindow.toggleFullScreen(_:)), "f", [.command, .control], to: nil),
        ])

        // Web: the page
        _ = submenu("Web", [
            item("Open Location…", #selector(AppDelegate.openLocation(_:)), "l"),
            item("Reload Page", #selector(AppDelegate.reloadPage(_:)), "r"),
            item("Back", #selector(AppDelegate.goBackPage(_:))),
            item("Forward", #selector(AppDelegate.goForwardPage(_:))),
            item("Find on Page…", #selector(AppDelegate.findOnPage(_:)), "f", [.command, .option]),
            item("Print…", #selector(AppDelegate.printPage(_:)), "p"),
            item("Reopen Closed Tab", #selector(AppDelegate.reopenClosedPage(_:)), "t", [.command, .shift]),
            .separator(),
            item("History", #selector(AppDelegate.showBrowserHistory(_:)), "y"),
            item("Bookmarks", #selector(AppDelegate.showBookmarks(_:)), "b", [.command, .option]),
            item("Downloads", #selector(AppDelegate.showDownloads(_:))),
            item("See It on Other Screens", #selector(AppDelegate.toggleDevices(_:)), "r", [.command, .option]),
            .separator(),
            item("Web Inspector", #selector(AppDelegate.toggleInspector(_:)), "i", [.command, .option]),
            item("Inspect an Element", #selector(AppDelegate.inspectElement(_:)), "c", [.command, .shift]),
            item("Console", #selector(AppDelegate.showConsole(_:)), "j", [.command, .option]),
            .separator(),
            item("Show Claude’s Web Tab", #selector(AppDelegate.showClaudesTab(_:)), "k", [.command, .shift]),
        ])

        // Tab
        let left = String(UnicodeScalar(NSLeftArrowFunctionKey)!)
        let right = String(UnicodeScalar(NSRightArrowFunctionKey)!)
        var tabItems: [NSMenuItem] = [
            item("Rename Session…", #selector(AppDelegate.renameTab(_:)), "i", [.command, .shift]),
            .separator(),
            item("Add to New Group / Edit Group", #selector(AppDelegate.groupActiveTab(_:)), "g", [.command, .option]),
            item("Collapse or Expand Group", #selector(AppDelegate.toggleActiveGroup(_:)), "c", [.command, .option]),
            item("Remove from Group", #selector(AppDelegate.removeActiveTabFromGroup(_:))),
            .separator(),
            item("Move Up in Group", #selector(AppDelegate.shiftTabLeft(_:)), left, .control),
            item("Move Down in Group", #selector(AppDelegate.shiftTabRight(_:)), right, .control),
            // ⌃←/⌃→ are taken by Mission Control ("Move left/right a space") by default.
            item("Move Up in Group", #selector(AppDelegate.shiftTabLeft(_:)), left, [.control, .option]).hiddenAlternate(),
            item("Move Down in Group", #selector(AppDelegate.shiftTabRight(_:)), right, [.control, .option]).hiddenAlternate(),
            item("Move to New Window", #selector(AppDelegate.moveTabToNewWindow(_:))),
            .separator(),
            item("Next", #selector(AppDelegate.selectNextTab(_:)), "]", [.command, .shift]),
            item("Previous", #selector(AppDelegate.selectPreviousTab(_:)), "[", [.command, .shift]),
            item("Next", #selector(AppDelegate.selectNextTab(_:)), "\t", .control).hiddenAlternate(),
            item("Previous", #selector(AppDelegate.selectPreviousTab(_:)), "\t", [.control, .shift]).hiddenAlternate(),
            .separator(),
        ]
        for n in 1...9 {
            tabItems.append(item(n == 9 ? "Last" : "Number \(n)",
                                 #selector(AppDelegate.selectTabByNumber(_:)), "\(n)", tag: n))
        }
        _ = submenu("Session", tabItems)

        // Panes
        let up = String(UnicodeScalar(NSUpArrowFunctionKey)!)
        let down = String(UnicodeScalar(NSDownArrowFunctionKey)!)
        _ = submenu("Pane", [
            item("Split Pane Left", #selector(AppDelegate.splitLeft(_:))),
            item("Split Pane Up", #selector(AppDelegate.splitUp(_:))),
            .separator(),
            item("Select Next Pane", #selector(AppDelegate.selectNextPane(_:)), "]"),
            item("Select Previous Pane", #selector(AppDelegate.selectPreviousPane(_:)), "["),
            item("Select Pane Left", #selector(AppDelegate.selectPaneLeft(_:)), left, [.command, .option]),
            item("Select Pane Right", #selector(AppDelegate.selectPaneRight(_:)), right, [.command, .option]),
            item("Select Pane Above", #selector(AppDelegate.selectPaneUp(_:)), up, [.command, .option]),
            item("Select Pane Below", #selector(AppDelegate.selectPaneDown(_:)), down, [.command, .option]),
            .separator(),
            item("Show as Chat", #selector(AppDelegate.toggleReader(_:)), "r", [.command, .shift]),
        ])

        // Window
        let window = submenu("Window", [
            item("Minimize", #selector(NSWindow.performMiniaturize(_:)), "m", to: nil),
            item("Zoom", #selector(NSWindow.performZoom(_:)), to: nil),
            .separator(),
            item("Next Window", #selector(AppDelegate.nextWindow(_:)), "`"),
            item("Previous Window", #selector(AppDelegate.previousWindow(_:)), "`", [.command, .shift]),
            .separator(),
            item("Bring All to Front", #selector(NSApplication.arrangeInFront(_:)), to: nil),
        ])
        NSApp.windowsMenu = window.submenu

        // Help
        NSApp.helpMenu = submenu("Help", [
            item("What Shannon Can Do", #selector(AppDelegate.showFeatures(_:))),
            item("Show Me Around", #selector(AppDelegate.showAround(_:))),
            item("The First Steps", #selector(AppDelegate.showFirstSteps(_:))),
            item("Set Up \(appName)…", #selector(AppDelegate.showSetup(_:))),
        ]).submenu
        #if DEBUG
        if FirstRunCopy.on { main.addItem(FirstRunCopy.menu()) }
        #endif
        return main
    }
}

private extension NSMenuItem {
    /// Keeps the shortcut working without showing a duplicate menu row.
    func hiddenAlternate() -> NSMenuItem {
        isHidden = true
        allowsKeyEquivalentWhenHidden = true
        return self
    }
}
