import AppKit
import ApplicationServices
import AVFoundation
import CoreLocation
import Speech
import SwiftUI
import UserNotifications
import AtlastKit
import ShannonCore

/// What Shannon asks macOS for, once. Five of them macOS asks you about itself (notifications, microphone,
/// speech recognition, camera, location); the other three you can only turn on in System Settings, so Shannon opens the right page there
/// and puts a small guide under it: drag Shannon into the list, turn it on. Shannon watches, and the moment
/// it's on, the guide goes and Shannon comes back with a check.
enum MacPermission: String, CaseIterable, Identifiable {
    case notifications, files, microphone, speech, camera, location, screen, accessibility

    var id: String { rawValue }

    var title: String {
        switch self {
        case .notifications: "Notifications"
        case .files: "Files and folders"
        case .microphone: "Microphone"
        case .speech: "Speech recognition"
        case .camera: "Camera"
        case .location: "Location"
        case .screen: "Screen recording"
        case .accessibility: "Control other apps"
        }
    }

    var detail: String {
        switch self {
        case .notifications: "Know when Claude finishes or needs you, even when you’re in another app."
        case .files: "Claude works in any folder, and macOS stops asking about Documents, Desktop and Downloads."
        case .microphone: "For calls, voice notes and dictation on websites, like Meet or Zoom."
        case .speech: "So websites that listen, like voice search, can turn what you say into text."
        case .camera: "For video calls on websites."
        case .location: "For maps, weather and store finders on websites. Each site still asks you first."
        case .screen: "So Claude can take a screenshot when you ask, and you can share your screen in calls."
        case .accessibility: "So Claude can click and type in other apps when you ask it to."
        }
    }

    var symbol: String {
        switch self {
        case .notifications: "bell.badge"
        case .files: "folder"
        case .microphone: "mic"
        case .speech: "waveform"
        case .camera: "video"
        case .location: "location"
        case .screen: "camera.viewfinder"
        case .accessibility: "cursorarrow.click.2"
        }
    }

    /// Its name in System Settings.
    var settingsName: String {
        switch self {
        case .notifications: "Notifications"
        case .files: "Full Disk Access"
        case .microphone: "Microphone"
        case .speech: "Speech Recognition"
        case .camera: "Camera"
        case .location: "Location Services"
        case .screen: "Screen & System Audio Recording"
        case .accessibility: "Accessibility"
        }
    }

    /// macOS may ask to quit and reopen Shannon once it's on.
    var reopens: Bool { self == .files || self == .screen }

    /// Only in System Settings: macOS has no question to ask for these, and lists an app only once it's added.
    var settingsOnly: Bool { self == .files || self == .screen || self == .accessibility }

    var settingsURL: URL {
        let privacy = "x-apple.systempreferences:com.apple.preference.security?Privacy_"
        switch self {
        case .notifications:
            return URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension?id=" + (Bundle.main.bundleIdentifier ?? ""))!
        case .files: return URL(string: privacy + "AllFiles")!
        case .microphone: return URL(string: privacy + "Microphone")!
        case .speech: return URL(string: privacy + "SpeechRecognition")!
        case .camera: return URL(string: privacy + "Camera")!
        case .location: return URL(string: privacy + "LocationServices")!
        case .screen: return URL(string: privacy + "ScreenCapture")!
        case .accessibility: return URL(string: privacy + "Accessibility")!
        }
    }
}

/// Hears macOS's answer about location.
private final class LocationWatch: NSObject, CLLocationManagerDelegate {
    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        Task { @MainActor in MacPermissions.shared.locationAnswered() }
    }
}

@MainActor @Observable
final class MacPermissions {
    static let shared = MacPermissions()

    private(set) var allowed: Set<MacPermission> = []
    /// Asked before and turned down: only System Settings can turn these on now.
    private(set) var declined: Set<MacPermission> = []
    /// The one System Settings is open for.
    private(set) var waiting: MacPermission?
    /// The last one turned on, for its check to bounce.
    private(set) var justAllowed: MacPermission?
    /// Allow All: the ones still to go, one after another.
    private var queue: [MacPermission] = []
    @ObservationIgnored private var poll: Timer?
    /// Asks for location, and hears the answer: macOS tells only a manager that's still there.
    @ObservationIgnored private let locator = CLLocationManager()
    @ObservationIgnored private let locationWatch = LocationWatch()
    @ObservationIgnored private var watchers: [NSObjectProtocol] = []

