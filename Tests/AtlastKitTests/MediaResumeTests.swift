import Foundation
import Testing
@testable import AtlastKit

@MainActor
@Suite struct MediaResumeTests {
    @Test func youTubeStartsWhereYouWere() {
        let url = URL(string: "https://www.youtube.com/watch?v=abc&t=10s&list=x")!
        let resumed = MediaResume.address(url, at: 754)
        let items = URLComponents(url: resumed, resolvingAgainstBaseURL: false)?.queryItems ?? []
        #expect(items.first { $0.name == "t" }?.value == "754s")
        #expect(items.filter { $0.name == "t" }.count == 1)
        #expect(items.first { $0.name == "v" }?.value == "abc")
    }

    @Test func sitesThatRememberAreLeftAlone() {
        #expect(MediaResume.remembersItself(URL(string: "https://www.netflix.com/watch/80100172")))
        #expect(MediaResume.remembersItself(URL(string: "https://netflix.com/watch/1")))
        #expect(!MediaResume.remembersItself(URL(string: "https://notnetflix.com/watch/1")))
        #expect(!MediaResume.remembersItself(URL(string: "https://vimeo.com/123")))
    }

    @Test func onlyYouTubeVideosGetAnAddressChange() {
        #expect(MediaResume.isYouTube(URL(string: "https://youtu.be/abc")!))
        #expect(MediaResume.isYouTube(URL(string: "https://m.youtube.com/watch?v=abc")!))
        #expect(!MediaResume.isYouTube(URL(string: "https://www.youtube.com/feed/subscriptions")!))
        let other = URL(string: "https://vimeo.com/123")!
        #expect(MediaResume.address(other, at: 60) == other)
    }
}
