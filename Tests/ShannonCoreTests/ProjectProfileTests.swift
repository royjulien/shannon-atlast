import Foundation
import Testing
@testable import ShannonCore

struct ProjectProfileTests {
    @Test func deepestFolderWins() {
        let outer = Project(name: "Apps", folder: "/u/apps"), inner = Project(name: "Shannon", folder: "/u/apps/shannon/")
        let all = [outer, inner]
        #expect(Project.holding(folder: "/u/apps/shannon/Sources", in: all)?.name == "Shannon")
        #expect(Project.holding(folder: "/u/apps/shannon", in: all)?.name == "Shannon")
        #expect(Project.holding(folder: "/u/apps/shannon-old", in: all)?.name == "Apps")
        #expect(Project.holding(folder: "/u/other", in: all) == nil)
    }

    /// Projects and tabs saved before profiles existed still load; the new fields survive a round trip.
    @Test func oldLayoutsLoad() throws {
        let old = #"{"id":"6F1B2C3D-4E5F-4A6B-8C7D-0000000A0001","name":"P","folder":"/p","launchers":[],"isCollapsed":false}"#
        var project = try JSONDecoder().decode(Project.self, from: Data(old.utf8))
        #expect(project.browserProfile == nil && project.otherBrowserProfiles == nil)
        project.browserProfile = "shop"
        project.otherBrowserProfiles = ["books"]
        #expect(try JSONDecoder().decode(Project.self, from: JSONEncoder().encode(project)) == project)
        var tab = TerminalTab()
        tab.browserProfile = "me"
        #expect(try JSONDecoder().decode(TerminalTab.self, from: JSONEncoder().encode(tab)).browserProfile == "me")
    }
}
