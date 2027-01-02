import AppKit
import SwiftUI
import AtlastKit
import ShannonCore

// MARK: - Scheduled

/// Your routines, which run here, and the tasks your chats scheduled on Claude's servers.
struct ScheduledPage: View {
    let windowID: UUID
    let model: AppModel
    private var book: RoutineBook { .shared }
    private var library: ClaudeLibrary { .shared }

    static let cloudPage = URL(string: "https://claude.ai/code/routines")!

    var body: some View {
        let routines = book.routines
        let cloud = library.cloudTasks
        if routines.isEmpty, cloud.isEmpty {
            VStack(spacing: 0) {
                PlaceBar(title: "Scheduled") { EmptyView() }
                LookEmpty("No routines yet", "Tell Claude what to do and when, like “every weekday at 8, tell me about yesterday’s orders”.", symbol: "clock") {
                    Button("New routine") { book.startNew(in: windowID) }.buttonStyle(.look(.main))
                }
            }
        } else {
            PlacePage(title: "Scheduled", intro: "Jobs Claude does by itself while Shannon is open. One it missed runs when you open Shannon.", width: 760) {
                Button { book.startNew(in: windowID) } label: { Label("New routine", systemImage: "plus") }.buttonStyle(.look(.main, height: 28))
            } content: {
                if routines.isEmpty { Text("None on this Mac yet.").font(Look.body).foregroundStyle(.look(Look.muted)) }
                else { PlaceList(items: routines) { RoutineRow(routine: $0, windowID: windowID, model: model) } }
                if !cloud.isEmpty {
                    PlaceHeading(title: "On Claude’s servers", detail: "Made with /schedule in a chat").padding(.top, 8)
                    PlaceList(items: cloud) { task in
                        PlaceRow(title: task.name, detail: CronWords.describe(task.cron) ?? (task.cron.isEmpty ? "Runs once" : "On its own schedule"),
                                 dimmed: !task.enabled, action: { model.atlast(windowID).open(Self.cloudPage) }) {
                            Image(systemName: "cloud").font(.system(size: 14)).foregroundStyle(.look(Look.muted))
                        } trailing: {
                            if !task.enabled { Text("Paused").font(Look.body).foregroundStyle(.look(Look.muted)) }
                            LookIconLabel(symbol: "arrow.up.right", size: 12)
                        }
                        .help("Change it on claude.ai")
                    }
                }
            }
        }
    }
}

/// One routine: how its last run went, when and where it runs, and what's next.
private struct RoutineRow: View {
    let routine: Routine
    let windowID: UUID
    let model: AppModel

    /// Its last run's session, while it's still there.
    private var run: TerminalTab? { routine.lastTab.flatMap { id in model.layout.windows.lazy.compactMap { $0.tab(id) }.first } }

    var body: some View {
        let run = run, status = run.map(model.status(ofTab:)) ?? .none
        PlaceRow(title: routine.name, detail: detail, dimmed: routine.paused, action: edit) {
            if routine.problem != nil { Image(systemName: "exclamationmark.circle").font(.system(size: 15, weight: .medium)).foregroundStyle(.look(Look.danger)) }
            else { StatusDot(status: status) }
        } trailing: {
            said(status, run)
            LookMenu("ellipsis", "More for \(routine.name)", size: 14) { choices; Divider(); Button("Delete…") { confirmDelete() } }
        }
        .contextMenu { choices }
    }

    /// "Weekdays at 8:00 AM, in Shop".
    private var detail: String {
        var words = routine.schedule()
        if let project = routine.projectID.flatMap(model.project) { words += ", in \(project.name)" }
        if AIAccounts.shared.added.count > 1 { words += ", with \((routine.ai ?? .claude).name)" }
        if AtlastHost.profiles.count > 1, let profile = AtlastHost.profileName(model.profile(of: routine)) { words += ", as \(profile)" }
        if routine.hidesRuns == true { words += ". Hidden from the sidebar" }
        return words
    }

