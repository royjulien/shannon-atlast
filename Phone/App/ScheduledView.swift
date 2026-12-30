import SwiftUI

/// What the AIs do on a schedule.
struct ScheduledPlace: View {
    let link: MacLink
    @Environment(Way.self) private var way
    private var all: [Places.Schedule] { link.places?.schedules ?? [] }

    var body: some View {
        PlacePage("Scheduled", about: "What your AIs do on a schedule.") {
            let shown = all.filter { !$0.isHidden }, hidden = all.filter(\.isHidden)
            if !shown.isEmpty { rows(shown).padding(.top, 20) }
            if !hidden.isEmpty {
                Heading("Hidden from Chats").padding(.top, 28).padding(.bottom, 10)
                rows(hidden)
            }
            if all.isEmpty { Waiting(link: link, isReading: link.places == nil, title: "Nothing on a schedule", words: "Ask a chat to do something every day or every week, and it shows here.") }
        }
    }

    private func rows(_ schedules: [Places.Schedule]) -> some View {
        Box {
            ForEach(schedules) { one in
                Button { way.sheet = .schedule(one.id) } label: {
                    HStack(spacing: 14) {
                        if one.problem != nil, one.state != .working { Image(systemName: "exclamationmark.circle").foregroundStyle(Ink.danger).frame(width: 18) } else { VoiceRing(one.isPaused && one.state == .quiet ? .quiet : one.state).frame(width: 18, height: 18) }
                        VStack(alignment: .leading, spacing: 1) {
                            Text(one.name).fontWeight(.semibold).lineLimit(1)
                            Text(one.words + (project(one).map { ", in \($0)" } ?? "")).font(.subheadline).foregroundStyle(Ink.muted).lineLimit(2)
                            Text(one.now).font(.subheadline).foregroundStyle(one.tone)
                        }
                        .multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
                        Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Ink.faint)
                    }
                    .boxRow(72)
                }
                .buttonStyle(.plain)
                .accessibilityElement(children: .combine)
            }
        }
    }

    private func project(_ one: Places.Schedule) -> String? { link.list?.projects.first { $0.id == one.project }?.name }
}

extension Places.Schedule {
    /// What there is to know now.
    var now: String {
        switch state {
        case .needsYou: return "Needs you"
        case .working: return "Running now"
        case .background: return "Still running"
        case .done: return "Ran \((lastRun ?? .now).day), not read"
        case .quiet: break
        }
        if problem != nil { return "Didn’t run" }
        if isPaused { return "Paused" }
        return next.map { $0 <= .now ? "Runs any moment" : "Runs " + $0.formatted(.relative(presentation: .numeric)) } ?? "On"
    }

    var tone: Color {
        switch state { case .needsYou: Ink.needsYou; case .working: Ink.work; case .done: Ink.done; case .background: Ink.running; case .quiet: problem == nil ? Ink.muted : Ink.danger }
    }
}

extension Date {
    /// "today", "yesterday", "December 18".
    var day: String {
        Calendar.current.isDateInToday(self) ? "today" : Calendar.current.isDateInYesterday(self) ? "yesterday" : formatted(.dateTime.month(.wide).day())
    }

    /// "Tomorrow at 8:00 AM", "Friday at 8:00 AM", "January 4 at 8:00 AM".
    var spoken: String {
        let calendar = Calendar.current, time = formatted(date: .omitted, time: .shortened)
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: .now), to: calendar.startOfDay(for: self)).day ?? 0
        let day = switch days {
        case 0: "Today"
        case 1: "Tomorrow"
        case -1: "Yesterday"
        case -6...6: formatted(.dateTime.weekday(.wide))
        default: formatted(.dateTime.month(.wide).day())
        }
        return "\(day) at \(time)"
    }
}

/// One schedule: what it does, when, and how it went.
struct ScheduleView: View {
    let link: MacLink
    let id: UUID
    @Environment(\.dismiss) private var dismiss
    @Environment(Way.self) private var way
    @State private var asks = false
    @State private var isOpen = false

    private var one: Places.Schedule? { link.places?.schedules.first { $0.id == id } }

