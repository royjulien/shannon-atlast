import AppKit
import SwiftUI
import AtlastKit
import ShannonCore

/// Where the look around stops: four places a new Shannon is easier with once you know them.
enum TourStop: CaseIterable {
    case views, profile, project, message

    var landmark: Landmarks.Name {
        switch self { case .views: .views; case .profile: .profile; case .project: .project; case .message: .message }
    }

    var side: TourPlacement.Side {
        switch self { case .views, .profile: .below; case .project: .right; case .message: .above }
    }

    var title: String {
        switch self {
        case .views: "Your AI and the web, together"
        case .profile: "Who you are on the web"
        case .project: "One project for each job"
        case .message: "Now ask for something"
        }
    }

    @MainActor var text: String {
        switch self {
        case .views: "Only the chat, only the web, or both side by side. This is where you switch."
        case .profile: "Each profile keeps its own sign-ins. Click it to change profile or make a new one."
        case .project: "A project is a folder with its own chats. It remembers which profile its AI uses."
        case .message: AIAccounts.shared.opensSites(AIAccounts.shared.defaultAI)
            ? "Your AI can open sites, work in your files and write code. Name a site to start with, and watch it go."
            : "Your AI can work in your files, write code and answer questions. Give it a job, and get on with your day."
        }
    }

    /// Brings what it points at into view.
    @MainActor func prepare(_ windowID: UUID, _ model: AppModel) {
        switch self {
        case .views, .project: break
        case .profile: if !model.stage(windowID).showsPage { model.pick(model.stage(windowID).narrow ? .web : .both, in: windowID) }
        case .message: model.showChat(in: windowID)
        }
    }
}

/// The look around after the first steps: a small card that points at a place in the window, and a line round it. The
/// window goes on working under it.
struct TourCard: View {
    let windowID: UUID
    let model: AppModel
    /// Where the place is now, followed while the card is up: the window can change size, and its sidebar fold.
    @State private var target: CGRect?
    @State private var size = CGSize(width: Self.width, height: 160)
    @Environment(\.accessibilityReduceMotion) private var still
    private static let width: CGFloat = 316

    private var tour: Onboarding.Tour? { Onboarding.shared.tour.flatMap { $0.window == windowID ? $0 : nil } }

    var body: some View {
        GeometryReader { room in
            ZStack(alignment: .topLeading) {
                if let tour, let target {
                    let around = target.insetBy(dx: -4, dy: -4)
                    let place = TourPlacement.place(size, at: around, in: room.size, first: tour.stop.side)
                    RoundedRectangle(cornerRadius: min(Look.medium, around.height / 2), style: .continuous)
                        .strokeBorder(.look(Look.text), lineWidth: 2)
                        .frame(width: around.width, height: around.height)
                        .offset(x: around.minX, y: around.minY)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                    card(tour)
                        .onGeometryChange(for: CGSize.self) { $0.size } action: { size = $0 }
                        .background(Bubble(side: place.side, pointer: place.pointer).fill(.look(Look.card)).shadow(color: .black.opacity(0.35), radius: 24, y: 10))
                        .overlay(Bubble(side: place.side, pointer: place.pointer).stroke(.look(Look.fieldEdge), lineWidth: 1).allowsHitTesting(false))
                        .background(EscapeKey { Onboarding.shared.endTour(model) })
                        .offset(x: place.frame.minX, y: place.frame.minY)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .animation(still ? nil : .snappy(duration: 0.3), value: target)
            .animation(.easeOut(duration: 0.18), value: target == nil)
        }
        .ignoresSafeArea()
        .task(id: tour) { await follow() }
    }

    private func card(_ tour: Onboarding.Tour) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top) {
                Text(tour.stop.title).title(Look.dialog).fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
                Spacer(minLength: 8)
                LookIcon("xmark", "Close", size: 11) { Onboarding.shared.endTour(model) }.padding(.top, -5).padding(.trailing, -6)
            }
            Text(tour.stop.text).font(Look.body).lineSpacing(2).foregroundStyle(.look(Look.muted)).fixedSize(horizontal: false, vertical: true)
            HStack {
                Text("\(tour.at + 1) of \(tour.stops.count)").font(Look.label).monospacedDigit().foregroundStyle(.look(Look.faint))
                Spacer()
                Button(tour.last ? "Done" : "Next") { Onboarding.shared.next(model) }.buttonStyle(.look(.main, height: Look.target))
            }
            .padding(.top, 8)
        }
        .foregroundStyle(.look(Look.text))
        .padding(16)
        .frame(width: Self.width, alignment: .leading)
        .contentShape(.rect)
        .accessibilityElement(children: .contain)
    }

    /// Twenty times a second, only while it's up. A place that isn't there goes by after a moment.
    private func follow() async {
        guard let tour else { target = nil; return }
        var missing = 0
        while !Task.isCancelled {
            if let found = Landmarks.frame(tour.stop.landmark, in: model.nsWindow(windowID)) {
                missing = 0
                if found != target { target = found }
            } else {
                missing += 1
                if missing == 6 { target = nil }
                // The first chat can take a few seconds to be there.
                if missing > (tour.stop == .message ? 160 : 40) { return Onboarding.shared.next(model) }
            }
            try? await Task.sleep(for: .milliseconds(50))
        }
    }
}

/// A card with a tip on one side, `pointer` along it.
private struct Bubble: Shape {
    let side: TourPlacement.Side
    var pointer: CGFloat
    var animatableData: CGFloat { get { pointer } set { pointer = newValue } }

    func path(in rect: CGRect) -> Path {
        let half: CGFloat = 9, tip: CGFloat = 9
        let points: [CGPoint] = switch side {
        case .below: [CGPoint(x: pointer - half, y: 1), CGPoint(x: pointer, y: -tip), CGPoint(x: pointer + half, y: 1)]
        case .above: [CGPoint(x: pointer - half, y: rect.maxY - 1), CGPoint(x: pointer, y: rect.maxY + tip), CGPoint(x: pointer + half, y: rect.maxY - 1)]
        case .right: [CGPoint(x: 1, y: pointer - half), CGPoint(x: -tip, y: pointer), CGPoint(x: 1, y: pointer + half)]
        case .left: [CGPoint(x: rect.maxX - 1, y: pointer - half), CGPoint(x: rect.maxX + tip, y: pointer), CGPoint(x: rect.maxX - 1, y: pointer + half)]
        }
        let triangle = Path { $0.addLines(points); $0.closeSubpath() }
        return Path(roundedRect: rect, cornerRadius: Look.menu, style: .continuous).union(triangle)
    }
}
