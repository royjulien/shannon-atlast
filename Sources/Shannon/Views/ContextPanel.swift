import SwiftUI
import AtlastKit
import ShannonCore

/// What fills a Claude session's context, live as you use it: how full it
/// is, and what fills it. The total comes from what Claude hands the status line, else the
/// latest reply. The split: the session's own `/context` output if you ran it; otherwise
/// what came before the conversation (measured from the first reply), with memory files,
/// skills and MCP servers' share from `claude -p /context` in the session's folder, and the
/// conversation as the rest.
struct ContextPanel: View {
    let paneID: UUID
    let model: AppModel

    let info: StatusLineInfo?
    @State private var expanded: Set<String> = []

    struct Row: Identifiable {
        var name: String
        var tokens: Int?
        var color: NSColor
        var help: String? = nil
        var faint = false
        var id: String { name }
    }

    var body: some View {
        let agent = model.agents[paneID]
        let usage = agent?.usage
        let window = info?.contextSize ?? usage?.contextWindow.tokens ?? 200_000
        let probe = agent?.cwd.flatMap { ContextProbe.shared.reports[$0] }
        let rows = Self.rows(usage: usage, probe: probe, used: info?.contextUsed ?? usage?.contextTokens ?? 0, window: window)
        VStack(alignment: .leading, spacing: 7) {
            bar(rows.used + [rows.buffer], window: window).padding(.bottom, 5)
            ForEach(rows.used + [rows.buffer, rows.free]) { row(window: window, $0) }
            if !rows.deferred.isEmpty {
                Spacer().frame(height: 3)
                ForEach(rows.deferred) { row(window: window, $0) }
            }
            lists(usage?.contextReport, probe)
            if let note = Self.note(usage) { Text(note).font(Look.label).foregroundStyle(.look(Look.faint)).padding(.top, 3) }
        }
        .task(id: agent?.cwd) {
            if let cwd = agent?.cwd { ContextProbe.shared.refresh(cwd) }
        }
    }