    private init() {
        locator.delegate = locationWatch
        refresh()
        let center = NSWorkspace.shared.notificationCenter
        watchers.append(NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { MacPermissions.shared.cameBack() }
        })
        watchers.append(center.addObserver(forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main) { note in
            let id = (note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.bundleIdentifier
            MainActor.assumeIsolated { if id == SettingsGuide.settingsApp { MacPermissions.shared.stopWaiting() } }
        })
    }

    var missing: [MacPermission] { MacPermission.allCases.filter { !allowed.contains($0) } }

    func refresh() {
        var now = Set<MacPermission>()
        var no = Set<MacPermission>()
        if Self.fullDiskAccess() { now.insert(.files) }
        if CGPreflightScreenCaptureAccess() { now.insert(.screen) }
        if AXIsProcessTrusted() { now.insert(.accessibility) }
        for (p, media) in [(MacPermission.microphone, AVMediaType.audio), (.camera, .video)] {
            switch AVCaptureDevice.authorizationStatus(for: media) {
            case .authorized: now.insert(p)
            case .denied, .restricted: no.insert(p)
            default: break
            }
        }
        switch SFSpeechRecognizer.authorizationStatus() {
        case .authorized: now.insert(.speech)
        case .denied, .restricted: no.insert(.speech)
        default: break
        }
        switch locator.authorizationStatus {
        case .authorizedAlways, .authorized: now.insert(.location)
        case .denied, .restricted: no.insert(.location)
        default: break
        }
        if allowed.contains(.notifications) { now.insert(.notifications) }
        if declined.contains(.notifications) { no.insert(.notifications) }
        apply(now, no)
        UNUserNotificationCenter.current().getNotificationSettings { settings in
            let status = settings.authorizationStatus
            Task { @MainActor in
                let s = MacPermissions.shared
                var now = s.allowed, no = s.declined
                now.remove(.notifications); no.remove(.notifications)
                if status == .authorized || status == .provisional { now.insert(.notifications) }
                if status == .denied { no.insert(.notifications) }
                s.apply(now, no)
            }
        }
    }

    private func apply(_ now: Set<MacPermission>, _ no: Set<MacPermission>) {
        let added = now.subtracting(allowed)
        if declined != no { declined = no }
        guard now != allowed else { return }
        allowed = now
        if let p = added.first { justAllowed = p }
        if let w = waiting, now.contains(w) { granted(w) }
    }

    /// Full Disk Access: whether macOS lets Shannon open its own privacy database, which it keeps from every
    /// app without it. Opened and closed, never read.
    static func fullDiskAccess() -> Bool {
        let path = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/com.apple.TCC/TCC.db").path
        let fd = open(path, O_RDONLY)
        guard fd >= 0 else { return false }
        close(fd)
        return true
    }

    // MARK: Asking

