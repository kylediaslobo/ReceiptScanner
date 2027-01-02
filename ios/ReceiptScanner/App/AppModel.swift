import SwiftUI
import UIKit

/// The three ways into the review screen.
enum ReviewInput: Identifiable {
    /// A fresh photo to upload, then read.
    case capture(UIImage)
    /// A photo already in storage (from "Recent photos") to read again.
    case stored(path: String)
    /// An existing receipt to edit.
    case edit(id: String)

    var id: String {
        switch self {
        case .capture: return "capture"
        case .stored(let path): return "stored-\(path)"
        case .edit(let id): return "edit-\(id)"
        }
    }
}

/// Screens pushed onto the navigation stack from the receipts list.
enum Route: Hashable {
    case detail(id: String)
    case settings
    case recentPhotos
}

/// App-wide state: who is signed in, their name for the form, and what is being reviewed.
@MainActor
final class AppModel: ObservableObject {
    enum Phase {
        /// Config.xcconfig has no Supabase project in it.
        case notConfigured
        case signedOut
        case signedIn
    }

    @Published private(set) var phase: Phase
    @Published private(set) var email: String
    /// The claimant's name, kept on the device for each account that signs in on it. It goes in
    /// the form's "Name" box and starts off each receipt's "Names" column.
    @Published private(set) var fullName: String
    /// What a new receipt's Names starts with: the first of the claimant's names. Surnames
    /// aren't needed there, though one can be typed.
    var firstName: String {
        fullName.split(separator: " ").first.map(String.init) ?? ""
    }

    /// The currency amounts are shown in, kept on the device.
    @Published private(set) var currency: Currency
    /// Non-nil while the review screen is open.
    @Published var review: ReviewInput?
    /// Goes up whenever receipts are saved or deleted, so lists know to reload.
    @Published private(set) var dataVersion = 0
    /// Non-nil while the "Update available" notice is showing.
    @Published private(set) var update: AvailableUpdate?
    /// True while the plan screen is open.
    @Published var showPlan = false

    /// Set by "Later", so the notice stays away until the app is next opened from scratch.
    private var updateDismissed = false
    private var lastUpdateCheck = Date.distantPast

    let api: Supabase
    /// The paid yearly plan. The app opens only for an account that has it or has free access.
    let plan: PlanStore

    private static let currencyKey = "currency"
    /// Before names were kept per account, one name was kept for the whole phone under this key.
    private static let sharedNameKey = "full_name"

    /// The name typed by the account with this email, on this phone. Blank when there is none.
    static func savedName(for email: String, in defaults: UserDefaults = .standard) -> String {
        email.isBlank ? "" : defaults.string(forKey: nameKey(for: email)) ?? ""
    }

    static func saveName(_ name: String, for email: String, in defaults: UserDefaults = .standard) {
        guard !email.isBlank else { return }
        defaults.set(name, forKey: nameKey(for: email))
    }

    private static func nameKey(for email: String) -> String {
        "full_name." + email.trimmed.lowercased()
    }

    init() {
        plan = PlanStore()
        // The phone-wide name can't be matched to an account, so each account is asked once more.
        UserDefaults.standard.removeObject(forKey: Self.sharedNameKey)
        fullName = ""
        currency = Currency.withCode(UserDefaults.standard.string(forKey: Self.currencyKey)) ?? Currency.deviceDefault

        guard let url = AppConfig.supabaseURL, let key = AppConfig.supabaseAnonKey else {
            api = Supabase(baseURL: URL(string: "https://invalid.invalid")!, anonKey: "")
            phase = .notConfigured
            email = ""
            return
        }

        api = Supabase(baseURL: url, anonKey: key)
        let saved = SessionStore.load()
        phase = saved == nil ? .signedOut : .signedIn
        email = saved?.email ?? ""
        fullName = Self.savedName(for: email)

        Task { [weak self, api = self.api] in
            await api.setOnSessionEnded { [weak self] in
                Task { @MainActor [weak self] in self?.sessionEnded() }
            }
        }
        if saved != nil { checkFreeAccess() }
    }

    /// Tells the plan who is signed in, so it can ask the server whether the account has free
    /// access and show the server this Apple ID's purchase.
    private func checkFreeAccess() {
        plan.setAccount(
            email,
            ask: { [api] in try await api.hasFreeAccess() },
            register: { [api] signed in try await api.registerPlan(signedTransaction: signed) }
        )
    }

    /// A signed-in app talking to `api`, with nothing read from the device. Used by the tests,
    /// which take the App Store screenshots this way.
    init(api: Supabase, email: String, fullName: String, currency: Currency, plan: PlanStore) {
        self.api = api
        self.plan = plan
        self.email = email
        self.fullName = fullName
        self.currency = currency
        phase = .signedIn
    }

    func signIn(email: String, password: String) async throws {
        let session = try await api.signIn(email: email, password: password)
        self.email = session.email
        fullName = Self.savedName(for: session.email)
        phase = .signedIn
        checkFreeAccess()
    }

    /// Creates an account. True when the new user is now signed in; false when they have to
    /// confirm their email first.
    func signUp(email: String, password: String) async throws -> Bool {
        guard let session = try await api.signUp(email: email, password: password) else { return false }
        self.email = session.email
        fullName = Self.savedName(for: session.email)
        phase = .signedIn
        checkFreeAccess()
        return true
    }

    func signOut() async {
        await api.signOut()
        sessionEnded()
    }

    func deleteAccount() async throws {
        try await api.deleteAccount()
        sessionEnded()
    }

    func setFullName(_ value: String) {
        fullName = value.trimmed
        Self.saveName(fullName, for: email)
    }

    func setCurrency(_ value: Currency) {
        currency = value
        UserDefaults.standard.set(value.code, forKey: Self.currencyKey)
    }

    /// Looks for a newer version. Called when the app opens and whenever it comes back to the
    /// front, but asks at most every ten minutes.
    func checkForUpdate() async {
        guard phase != .notConfigured, !updateDismissed, update == nil,
              Date().timeIntervalSince(lastUpdateCheck) > 600
        else { return }
        lastUpdateCheck = Date()
        let found = await UpdateCheck.find(api: api)
        if !updateDismissed { update = found }
    }

    func dismissUpdate() {
        updateDismissed = true
        update = nil
    }

    /// Opens the review screen. The app only gets this far with access, so the plan screen here
    /// is for a plan that lapsed a moment ago.
    func open(_ input: ReviewInput) {
        Task {
            if await plan.isActive() {
                review = input
            } else {
                showPlan = true
            }
        }
    }

    /// Call after saving or deleting receipts.
    func dataChanged() {
        dataVersion += 1
    }

    private func sessionEnded() {
        review = nil
        showPlan = false
        email = ""
        fullName = ""
        phase = .signedOut
        plan.setAccount(nil)
    }
}