    private func bar(_ rows: [Row], window: Int) -> some View {
        GeometryReader { geo in
            HStack(spacing: 1.5) {
                ForEach(rows.filter { ($0.tokens ?? 0) > 0 }) { r in
                    Rectangle().fill(.look(r.color))
                        .frame(width: max(3, geo.size.width * CGFloat(r.tokens ?? 0) / CGFloat(max(1, window))))
                }
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .background(Capsule().fill(.look(Look.on)))
            .clipShape(Capsule())
        }
        .frame(height: 6)
        .accessibilityHidden(true)
    }

    private func row(window: Int, _ r: Row) -> some View {
        HStack(spacing: 7) {
            RoundedRectangle(cornerRadius: 3).fill(.look(r.color)).frame(width: 9, height: 9)
            Text(Self.title(r.name)).lineLimit(1).truncationMode(.tail)
                .foregroundStyle(.look(r.faint ? Look.faint : Look.text))
            Spacer(minLength: 4)
            Text(r.tokens.map(Self.tokens) ?? "—")
                .foregroundStyle(.look(r.faint ? Look.faint : Look.muted))
            Text(r.faint ? "—" : r.tokens.map { Self.share($0, of: window) } ?? "—")
                .foregroundStyle(.look(r.faint ? Look.faint : Look.muted))
                .frame(width: 48, alignment: .trailing)
        }
        .font(Look.label.monospacedDigit())
        .help(r.help ?? "")
        .accessibilityElement(children: .combine)
    }

    /// MCP tools by server, memory files and skills, folded.
    @ViewBuilder private func lists(_ own: ContextReport?, _ probe: ContextReport?) -> some View {
        let servers = Dictionary(grouping: probe?.mcpTools ?? [], by: { $0.detail ?? "?" })
            .map { ContextReport.Item(name: $0.key, detail: $0.value.count == 1 ? "1 tool" : "\($0.value.count) tools", tokens: $0.value.reduce(0) { $0 + $1.tokens }) }
            .sorted { $0.tokens > $1.tokens }
        let memory = (probe?.memoryFiles ?? []).map {
            ContextReport.Item(name: ($0.name as NSString).lastPathComponent, detail: $0.name, tokens: $0.tokens)
        }
        let skills = (probe?.skills ?? []).sorted { $0.tokens > $1.tokens }
        VStack(alignment: .leading, spacing: 5) {
            fold("Connected tools", count: own?.mcpToolCount ?? probe?.mcpToolCount, items: servers)
            fold("Memory files", count: own?.memoryFileCount ?? probe?.memoryFileCount, items: memory)
            fold("Skills", count: own?.skillCount ?? probe?.skillCount, items: skills)
        }
        .padding(.top, 6)
    }

    @ViewBuilder private func fold(_ title: String, count: Int?, items: [ContextReport.Item]) -> some View {
        if let count {
            let isOpen = expanded.contains(title)
            Button {
                withAnimation(.snappy(duration: 0.18)) {
                    if isOpen { expanded.remove(title) } else { expanded.insert(title) }
                }
            } label: {
                HStack(spacing: 7) {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 9, weight: .semibold))
                        .rotationEffect(.degrees(isOpen ? 90 : 0))
                        .frame(width: 9)
                        .opacity(items.isEmpty ? 0 : 1)
                    Text(title)
                    Spacer(minLength: 4)
                    Text("\(count)")
                }
                .font(Look.label.monospacedDigit())
                .foregroundStyle(.look(Look.muted))
                .frame(minHeight: 22)
                .contentShape(Rectangle())
            }
            .buttonStyle(.pointer)
            .disabled(items.isEmpty)
            if isOpen, !items.isEmpty {
                ScrollView(.vertical) {
                    VStack(alignment: .leading, spacing: 3) {
                        ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                            HStack(spacing: 6) {
                                Text(item.name).lineLimit(1).truncationMode(.middle)
                                    .foregroundStyle(.look(Look.muted))
                                Spacer(minLength: 4)
                                Text(Self.tokens(item.tokens)).foregroundStyle(.look(Look.faint))
                            }
                            .help(item.detail.map { "\(item.name) · \($0)" } ?? item.name)
                        }
                    }
                    .padding(.leading, 16)
                }
                .font(Look.label.monospacedDigit())
                .frame(height: min(150, CGFloat(items.count) * 19)) // a ScrollView here gets no height of its own
            }
        }
    }

    // MARK: The numbers

    static func rows(usage: ClaudeUsage?, probe: ContextReport?, used: Int, window: Int)
        -> (used: [Row], buffer: Row, free: Row, deferred: [Row], total: Int) {
        let own = usage?.contextReport
        var fixed: [Row]
        if let own, !own.fixedCategories.isEmpty {
            // You ran /context in this session: its split.
            fixed = own.fixedCategories.map { Row(name: $0.name, tokens: $0.tokens, color: color($0.name)) }
        } else if let base = usage?.baseContextTokens {
            let parts = ["MCP server instructions", "Skills", "Memory files"].compactMap { name in
                probe?.tokens(name).map { Row(name: name, tokens: $0, color: color(name)) }
            }
            let rest = max(0, base - parts.reduce(0) { $0 + ($1.tokens ?? 0) })
            fixed = [Row(name: "System prompt & tools", tokens: rest, color: color("System tools"),
                         help: "Measured from this session’s first answer. Type /context in the chat to see it split.")] + parts
        } else {
            fixed = (probe?.fixedCategories ?? []).map { Row(name: $0.name, tokens: $0.tokens, color: color($0.name)) }
        }
        let fixedTotal = fixed.reduce(0) { $0 + ($1.tokens ?? 0) }
        let used = used > 0 ? used : fixedTotal // before the first reply: what's there already
        let messages = Row(name: "Messages", tokens: max(0, used - fixedTotal), color: color("Messages"),
                           help: "What you and Claude wrote, and what its tools found")
        let usedRows = (fixed + [messages]).filter { ($0.tokens ?? 0) > 0 }
            .sorted { ($0.tokens ?? 0) > ($1.tokens ?? 0) }
        let bufferTokens = own?.tokens("Autocompact buffer") ?? probe?.tokens("Autocompact buffer") ?? 33_000
        let buffer = Row(name: "Autocompact buffer", tokens: bufferTokens, color: color("Autocompact buffer"),
                         help: "When the conversation reaches this, Claude sums up its start and goes on")
        let free = Row(name: "Free space", tokens: max(0, window - used - bufferTokens), color: color("Free space"))
        let deferred = ((own?.categories.contains { $0.name.contains("(deferred)") } == true ? own : probe)?.categories ?? [])
            .filter { $0.name.contains("(deferred)") }
            .map { Row(name: $0.name, tokens: $0.tokens, color: color("deferred"), help: "Takes no room until Claude looks them up", faint: true) }
        return (usedRows, buffer, free, deferred, used)
    }

    /// The parts are told apart by how bright they are: every color in the window means something else already.
    static func color(_ name: String) -> NSColor {
        switch name {
        case "Messages": Look.text
        case "System tools", "System prompt": Look.muted
        case "Autocompact buffer": Look.fieldEdge
        case "Free space", "deferred": Look.on
        default: Look.quiet
        }
    }

    /// The names `/context` uses, in words.
    static func title(_ name: String) -> String {
        switch name {
        case "Messages": "This conversation"
        case "System prompt": "How Claude works"
        case "System tools": "Claude’s own tools"
        case "System prompt & tools": "How Claude works, and its tools"
        case "MCP tools": "Connected tools"
        case "MCP server instructions": "How to use connected tools"
        case "Custom agents": "Your agents"
        case "Autocompact buffer": "Kept free to sum up"
        case "Free space": "Free"
        default: name.hasSuffix(" (deferred)") ? title(String(name.dropLast(11))) + ", when needed" : name
        }
    }

    /// Where the split comes from.
    static func note(_ usage: ClaudeUsage?) -> String? {
        guard let usage else { return nil }
        if usage.contextReport != nil, let at = usage.contextReportAt {
            return "As /context said at \(at.formatted(date: .omitted, time: .shortened))"
        }
        return usage.baseContextTokens == nil ? "A guess until Claude’s first answer" : nil
    }

    static func share(_ tokens: Int, of window: Int) -> String {
        String(format: "%.1f%%", Double(tokens) * 100 / Double(max(1, window)))
    }

    /// 827, 17.3k, 1M.
    static func tokens(_ n: Int) -> String {
        func short(_ v: Double, _ unit: String) -> String {
            String(format: "%.1f", v).replacingOccurrences(of: ".0", with: "") + unit
        }
        if n >= 1_000_000 { return short(Double(n) / 1_000_000, "M") }
        if n >= 1_000 { return short(Double(n) / 1_000, "k") }
        return "\(n)"
    }
}
