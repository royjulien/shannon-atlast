import SwiftUI

/// A named, coloured set of tabs. Its tabs always sit together in the profile's tab list.
struct TabGroup: Codable, Identifiable, Equatable {
    let id: String
    var name: String
    /// ARGB
    var color: UInt32
    /// Folded to its label in the top bar.
    var collapsed = false

    var tint: Color { Color(argb: color) }
    func title(count: Int) -> String { name.isEmpty ? (count == 1 ? "1 tab" : "\(count) tabs") : name }

    enum Palette {
        static let all: [UInt32] = [
            0xFF0A84FF, 0xFFFF453A, 0xFFFF9F0A, 0xFFFFD60A, 0xFF30D158,
            0xFF40C8E0, 0xFFBF5AF2, 0xFFFF375F, 0xFF8E8E93,
        ]
    }

    /// Text that reads on the group's colour: dark on yellow and cyan, white on the rest.
    var ink: Color {
        let r = Double((color >> 16) & 0xFF), g = Double((color >> 8) & 0xFF), b = Double(color & 0xFF)
        return (0.299 * r + 0.587 * g + 0.114 * b) / 255 > 0.68 ? .black.opacity(0.8) : .white
    }
}

struct GroupEditRequest: Identifiable {
    let id = UUID()
    /// The group to edit; nil makes a new one.
    var groupID: String?
    /// The tab a new group starts with.
    var tabID: BrowserTab.ID?
}

/// An item of the top bar: a group's label, or a tab (a folded group's tabs aren't shown).
enum TopItem: Identifiable {
    case label(TabGroup, count: Int)
    case tab(BrowserTab)

    var id: String {
        switch self {
        case .label(let group, _): "g-\(group.id)"
        case .tab(let tab): "t-\(tab.id)"
        }
    }
}

extension Browser {
    func group(_ id: String?, in profile: Profile? = nil) -> TabGroup? {
        guard let id else { return nil }
        return (profile ?? currentProfile).groups.first { $0.id == id }
    }

    func members(of groupID: String, in profile: Profile? = nil) -> [BrowserTab] {
        (profile ?? currentProfile).tabs.filter { $0.groupID == groupID }
    }

    func topItems(_ profile: Profile) -> [TopItem] {
        var items: [TopItem] = []
        var seen = Set<String>()
        for tab in profile.tabs where !tab.pinned {
            guard let id = tab.groupID, let group = group(id, in: profile) else {
                items.append(.tab(tab))
                continue
            }
            if seen.insert(id).inserted { items.append(.label(group, count: members(of: id, in: profile).count)) }
            // In hand, it's folded into its label.
            if !group.collapsed, tabDrag?.holds("g-\(id)") != true { items.append(.tab(tab)) }
        }
        return items
    }

    // MARK: Changing groups

    @discardableResult
    func createGroup(name: String, color: UInt32, with tab: BrowserTab?) -> TabGroup {
        let group = TabGroup(id: UUID().uuidString.prefix(8).lowercased(), name: name, color: color)
        currentProfile.groups.append(group)
        if let tab { add(tab, to: group.id) } else { save(currentProfile) }
        return group
    }

    func updateGroup(_ id: String, name: String, color: UInt32) {
        let profile = currentProfile
        guard let index = profile.groups.firstIndex(where: { $0.id == id }) else { return }
        profile.groups[index].name = name
        profile.groups[index].color = color
        save(profile)
    }

    func toggleCollapsed(_ id: String) {
        let profile = currentProfile
        guard let index = profile.groups.firstIndex(where: { $0.id == id }) else { return }
        withAnimation(.snappy(duration: 0.25)) { profile.groups[index].collapsed.toggle() }
        save(profile)
    }

    /// Puts a tab in a group, moving it next to the group's other tabs.
    func add(_ tab: BrowserTab, to groupID: String) {
        let profile = currentProfile
        guard tab.groupID != groupID, let from = profile.tabs.firstIndex(where: { $0.id == tab.id }) else { return }
        withAnimation(.snappy(duration: 0.22)) {
            tab.pinned = false
            profile.tabs.remove(at: from)
            if let last = profile.tabs.lastIndex(where: { $0.groupID == groupID }) {
                profile.tabs.insert(tab, at: last + 1)
            } else {
                profile.tabs.insert(tab, at: from)
            }
            tab.groupID = groupID
            keepPinsFirst(profile)
        }
        save(profile)
    }

    /// Takes a tab out of its group; it lands just after the group.
    func removeFromGroup(_ tab: BrowserTab) {
        let profile = currentProfile
        guard let groupID = tab.groupID, let from = profile.tabs.firstIndex(where: { $0.id == tab.id }) else { return }
        withAnimation(.snappy(duration: 0.22)) {
            profile.tabs.remove(at: from)
            let last = profile.tabs.lastIndex { $0.groupID == groupID }
            profile.tabs.insert(tab, at: last.map { $0 + 1 } ?? from)
            tab.groupID = nil
        }
        save(profile)
    }