    /// Asks macOS, or opens System Settings with the guide when only that can turn it on.
    func ask(_ p: MacPermission) {
        switch p {
        case .notifications where !declined.contains(.notifications):
            UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in
                Task { @MainActor in MacPermissions.shared.answered() }
            }
        case .microphone where AVCaptureDevice.authorizationStatus(for: .audio) == .notDetermined,
             .camera where AVCaptureDevice.authorizationStatus(for: .video) == .notDetermined:
            AVCaptureDevice.requestAccess(for: p == .camera ? .video : .audio) { _ in
                Task { @MainActor in MacPermissions.shared.answered() }
            }
        case .speech where SFSpeechRecognizer.authorizationStatus() == .notDetermined:
            SFSpeechRecognizer.requestAuthorization { _ in
                Task { @MainActor in MacPermissions.shared.answered() }
            }
        case .location where locator.authorizationStatus == .notDetermined && CLLocationManager.locationServicesEnabled():
            // Its answer comes to `LocationWatch`.
            locator.requestWhenInUseAuthorization()
        default:
            openSettings(for: p)
        }
    }

    /// Each one still off, one after another: macOS's own questions first, then System Settings for the rest.
    func allowAll() {
        queue = missing.sorted { !$0.settingsOnly && $1.settingsOnly }
        next()
    }

    /// Notifications for anyone who skipped the welcome, as Shannon always asked before it had one.
    func askNotificationsIfNew() {
        UNUserNotificationCenter.current().getNotificationSettings { settings in
            guard settings.authorizationStatus == .notDetermined else { return }
            Task { @MainActor in MacPermissions.shared.ask(.notifications) }
        }
    }

    private func next() {
        guard !queue.isEmpty else { return }
        let p = queue.removeFirst()
        if allowed.contains(p) { next() } else { ask(p) }
    }

    func locationAnswered() {
        guard locator.authorizationStatus != .notDetermined else { return }
        answered()
    }

    private func answered() {
        refresh()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { MacPermissions.shared.next() }
    }

    private func openSettings(for p: MacPermission) {
        waiting = p
        OtherApp.open(p.settingsURL)
        SettingsGuide.shared.show(p)
        poll?.invalidate()
        poll = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { _ in
            MainActor.assumeIsolated { MacPermissions.shared.refresh() }
        }
    }

    private func granted(_ p: MacPermission) {
        stopWaiting(keepQueue: true)
        // Screen recording and Full Disk Access: macOS may ask to reopen Shannon; coming forward would cover that.
        if !p.reopens, NSWorkspace.shared.frontmostApplication?.bundleIdentifier == SettingsGuide.settingsApp {
            NSApp.activate()
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) { MacPermissions.shared.next() }
    }

    /// Back in Shannon without turning it on: leave it for now.
    private func cameBack() {
        refresh()
        guard waiting != nil else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
            let s = MacPermissions.shared
            if let w = s.waiting, !s.allowed.contains(w), NSApp.isActive { s.stopWaiting() }
        }
    }

    func stopWaiting(keepQueue: Bool = false) {
        if !keepQueue { queue = [] }
        waiting = nil
        poll?.invalidate(); poll = nil
        SettingsGuide.shared.close()
    }

    /// Back to Shannon from the guide.
    func giveUp() {
        stopWaiting()
        NSApp.activate()
    }
}

// MARK: - The list, in the welcome and in Settings

struct PermissionList: View {
    private var permissions: MacPermissions { .shared }

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(MacPermission.allCases.enumerated()), id: \.element) { i, p in
                if i > 0 { Divider().padding(.leading, 52) }
                PermissionRow(permission: p)
            }
        }
        .onAppear { permissions.refresh() }
    }
}

private struct PermissionRow: View {
    let permission: MacPermission
    private var permissions: MacPermissions { .shared }

    var body: some View {
        let on = permissions.allowed.contains(permission)
        let waiting = permissions.waiting == permission
        HStack(spacing: 12) {
            Image(systemName: permission.symbol)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(on ? Color(Theme.blue) : .look(Look.muted))
                .frame(width: 30, height: 30)
                .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(.look(Look.raised)))
            VStack(alignment: .leading, spacing: 2) {
                Text(permission.title).font(Look.bodyStrong)
                Text(waiting ? "Waiting for you in System Settings → \(permission.settingsName)…" : permission.detail)
                    .font(Look.label).foregroundStyle(.look(Look.muted))
                    .fixedSize(horizontal: false, vertical: true)
                    .contentTransition(.opacity)
            }
            Spacer(minLength: 12)
            Group {
                if on {
                    Label("Allowed", systemImage: "checkmark.circle.fill")
                        .labelStyle(AllowedLabel())
                        .symbolEffect(.bounce, value: permissions.justAllowed == permission)
                        .transition(.scale(scale: 0.6).combined(with: .opacity))
                } else if waiting {
                    HStack(spacing: 8) {
                        ProgressView().controlSize(.small)
                        Button("Cancel") { permissions.stopWaiting() }.buttonStyle(.look(.plain, height: 28))
                    }
                    .transition(.opacity)
                } else {
                    Button(permissions.declined.contains(permission) || permission.settingsOnly ? "Open Settings…" : "Allow") {
                        permissions.ask(permission)
                    }
                    .buttonStyle(.look(.plain, height: 28))
                    .transition(.opacity)
                }
            }
            .animation(.snappy(duration: 0.3), value: on)
            .animation(.snappy(duration: 0.3), value: waiting)
        }
        .padding(.vertical, 9)
        .accessibilityElement(children: .combine)
        .accessibilityValue(on ? "Allowed" : waiting ? "Waiting in System Settings" : "Not allowed")
    }
}

