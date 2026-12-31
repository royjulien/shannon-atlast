import ActivityKit
import SwiftUI
import WidgetKit

@main
struct Island: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: ChatsActivity.self) { context in
            Whole(state: context.state, isOld: context.isStale).padding(16)
                .activityBackgroundTint(.black).activitySystemActionForegroundColor(.white).foregroundStyle(.white)
                .widgetURL(link(context.state))
        } dynamicIsland: { context in
            DynamicIsland {
                // Beside the camera there's room for whose it is; the rest goes under it.
                DynamicIslandExpandedRegion(.leading) {
                    if let ask = context.state.ask, !context.isStale {
                        HStack(spacing: 8) { Rings(state: context.state, isOld: false, most: 1); Text(ask.place).font(.footnote).foregroundStyle(.secondary).lineLimit(1) }.padding(.leading, 2)
                    }
                }
                DynamicIslandExpandedRegion(.trailing) {
                    if context.state.ask != nil, !context.isStale, context.state.needsYou > 1 { Text("1 of \(context.state.needsYou)").font(.footnote).foregroundStyle(.secondary).monospacedDigit().padding(.top, 4).padding(.trailing, 4) }
                }
                DynamicIslandExpandedRegion(.bottom) { Whole(state: context.state, isOld: context.isStale, isUnderCamera: true).padding(.horizontal, 4).padding(.bottom, 4) }
            } compactLeading: {
                Rings(state: context.state, isOld: context.isStale)
            } compactTrailing: {
                if !context.isStale { Text("\(context.state.count)").font(.subheadline.weight(.semibold)).monospacedDigit().accessibilityLabel(context.state.words) }
            } minimal: {
                Rings(state: context.state, isOld: context.isStale, most: 1)
            }
            .widgetURL(link(context.state))
        }
    }

    private func link(_ state: ChatsActivity.ContentState) -> URL? { URL(string: "shannon-phone://chat/" + (state.ask?.chat.uuidString ?? "")) }
}

extension ChatsActivity.ContentState {
    var count: Int { needsYou > 0 ? needsYou : working }
    var words: String { needsYou > 0 ? (needsYou == 1 ? "1 needs you" : "\(needsYou) need you") : working == 1 ? "1 chat works" : "\(working) chats work" }
}

private let yellow = Color(red: 0xF2 / 255, green: 0xC1 / 255, blue: 0x4E / 255), orange = Color(red: 0xF0 / 255, green: 0x8A / 255, blue: 0x5D / 255)

/// The profiles that need you, each in its ring; or one small circle.
private struct Rings: View {
    let state: ChatsActivity.ContentState, isOld: Bool
    var most = 2

    var body: some View {
        let color = isOld ? Color.gray : state.needsYou > 0 ? yellow : orange
        if state.badges.isEmpty || isOld {
            Circle().strokeBorder(color, lineWidth: 2.6).frame(width: 15, height: 15).overlay { if state.needsYou > 0, !isOld { Circle().fill(color).frame(width: 4.5, height: 4.5) } }.padding(4)
        } else {
            HStack(spacing: -6) { ForEach(state.badges.prefix(most), id: \.self) { Badge(badge: $0, color: color, size: 23) } }
        }
    }
}

private struct Badge: View {
    let badge: ChatsActivity.ContentState.Badge, color: Color, size: CGFloat
    var body: some View {
        Text(badge.letter).font(.system(size: size * 0.38, weight: .semibold)).foregroundStyle(.white).frame(width: size * 0.74, height: size * 0.74)
            .background(Circle().fill(Color(red: Double(badge.color >> 16 & 255) / 255, green: Double(badge.color >> 8 & 255) / 255, blue: Double(badge.color & 255) / 255)))
            .frame(width: size, height: size).background(Circle().fill(.black)).overlay(Circle().strokeBorder(color, lineWidth: 2)).accessibilityHidden(true)
    }
}

/// Held, and on the Lock Screen: the question and its answers, or how many chats work.
private struct Whole: View {
    let state: ChatsActivity.ContentState, isOld: Bool
    var isUnderCamera = false

    var body: some View {
        if isOld {
            HStack(spacing: 12) { Rings(state: state, isOld: true); Text("Open Shannon for the latest"); Spacer(minLength: 0) }.font(.subheadline).foregroundStyle(.secondary)
        } else if let ask = state.ask {
            VStack(alignment: .leading, spacing: isUnderCamera ? 6 : 10) {
                if isUnderCamera { Text(ask.title).font(.subheadline.weight(.semibold)).lineLimit(1) } else { HStack(spacing: 12) {
                    if let badge = state.badges.first { Badge(badge: badge, color: yellow, size: 34) } else { Rings(state: state, isOld: false) }
                    VStack(alignment: .leading, spacing: 1) {
                        Text(ask.title).font(.subheadline.weight(.semibold))
                        if !ask.place.isEmpty { Text(ask.place).font(.footnote).foregroundStyle(.secondary) }
                    }
                    Spacer(minLength: 0)
                    if state.needsYou > 1 { Text("1 of \(state.needsYou)").font(.footnote).foregroundStyle(.secondary).monospacedDigit() }
                }
                .lineLimit(1) }
                VStack(alignment: .leading, spacing: 3) {
                    Text(ask.words).font(.subheadline.weight(isUnderCamera ? .regular : .semibold)).lineLimit(ask.code == nil ? 2 : 1).minimumScaleFactor(0.8)
                    if let code = ask.code { Text(code).font(.system(.footnote, design: .monospaced)).foregroundStyle(.secondary).lineLimit(2).minimumScaleFactor(0.8) }
                }
                if let question = ask.question, !ask.answers.isEmpty {
                    HStack(spacing: 8) {
                        ForEach(ask.answers) { answer in
                            Button(intent: AnswerIntent(chat: ask.chat, question: question, answer)) {
                                Text(answer.short).font(.subheadline.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.8).foregroundStyle(answer.isMain ? .black : .white)
                                    .padding(.horizontal, 16).frame(minHeight: isUnderCamera ? 34 : 40).background(Capsule().fill(answer.isMain ? Color.white : Color.white.opacity(0.16)))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                } else { Text("Open Shannon to answer").font(.footnote).foregroundStyle(.secondary) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            HStack(spacing: 12) {
                Rings(state: state, isOld: false)
                Text(state.words).fontWeight(.semibold)
                Spacer(minLength: 0)
                if state.needsYou > 0, state.working > 0 { Text(state.working == 1 ? "1 works" : "\(state.working) work").font(.subheadline).foregroundStyle(.secondary) }
            }
        }
    }
}
