import Foundation
import Testing
@testable import AtlastKit

@MainActor struct SignInPageTests {
    @Test func onlySignInPagesAreClosed() {
        let yes = ["https://claude.ai/oauth/authorize?x=1", "https://claude.com/cai/oauth/authorize", "http://localhost:50856/callback?code=1", "https://platform.claude.com/oauth/code/success",
                   "https://auth.openai.com/oauth/authorize?x=1", "http://localhost:1455/success?id=1", "http://localhost:1455/auth/callback?code=1", "https://accounts.x.ai/sign-in"]
        let no = ["https://claude.ai/chat/1", "http://localhost:3000/", "http://localhost:3000/stand-in/1", "https://notclaude.ai/oauth/x", "https://accounts.google.com/o/oauth2/auth", "https://chatgpt.com/", "https://x.ai/", "http://localhost:8080/success-stories"]
        for url in yes { #expect(AtlastHost.isSignInPage(URL(string: url)), "\(url)") }
        for url in no { #expect(!AtlastHost.isSignInPage(URL(string: url)), "\(url)") }
    }
}
