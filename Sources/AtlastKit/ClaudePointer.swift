import SwiftUI

/// Where Claude is acting, shown only on a Claude tab the user is watching.
/// Claude doesn't need it (it acts by ref); it's there so the user can follow along.
struct ClaudePointer: Equatable {
    var tabID: BrowserTab.ID
    /// The element, in the page's CSS pixels; nil for page-wide actions such as scrolling.
    var target: CGRect?
    var anchor: CGPoint
    var viewport: CGSize
    var caption: String
    var serial: Int
    var pressed = false
    var showsDetail = true
}

struct ClaudePointerOverlay: View {
    let pointer: ClaudePointer
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { geo in
            let scale = pointer.viewport.width > 0 ? geo.size.width / pointer.viewport.width : 1
            let anchor = CGPoint(x: min(max(pointer.anchor.x * scale, 16), geo.size.width - 16),
                                 y: min(max(pointer.anchor.y * scale, 16), geo.size.height - 16))
            let flip = anchor.x > geo.size.width - 260
            ZStack(alignment: .topLeading) {
                if let target = pointer.target, pointer.showsDetail {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(Color.claude.opacity(0.10))
                        .strokeBorder(Color.claude, lineWidth: 2)
                        .frame(width: target.width * scale + 10, height: target.height * scale + 10)
                        .position(x: target.midX * scale, y: target.midY * scale)
                        .transition(.opacity)
                }
                spark
                    .overlay(alignment: flip ? .trailing : .leading) {
                        if pointer.showsDetail {
                            caption
                                .fixedSize()
                                .offset(x: flip ? -30 : 30, y: 18)
                                .transition(.opacity)
                        }
                    }
                    .position(anchor)
            }
        }
        .allowsHitTesting(false)
        .animation(reduceMotion ? nil : .spring(duration: 0.45, bounce: 0.12), value: pointer.serial)
        .animation(.easeOut(duration: 0.2), value: pointer.showsDetail)
        .animation(.spring(duration: 0.2, bounce: 0.4), value: pointer.pressed)
        .accessibilityHidden(true)
    }

    private var spark: some View {
        ZStack {
            ClaudeSpark().stroke(.white, style: StrokeStyle(lineWidth: 3, lineJoin: .round))
            ClaudeSpark().fill(Color.claude)
        }
        .frame(width: 22, height: 22)
        .shadow(color: .black.opacity(0.25), radius: 3, y: 1)
        .shadow(color: .claude.opacity(0.5), radius: 8)
        .rotationEffect(.degrees(reduceMotion ? 0 : Double(pointer.serial) * 40))
        .scaleEffect(pointer.pressed ? 0.72 : 1)
    }

    private var caption: some View {
        Text(pointer.caption)
            .font(.system(size: 12, weight: .medium))
            .lineLimit(1)
            .padding(.horizontal, 10)
            .frame(height: 26)
            .foregroundStyle(.look(Look.text))
            .background(Capsule().fill(.look(Look.card)))
            .overlay(Capsule().strokeBorder(Color.claude.opacity(0.6), lineWidth: 1))
    }
}