private struct AllowedLabel: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 5) {
            configuration.icon.foregroundStyle(Color(Theme.blue)).font(.system(size: 14))
            configuration.title.font(Look.label).foregroundStyle(.look(Look.muted))
        }
        .frame(height: 28)
    }
}

/// Allowed so far, for Get Started.
struct PermissionSummary {
    @MainActor static var line: String {
        let s = MacPermissions.shared
        let n = s.allowed.count, all = MacPermission.allCases.count
        return n == all ? "Everything Shannon uses is allowed." : "\(n) of \(all) allowed. Allow what you’ll use; each one is asked once."
    }
}

// MARK: - The guide beside System Settings

/// A small panel under System Settings' window, saying what to do there, with Shannon to drag into the list.
/// It follows the window, hides when you go to another app, and never takes the keyboard.
@MainActor
final class SettingsGuide {
    static let shared = SettingsGuide()
    static let settingsApp = "com.apple.systempreferences"

    private var panel: NSPanel?
    private var follow: Timer?

    func show(_ p: MacPermission) {
        close()
        let host = NSHostingView(rootView: GuideCard(permission: p))
        host.frame.size = host.fittingSize
        let panel = NSPanel(contentRect: host.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.hidesOnDeactivate = false
        panel.becomesKeyOnlyIfNeeded = true
        panel.isReleasedWhenClosed = false
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = true
        panel.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary, .transient]
        panel.contentView = host
        panel.appearance = NSApp.effectiveAppearance
        self.panel = panel
        follow = Timer.scheduledTimer(withTimeInterval: 0.15, repeats: true) { _ in
            MainActor.assumeIsolated { SettingsGuide.shared.place() }
        }
    }

    func close() {
        follow?.invalidate(); follow = nil
        panel?.orderOut(nil)
        panel = nil
    }

    /// Under System Settings' window when there's room on screen, else over its bottom edge; hidden while
    /// you're in another app or the window isn't up yet.
    private func place() {
        guard let panel else { return }
        let front = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
        guard front == Self.settingsApp, let window = Self.settingsWindow() else {
            if panel.isVisible { panel.orderOut(nil) }
            return
        }
        let frame = GuidePlacement.frame(for: panel.frame.size, under: window,
                               screen: NSScreen.screens.first { $0.frame.intersects(window) }?.visibleFrame ?? window)
        if panel.frame.origin != frame.origin { panel.setFrameOrigin(frame.origin) }
        if !panel.isVisible { panel.alphaValue = 0; panel.orderFrontRegardless(); panel.animator().alphaValue = 1 }
    }

    /// System Settings' window, in screen points. Window bounds need no permission; only their titles do.
    static func settingsWindow() -> CGRect? {
        guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: settingsApp).first,
              let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]]
        else { return nil }
        let bounds = list.compactMap { info -> CGRect? in
            guard info[kCGWindowOwnerPID as String] as? pid_t == app.processIdentifier,
                  info[kCGWindowLayer as String] as? Int == 0,
                  let b = info[kCGWindowBounds as String] as? NSDictionary,
                  let rect = CGRect(dictionaryRepresentation: b), rect.width > 300 else { return nil }
            return rect
        }
        guard let b = bounds.max(by: { $0.width * $0.height < $1.width * $1.height }) else { return nil }
        let top = NSScreen.screens.first?.frame.maxY ?? 0
        return CGRect(x: b.minX, y: top - b.maxY, width: b.width, height: b.height)
    }
}

/// What to do in System Settings, said once, with the thing to do it with.
struct GuideCard: View {
    let permission: MacPermission
    @State private var lift = false

