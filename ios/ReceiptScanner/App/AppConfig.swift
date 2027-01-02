import Foundation

/// Build-time settings. The Supabase values come from Config.xcconfig through Info.plist.
enum AppConfig {
    /// e.g. https://abcd1234.supabase.co, or nil when Config.xcconfig hasn't been filled in.
    static let supabaseURL: URL? = {
        guard let host = value("SupabaseHost"), !host.contains("YOUR") else { return nil }
        return URL(string: "https://\(host)")
    }()

    static let supabaseAnonKey: String? = {
        guard let key = value("SupabaseAnonKey"), !key.contains("YOUR") else { return nil }
        return key
    }()

    /// The pages in docs/, served by GitHub Pages. The App Store listing gives the same addresses.
    static let privacyPolicyURL = URL(string: "https://kylediaslobo.github.io/ReceiptScanner/privacy.html")
    static let supportURL = URL(string: "https://kylediaslobo.github.io/ReceiptScanner/")
    /// Apple's standard licence agreement, which is the app's terms of use.
    static let termsURL = URL(string: "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/")

    static let version = value("CFBundleShortVersionString") ?? "1.0"

    /// The build number. For a TestFlight upload it's the run number of the workflow that made it.
    static let build = Int(value("CFBundleVersion") ?? "") ?? 0

    private static func value(_ key: String) -> String? {
        guard let text = Bundle.main.object(forInfoDictionaryKey: key) as? String else { return nil }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}
