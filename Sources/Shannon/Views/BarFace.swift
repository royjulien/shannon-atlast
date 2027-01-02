import SwiftUI
import AtlastKit
import ShannonCore

/// Shannon's circle at the top of the Mac: gray, or how many chats work, or what one of them asks or has done.
struct BarFace: View {
    /// On the Mac's own bar, or at the end of a full screen window's top row.
    enum Place { case menuBar, window }
    let model: AppModel
    let place: Place
    var fit: (CGFloat) -> Void = { _ in }

    var body: some View {
        let news = model.news, face = news.face, words = face.telling == nil ? nil : news.words
        let picture: CGFloat = place == .menuBar ? 20 : 24, pictures = !face.profiles.isEmpty, texts = words != nil || face.count != nil
        HStack(spacing: 7) {
            if pictures {
                HStack(spacing: -4) {
                    ForEach(face.profiles, id: \.self) { RingPicture(profile: $0, ring: face.ring.mode, size: picture) }
                }
                .background(alignment: .leading) { if face.pulses { Halo(mode: face.ring.mode, reach: 1.45).frame(width: picture, height: picture) } }
            } else {
                VoiceRing(mode: face.ring.mode).frame(width: 15, height: 15)
                    .background { if face.pulses { Halo(mode: face.ring.mode) } }
            }
            if let words {
                Text(words).lineLimit(1).truncationMode(.tail).frame(maxWidth: 270).fixedSize(horizontal: true, vertical: false)
            } else if let count = face.count {
                Text("\(count)").monospacedDigit()
            }
        }
        .font(Look.bodyStrong)
        .foregroundStyle(.look(Look.text))
        .padding(.leading, pictures ? (place == .menuBar ? 1 : 4) : place == .menuBar ? 5 : 9)
        .padding(.trailing, texts ? 10 : pictures ? (place == .menuBar ? 1 : 4) : place == .menuBar ? 5 : 9)
        .frame(height: place == .menuBar ? 22 : Look.button)
        .background(Capsule().fill(.look(face.ring == .needsYou ? Look.needsBox : Look.raised)).opacity(face.ring == .needsYou || place == .window ? 1 : 0))
        .padding(.horizontal, place == .menuBar ? 3 : 0)
        .fixedSize()
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { fit($0) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Self.spoken(model))
    }

    static func spoken(_ model: AppModel) -> String {
        let news = model.news, face = news.face
        if let telling = face.telling { return "Shannon: \(telling.asking ? "a chat asks" : "a chat is done"), \(news.words ?? "")" }
        switch face.ring {
        case .needsYou: let asks = news.chats.count { $0.state == .asking }; return "Shannon: \(asks) \(asks == 1 ? "chat needs" : "chats need") you"
        case .working: return "Shannon: \(face.count ?? 0) working"
        case .quiet, .done: return "Shannon"
        }
    }
}

/// In a window that fills the screen: the same, in its top row.
struct BarCapsule: View {
    let windowID: UUID
    let model: AppModel
    @State private var place = CGRect.zero

    var body: some View {
        if model.news.full.contains(windowID) {
            Button {
                guard let window = model.nsWindow(windowID) else { return }
                MenuBarCircle.shared.toggle(from: window.convertToScreen(NSRect(x: place.minX, y: window.frame.height - place.maxY, width: place.width, height: place.height)))
            } label: { BarFace(model: model, place: .window).contentShape(.capsule) }
                .buttonStyle(.pointer)
                .help("What your chats are doing")
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { place = $0 }
        }
    }
}

extension BarNews.Face.Ring {
    var mode: VoiceRing.Mode { switch self { case .quiet: .quiet; case .working: .working; case .needsYou: .needsYou; case .done: .done } }
}

extension BarNews.State {
    var mode: VoiceRing.Mode { switch self { case .asking: .needsYou; case .done: .done; case .working: .working } }
}

/// A profile's picture, with how its chats are doing round it.
struct RingPicture: View {
    let profile: String
    let ring: VoiceRing.Mode?
    let size: CGFloat