    private var drags: Bool { permission.settingsOnly }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: drags ? "arrow.up" : "togglepower")
                    .font(.system(size: 22, weight: .bold))
                    .foregroundStyle(Color(Theme.blue))
                    .symbolEffect(.bounce.up, options: .repeat(.periodic(delay: 0.8)))
                    .frame(width: 30)
                VStack(alignment: .leading, spacing: 3) {
                    Text(headline).font(.system(size: 13))
                    Text(subline).font(Look.label).foregroundStyle(.look(Look.muted))
                }
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            HStack(spacing: 10) {
                Button { MacPermissions.shared.giveUp() } label: {
                    Image(systemName: "chevron.left").font(.system(size: 12, weight: .semibold))
                        .frame(width: 28, height: 28).contentShape(Rectangle())
                }
                .buttonStyle(.pointer)
                .help("Back to Shannon")
                if drags {
                    tile.overlay { AppDragSource() }
                } else {
                    switchHint
                }
            }
        }
        .padding(14)
        .frame(width: 460)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(.look(Look.hairline)))
        .foregroundStyle(.look(Look.text))
    }

    private var headline: AttributedString {
        var s: AttributedString
        if permission == .notifications {
            s = AttributedString("Turn on ") + bold("Allow notifications") + AttributedString(" above")
        } else if drags {
            s = AttributedString("Drag ") + bold(appName) + AttributedString(" into the list above to allow ") + bold(permission.settingsName)
        } else {
            s = AttributedString("Turn on ") + bold(appName) + AttributedString(" in the list above")
        }
        return s
    }

    private var subline: String {
        if permission.reopens { return "Already in the list? Just turn it on. If macOS asks, choose Quit & Reopen: you’ll be right back here." }
        if drags { return "Already in the list? Just turn it on." }
        return "\(appName) notices as soon as it’s on and brings you back."
    }

    private func bold(_ text: String) -> AttributedString {
        var a = AttributedString(text)
        a.font = .system(size: 13, weight: .semibold)
        return a
    }

    /// Shannon, ready to drag, nudging up toward the list.
    private var tile: some View {
        HStack(spacing: 10) {
            Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 26, height: 26)
            Text(appName).font(.system(size: 13, weight: .medium))
            Spacer(minLength: 0)
            Image(systemName: "line.3.horizontal").font(.system(size: 12)).foregroundStyle(.look(Look.faint))
        }
        .padding(.horizontal, 10)
        .frame(height: 40)
        .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(.look(Look.field)))
        .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(.look(Look.fieldEdge)))
        .offset(y: lift ? -3 : 0)
        .onAppear { withAnimation(.easeInOut(duration: 0.7).repeatForever(autoreverses: true)) { lift = true } }
    }

    /// A switch turning itself on, over and over.
    private var switchHint: some View {
        HStack(spacing: 10) {
            Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 26, height: 26)
            Text(permission == .notifications ? "Allow notifications" : appName).font(.system(size: 13, weight: .medium))
            Spacer(minLength: 0)
            Capsule().fill(lift ? Color(Theme.blue) : Color.gray.opacity(0.35))
                .frame(width: 32, height: 18)
                .overlay(alignment: lift ? .trailing : .leading) {
                    Circle().fill(.white).frame(width: 15).padding(1.5).shadow(radius: 0.5)
                }
        }
        .padding(.horizontal, 10)
        .frame(height: 40)
        .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(.look(Look.field)))
        .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(.look(Look.fieldEdge)))
        .onAppear { withAnimation(.easeInOut(duration: 0.35).delay(0.6).repeatForever(autoreverses: true)) { lift = true } }
    }

    private var appName: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? "Shannon"
    }
}

/// Drags Shannon's own app, as Finder would, so System Settings' lists take it.
private struct AppDragSource: NSViewRepresentable {
    func makeNSView(context: Context) -> DragView { DragView() }
    func updateNSView(_ view: DragView, context: Context) {}

    final class DragView: NSView, NSDraggingSource {
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func mouseDown(with event: NSEvent) {}
        override func resetCursorRects() { addCursorRect(bounds, cursor: .openHand) }

        override func mouseDragged(with event: NSEvent) {
            let item = NSDraggingItem(pasteboardWriter: Bundle.main.bundleURL as NSURL)
            let icon = NSApp.applicationIconImage ?? NSImage()
            let point = convert(event.locationInWindow, from: nil)
            item.setDraggingFrame(NSRect(x: point.x - 24, y: point.y - 24, width: 48, height: 48), contents: icon)
            beginDraggingSession(with: [item], event: event, source: self)
        }

        func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
            context == .outsideApplication ? [.copy, .link, .generic] : []
        }
    }
}