    /// What there is to know now. With a run to look at, a click goes to it.
    @ViewBuilder private func said(_ status: AppModel.PaneStatus, _ run: TerminalTab?) -> some View {
        let words = words(status)
        if let run, status != .none, status != .idle {
            Button(words) { model.goTo(chat: run.id) }.buttonStyle(.look(.quiet, height: 28)).help("Go to this run").accessibilityLabel("\(words). Go to this run")
        } else {
            Text(words).font(Look.body).foregroundStyle(.look(routine.problem == nil ? Look.muted : Look.danger)).lineLimit(1)
                .help(routine.problem ?? routine.lastRun.map { "Last ran " + $0.formatted(.relative(presentation: .named)) } ?? "Hasn’t run yet")
        }
    }

    private func words(_ status: AppModel.PaneStatus) -> String {
        switch status {
        case .needsYou: return "Needs you"
        case .working: return "Running now"
        case .background: return "Still running"
        case .finished, .activity: return "Ran \(Self.when(routine.lastRun ?? .now)), not read"
        default: break
        }
        if routine.problem != nil { return "Didn’t run" }
        return routine.paused ? "Paused" : "Runs " + routine.next(after: .now).formatted(.relative(presentation: .numeric))
    }

    /// "today", "yesterday", "Friday", "December 9".
    static func when(_ date: Date, now: Date = .now) -> String {
        guard now.timeIntervalSince(date) > 86_400, now.timeIntervalSince(date) < 6 * 86_400, Made.day(date, now: now) != "yesterday" else { return Made.day(date, now: now) }
        return date.formatted(.dateTime.weekday(.wide))
    }

    @ViewBuilder private var choices: some View {
        Button("Run Now") { RoutineBook.shared.run(routine.id, in: windowID) }
        if let run { Button("Go to Its Last Run") { model.goTo(chat: run.id) } }
        Button(routine.paused ? "Turn Back On" : "Pause") { RoutineBook.shared.setPaused(routine.id, !routine.paused) }
        Button(routine.hidesRuns == true ? "Show in the Sidebar" : "Hide from the Sidebar") { RoutineBook.shared.setHidden([routine.id], routine.hidesRuns != true) }
        Button("Change…", action: edit)
    }

    private func edit() { RoutineBook.shared.edit(routine, in: windowID) }

    private func confirmDelete() {
        Task {
            let window = model.nsWindow(windowID)
            if await Dialogs.shared.confirm("Delete “\(routine.name)”?", "It won’t run again. Sessions it already started stay.",
                                            action: "Delete", danger: true, in: window) {
                RoutineBook.shared.remove(routine.id)
            }
        }
    }
}

/// A routine's name, what Claude does, where and when. Nothing changes until you save.
struct RoutineDialog: View {
    let isNew: Bool
    let model: AppModel
    /// As it was when the dialog opened.
    let original: Routine
    @State private var draft: Routine
    @FocusState private var naming: Bool

    init(routine: Routine, model: AppModel) {
        self.isNew = RoutineBook.shared.routine(routine.id) == nil
        self.model = model
        original = routine
        _draft = State(initialValue: routine)
    }

    /// What's being saved: made hourly here, it runs on the hour (an hourly one keeps its minute).
    private var edited: Routine {
        var r = draft
        r.name = r.name.trimmingCharacters(in: .whitespacesAndNewlines)
        r.prompt = r.prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        if r.repeats == .hourly, original.repeats != .hourly { r.minute = 0 }
        r.profile = profile == projectProfile ? nil : profile
        return r
    }

    private var projectProfile: String? { draft.projectID.flatMap(model.project)?.browserProfile }
    /// Picked here, else the project's, else the one of the window you're in.
    private var profile: String? {
        model.profile(of: draft) ?? RoutineBook.shared.editing.map { model.atlast($0.windowID).homeProfileID }
    }

    private func close() { withAnimation(.snappy(duration: 0.15)) { RoutineBook.shared.editing = nil } }

