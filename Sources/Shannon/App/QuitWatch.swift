import AppKit
import SwiftUI
import ShannonCore
import AtlastKit

/// ⌘Q takes holding, or a second press, as in Chrome (`QuitKey`). Quit in the menu, in the Dock and when the Mac
/// shuts down go on at once: nobody picks those by mistake.
@MainActor
@Observable
final class QuitWatch {
    static let shared = QuitWatch()

    /// Shannon › Warn Before Quitting (⌘Q).
    static var warns: Bool {
        get { UserDefaults.standard.object(forKey: "warnBeforeQuitting") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "warnBeforeQuitting") }
    }

    /// How full the ring is.
    private(set) var progress = 0.0

    @ObservationIgnored private var key = QuitKey()
    @ObservationIgnored private var code: UInt16 = 0
    @ObservationIgnored private weak var app: AppDelegate?
    @ObservationIgnored private var looking: Timer?
    @ObservationIgnored private var panel: NSPanel?
    /// The windows are gone from sight, and Shannon goes as soon as the key is up.
    @ObservationIgnored private var leaving = false
    #if DEBUG
    /// Stands for the keyboard, in a copy being tested.
    @ObservationIgnored var pretendDown: Bool?
    #endif

    private var now: TimeInterval { ProcessInfo.processInfo.systemUptime }

    func start(_ app: AppDelegate) {
        self.app = app
        // Before the menu, and before a web page, which takes every ⌘ key it's given.
        _ = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            // What the key types with ⌘ down, so it's the right one on any keyboard: AZERTY, Dvorak, Cyrillic.
            guard event.modifierFlags.intersection([.command, .shift, .option, .control]) == .command,
                  event.characters?.lowercased() == "q" else { return event }
            let code = event.keyCode, repeating = event.isARepeat
            return MainActor.assumeIsolated { QuitWatch.shared.takes(code, repeating: repeating) } ? nil : event
        }
        NotificationCenter.default.addObserver(forName: NSApplication.didResignActiveNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { let watch = QuitWatch.shared; watch.follow(watch.key.forget()) }
        }
    }

    /// Whether this ⌘Q is handled here. Not when you turned the warning off, or gave Quit keys of your own in System Settings.
    private func takes(_ code: UInt16, repeating: Bool) -> Bool {
        guard let app, !app.isTerminating else { return true }
        guard key.phase != .idle || (Self.warns && Self.quitItem?.userKeyEquivalent.isEmpty != false) else { return false }
        if app.askingToQuit, key.phase == .idle { return true } // the question is already up
        self.code = code
        follow(key.pressed(at: now, repeating: repeating))
        return true
    }

    private static var quitItem: NSMenuItem? {
        NSApp.mainMenu?.items.first?.submenu?.items.first { $0.action == #selector(NSApplication.terminate(_:)) }
    }

    private func follow(_ step: QuitKey.Step) {
        progress = key.progress(at: now)
        switch step {
        case .nothing: break
        case .explain: show()
        case .forget: hide()
        case .quit: quit()
        case .released: if leaving { NSApp.terminate(nil) } else { panel?.orderOut(nil) }
        }
        if key.phase == .idle { looking?.invalidate(); looking = nil } else if looking == nil {
            let timer = Timer(timeInterval: 1.0 / 60, repeats: true) { _ in
                MainActor.assumeIsolated { let watch = QuitWatch.shared; watch.follow(watch.key.looked(at: watch.now, isDown: watch.isDown)) }
            }
            RunLoop.main.add(timer, forMode: .common) // while a menu or a sheet is up too
            looking = timer
        }
    }

    /// The key itself, not its events: a key-up can go to another app, or come late.
    private var isDown: Bool {
        #if DEBUG
        if let pretendDown { return pretendDown }
        #endif
        guard CGEventSource.keyState(.combinedSessionState, key: CGKeyCode(code)) else { return false }
        return key.phase == .settled || NSEvent.modifierFlags.contains(.command)
    }

    private func quit() {
        guard let app, !app.wouldAskToQuit else {
            hide()
            NSApp.terminate(nil) // it asks
            return
        }
        app.quitWithoutAsking = true
        leaving = true
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.15
            // Seen through, not closed: which windows were open, and in what order, is kept as it quits.
            for window in NSApp.windows where window.isVisible { window.animator().alphaValue = 0 }
        }
    }

    // MARK: Saying so

    private func show() {
        let panel = panel ?? makePanel()
        self.panel = panel
        panel.appearance = NSApp.effectiveAppearance
        // In the middle of the window you're using, where you're looking.
        let window = NSApp.keyWindow ?? NSApp.mainWindow ?? NSApp.orderedWindows.first { $0 is TerminalWindow && $0.isVisible }
        let screen = (window?.screen ?? NSScreen.main)?.visibleFrame ?? .zero
        let around = window.map { $0.frame.intersection(screen) }.flatMap { $0.isEmpty ? nil : $0 } ?? screen
        let size = panel.frame.size
        panel.setFrameOrigin(NSPoint(x: (around.midX - size.width / 2).rounded(), y: (around.midY - size.height / 2).rounded()))
        panel.alphaValue = 1
        panel.orderFrontRegardless()
        NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested, userInfo: [
            .announcement: "Hold Command Q to quit, or press it again.", .priority: NSAccessibilityPriorityLevel.high.rawValue,
        ])
    }

    private func hide() {
        guard let panel, panel.isVisible else { return }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.2
            panel.animator().alphaValue = 0
        } completionHandler: {
            MainActor.assumeIsolated { if QuitWatch.shared.key.phase == .idle { QuitWatch.shared.panel?.orderOut(nil) } }
        }
    }

    private func makePanel() -> NSPanel {
        let host = NSHostingView(rootView: QuitCard())
        host.frame.size = host.fittingSize
        let panel = NSPanel(contentRect: host.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        panel.level = .modalPanel
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = true
        panel.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary, .transient]
        panel.contentView = host
        return panel
    }

    #if DEBUG
    /// What it's doing, and the panel drawn to a file, for a copy being tested.
    func debugState(picture: String?) -> String {
        if let picture, let host = panel?.contentView, let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) {
            host.cacheDisplay(in: host.bounds, to: rep)
            try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: picture))
        }
        return "phase \(key.phase) progress \(String(format: "%.2f", progress)) shown \(panel?.isVisible == true) at \(panel?.frame ?? .zero) alpha \(panel?.alphaValue ?? -1) leaving \(leaving)"
    }
    #endif
}

private struct QuitCard: View {
    private let watch = QuitWatch.shared

    var body: some View {
        HStack(spacing: 16) {
            ZStack {
                Circle().stroke(.look(Look.text).opacity(0.16), lineWidth: 3)
                Circle().trim(from: 0, to: watch.progress)
                    .stroke(.look(Look.text), style: StrokeStyle(lineWidth: 3, lineCap: .round))
                    .rotationEffect(.degrees(-90))
            }
            .frame(width: 28, height: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text("Hold ⌘Q to quit").font(Look.dialog).foregroundStyle(.look(Look.text))
                Text("or press it again").font(Look.body).foregroundStyle(.look(Look.muted))
            }
            .fixedSize()
        }
        .padding(.leading, 20).padding(.trailing, 24).padding(.vertical, 18)
        .background(RoundedRectangle(cornerRadius: Look.large, style: .continuous).fill(.look(Look.raised)))
        .overlay(RoundedRectangle(cornerRadius: Look.large, style: .continuous).strokeBorder(.look(Look.fieldEdge)))
        .accessibilityHidden(true) // said aloud as it comes up
    }
}
