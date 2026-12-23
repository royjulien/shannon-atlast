import Testing
@testable import ShannonCore

struct WindowStageTests {
    @Test func pagesOpenBesideTheChat() {
        var s = WindowStage()
        s.openPage()
        #expect(s.view == .both && s.onPage)
        s.openPage()
        #expect(s.view == .both)
        var web = WindowStage(.web)
        web.openPage()
        #expect(web.view == .web)
    }

    @Test func aNarrowWindowShowsOneAndRemembersTwo() {
        var s = WindowStage()
        s.resize(width: 900)
        s.openPage()
        #expect(s.view == .web && s.offered == [.chat, .stack, .web])
        s.openChat()
        #expect(s.view == .chat)
        s.resize(width: 1400)
        #expect(s.view == .both)
        s.resize(width: 600)
        s.pick(.both)
        #expect(s.view != .both)
    }

    @Test func stackedIsTheWayBothShowOnceYouPickIt() {
        var s = WindowStage()
        s.pick(.stack)
        #expect(s.view == .stack && !s.onPage && s.showsPage && s.showsChat)
        s.use(.page)
        #expect(s.onPage)
        s.pick(.chat)
        // A page opened from the chat comes up stacked, as you last showed both.
        s.openPage()
        #expect(s.view == .stack && s.onPage)
        // ⌘J puts the chat away and brings it back stacked.
        let hidden = s.toggleChat(hidden: false)
        #expect(s.view == .web)
        _ = s.toggleChat(hidden: hidden)
        #expect(s.view == .stack && !s.onPage)
        // Narrow, stacked still fits.
        s.resize(width: 700)
        #expect(s.view == .stack)
        s.pick(.both)
        #expect(s.view == .stack)
        s.resize(width: 1400)
        s.pick(.both)
        s.pick(.chat)
        s.openPage()
        #expect(s.view == .both)
    }

    @Test func pickingAChatLeavesThePageAndANewOneStaysBesideIt() {
        var s = WindowStage(.web)
        s.openChat()
        #expect(s.view == .chat)
        s = WindowStage(.web)
        s.newChat()
        #expect(s.view == .both && !s.onPage)
    }

    @Test func flipGoesBackAndForthLikeCommandTab() {
        var s = WindowStage()
        // Nothing before yet: the chat goes to the page, and back.
        s.flip(); #expect(s.view == .web)
        s.flip(); #expect(s.view == .chat)
        // Side by side and the chat, back and forth.
        s.pick(.both); s.flip(); #expect(s.view == .chat)
        s.flip(); #expect(s.view == .both)
        // A page Claude opened counts as where you were.
        s.pick(.chat); s.openPage(); #expect(s.view == .both)
        s.flip(); #expect(s.view == .chat)
        // Too narrow for two: the chat and the page.
        s.resize(width: 800)
        s.flip(); #expect(s.view == .web)
        s.flip(); #expect(s.view == .chat)
        // Out of a place, to what was under it.
        s.go(to: .library); s.flip(); #expect(s.place == nil && s.view == .chat)
    }

    @Test func theChatGoesAwayAndComesBackWhereItWas() {
        var s = WindowStage(.both)
        var hidden = s.toggleChat(hidden: false)
        #expect(s.view == .web && hidden)
        hidden = s.toggleChat(hidden: hidden)
        #expect(s.view == .both && !hidden)
        // Hidden on pages by choice, it still is once it's back beside one.
        hidden = s.toggleChat(hidden: true)
        hidden = s.toggleChat(hidden: hidden)
        #expect(s.view == .both && hidden)
        s = WindowStage(.web)
        hidden = s.toggleChat(hidden: false)
        #expect(s.view == .web && hidden)
        hidden = s.toggleChat(hidden: hidden)
        #expect(s.view == .web && !hidden)
        s = WindowStage(.chat)
        #expect(!s.allowsToggleChat && !s.allowsPageCommands)
        #expect(s.toggleChat(hidden: true) && s.view == .chat)
    }

    /// Every order of what can happen, a few steps deep: the rules hold throughout.
    @Test func rulesHoldWhateverHappens() {
        var seen: [WindowStage] = [WindowStage(), WindowStage(.web), WindowStage(.both)], layer = seen
        let events: [(inout WindowStage) -> Void] = [
            { $0.pick(.chat) }, { $0.pick(.both) }, { $0.pick(.stack) }, { $0.pick(.web) }, { $0.flip() }, { $0.openPage() }, { $0.openChat() }, { $0.newChat() },
            { _ = $0.toggleChat(hidden: true) }, { _ = $0.toggleChat(hidden: false) }, { $0.use(.page) }, { $0.use(.chat) },
            { $0.resize(width: 700) }, { $0.resize(width: 1500) },
        ]
        while !layer.isEmpty {
            var next: [WindowStage] = []
            for stage in layer {
                for event in events {
                    var s = stage
                    event(&s)
                    #expect(!(s.narrow && s.view == .both))
                    #expect(s.showsPage || s.showsChat)
                    #expect(s.offered.contains(s.view))
                    #expect(!s.onPage || s.showsPage)
                    var page = s; page.openPage(); #expect(page.showsPage && page.onPage)
                    var chat = s; chat.openChat(); #expect(chat.showsChat && !chat.onPage)
                    var new = s; new.newChat(); #expect(new.showsChat && !new.onPage)
                    if !seen.contains(s) { seen.append(s); next.append(s) }
                }
            }
            layer = next
        }
        #expect(seen.count < 120)
    }

    @Test func mostUrgentFirst() {
        #expect(AttentionKind.pick(question: true, waiting: true, working: true, done: true) == .question)
        #expect(AttentionKind.pick(question: false, waiting: true, working: true, done: true) == .waiting)
        #expect(AttentionKind.pick(question: false, waiting: false, working: true, done: true) == .working)
        #expect(AttentionKind.pick(question: false, waiting: false, working: false, done: true) == .done)
        #expect(AttentionKind.pick(question: false, waiting: false, working: false, done: false) == .nothing)
    }

    @Test func windowsGoRound() {
        let windows = [1, 2, 3]
        #expect(WindowCycle.next(after: 1, in: windows) == 2)
        #expect(WindowCycle.next(after: 2, in: windows) == 3)
        #expect(WindowCycle.next(after: 3, in: windows) == 1)
        #expect(WindowCycle.next(after: 1, in: windows, backward: true) == 3)
        #expect(WindowCycle.next(after: 1, in: [1]) == nil)
        #expect(WindowCycle.next(after: nil, in: [1]) == 1)
        #expect(WindowCycle.next(after: 9, in: windows) == 1)
    }
}
