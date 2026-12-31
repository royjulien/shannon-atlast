import SwiftUI

/// Side by side, and on to the next row where there's no more room.
struct Wrap: Layout {
    var spacing: CGFloat = 8

    private func rows(_ width: CGFloat, _ views: Subviews) -> [(views: [Int], height: CGFloat)] {
        var rows: [(views: [Int], height: CGFloat)] = [], x: CGFloat = 0
        for i in views.indices {
            let size = views[i].sizeThatFits(.init(width: width, height: nil))
            if let last = rows.indices.last, x + spacing + size.width <= width {
                rows[last].views.append(i)
                rows[last].height = max(rows[last].height, size.height)
                x += spacing + size.width
            } else {
                rows.append(([i], size.height))
                x = size.width
            }
        }
        return rows
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 340, rows = rows(width, subviews)
        return CGSize(width: width, height: rows.map(\.height).reduce(0, +) + spacing * CGFloat(max(0, rows.count - 1)))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in rows(bounds.width, subviews) {
            var x = bounds.minX
            for i in row.views {
                let size = subviews[i].sizeThatFits(.init(width: bounds.width, height: nil))
                subviews[i].place(at: CGPoint(x: x, y: y), proposal: .init(size))
                x += size.width + spacing
            }
            y += row.height + spacing
        }
    }
}
