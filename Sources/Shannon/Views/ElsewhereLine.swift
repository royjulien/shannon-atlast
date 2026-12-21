import SwiftUI
import AtlastKit
import ShannonCore

/// A chat in another window (another profile's, most often) that's done or asks for you: one quiet line at
/// the foot of the sidebar, with that profile's picture. A click goes there and opens it. It goes once
/// you've looked at the chat, like the dot in its own sidebar.
struct ElsewhereNews: Identifiable, Equatable {
    let windowID: UUID
    let tabID: UUID
    let title: String
    let asking: Bool
    var id: UUID { tabID }
}

extension AppModel {
    /// What's new in the other open windows, what asks for you first.
    func newsElsewhere(than windowID: UUID) -> [ElsewhereNews] {
        layout.windows.filter { $0.id != windowID && windows?.isOpen($0.id) != false }.flatMap { other in
            other.tabs.compactMap { tab -> ElsewhereNews? in
                let status = status(ofTab: tab)
                guard status == .finished || status == .needsYou else { return nil }
                return ElsewhereNews(windowID: other.id, tabID: tab.id, title: tab.displayTitle, asking: status == .needsYou)
            }
        }
        .sorted { $0.asking && !$1.asking }
    }
}

/// In the sidebar, over your account: the newest news from elsewhere, and how many more.
struct ElsewhereLine: View {
    let windowID: UUID
    let model: AppModel
    @State private var hovering = false

    var body: some View {
        let news = model.newsElsewhere(than: windowID)
        Group {
            if let first = news.first {
                let more = news.count - 1
                Button { model.reveal(tabID: first.tabID) } label: {
                    HStack(spacing: 9) {
                        model.atlast(first.windowID).homeProfileBadge(18)
                            .overlay(alignment: .topLeading) { dot(first).offset(x: -4, y: -4) }
                        Text(first.title).font(Look.label).foregroundStyle(.look(Look.text)).lineLimit(1).truncationMode(.tail)
                        Spacer(minLength: 4)
                        // The dot tells done from asking; only a question gets words.
                        let words = [first.asking ? "Needs you" : nil, more > 0 ? "+\(more)" : nil].compactMap { $0 }
                        if !words.isEmpty {
                            Text(words.joined(separator: " · "))
                                .font(Look.label).foregroundStyle(.look(Look.muted)).fixedSize()
                        }
                    }
                    .padding(.horizontal, 10)
                    .frame(height: 32)
                    .background(RoundedRectangle(cornerRadius: Look.small, style: .continuous).fill(.look(Look.hover)).opacity(hovering ? 1 : 0))
                    .contentShape(.rect)
                }
                .buttonStyle(.pointer)
                .onHover { hovering = $0 }
                .help(help(first, more: more))
                .accessibilityLabel("\(first.title), \(first.asking ? "needs you" : "done") in \(model.atlast(first.windowID).homeProfileName). Go there")
                .padding(.horizontal, 8)
                .padding(.bottom, 2)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.snappy(duration: 0.22), value: news)
    }

    private func dot(_ news: ElsewhereNews) -> some View {
        VoiceRing(mode: news.asking ? .needsYou : .done).frame(width: 10, height: 10)
            .padding(1.5).background(Circle().fill(.look(Look.sidebar)))
    }

    private func help(_ news: ElsewhereNews, more: Int) -> String {
        let profile = model.atlast(news.windowID).homeProfileName
        let what = news.asking ? "needs you" : "is done"
        return "“\(news.title)” \(what) in \(profile). Click to go there." + (more > 0 ? "\n\(more) more in other windows." : "")
    }
}

/// The folded sidebar's version: that profile's picture with its dot; a click goes there.
struct ElsewhereTile: View {
    let windowID: UUID
    let model: AppModel

    var body: some View {
        let news = model.newsElsewhere(than: windowID)
        Group {
            if let first = news.first {
                Button { model.reveal(tabID: first.tabID) } label: {
                    model.atlast(first.windowID).homeProfileBadge(22)
                        .overlay(alignment: .topLeading) {
                            RailRing(mode: first.asking ? .needsYou : .done).offset(x: -4, y: -4)
                        }
                        .frame(width: 36, height: 36)
                        .contentShape(.rect)
                }
                .buttonStyle(.pointer)
                .help("“\(first.title)” \(first.asking ? "needs you" : "is done") in \(model.atlast(first.windowID).homeProfileName). Click to go there."
                      + (news.count > 1 ? "\n\(news.count - 1) more in other windows." : ""))
                .transition(.opacity)
            }
        }
        .animation(.snappy(duration: 0.22), value: news)
    }
}
