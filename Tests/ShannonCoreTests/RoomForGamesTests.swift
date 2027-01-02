import Testing
@testable import ShannonCore

@Suite("Room for a game") struct RoomForGamesTests {
    private func room(_ looks: [(front: Int32?, uses: [Int32: Double])]) -> Int32? {
        var room = RoomForGames()
        for look in looks { room.look(front: look.front) { look.uses[$0] ?? 0 } }
        return room.app
    }

    @Test("a game gets it on the second look, a moment's work doesn't") func begins() {
        #expect(room([(7, [7: 0.5])]) == nil)
        #expect(room([(7, [7: 0.5]), (7, [7: 0.4])]) == 7)
        #expect(room([(7, [7: 0.5]), (7, [7: 0.02]), (7, [7: 0.5])]) == nil)
        #expect(room([(7, [7: 0.1]), (7, [7: 0.1]), (7, [7: 0.1])]) == nil)
    }

    @Test("another app beside it doesn't end it, Shannon does") func lasts() {
        let game: [(front: Int32?, uses: [Int32: Double])] = [(7, [7: 0.5]), (7, [7: 0.5])]
        #expect(room(game + [(8, [7: 0.3, 8: 0.01])]) == 7)
        #expect(room(game + [(nil, [7: 0.5])]) == nil)
    }

    @Test("a loading screen doesn't end it, a game that's gone does") func ends() {
        let game: [(front: Int32?, uses: [Int32: Double])] = [(7, [7: 0.5]), (7, [7: 0.5])]
        #expect(room(game + [(7, [:]), (7, [:]), (7, [7: 0.5]), (7, [:]), (7, [:])]) == 7)
        #expect(room(game + Array(repeating: (front: 8, uses: [:]), count: 4)) == nil)
    }
}
