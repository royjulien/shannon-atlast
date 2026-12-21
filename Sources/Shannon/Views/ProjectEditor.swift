import AppKit
import SwiftUI
import AtlastKit
import ShannonCore

/// A project's name, folder, who Claude browses as, color and start buttons. Nothing changes until you save.
struct ProjectDialog: View {
    let projectID: UUID
    let model: AppModel
    @State private var draft: Project?
    /// The start button being changed.
    @State private var editing: UUID?
    /// For the debug channel: opens with its first start button being changed.
    static var editsFirstButton = false

    var body: some View {
        ZStack {
            Color.black.opacity(0.45).contentShape(.rect).onTapGesture {}.accessibilityHidden(true)
                .background(EscapeKey { if editing != nil { editing = nil } else { close() } })
            if let draft { dialog(draft) }
        }
        .ignoresSafeArea()
        .onAppear {
            draft = model.project(projectID)
            if draft == nil { close() }
            if Self.editsFirstButton { Self.editsFirstButton = false; editing = draft?.launchers.first?.id }
        }
        .transition(.opacity)
    }

    private func close() { withAnimation(.snappy(duration: 0.15)) { model.editingProject = nil } }

    private func save() {
        guard var new = draft else { return }
        new.name = new.name.trimmingCharacters(in: .whitespacesAndNewlines)
        // A button with nothing to do: no AI and no command.
        new.launchers.removeAll { $0.ai == nil && $0.command.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        model.updateProject(projectID) { old in
            // What the sidebar changed meanwhile stays.
            new.isCollapsed = old.isCollapsed
            old = new
        }
        close()
    }

    private func dialog(_ project: Project) -> some View {
        DialogFrame(model.project(projectID)?.name ?? "Project", width: 520, close: close) {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Name").font(Look.body).foregroundStyle(.look(Look.muted))
                        LookField("Name", text: binding(\.name), submit: save)
                    }
                    row("Folder") {
                        Text(Folder.short(project.folder)).font(Look.body)
                            .foregroundStyle(.look(model.folderIfPresent(project) == nil ? Look.danger : Look.text))
                            .lineLimit(1).truncationMode(.head)
                            .help(model.folderIfPresent(project) == nil ? "This folder isn’t there any more" : project.folder)
                        Spacer(minLength: 4)
                        Button("Choose…") {
                            if let folder = model.chooseFolder(title: "Project Folder", message: "Choose \(project.name)’s folder.", start: project.folder) { draft?.folder = folder }
                        }
                        .buttonStyle(.look)
                    }
                    row("Signed in as") {
                        Menu { BrowserProfileChoices(selected: project.browserProfile, none: "Ask When Claude Needs the Browser") { id in
                            draft?.browserProfile = id
                            draft?.otherBrowserProfiles?.removeAll { $0 == id }
                        } } label: {
                            HStack(spacing: 8) {
                                AtlastHost.profileBadge(project.browserProfile, size: 20)
                                Text(AtlastHost.profileName(project.browserProfile) ?? "Ask the first time").font(Look.bodyOn).foregroundStyle(.look(Look.text)).lineLimit(1)
                                Image(systemName: "chevron.up.chevron.down").font(.system(size: 9, weight: .semibold)).foregroundStyle(.look(Look.muted))
                            }
                            .padding(.leading, project.browserProfile == nil ? 12 : 7).padding(.trailing, 12)
                            .frame(height: Look.toolbarHeight)
                            .background(Capsule().fill(.look(Look.pill)))
                            .contentShape(Capsule())
                        }
                        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
                        .accessibilityLabel("Claude browses as \(AtlastHost.profileName(project.browserProfile) ?? "whoever you pick the first time")")
                        Text("Claude asks before using another.").font(Look.label).foregroundStyle(.look(Look.muted)).lineLimit(2)
                        Spacer(minLength: 0)
                    }
                    ForEach(project.otherBrowserProfiles ?? [], id: \.self) { id in
                        if let name = AtlastHost.profileName(id) {
                            row("") {
                                AtlastHost.profileBadge(id, size: 16)
                                Text("\(name) too").font(Look.body).foregroundStyle(.look(Look.text))
                                LookIcon("xmark", "Stop letting Claude use \(name)", size: 11) { draft?.otherBrowserProfiles?.removeAll { $0 == id } }
                            }
                        }
                    }
                    row("New sessions") { aiChoice(project) }
                    row("Color") { colors(project) }
                        .help("Its tile in the folded sidebar")
                    startButtons(project)
                }
                .padding(2)
            }
            .scrollBounceBehavior(.basedOnSize)
            .frame(maxHeight: 440)
            .fixedSize(horizontal: false, vertical: true)
        } leading: {
            Button("Delete project…") {
                if let saved = model.project(projectID), let window = model.editingProject?.windowID { close(); model.askToDelete(saved, in: window) }
            }
            .buttonStyle(.look(.quietDanger, height: 34))
        } buttons: {
            Button("Cancel", action: close).buttonStyle(.look(.plain, height: 34))
            Button("Save", action: save).buttonStyle(.look(.main, height: 34))
                .disabled(project.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
    }

    private func row(_ label: String, @ViewBuilder content: () -> some View) -> some View {
        HStack(spacing: 8) {
            Text(label).font(Look.body).foregroundStyle(.look(Look.muted)).frame(width: 96, alignment: .leading)
            content()
        }
        .frame(minHeight: 30)
    }

    /// Eight to pick from, and the one it has if that's another.
    private static let palette: [GroupColor] = [.grey, .blue, .green, .yellow, .red, .pink, .purple, .cyan]

    private func colors(_ project: Project) -> some View {
        let current = project.color ?? model.color(of: project)
        return HStack(spacing: 4) {
            ForEach(Self.palette + (Self.palette.contains(current) ? [] : [current]), id: \.self) { color in
                Button { draft?.color = color } label: {
                    Circle().fill(color.color).padding(4)
                        .overlay(Circle().strokeBorder(.look(Look.text), lineWidth: 2).opacity(color == current ? 1 : 0))
                        .frame(width: Look.target, height: Look.target)
                        .contentShape(Circle())
                }
                .buttonStyle(.pointer)
                .help(color.displayName)
                .accessibilityLabel(color.displayName)
                .accessibilityAddTraits(color == current ? [.isButton, .isSelected] : .isButton)
            }
        }
    }

    /// Which AI the project's + starts: its own, or the one Settings › AI starts with.
    private func aiChoice(_ project: Project) -> some View {
        let accounts = AIAccounts.shared
        let mine = project.ai.flatMap(AIProvider.init(rawValue:))
        let shown = mine ?? accounts.defaultAI
        return HStack(spacing: 8) {
            Menu {
                Button("As in Settings (\(accounts.defaultAI.name))") { draft?.ai = nil }
                Divider()
                ForEach(accounts.added) { ai in
                    Button(accounts.status(ai).ready || ai == .claude ? ai.name : "\(ai.name) (not set up yet)") { draft?.ai = ai.rawValue }
                }
            } label: {
                HStack(spacing: 8) {
                    AIBadge(ai: shown, size: 18)
                    Text(mine == nil ? "\(shown.name), as in Settings" : shown.name).font(Look.bodyOn).foregroundStyle(.look(Look.text)).lineLimit(1)
                    Image(systemName: "chevron.up.chevron.down").font(.system(size: 9, weight: .semibold)).foregroundStyle(.look(Look.muted))
                }
                .padding(.leading, 8).padding(.trailing, 12)
                .frame(height: Look.toolbarHeight)
                .background(Capsule().fill(.look(Look.pill)))
                .contentShape(Capsule())
            }
            .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
            .accessibilityLabel("New sessions start with \(shown.name)")
            Text("Its + starts this AI.").font(Look.label).foregroundStyle(.look(Look.muted)).lineLimit(2)
            Spacer(minLength: 0)
        }
    }

    private func startButtons(_ project: Project) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Start buttons").font(Look.labelStrong).foregroundStyle(.look(Look.muted))
                .help("In the project’s right-click menu: each opens a session in the folder with its AI, after running its commands, if any")
            ForEach(Array(project.launchers.enumerated()), id: \.element.id) { i, launcher in
                if editing == launcher.id {
                    launcherForm(launcher)
                } else {
                    HStack(spacing: 10) {
                        launcherIcon(launcher)
                        Text(launcher.name).font(Look.bodyOn).foregroundStyle(.look(Look.text)).lineLimit(1)
                        Spacer(minLength: 4)
                        Text(Self.summary(launcher)).font(.system(size: 12)).foregroundStyle(.look(Look.muted)).lineLimit(1).truncationMode(.middle)
                        Menu {
                            Button("Edit") { editing = launcher.id }
                            Button("Move Up") { draft?.launchers.swapAt(i, i - 1) }.disabled(i == 0)
                            Button("Move Down") { draft?.launchers.swapAt(i, i + 1) }.disabled(i == project.launchers.count - 1)
                            Divider()
                            Button("Remove", role: .destructive) { draft?.launchers.removeAll { $0.id == launcher.id } }
                        } label: { LookIconLabel(symbol: "ellipsis", size: 13) }
                            .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
                            .help("Edit, move or remove").accessibilityLabel("Edit \(launcher.name)")
                    }
                    .padding(.leading, 12).padding(.trailing, 4)
                    .frame(height: 38)
                    .background(RoundedRectangle(cornerRadius: Look.small, style: .continuous).fill(.look(Look.raised)))
                    .contentShape(.rect)
                    .onTapGesture(count: 2) { editing = launcher.id }
                }
            }
            Button {
                let ai = project.ai.flatMap(AIProvider.init(rawValue:)) ?? AIAccounts.shared.defaultAI
                let made = Launcher(name: ai.name, command: "", ai: ai.rawValue)
                draft?.launchers.append(made)
                editing = made.id
            } label: { Label("Add a start button", systemImage: "plus") }
                .buttonStyle(.look)
        }
    }

    /// What a button does, in a few words: "ChatGPT", "Claude, after nvm use 20", "npm run dev".
    static func summary(_ launcher: Launcher) -> String {
        let first = launcher.command.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        guard let ai = launcher.ai.flatMap(AIProvider.init(rawValue:)) else { return first.joined(separator: " && ") }
        return first.isEmpty ? ai.name : "\(ai.name), after \(first.joined(separator: " && "))"
    }

    @ViewBuilder private func launcherIcon(_ launcher: Launcher) -> some View {
        if let ai = launcher.ai.flatMap(AIProvider.init(rawValue:)) {
            AIBadge(ai: ai, size: 18).frame(width: 18)
        } else {
            Image(systemName: "terminal").font(.system(size: 13)).foregroundStyle(.look(Look.muted)).frame(width: 18)
        }
    }

    /// A button being changed: its name, the AI it starts (or none), and what runs first.
    private func launcherForm(_ launcher: Launcher) -> some View {
        let ai = launcher.ai.flatMap(AIProvider.init(rawValue:))
        let accounts = AIAccounts.shared
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                LookField("Name", text: launcherBinding(launcher.id, \.name)) { editing = nil }.frame(width: 150)
                Menu {
                    ForEach(accounts.added) { choice in
                        Button(accounts.status(choice).ready || choice == .claude ? choice.name : "\(choice.name) (not set up yet)") { setAI(choice.rawValue, of: launcher) }
                    }
                    Divider()
                    Button("No AI, Only the Command") { setAI(nil, of: launcher) }
                } label: {
                    HStack(spacing: 8) {
                        launcherIcon(launcher)
                        Text(ai?.name ?? "Only the command").font(Look.bodyOn).foregroundStyle(.look(Look.text)).lineLimit(1)
                        Image(systemName: "chevron.up.chevron.down").font(.system(size: 9, weight: .semibold)).foregroundStyle(.look(Look.muted))
                    }
                    .padding(.leading, 8).padding(.trailing, 12)
                    .frame(height: Look.toolbarHeight)
                    .background(Capsule().fill(.look(Look.pill)))
                    .contentShape(Capsule())
                }
                .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
                .accessibilityLabel("Starts \(ai?.name ?? "no AI")")
                Spacer(minLength: 0)
                LookIcon("checkmark", "Done", size: 12) { editing = nil }
            }
            LookField(ai == nil ? "Command to run in the folder, like npm run dev" : "Run first, if you like: nvm use 20",
                      text: launcherBinding(launcher.id, \.command)) { editing = nil }
            Text(ai == nil ? "Runs in a new terminal in the project’s folder." : "Runs in the project’s folder, then \(ai!.name) starts. Leave it empty to just start \(ai!.name).")
                .font(Look.label).foregroundStyle(.look(Look.muted))
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: Look.small, style: .continuous).fill(.look(Look.raised)))
    }

    private func setAI(_ ai: String?, of launcher: Launcher) {
        guard let i = draft?.launchers.firstIndex(where: { $0.id == launcher.id }) else { return }
        // A name that was only the old AI's follows the new one.
        let old = draft?.launchers[i].ai.flatMap(AIProvider.init(rawValue:))?.name
        if let name = draft?.launchers[i].name, name == old || name == "New button" || name.isEmpty {
            draft?.launchers[i].name = ai.flatMap(AIProvider.init(rawValue:))?.name ?? "Terminal"
        }
        draft?.launchers[i].ai = ai
    }

    private func binding(_ key: WritableKeyPath<Project, String>) -> Binding<String> {
        Binding(get: { draft?[keyPath: key] ?? "" }, set: { draft?[keyPath: key] = $0 })
    }

    private func launcherBinding(_ id: UUID, _ key: WritableKeyPath<Launcher, String>) -> Binding<String> {
        Binding(get: { draft?.launchers.first { $0.id == id }?[keyPath: key] ?? "" },
                set: { value in if let i = draft?.launchers.firstIndex(where: { $0.id == id }) { draft?.launchers[i][keyPath: key] = value } })
    }
}

/// Every browser profile as menu items, the one in use checked; the first item is "none of its own".
struct BrowserProfileChoices: View {
    let selected: String?
    let none: String
    let pick: (String?) -> Void

    var body: some View {
        Picker("Browser Profile", selection: Binding(get: { selected }, set: pick)) {
            Text(none).tag(String?.none)
            ForEach(AtlastHost.profiles) { Text($0.name).tag(String?.some($0.id)) }
        }
        .pickerStyle(.inline)
        .labelsHidden()
    }
}