    var body: some View {
        NavigationStack {
            ScrollView {
                if let one { content(one).padding(.horizontal, 20).padding(.bottom, 24) } else {
                    Says("This schedule was deleted", "It won’t run again.").padding(.top, 80)
                }
            }
            .background(Ink.sheet.ignoresSafeArea())
            .safeAreaInset(edge: .top, spacing: 0) {
                HStack(alignment: .top, spacing: 12) {
                    Text(one?.name ?? "").font(Ink.title(24)).padding(.top, 5).frame(maxWidth: .infinity, alignment: .leading).accessibilityAddTraits(.isHeader)
                    CircleButton("Close", "xmark") { dismiss() }
                }
                .padding(.horizontal, 20).padding(.top, 18).padding(.bottom, 10).background(Ink.sheet)
            }
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: Places.When.self) { WhenView(link: link, id: id, when: $0) }
        }
        .presentationDetents([.large])
    }

    @ViewBuilder private func content(_ one: Places.Schedule) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(one.prompt).foregroundStyle(Ink.muted).lineLimit(isOpen ? nil : 5).frame(maxWidth: .infinity, alignment: .leading).textSelection(.enabled)
            if one.prompt.count > 240 { Button(isOpen ? "Show Less" : "Show All") { withAnimation(.snappy) { isOpen.toggle() } }.font(.subheadline.weight(.semibold)).buttonStyle(.plain).frame(minHeight: 40) }
            if let problem = link.problems[id] { ProblemCard(text: problem) { link.dismissProblem(id) }.padding(.top, 14) }
            else if let problem = one.problem { Label(problem, systemImage: "exclamationmark.circle").font(.subheadline).foregroundStyle(Ink.danger).padding(.top, 14) }
            HStack(spacing: 8) {
                Button(one.isPaused ? "Turn Back On" : "Pause") { link.give(.schedule(id, one.isPaused ? .resume : .pause)) }.buttonStyle(WideButton())
                Button { link.give(.schedule(id, .run)) } label: { Label(one.state == .working ? "Running" : "Run Now", systemImage: "play.fill") }.buttonStyle(WideButton(isMain: true)).disabled(one.state == .working || one.state == .needsYou)
            }
            .padding(.top, 18)
            Box {
                NavigationLink(value: one.when) {
                    row("When", one.words, chevron: true)
                }
                .buttonStyle(.plain)
                row("Next run", one.isPaused ? "Paused" : one.next?.spoken ?? "")
                Toggle("Show in Chats", isOn: Binding(get: { !one.isHidden }, set: { link.give(.schedule(id, $0 ? .show : .hide)) })).tint(Ink.running).boxRow()
            }
            .padding(.top, 20)
            if !one.runs.isEmpty {
                Heading("Past runs").padding(.top, 26).padding(.bottom, 10)
                Box {
                    ForEach(one.runs) { run in
                        // One whose chat is closed on the Mac has nothing to open here.
                        if let chat = run.open, link.list?.chats.contains(where: { $0.id == chat }) == true {
                            Button { way.go(to: chat) } label: { past(run, opens: true) }.buttonStyle(.plain)
                        } else { past(run, opens: false) }
                    }
                }
            }
            Button("Delete This Schedule…", role: .destructive) { asks = true }.fontWeight(.semibold).foregroundStyle(Ink.danger).frame(maxWidth: .infinity, minHeight: 48).padding(.top, 14).buttonStyle(.plain)
                .confirmationDialog("Delete “\(one.name)”?", isPresented: $asks, titleVisibility: .visible) {
                    Button("Delete", role: .destructive) { dismiss(); link.give(.schedule(id, .delete)) }
                } message: { Text("It won’t run again. Chats it already started stay.") }
        }
    }

    private func row(_ name: String, _ value: String, chevron: Bool = false) -> some View {
        HStack(spacing: 10) {
            Text(name)
            Text(value).foregroundStyle(Ink.muted).multilineTextAlignment(.trailing).frame(maxWidth: .infinity, alignment: .trailing)
            if chevron { Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Ink.faint) }
        }
        .boxRow().accessibilityElement(children: .combine)
    }

    private func past(_ run: Places.Schedule.Run, opens: Bool) -> some View {
        HStack(spacing: 14) {
            VoiceRing(run.state).frame(width: 16, height: 16)
            Text(run.at?.spoken ?? "Earlier").fontWeight(run.state == .done ? .semibold : .regular).foregroundStyle(opens ? Ink.text : Ink.muted).frame(maxWidth: .infinity, alignment: .leading)
            if opens { Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Ink.faint) }
        }
        .boxRow().accessibilityElement(children: .ignore).accessibilityLabel("\(run.at?.spoken ?? "Earlier"), \(run.state.words)").accessibilityAddTraits(opens ? .isButton : [])
    }
}

/// When it runs. Nothing changes until you save.
private struct WhenView: View {
    let link: MacLink
    let id: UUID
    @State var when: Places.When
    @Environment(\.dismiss) private var dismiss

    init(link: MacLink, id: UUID, when: Places.When) { self.link = link; self.id = id; _when = State(initialValue: when) }

    var body: some View {
        Form {
            Section {
                Picker("Every", selection: $when.every) {
                    Text("Hour").tag(Places.When.Every.hourly); Text("Day").tag(Places.When.Every.daily)
                    Text("Weekday").tag(Places.When.Every.weekdays); Text("Week").tag(Places.When.Every.weekly)
                }
                if when.every == .weekly {
                    Picker("On", selection: $when.weekday) { ForEach(1...7, id: \.self) { Text(Calendar.current.standaloneWeekdaySymbols[$0 - 1]).tag($0) } }
                }
                if when.every == .hourly {
                    Picker("Minutes past the hour", selection: $when.minute) { ForEach(0..<60, id: \.self) { Text("\($0)").tag($0) } }
                } else { DatePicker("At", selection: time, displayedComponents: .hourAndMinute) }
            } footer: { Text("On your Mac’s clock. It runs while Shannon is open there.") }
            .listRowBackground(Ink.card)
        }
        .scrollContentBackground(.hidden).background(Ink.sheet.ignoresSafeArea())
        .tint(Ink.text)
        .navigationTitle("When").navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Save") { link.give(.schedule(id, .move(when))); dismiss() } } }
    }

    private var time: Binding<Date> {
        Binding(get: { Calendar.current.date(from: DateComponents(year: 2026, month: 1, day: 5, hour: when.hour, minute: when.minute)) ?? .now }, set: {
            let parts = Calendar.current.dateComponents([.hour, .minute], from: $0)
            (when.hour, when.minute) = (parts.hour ?? 9, parts.minute ?? 0)
        })
    }
}
