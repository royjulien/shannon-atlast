import Foundation
import Testing
@testable import AtlastKit

@MainActor @Suite struct AddressShownTests {
    @Test func sites() {
        #expect(AddressPill.shown(URL(string: "https://www.example.com/")!) == "example.com")
        #expect(AddressPill.shown(URL(string: "https://example.com/a/b?q=1")!) == "example.com/a/b")
    }

    @Test func localServerKeepsItsPort() {
        #expect(AddressPill.shown(URL(string: "http://localhost:5173/app")!) == "localhost:5173/app")
        #expect(AddressPill.shown(URL(string: "http://127.0.0.1:8080/")!) == "127.0.0.1:8080")
    }

    @Test func fileOnThisMac() {
        let home = NSHomeDirectory()
        #expect(AddressPill.shown(URL(fileURLWithPath: home + "/Documents/my page.html")) == "~/Documents/my page.html")
        #expect(AddressPill.shown(URL(fileURLWithPath: "/tmp/page.html")) == "/tmp/page.html")
    }

    @Test func otherSchemes() {
        #expect(AddressPill.shown(URL(string: "about:blank")!) == "about:blank")
    }
}
