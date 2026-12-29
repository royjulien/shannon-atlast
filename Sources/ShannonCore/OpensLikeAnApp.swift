import Foundation
import UniformTypeIdentifiers

/// Files that do something when opened, rather than show something: apps, terminal settings that hold a command,
/// shortcuts, links to somewhere else. A click on a file's name in a chat or a terminal can be anyone's text, so
/// these ask first.
public enum OpensLikeAnApp {
    private static let kinds: Set<String> = [
        "app", "command", "tool", "terminal", "term", "itermcolors", "workflow", "wflow", "action", "shortcut", "scpt", "scptd", "applescript",
        "fileloc", "inetloc", "webloc", "url", "afploc", "ftploc", "vncloc", "mailloc", "newsloc", "savedsearch", "library-ms", "desktop",
        "jar", "jnlp", "mobileconfig", "configprofile", "provisionprofile", "prefpane", "saver", "qlgenerator", "mdimporter", "service",
        "plugin", "bundle", "component", "vst", "vst3", "kext", "dext", "systemextension", "osax", "framework", "xpc", "appex", "dylib",
        "docm", "dotm", "xlsm", "xltm", "xlam", "pptm", "potm", "ppsm", "ppam", "xla", "iqy", "slk",
        "exe", "msi", "bat", "cmd", "ps1", "vbs", "hta", "lnk", "reg", "scr", "code-workspace", "sublime-project", "xcodeproj", "xcworkspace", "playground",
    ]
    private static let types: [UTType] = [.application, .executable, .aliasFile, .bundle, .framework, .internetLocation, .symbolicLink]

    /// `path` as it really is: a link to an app is an app.
    public static func check(_ path: String) -> Bool {
        let url = URL(fileURLWithPath: path).resolvingSymlinksInPath()
        return named(url.lastPathComponent)
            || (try? url.resourceValues(forKeys: [.isAliasFileKey]))?.isAliasFile == true
            || (try? url.resourceValues(forKeys: [.contentTypeKey]))?.contentType.map(isKind) == true
    }

    static func named(_ name: String) -> Bool {
        let ext = (name as NSString).pathExtension.lowercased()
        return kinds.contains(ext) || (!ext.isEmpty && UTType(filenameExtension: ext).map(isKind) == true)
    }

    /// The Mac counts JavaScript as a program; opened, it's a text like any other code.
    private static func isKind(_ type: UTType) -> Bool { !type.conforms(to: .sourceCode) && types.contains { type.conforms(to: $0) } }
}
