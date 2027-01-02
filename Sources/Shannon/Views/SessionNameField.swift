import ShannonCore
import SwiftUI

/// A session's name while you change it, in the strip and in the sidebar: Return or a click elsewhere keeps it,
/// Escape leaves it as it was.
struct SessionNameField: View {
    @Environment(\.interfaceScale) private var scale
    let prompt: String
    let tab: TerminalTab
    let model: AppModel
    @State private var name: String
    @FocusState private var typing: Bool

    init(prompt: String, tab: TerminalTab, model: AppModel) {
        (self.prompt, self.tab, self.model) = (prompt, tab, model)
        _name = State(initialValue: tab.customTitle ?? tab.displayTitle)
    }

    var body: some View {
        TextField(prompt, text: $name)
            .textFieldStyle(.plain).font(Theme.ui(13 * scale))
            .focused($typing)
            .onSubmit(keep)
            .onExitCommand { model.renamingTabID = nil }
            .onChange(of: typing) { had, has in if had, !has { keep() } }
            .task { typing = true } // once it's in the window
    }

    /// Escape takes the field away too, and by then it's no longer being renamed.
    private func keep() {
        guard model.renamingTabID == tab.id else { return }
        // The name it had by itself: it goes on having it, whatever that becomes.
        model.rename(tab: tab.id, to: name == tab.autoTitle ? nil : name)
        model.renamingTabID = nil
    }
}