    private var ready: Bool {
        !draft.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !draft.prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        ZStack {
            Color.look(Look.dim).contentShape(.rect).onTapGesture {}.accessibilityHidden(true)
                .background(EscapeKey(close))
            DialogFrame(isNew ? "New routine" : draft.name, width: 520, close: close) {
                VStack(alignment: .leading, spacing: 14) {
                    field("Name") { LookField("Morning orders", text: $draft.name, focus: $naming) }
                    if AIAccounts.shared.added.count > 1 {
                        row("AI") {
                            LookPick("AI", AIAccounts.shared.added.map { (value: $0, title: $0.name) }, selection: Binding(get: { draft.ai ?? .claude }, set: { draft.ai = $0 == .claude ? nil : $0 }))
                            Spacer(minLength: 0)
                        }
                    }
                    field("What should \((draft.ai ?? .claude).name) do?") {
                        LookWords("Look at last night’s orders and tell me which to send first.", text: $draft.prompt, lines: 3...8)
                            .font(Look.reading)
                            .padding(.horizontal, 12).padding(.vertical, 10)
                            .background(RoundedRectangle(cornerRadius: Look.small, style: .continuous).fill(.look(Look.field)))
                            .overlay(RoundedRectangle(cornerRadius: Look.small, style: .continuous).strokeBorder(.look(Look.fieldEdge)))
                            .accessibilityLabel("What \((draft.ai ?? .claude).name) should do")
                    }
                    row("Project") {
                        LookPick("Project", [(value: UUID?.none, title: "None")] + model.projects.map { (value: Optional($0.id), title: $0.name) }, selection: $draft.projectID)
                        Spacer(minLength: 0)
                    }
                    if AtlastHost.profiles.count > 1 {
                        row("Profile") {
                            LookPick("Profile", AtlastHost.profiles.map { (value: Optional($0.id), title: $0.name) }, selection: Binding(get: { profile }, set: { draft.profile = $0 }))
                            Spacer(minLength: 0)
                        }
                    }
                    row("Repeat") {
                        LookPick("Repeat", [(value: Routine.Repeat.hourly, title: "Every hour"), (value: .daily, title: "Every day"), (value: .weekdays, title: "Weekdays"), (value: .weekly, title: "Every week")], selection: $draft.repeats)
                        if draft.repeats == .weekly {
                            LookPick("Day", Calendar.current.weekdaySymbols.enumerated().map { (value: $0.offset + 1, title: $0.element) }, selection: $draft.weekday)
                        }
                        if draft.repeats != .hourly {
                            Text("at").font(Look.body).foregroundStyle(.look(Look.muted))
                            TimeField(hour: $draft.hour, minute: $draft.minute)
                        }
                        Spacer(minLength: 0)
                    }
                    Text(nextRun).font(Look.label).foregroundStyle(.look(Look.muted))
                    Toggle(isOn: Binding(get: { draft.hidesRuns != true }, set: { draft.hidesRuns = $0 ? nil : true })) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Show it in the sidebar").font(Look.body).foregroundStyle(.look(Look.text))
                            Text("With its project’s sessions. Off, it’s only under Scheduled, and comes up when it needs you.")
                                .font(Look.label).foregroundStyle(.look(Look.muted)).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .toggleStyle(LookCheckStyle())
                }
            } leading: {
                if !isNew {
                    Button("Delete") { RoutineBook.shared.remove(draft.id); close() }.buttonStyle(.look(.quietDanger))
                }
            } buttons: {
                Button("Cancel", action: close).buttonStyle(.look).keyboardShortcut(.cancelAction)
                Button(isNew ? "Add routine" : "Save", action: save).buttonStyle(.look(.main)).keyboardShortcut(.defaultAction).disabled(!ready)
            }
        }
        .ignoresSafeArea()
        .transition(.opacity)
        .background(PlaceMarker())
        .onAppear { if isNew { DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { naming = true } } }
    }

    private var nextRun: String {
        let next = edited.next(after: Date())
        return "Runs next " + next.formatted(.relative(presentation: .numeric)) + ", " + next.formatted(.dateTime.weekday(.wide).hour().minute()) + ". Shannon has to be open."
    }

