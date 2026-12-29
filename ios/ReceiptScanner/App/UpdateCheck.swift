import Foundation

/// A newer version of the app that the person can move to.
struct AvailableUpdate: Equatable {
    /// Where "Update" goes: the app's App Store page, or TestFlight for a test build.
    let url: URL
    /// The new version's number when it's known, e.g. "1.1".
    let version: String?
}

/// Finds out, when the app opens, whether a newer version exists.
///
/// An app from the App Store asks Apple's public lookup what the newest version is. A test build
/// from TestFlight can't, because Apple doesn't publish that, so it asks our own server for the
/// newest build that has been announced (scripts/announce-build.sh).
enum UpdateCheck {
    static func find(api: Supabase) async -> AvailableUpdate? {
        #if targetEnvironment(simulator)
        return nil
        #else
        if installedFromTestFlight {
            guard let newest = try? await api.latestAnnouncedBuild(),
                  newest > AppConfig.build,
                  let testFlight = URL(string: "itms-beta://")
            else { return nil }
            return AvailableUpdate(url: testFlight, version: nil)
        }
        return await appStoreUpdate()
        #endif
    }

    /// True for a build installed through TestFlight rather than from the App Store: its receipt
    /// is a sandbox one. Asking StoreKit instead could put up an Apple ID sign-in at launch.
    private static var installedFromTestFlight: Bool {
        Bundle.main.appStoreReceiptURL?.lastPathComponent == "sandboxReceipt"
    }

    private static func appStoreUpdate() async -> AvailableUpdate? {
        guard let bundleID = Bundle.main.bundleIdentifier,
              var address = URLComponents(string: "https://itunes.apple.com/lookup")
        else { return nil }
        var query = [URLQueryItem(name: "bundleId", value: bundleID)]
        // The lookup answers for one country's App Store; without this it's the United States'.
        if let region = Locale.current.region?.identifier {
            query.append(URLQueryItem(name: "country", value: region.lowercased()))
        }
        address.queryItems = query
        guard let url = address.url else { return nil }

        var request = URLRequest(url: url)
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.timeoutInterval = 15
        guard let (data, _) = try? await URLSession.shared.data(for: request) else { return nil }
        return storeUpdate(in: data, installed: AppConfig.version)
    }

    /// Reads Apple's lookup answer. Nil unless the App Store has a newer version than `installed`.
    static func storeUpdate(in data: Data, installed: String) -> AvailableUpdate? {
        struct Lookup: Decodable {
            struct App: Decodable {
                let version: String
                let trackViewUrl: String
            }

            let results: [App]
        }
        guard let app = (try? JSONDecoder().decode(Lookup.self, from: data))?.results.first,
              isNewer(app.version, than: installed),
              let url = URL(string: app.trackViewUrl)
        else { return nil }
        return AvailableUpdate(url: url, version: app.version)
    }

    /// Compares version numbers piece by piece, so 1.10 is newer than 1.9 and 1.0 equals 1.0.0.
    static func isNewer(_ candidate: String, than installed: String) -> Bool {
        let new = pieces(candidate)
        let old = pieces(installed)
        for index in 0..<max(new.count, old.count) {
            let a = index < new.count ? new[index] : 0
            let b = index < old.count ? old[index] : 0
            if a != b { return a > b }
        }
        return false
    }

    private static func pieces(_ version: String) -> [Int] {
        version.split(separator: ".").map { Int($0) ?? 0 }
    }
}
