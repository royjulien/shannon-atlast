import Foundation
import Testing
@testable import AtlastKit

@MainActor struct SignInPageTests {
    @Test func onlyClaudesSignInPagesAreClosed() {
        let yes = ["https://claude.ai/oauth/authorize?x=1", "https://claude.com/cai/oauth/authorize", "http://localhost:50856/callback?code=1", "https://platform.claude.com/oauth/code/success"]
        let no = ["https://claude.ai/chat/1", "http://localhost:3000/", "https://notclaude.ai/oauth/x", "https://accounts.google.com/o/oauth2/auth"]
        for url in yes { #expect(AtlastHost.isSignInPage(URL(string: url)), "\(url)") }
        for url in no { #expect(!AtlastHost.isSignInPage(URL(string: url)), "\(url)") }
    }
}
