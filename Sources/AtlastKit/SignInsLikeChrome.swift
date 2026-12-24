import WebKit

extension Atlast {
    /// The fixes Safari applies to sites it knows need them (Google's sign-in among them).
    static func siteFixes(_ preferences: WKPreferences) { preferences.setPrivate("needsSiteSpecificQuirks", true) }
}
