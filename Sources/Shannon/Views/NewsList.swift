import SwiftUI
import AtlastKit
import ShannonCore

/// Opens the list of the latest news, whatever there is. Beside Settings: it's about every profile's chats.
struct NewsBell: View {
    let windowID: UUID
    let model: AppModel

    var body: some View {
        let open = model.news.list?.window == windowID
        LookIcon("bell", "Notifications", size: 14, lit: open) {
            if open { model.news.closeList() } else { model.news.openList(in: windowID, from: .bell) }
        }
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { model.news.bells[windowID] = $0 }
    }
}

/// The list, over the chat and the page, from the bell or from the card that was clicked. A click beside it, Esc or
/// a chat in it closes it.
struct NewsListLayer: View {
    let windowID: UUID
    let model: AppModel
    @Environment(\.accessibilityReduceMotion) private var still

    private static let width: CGFloat = 344

    var body: some View {
        let list = model.news.list.flatMap { $0.window == windowID ? $0 : nil }
        GeometryReader { room in
            if let list {
                let from = (list.from == .bell ? model.news.bells : model.news.places)[windowID] ?? CGRect(x: 10, y: room.size.height - 44, width: 28, height: 28)
                let up = from.midY > room.size.height / 2, right = from.midX > room.size.width / 2
                // Over the bell, which closes it again; in the place of the card.
                let beside: CGFloat = list.from == .bell ? from.height + 8 : -NewsFold.edge
                let space = (up ? from.maxY - (list.from == .bell ? from.height + 8 : 0) : room.size.height - from.minY - max(beside, 0)) - 8
                let corner = Alignment(horizontal: right ? .trailing : .leading, vertical: up ? .bottom : .top)
                // Not `clear`: over a page or a terminal, a click goes through what isn't drawn.
                Button { model.news.closeList() } label: { Color.black.opacity(0.001).contentShape(.rect) }
                    .buttonStyle(.plain)
                    .focusEffectDisabled()
                    .background(EscapeKey { model.news.closeList() })
                    .accessibilityHidden(true)
                NewsList(windowID: windowID, model: model, room: max(space, 160))
                    .frame(width: min(Self.width, room.size.width - 16))
                    .padding(.horizontal, min(max(right ? room.size.width - from.maxX - NewsFold.edge : from.minX - NewsFold.edge, 8), max(room.size.width - Self.width - 8, 8)))
                    .padding(.vertical, max((up ? room.size.height - from.maxY : from.minY) + beside, 8))
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: corner)
                    .transition(still ? .opacity : .scale(scale: 0.92, anchor: UnitPoint(x: right ? 1 : 0, y: up ? 1 : 0)).combined(with: .opacity))
            }
        }
        .animation(still ? .easeInOut(duration: 0.18) : .spring(duration: 0.3, bounce: 0.1), value: list)
        .ignoresSafeArea()
    }
}

/// The latest news of your chats: by profile, and in each by project, in the project's color.
private struct NewsList: View {
    let windowID: UUID
    let model: AppModel
    /// How tall it can be.
    let room: CGFloat
    @AppStorage(NewsSound.key) private var sound = false
    @Environment(\.colorScheme) private var scheme

    private typealias Groups = [NewsLog.Group<String, UUID?>]
    private static let bar: CGFloat = 48, heading: CGFloat = 30, project: CGFloat = 30, foot: CGFloat = 6, gap: CGFloat = 8, bottom: CGFloat = 10
    fileprivate static let row: CGFloat = 46