    /// Keeps the tabs where they are and drops the group.
    func ungroup(_ id: String) {
        let profile = currentProfile
        withAnimation(.snappy(duration: 0.22)) {
            for tab in profile.tabs where tab.groupID == id { tab.groupID = nil }
        }
        save(profile)
    }

    func closeGroup(_ id: String) {
        for tab in members(of: id) { close(tab, in: currentProfile) }
    }

    func newTab(inGroup id: String) {
        guard let last = members(of: id).last else { return }
        newTab(after: last)
    }

    // MARK: Placing (after a drag; each index is the tab's place in its new list)

    /// Pinned tabs always come first.
    func keepPinsFirst(_ profile: Profile) {
        let pins = profile.tabs.filter(\.pinned)
        guard !profile.tabs.prefix(pins.count).allSatisfy(\.pinned) else { return }
        profile.tabs = pins + profile.tabs.filter { !$0.pinned }
    }

    func pin(_ tab: BrowserTab) {
        placePinned(tab, at: currentProfile.tabs.filter(\.pinned).count)
    }

    func unpin(_ tab: BrowserTab) {
        let profile = currentProfile
        tab.pinned = false
        // Lands first among the other tabs, just after the pinned ones.
        profile.tabs = profile.tabs.filter { $0.pinned && $0.id != tab.id } + [tab] + profile.tabs.filter { !$0.pinned && $0.id != tab.id }
        save(profile)
    }

    func placePinned(_ tab: BrowserTab, at index: Int) {
        let profile = currentProfile
        tab.pinned = true
        tab.groupID = nil
        var pins = profile.tabs.filter { $0.pinned && $0.id != tab.id }
        pins.insert(tab, at: min(max(index, 0), pins.count))
        profile.tabs = pins + profile.tabs.filter { !$0.pinned }
        save(profile)
    }

    /// Puts a tab at a place along the top bar. Among a group's tabs (or just after its label) it joins
    /// that group; outside its group it leaves it.
    func placeTop(_ tab: BrowserTab, at index: Int) {
        let profile = currentProfile
        let wasPinned = tab.pinned
        tab.pinned = false
        var items = topItems(profile).filter { $0.id != "t-\(tab.id)" }
        let place = min(max(index, 0), items.count)
        items.insert(.tab(tab), at: place)
        let before = place > 0 ? items[place - 1] : nil
        let after = place + 1 < items.count ? items[place + 1] : nil

        var joins: String?
        switch (before, after) {
        case (.label(let group, _)?, _) where !group.collapsed:
            joins = group.id
        case (.tab(let previous)?, .tab(let next)?) where previous.groupID != nil && previous.groupID == next.groupID:
            joins = previous.groupID
        case (.tab(let previous)?, _) where !wasPinned && previous.groupID != nil && previous.groupID == tab.groupID:
            joins = tab.groupID
        default:
            joins = nil
        }

        // In the full list it goes before whatever follows it in the bar.
        var anchor: BrowserTab?
        for item in items[(place + 1)...] {
            switch item {
            case .tab(let next): anchor = next
            case .label(let group, _): anchor = members(of: group.id, in: profile).first
            }
            if anchor != nil { break }
        }
        var tabs = profile.tabs.filter { $0.id != tab.id }
        let at = anchor.flatMap { anchor in tabs.firstIndex { $0.id == anchor.id } } ?? tabs.count
        tabs.insert(tab, at: at)
        tab.groupID = joins
        profile.tabs = tabs
        keepPinsFirst(profile)
        save(profile)
    }

    /// Puts a whole group at a place along the top bar, counted without it.
    func placeGroup(_ id: String, at index: Int) {
        let profile = currentProfile, moving = members(of: id)
        guard !moving.isEmpty else { return }
        let others = topItems(profile).filter { !$0.isIn(id) }
        var place = min(max(index, 0), others.count)
        while TopItem.insideGroups(others).contains(place) { place += 1 }
        var tabs = profile.tabs.filter { $0.groupID != id }
        let next: BrowserTab? = place < others.count ? {
            switch others[place] {
            case .tab(let tab): tab
            case .label(let group, _): members(of: group.id).first
            }
        }() : nil
        tabs.insert(contentsOf: moving, at: next.flatMap { next in tabs.firstIndex { $0 === next } } ?? tabs.count)
        profile.tabs = tabs
        keepPinsFirst(profile)
        save(profile)
    }
}

@MainActor extension TopItem {
    func isIn(_ group: String) -> Bool {
        switch self {
        case .label(let label, _): label.id == group
        case .tab(let tab): tab.groupID == group
        }
    }

