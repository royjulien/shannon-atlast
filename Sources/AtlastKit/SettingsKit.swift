import SwiftUI

// What every page of Settings is made of, Shannon's and the browser's alike, so they read as one.

/// A titled box of rows, a hairline between them.
public struct SettingsGroup<Content: View>: View {
    let title: String?
    let footer: String?
    let content: Content

    public init(_ title: String? = nil, footer: String? = nil, @ViewBuilder content: () -> Content) {
        self.title = title; self.footer = footer; self.content = content()
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let title { Text(title).font(.system(size: 13, weight: .semibold)).padding(.leading, 2) }
            VStack(spacing: 0) {
                Group(subviews: content) { rows in
                    ForEach(rows) { row in
                        if row.id != rows.first?.id { Divider().opacity(0.6).padding(.leading, 14) }
                        row.padding(.horizontal, 14).padding(.vertical, 11)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.primary.opacity(0.045)))
            if let footer {
                Text(footer).font(.system(size: 12)).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true).padding(.leading, 2)
            }
        }
    }
}

/// One setting: what it is, what it does, and its control.
public struct SettingsLine<Control: View>: View {
    let title: String
    let detail: String?
    let control: Control

    public init(_ title: String, _ detail: String? = nil, @ViewBuilder control: () -> Control) {
        self.title = title; self.detail = detail; self.control = control()
    }

    public var body: some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 13))
                if let detail {
                    Text(detail).font(.system(size: 12)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 8)
            control
        }
        .frame(minHeight: 22)
    }
}

public extension SettingsLine where Control == EmptyView {
    init(_ title: String, _ detail: String? = nil) { self.init(title, detail) { EmptyView() } }
}

/// A page: its title, what goes beside the title, and its groups, scrolling.
public struct SettingsPage<Accessory: View, Content: View>: View {
    let title: String
    let accessory: Accessory
    let content: Content

    public init(_ title: String, @ViewBuilder accessory: () -> Accessory, @ViewBuilder content: () -> Content) {
        self.title = title; self.accessory = accessory(); self.content = content()
    }

    public var body: some View {
        VStack(spacing: 0) {
            SettingsTitle(title) { accessory }
            ScrollView {
                VStack(alignment: .leading, spacing: 22) { content }
                    .padding(.horizontal, 24)
                    .padding(.bottom, 24)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
}

public extension SettingsPage where Accessory == EmptyView {
    init(_ title: String, @ViewBuilder content: () -> Content) { self.init(title, accessory: { EmptyView() }, content: content) }
}

public struct SettingsTitle<Accessory: View>: View {
    let title: String
    let accessory: Accessory
    public init(_ title: String, @ViewBuilder accessory: () -> Accessory) { self.title = title; self.accessory = accessory() }

    public var body: some View {
        HStack(spacing: 10) {
            Text(title).font(.system(size: 20, weight: .bold))
            Spacer(minLength: 8)
            accessory
        }
        .frame(height: 28)
        .padding(.horizontal, 24)
        .padding(.top, 22)
        .padding(.bottom, 16)
    }
}

public extension Toggle {
    /// The one switch Settings uses.
    func settingsSwitch() -> some View { toggleStyle(.switch).controlSize(.small).labelsHidden() }
}