    var body: some View {
        let groups = groups, headed = groups.count > 1 || groups.first?.id != model.atlast(windowID).homeProfileID
        let shape = RoundedRectangle(cornerRadius: Look.menu, style: .continuous)
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Text("Notifications").title(Look.dialog).foregroundStyle(.look(Look.text)).accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
                bell
            }
            .padding(.leading, 14).padding(.trailing, 8)
            .frame(height: Self.bar)
            if groups.isEmpty {
                VStack(spacing: 4) {
                    Text("Nothing yet").font(Look.bodyStrong).foregroundStyle(.look(Look.text))
                    Text("When a chat is done or needs you, it shows up here.").font(Look.label).foregroundStyle(.look(Look.muted)).multilineTextAlignment(.center)
                }
                .padding(.horizontal, 24).padding(.top, 14).padding(.bottom, 30)
            } else {
                let (all, few) = Self.heights(groups, headed: headed)
                ScrollView(.vertical) {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(groups) { group in
                            if headed { profile(group.id) }
                            ForEach(group.parts) { part in
                                box(part).padding(.bottom, Self.gap)
                            }
                        }
                    }
                    .padding(.horizontal, 8)
                    .padding(.bottom, Self.bottom - Self.gap)
                }
                .scrollIndicators(all > few ? .automatic : .never)
                .scrollBounceBehavior(.basedOnSize)
                .frame(height: min(few, room - Self.bar))
            }
        }
        .background(shape.fill(.look(Look.card)))
        .clipShape(shape)
        .overlay(shape.strokeBorder(.look(Look.fieldEdge)))
        .shadow(color: .black.opacity(0.35), radius: 22, y: 10)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Notifications")
        .accessibilityAction(.escape) { model.news.closeList() }
    }

    /// The soft sound, on or off.
    private var bell: some View {
        Button {
            sound.toggle()
            if sound { NewsSound.play(trying: true) }
        } label: {
            HStack(spacing: 6) {
                LookSymbol(sound ? "bell.fill" : "bell.slash", size: 12)
                Text(sound ? "Sound on" : "Sound off")
            }
        }
        .buttonStyle(.look(sound ? .plain : .quiet, height: 28))
        .help(sound ? "A soft sound plays when a chat is done. Click for none" : "Play a soft sound when a chat is done")
        .accessibilityLabel("Sound when a chat is done")
        .accessibilityValue(sound ? "On" : "Off")
    }

    private var groups: Groups {
        // A window that's closed has its chats put away.
        let there = model.news.log.entries.compactMap { entry in model.windowID(containingTab: entry.chat).map { (entry, $0) } }.filter { model.windows?.isOpen($0.1) != false }
        let homes = Dictionary(there.map { ($0.0.chat, $0.1) }) { a, _ in a }
        return NewsLog.grouped(there.map(\.0)) { tab($0).map { model.status(ofTab: $0) } == .needsYou }
            profile: { homes[$0.chat].map { model.atlast($0).homeProfileID } ?? "" }
            project: { tab($0).flatMap { model.project(ofTab: $0) }?.id }
    }

    private func tab(_ entry: NewsLog.Entry) -> TerminalTab? {
        model.windowID(containingTab: entry.chat).flatMap { model.window($0)?.tab(entry.chat) }
    }

    /// Of all of it, and down to the last row that shows before you scroll.
    private static func heights(_ groups: Groups, headed: Bool) -> (all: CGFloat, few: CGFloat) {
        var y: CGFloat = 0, rows = 0, few: CGFloat?
        for group in groups {
            if headed { y += heading }
            for part in group.parts {
                y += project
                for _ in part.entries {
                    y += row
                    rows += 1
                    if rows == NewsLog.shown { few = y }
                }
                y += foot + gap
            }
        }
        y += bottom - gap
        // Nothing after the fifth: all of it, its margin too.
        return (y, rows <= NewsLog.shown ? y : few ?? y)
    }

    private func profile(_ id: String) -> some View {
        let window = model.news.log.entries.lazy.compactMap { model.windowID(containingTab: $0.chat) }.first { model.atlast($0).homeProfileID == id }
        return HStack(spacing: 8) {
            if let window {
                model.atlast(window).homeProfileBadge(18)
                Text(model.atlast(window).homeProfileName).font(Look.labelStrong).foregroundStyle(.look(Look.text)).lineLimit(1)
            }
        }
        .padding(.horizontal, 6)
        .frame(height: Self.heading, alignment: .center)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    private func box(_ part: NewsLog.Group<String, UUID?>.Part) -> some View {
        let project = part.id.flatMap { model.project($0) }, color = project.map { model.color(of: $0) }
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                if let project { ProjectTile(project: project, model: model, side: 18) }
                Text(project?.name ?? "No project").font(Look.labelStrong).foregroundStyle(.look(Look.muted)).lineLimit(1)
            }
            .padding(.horizontal, 8)
            .frame(height: Self.project)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            ForEach(part.entries) { entry in
                if let tab = tab(entry) { NewsRow(entry: entry, tab: tab, model: model) }
            }
        }
        .padding(.bottom, Self.foot)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: Look.small + 2, style: .continuous)
            .fill(color.map { AnyShapeStyle($0.color.opacity($0.isDeep && scheme == .dark ? 0.3 : 0.14)) } ?? AnyShapeStyle(.look(Look.raised))))
    }
}