    /// Only what this dialog changes goes onto the routine as it is now: a run that happened while it was
    /// open stays recorded.
    private func save() {
        guard ready else { return }
        // A "1" typed as the hour waits for a second digit until you leave the field.
        RoutineBook.shared.editing.flatMap { model.nsWindow($0.windowID) }?.makeFirstResponder(nil)
        let e = edited
        guard !isNew, var r = RoutineBook.shared.routine(e.id) else {
            var new = e
            new.created = Date()
            RoutineBook.shared.add(new)
            return close()
        }
        r.edit(as: e)
        RoutineBook.shared.update(r)
        close()
    }

    private func field(_ label: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label).font(Look.body).foregroundStyle(.look(Look.muted))
            content()
        }
    }

    private func row(_ label: String, @ViewBuilder content: () -> some View) -> some View {
        HStack(spacing: 8) {
            Text(label).font(Look.body).foregroundStyle(.look(Look.muted)).frame(width: 64, alignment: .leading)
            content()
        }
        .frame(minHeight: 30)
    }
}

/// A time of day, typed or stepped, in a box like the pickers beside it.
private struct TimeField: View {
    @Binding var hour: Int
    @Binding var minute: Int

    var body: some View {
        TimePicker(hour: $hour, minute: $minute).fixedSize().offset(y: 1)
            .padding(.leading, 7).padding(.trailing, 5)
            .frame(height: Look.button)
            .background(RoundedRectangle(cornerRadius: Look.small, style: .continuous).fill(.look(Look.field)))
            .overlay(RoundedRectangle(cornerRadius: Look.small, style: .continuous).strokeBorder(.look(Look.fieldEdge)))
    }
}

/// macOS's own time picker. It asks for too little room for "7:00 AM" (SwiftUI's cuts the end off), so it gets
/// what its widest time needs, and stays that wide.
private struct TimePicker: NSViewRepresentable {
    @Binding var hour: Int
    @Binding var minute: Int

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSDatePicker {
        let picker = NSDatePicker()
        picker.datePickerStyle = .textFieldAndStepper
        picker.datePickerElements = .hourMinute
        picker.isBezeled = false
        picker.isBordered = false
        picker.drawsBackground = false
        picker.focusRingType = .none
        picker.font = .systemFont(ofSize: 13)
        picker.textColor = Look.text
        picker.target = context.coordinator
        picker.action = #selector(Coordinator.changed)
        picker.setAccessibilityLabel("Time")
        return picker
    }

    func updateNSView(_ picker: NSDatePicker, context: Context) {
        context.coordinator.parent = self
        let parts = Calendar.current.dateComponents([.hour, .minute], from: picker.dateValue)
        guard parts.hour != hour || parts.minute != minute else { return }
        picker.dateValue = Self.date(hour, minute)
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView picker: NSDatePicker, context: Context) -> CGSize? {
        let own = picker.intrinsicContentSize
        return CGSize(width: max(own.width, Self.widest + 34), height: own.height)
    }

    /// The widest time of the day as this Mac writes it: "12:00 AM", "23:00", "오전 12:00".
    private static let widest: CGFloat = {
        let font = NSFont.systemFont(ofSize: 13)
        return (0..<24).map { (date($0, 0).formatted(date: .omitted, time: .shortened) as NSString).size(withAttributes: [.font: font]).width }.max()?.rounded(.up) ?? 60
    }()

    /// Today at that time.
    private static func date(_ hour: Int, _ minute: Int) -> Date {
        Calendar.current.date(bySettingHour: hour, minute: minute, second: 0, of: Date()) ?? Date()
    }

    @MainActor final class Coordinator: NSObject {
        var parent: TimePicker
        init(_ parent: TimePicker) { self.parent = parent }

        @objc func changed(_ picker: NSDatePicker) {
            let parts = Calendar.current.dateComponents([.hour, .minute], from: picker.dateValue)
            parent.hour = parts.hour ?? parent.hour
            parent.minute = parts.minute ?? parent.minute
        }
    }
}