    var body: some View {
        ZStack {
            if let ring { VoiceRing(mode: ring, hollow: true) }
            AtlastHost.profileBadge(profile, size: (size * (ring == nil ? 0.86 : 0.62)).rounded())
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// At the foot of the sidebar: the other profiles you have open, and how their chats are doing. A click goes there;
/// resting on one shows what they ask, to answer from here.
struct OtherProfiles: View {
    @Environment(\.interfaceScale) private var scale
    let windowID: UUID
    let model: AppModel

    static let most = 4

    /// What asks first, then what's done, then what works.
    static func shown(_ model: AppModel, besides windowID: UUID) -> [NewsWatch.Neighbor] {
        let mine = model.atlast(windowID).homeProfileID
        let others = model.news.neighbors.filter { $0.id != mine }
        guard others.count > most else { return others }
        // The same order each time, whoever they are: only which ones show depends on what they do.
        let first = Set([BarNews.State.asking, .done, .working, nil].flatMap { state in others.filter { $0.state == state } }.prefix(most).map(\.id))
        return others.filter { first.contains($0.id) }
    }

    var body: some View {
        let others = Self.shown(model, besides: windowID)
        VStack(spacing: 0) {
            if !others.isEmpty {
                SidebarHeading(title: "Other profiles", compact: true)
                ForEach(others) { ProfileRow(windowID: windowID, neighbor: $0, model: model) }
            }
        }
        .padding(.bottom, others.isEmpty ? 0 : 6)
        .animation(.snappy(duration: 0.22), value: others.map(\.id))
    }

    static func words(_ state: BarNews.State) -> String { switch state { case .asking: "needs you"; case .done: "done"; case .working: "working" } }

    private struct ProfileRow: View {
        @Environment(\.interfaceScale) private var scale
        let windowID: UUID
        let neighbor: NewsWatch.Neighbor
        let model: AppModel
        @State private var hovering = false

        var body: some View {
            let name = AtlastHost.profileName(neighbor.id) ?? model.atlast(neighbor.window).homeProfileName
            Button { ProfilePeek.shared.pressed(); model.go(to: neighbor) } label: {
                HStack(spacing: 8 * scale) {
                    NeighborPicture(neighbor: neighbor, size: 24 * scale)
                    Text(name).font(.system(size: 13 * scale)).foregroundStyle(.look(Look.text)).lineLimit(1)
                    Spacer(minLength: 4)
                    if let state = neighbor.state {
                        Text(OtherProfiles.words(state)).font(.system(size: 12 * scale)).foregroundStyle(state == .working ? .look(Look.muted) : state.mode.ink()).fixedSize()
                    }
                }
                .padding(.leading, 3).padding(.trailing, 8)
                .frame(height: 34 * scale)
                .lookRow(selected: false, hovering: hovering, onWindow: true)
                .contentShape(.rect)
            }
            .buttonStyle(.pointer)
            .onHover { hovering = $0 }
            .modifier(PeeksAtProfile(neighbor: neighbor, name: name, windowID: windowID, model: model, margin: 8))
        }
    }
}

/// Its picture, in the ring that says how its chats are doing. A question you haven't looked at yet pulses, as the circle
/// at the top of the Mac does.
private struct NeighborPicture: View {
    let neighbor: NewsWatch.Neighbor
    let size: CGFloat
    var body: some View {
        RingPicture(profile: neighbor.id, ring: neighbor.state?.mode, size: size)
            .background { if neighbor.isNew { Halo(mode: .needsYou, reach: 1.45).frame(width: size, height: size) } }
    }
}

/// The folded sidebar's version, and the top row's in a window without one: the pictures of those with something to say.
struct OtherProfileTiles: View {
    let windowID: UUID
    let model: AppModel
    var box: CGFloat = 36
    /// In the top row, not the sidebar.
    var onTop = false

    var body: some View {
        ForEach(OtherProfiles.shown(model, besides: windowID).filter { $0.state != nil }) { neighbor in
            let name = AtlastHost.profileName(neighbor.id) ?? ""
            Button { ProfilePeek.shared.pressed(); model.go(to: neighbor) } label: {
                NeighborPicture(neighbor: neighbor, size: box < 32 ? 24 : 28).frame(width: box, height: box).contentShape(.rect)
            }
            .buttonStyle(.pointer)
            .modifier(PeeksAtProfile(neighbor: neighbor, name: name, windowID: windowID, model: model, under: onTop, margin: (ProjectRail.width - box) / 2))
        }
    }
}