    /// The places between the tabs of an open group, or right after its label: a group doesn't go into another.
    static func insideGroups(_ items: [TopItem]) -> Set<Int> {
        Set(items.indices.filter { place in
            guard place > 0, case .tab(let next) = items[place], let id = next.groupID else { return false }
            return items[place - 1].isIn(id)
        })
    }
}

// MARK: Views

/// The actions on a group, in its right-click menus and the flyout's menu.
struct GroupMenu: View {
    let group: TabGroup
    @Environment(Browser.self) private var browser

    var body: some View {
        Button("New Tab in Group") { browser.newTab(inGroup: group.id) }
        Button("Edit Group…") { browser.groupEditor = GroupEditRequest(groupID: group.id) }
        Button(group.collapsed ? "Expand Group" : "Collapse Group") { browser.toggleCollapsed(group.id) }
        if browser.canMoveToNewWindow(group) { Button("Move Group to New Window") { browser.moveToNewWindow(group) } }
        OtherWindowMenu(what: "Group") { browser.moveToWindow(group, $0) }
        Divider()
        Button("Ungroup") { browser.ungroup(group.id) }
        Button("Close Group") { browser.closeGroup(group.id) }
    }
}

/// A group's name on its color; folded, with how many tabs are in it.
struct GroupChip: View {
    let group: TabGroup
    let count: Int
    let folded: Bool

    var body: some View {
        HStack(spacing: 6) {
            Text(group.title(count: count)).font(Look.labelStrong).lineLimit(1)
            if folded, !group.name.isEmpty {
                Text("\(count)").font(Look.labelStrong.monospacedDigit()).frame(minWidth: 20, minHeight: 16)
                    .background(Capsule().fill(group.ink.opacity(0.2)))
            }
        }
        .foregroundStyle(group.ink)
        .padding(.horizontal, 9)
        .frame(maxWidth: .infinity)
        .frame(height: 24)
        .background(RoundedRectangle(cornerRadius: Look.small, style: .continuous).fill(group.tint))
    }
}

/// A group's label in the row; click to fold or unfold its tabs, drag to move them all.
struct GroupLabel: View {
    let group: TabGroup
    let count: Int
    let height: CGFloat
    @Environment(Browser.self) private var browser

    private static let font = NSFont.systemFont(ofSize: 12, weight: .semibold)

    /// As wide as its name, up to a point; folded, with how many tabs are in it.
    static func width(_ group: TabGroup, _ count: Int, folded: Bool) -> CGFloat {
        let name = (group.title(count: count) as NSString).size(withAttributes: [.font: font]).width
        return min(name.rounded(.up), 130) + 18 + (folded && !group.name.isEmpty ? 26 : 0) + 4
    }

    var body: some View {
        GroupChip(group: group, count: count, folded: group.collapsed)
            .padding(.horizontal, 2)
            .frame(height: height)
        .contentShape(.rect)
        .onTapGesture { browser.toggleCollapsed(group.id) }
        .contextMenu { GroupMenu(group: group) }
        .help(group.collapsed ? "Show this group's \(count == 1 ? "tab" : "\(count) tabs")" : "Fold this group")
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Group \(group.title(count: count))" + (group.collapsed ? ", folded" : ""))
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { browser.toggleCollapsed(group.id) }
        .draggable(.group(group.id))
    }
}

/// Naming and colouring a group, new or existing.
struct GroupEditorSheet: View {
    let request: GroupEditRequest
    @Environment(Browser.self) private var browser
    let close: () -> Void
    @State private var name = ""
    @State private var color = TabGroup.Palette.all[0]
    @FocusState private var nameFocused: Bool

    private var group: TabGroup? { browser.group(request.groupID) }

    var body: some View {
        DialogFrame(group == nil ? "New tab group" : "Edit group", width: 440, close: close) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Name").font(Look.body).foregroundStyle(.look(Look.muted))
                LookField("Research, Shopping, Client…", text: $name, focus: $nameFocused, submit: save)
                Text("Without a name the group shows its number of tabs.").font(Look.label).foregroundStyle(.look(Look.muted))
            }
            ColorRow(colors: TabGroup.Palette.all, picked: $color)
        } buttons: {
            Button("Cancel", action: close).buttonStyle(.look)
            Button(group == nil ? "Create group" : "Save", action: save).buttonStyle(.look(.main))
        }
        .onAppear {
            if let group {
                name = group.name
                color = group.color
            } else {
                let used = Set(browser.currentProfile.groups.map(\.color))
                color = TabGroup.Palette.all.first { !used.contains($0) } ?? TabGroup.Palette.all[0]
            }
            nameFocused = true
        }
    }

    private func save() {
        let name = name.trimmingCharacters(in: .whitespaces)
        if let group {
            browser.updateGroup(group.id, name: name, color: color)
        } else {
            let tab = browser.currentProfile.tabs.first { $0.id == request.tabID }
            browser.createGroup(name: name, color: color, with: tab)
        }
        close()
    }
}