/// A project's two letters on its color.
struct ProjectTile: View {
    let project: Project
    let model: AppModel
    let side: CGFloat

    var body: some View {
        let color = model.color(of: project)
        Text(ProjectRail.initials(project.name)).font(.system(size: side * 0.5, weight: .bold)).foregroundStyle(color.onColor)
            .frame(width: side, height: side)
            .background(RoundedRectangle(cornerRadius: side * 0.28, style: .continuous).fill(color.color))
            .accessibilityHidden(true)
    }
}

/// A chat, how it is now, what it asks or what you had asked, and when that was. Read, it's quieter.
private struct NewsRow: View {
    let entry: NewsLog.Entry
    let tab: TerminalTab
    let model: AppModel
    @State private var hovering = false
    @State private var detail: String?

    var body: some View {
        let status = model.status(ofTab: tab), new = status == .needsYou || status == .finished
        Button { model.go(toChat: tab.id) } label: {
            HStack(spacing: 10) {
                StatusDot(status: status)
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 8) {
                        Text(tab.displayTitle).font(new ? Look.bodyStrong : Look.body).foregroundStyle(.look(new ? Look.text : Look.muted)).lineLimit(1)
                        Spacer(minLength: 0)
                        if let at = entry.at {
                            TimelineView(.everyMinute) { _ in
                                Text(Self.ago(at, Date())).font(Look.label).foregroundStyle(.look(Look.muted)).monospacedDigit()
                            }
                            .fixedSize()
                        }
                    }
                    if let detail, detail != tab.displayTitle {
                        Text(detail).font(Look.label).foregroundStyle(status == .needsYou ? .look(Look.needsYou) : .look(Look.muted)).lineLimit(1)
                    }
                }
            }
            .padding(.horizontal, 8)
            .frame(height: NewsList.row)
            .background(RoundedRectangle(cornerRadius: Look.small, style: .continuous).fill(.look(Look.text)).opacity(hovering ? 0.08 : 0))
            .contentShape(.rect)
        }
        .buttonStyle(.pointer)
        .padding(.horizontal, 2)
        .onHover { hovering = $0 }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(tab.displayTitle), \(status == .needsYou ? "needs you" : new ? "done" : status == .working ? "working" : "read")")
        .accessibilityHint("Goes to the chat")
        .task(id: status) {
            // A question comes on its screen a moment after it says it has one.
            for _ in 0..<12 {
                detail = model.newsDetail(of: tab, asking: status == .needsYou)
                if detail != nil || status != .needsYou { break }
                try? await Task.sleep(for: .milliseconds(150))
                if Task.isCancelled { return }
            }
        }
    }

    static func ago(_ date: Date, _ now: Date) -> String {
        let minutes = Int(max(0, now.timeIntervalSince(date)) / 60)
        return minutes < 1 ? "now" : minutes < 60 ? "\(minutes)m" : minutes < 24 * 60 ? "\(minutes / 60)h" : "\(minutes / (24 * 60))d"
    }
}
