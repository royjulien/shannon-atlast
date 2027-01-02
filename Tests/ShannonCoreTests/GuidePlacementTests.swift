import CoreGraphics
import Testing
@testable import ShannonCore

@Suite struct GuidePlacementTests {
    let screen = CGRect(x: 0, y: 0, width: 1512, height: 944)
    let size = CGSize(width: 490, height: 150)

    @Test func underTheWindowWhenThereIsRoom() {
        let window = CGRect(x: 300, y: 300, width: 780, height: 600)
        let f = GuidePlacement.frame(for: size, under: window, screen: screen)
        #expect(f.maxY == window.minY - 10)
        #expect(f.minX > window.minX + 200) // beside the page, not the sidebar
        #expect(f.maxX <= window.maxX)
    }

    @Test func overTheBottomEdgeWhenTheWindowFillsTheScreen() {
        let window = CGRect(x: 0, y: 40, width: 900, height: 880)
        let f = GuidePlacement.frame(for: size, under: window, screen: screen)
        #expect(f.minY == window.minY + 14)
    }

    @Test func staysOnScreen() {
        let window = CGRect(x: -200, y: 400, width: 400, height: 500)
        let f = GuidePlacement.frame(for: size, under: window, screen: screen)
        #expect(f.minX >= screen.minX + 8)
    }
}
