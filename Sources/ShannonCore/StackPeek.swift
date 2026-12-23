import Foundation

/// The Stacked view's sizes: how much of each card shows beside the other, kept as shares of the width so they
/// follow the window's.
public enum StackPeek {
    /// A twentieth of the width, until you drag an edge.
    public static let usual = 0.05
    /// What always shows of the card underneath, to go to it by.
    public static let least: CGFloat = 36
    /// The strip along the top card's edge that's for dragging, not for bringing the other card up.
    public static let grip: CGFloat = 10
    /// The narrowest each card gets.
    static let leastChat: CGFloat = 340, leastPage: CGFloat = 400
    /// The cards always overlap by this much, so nothing shows between them.
    static let overlap: CGFloat = 40

    /// What shows of the chat (at the left, under the page) and of the page (at the right, under the chat), in points.
    public static func points(chat: Double, page: Double, total: CGFloat) -> (chat: CGFloat, page: CGFloat) {
        let page = clamp((total * page).rounded(), most: total - leastChat)
        let chat = clamp((total * chat).rounded(), most: min(total - leastPage, total - page - overlap))
        return (chat, page)
    }

    /// The shares once the top card's edge is dragged to `x`: only that card's width changes.
    public static func dragged(to x: CGFloat, pageOnTop: Bool, chat: Double, page: Double, total: CGFloat) -> (chat: Double, page: Double) {
        guard total > 0 else { return (chat, page) }
        let now = points(chat: chat, page: page, total: total)
        if pageOnTop { return (Double(clamp(x, most: min(total - leastPage, total - now.page - overlap)) / total), page) }
        return (chat, Double(clamp(total - x, most: min(total - leastChat, total - now.chat - overlap)) / total))
    }

    private static func clamp(_ value: CGFloat, most: CGFloat) -> CGFloat { max(least, min(value, most)) }
}
