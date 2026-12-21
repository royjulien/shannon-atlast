import WebKit

extension Atlast {
    /// Tracking prevention stays on, as in Safari: claude.ai's artifacts need it to reach their own sign-in
    /// from inside the page (turning it off left them saying "Couldn't load artifact").
    static func signInsLikeChrome(_ store: WKWebsiteDataStore) {}

    /// The fixes Safari applies to sites it knows need them (Google's sign-in among them).
    static func siteFixes(_ preferences: WKPreferences) {
        if preferences.responds(to: NSSelectorFromString("_setNeedsSiteSpecificQuirks:")) {
            preferences.setValue(true, forKey: "needsSiteSpecificQuirks")
        }
    }
}
