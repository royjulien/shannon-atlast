import SwiftUI

/// Opens the profile sheet: a new profile, or editing one that exists.
struct ProfileEditRequest: Identifiable {
    let id = UUID()
    var profileID: String?
}

/// Colours offered for a profile, as ARGB.
enum ProfileColors {
    static let all: [UInt32] = [
        0xFF0A84FF, 0xFF5E5CE6, 0xFFBF5AF2, 0xFFFF375F, 0xFFFF453A,
        0xFFFF9F0A, 0xFFFFD60A, 0xFF30D158, 0xFF40C8E0, 0xFF8E8E93,
    ]

    /// The first colour no profile uses yet.
    @MainActor static func unused(in browser: Browser) -> UInt32 {
        let used = Set(browser.profiles.map(\.color))
        return all.first { !used.contains($0) } ?? all[browser.profiles.count % all.count]
    }
}

extension Browser {
    func confirmDelete(_ profile: Profile) {
        guard profiles.count > 1 else { return }
        let text = "Its tabs, sign-ins, history, bookmarks and saved passwords are deleted."
            + (profile.chromeID != nil ? " Chrome keeps its own copy." : "")
        Task {
            if await Dialogs.shared.confirm("Delete “\(profile.name)”?", text, action: "Delete profile", danger: true, in: window) { remove(profile) }
        }
    }
}

struct ProfileEditorSheet: View {
    let request: ProfileEditRequest
    @Environment(Browser.self) private var browser
    let close: () -> Void
    @State private var name = ""
    @State private var color: UInt32 = ProfileColors.all[0]
    @FocusState private var nameFocused: Bool

    private var profile: Profile? { browser.profiles.first { $0.id == request.profileID } }
    private var trimmed: String { name.trimmingCharacters(in: .whitespaces) }
    private var taken: Bool { browser.nameTaken(trimmed, except: profile) }

    var body: some View {
        DialogFrame(profile == nil ? "New profile" : "Edit profile", width: 440, close: close) {
            HStack(spacing: 14) {
                ProfileAvatar(name: trimmed.isEmpty ? "?" : trimmed, tint: Color(argb: color), picture: profile?.picture, size: 48)
                Text(profile == nil ? "Its own tabs, sign-ins, history and bookmarks, kept apart from your other profiles."
                                    : "Its tabs and sign-ins stay as they are.")
                    .font(Look.body).foregroundStyle(.look(Look.muted)).fixedSize(horizontal: false, vertical: true)
            }
            VStack(alignment: .leading, spacing: 6) {
                Text("Name").font(Look.body).foregroundStyle(.look(Look.muted))
                LookField("Personal, Work, Client…", text: $name, focus: $nameFocused, submit: save)
                if taken { Text("Another profile already has this name.").font(Look.label).foregroundStyle(.look(Look.danger)) }
            }
            ColorRow(colors: ProfileColors.all, picked: $color)
        } leading: {
            if let profile, browser.profiles.count > 1 {
                Button("Delete profile…") { close(); browser.confirmDelete(profile) }.buttonStyle(.look(.quietDanger, height: 34))
            }
        } buttons: {
            Button("Cancel", action: close).buttonStyle(.look(.plain, height: 34))
            Button(profile == nil ? "Create profile" : "Save", action: save).buttonStyle(.look(.main, height: 34))
                .disabled(trimmed.isEmpty || taken)
        }
        .onAppear {
            if let profile {
                name = profile.name
                color = profile.color
            } else {
                color = ProfileColors.unused(in: browser)
            }
            nameFocused = true
        }
    }

    private func save() {
        guard !trimmed.isEmpty, !taken else { return }
        if let profile {
            browser.update(profile, name: trimmed, color: color)
        } else {
            let profile = browser.createProfile(name: trimmed, color: color)
            browser.switchProfile(profile)
            browser.newTab(in: profile)
        }
        close()
    }
}

/// A row of colors to pick from, each big enough to hit.
struct ColorRow: View {
    let colors: [UInt32]
    @Binding var picked: UInt32
    static let names: [UInt32: String] = [
        0xFF0A84FF: "Blue", 0xFF5E5CE6: "Indigo", 0xFFBF5AF2: "Purple", 0xFFFF375F: "Pink", 0xFFFF453A: "Red",
        0xFFFF9F0A: "Orange", 0xFFFFD60A: "Yellow", 0xFF30D158: "Green", 0xFF40C8E0: "Teal", 0xFF8E8E93: "Grey",
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Color").font(Look.body).foregroundStyle(.look(Look.muted))
            HStack(spacing: 4) {
                ForEach(Array(colors.enumerated()), id: \.element) { index, swatch in
                    let on = picked == swatch, name = Self.names[swatch] ?? "Color \(index + 1)"
                    Button { picked = swatch } label: {
                        Circle().fill(Color(argb: swatch)).padding(4)
                            .overlay(Circle().strokeBorder(.look(Look.text), lineWidth: 2).opacity(on ? 1 : 0))
                            .frame(width: Look.target, height: Look.target).contentShape(.circle)
                    }
                    .buttonStyle(.plain)
                    .help(name)
                    .accessibilityLabel(name)
                    .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
                }
            }
        }
    }
}
