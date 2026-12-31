import AtlastKit
import CoreImage.CIFilterBuiltins
import PhoneLink
import SwiftUI

/// Settings › iPhone: the code to scan, and the phones that are connected.
struct PhoneSettings: View {
    private let desk = PhoneDesk.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            if desk.keysUnread {
                SettingsNote("Shannon couldn’t read your phones’ keys from the keychain. Quit Shannon and open it again.")
            }
            if let reception = desk.reception { code(reception) } else { connect }
            if !desk.phones.isEmpty {
                SettingsGroup("Connected", footer: desk.awayProblem) { ForEach(desk.phones) { PhoneRow(phone: $0, isNew: desk.justAdded == $0.id) } }
                SettingsGroup {
                    SettingsLine("Keep this Mac awake while it’s plugged in", "A Mac that sleeps can’t answer your phone. The screen still turns off.") {
                        Toggle("Keep this Mac awake while it’s plugged in", isOn: Binding { desk.staysAwake } set: { desk.staysAwake = $0 }).settingsSwitch()
                    }
                    SettingsLine("Sign in to sites on your phone", "A page you open there gets that site’s sign-in from this Mac’s browser. Off, you sign in on the phone, or see the page through your Mac.") {
                        Toggle("Sign in to sites on your phone", isOn: Binding { desk.givesSignIns } set: { desk.givesSignIns = $0 }).settingsSwitch()
                    }
                }
            }
        }
        // The code is only good while you look at it.
        .onDisappear { if desk.reception != nil { desk.hideCode() } }
    }

    private var connect: some View {
        SettingsGroup(footer: desk.phones.isEmpty ? "Your chats go from this Mac to your phone over your Wi-Fi, or through your own iCloud when you’re out. They’re locked with a key only the two have, so nobody else can read them." : nil) {
            SettingsLine(desk.phones.isEmpty ? "Your chats, on your iPhone" : "Connect another iPhone",
                         desk.phones.isEmpty ? "Read them, answer and start new ones, wherever you are. Everything still runs on this Mac." : "Each one shows all your chats.") {
                Button("Connect an iPhone") { desk.showCode() }.buttonStyle(.look(desk.phones.isEmpty ? .main : .plain))
            }
        }
    }

    private func code(_ reception: Reception) -> some View {
        HStack(alignment: .center, spacing: 24) {
            CodeSquare(text: reception.invite.link).frame(width: 196, height: 196)
                .accessibilityLabel("Code to scan with your iPhone")
            VStack(alignment: .leading, spacing: 12) {
                Text("Scan this with your iPhone").title(Look.dialog).foregroundStyle(.look(Look.text))
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(Array(["Get Shannon Atlast in your iPhone’s App Store, and open it.", "Press Scan the Code.", "Point it at this square."].enumerated()), id: \.offset) { i, step in
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text("\(i + 1).").foregroundStyle(.look(Look.faint)).monospacedDigit()
                            Text(step).foregroundStyle(.look(Look.muted))
                        }
                        .font(Look.body)
                    }
                }
                HStack(spacing: 10) {
                    VoiceRing(mode: .working).frame(width: 18, height: 18)
                    Text("Waiting for your phone").font(Look.body).foregroundStyle(.look(Look.muted))
                }
                Button("Cancel") { desk.hideCode() }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(18)
        .settingsBox()
    }
}

private struct PhoneRow: View {
    let phone: Pair
    let isNew: Bool
    @State private var asks = false
    private let desk = PhoneDesk.shared

    var body: some View {
        SettingsLine(phone.name, asks ? "It won’t see your chats anymore. You can connect it again." : detail) {
            if asks {
                Button("Cancel") { asks = false }.buttonStyle(.look(.quiet))
                Button("Disconnect") { desk.remove(phone.id) }.buttonStyle(.look(.danger))
            } else {
                Button("Disconnect") { asks = true }.buttonStyle(.look)
                    .accessibilityLabel("Disconnect \(phone.name)")
            }
        }
    }

    private var detail: String {
        if isNew { return "Connected. Your chats are on it now." }
        if desk.near.contains(phone.id) { return "On the same Wi-Fi now" }
        guard let heard = desk.heard[phone.id] else { return "Added " + phone.added.formatted(date: .abbreviated, time: .omitted) }
        return "Last here " + heard.formatted(.relative(presentation: .named))
    }
}

/// The square, black on white whatever the window's colors: cameras read it best so.
private struct CodeSquare: View {
    let text: String

    var body: some View {
        if let image = Self.draw(text) {
            Image(decorative: image, scale: 1).interpolation(.none).resizable().padding(12)
                .background(RoundedRectangle(cornerRadius: Look.medium, style: .continuous).fill(.white))
        }
    }

    private static func draw(_ text: String) -> CGImage? {
        let code = CIFilter.qrCodeGenerator()
        code.message = Data(text.utf8)
        code.correctionLevel = "M"
        return code.outputImage.flatMap { CIContext().createCGImage($0, from: $0.extent) }
    }
}
