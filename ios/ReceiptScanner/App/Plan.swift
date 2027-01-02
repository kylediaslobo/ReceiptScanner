import Combine
import Foundation
import StoreKit

/// The yearly plan as the App Store offers it to this person: its price in their currency and
/// whether they can still have the free trial.
struct PlanOffer: Equatable {
    /// The price as the App Store writes it, e.g. "R 49,99".
    var price: String
    /// How long one payment lasts, e.g. "year".
    var period: String
    /// The length of the free trial, e.g. "1 month". Nil when this Apple ID has already used it.
    var freeTrial: String?

    /// One line under the plan's name.
    var headline: String {
        if let freeTrial { return "\(freeTrial) free, then \(price) a \(period)" }
        return "\(price) a \(period)"
    }

    var buttonTitle: String {
        freeTrial == nil ? "Subscribe for \(price) a \(period)" : "Start free trial"
    }

    /// The small print Apple asks for next to the button.
    var terms: String {
        let renewal = "the plan costs \(price) a \(period) and renews automatically until you cancel. "
            + "Cancel at any time in the App Store, at least a day before it renews."
        if let freeTrial {
            return "Free for \(freeTrial). If you don't cancel before the trial ends, \(renewal)"
        }
        return "T" + renewal.dropFirst()
    }

    /// "1 month", "7 days", "2 weeks".
    static func length(_ value: Int, _ unit: Product.SubscriptionPeriod.Unit) -> String {
        value == 1 ? "1 \(word(unit))" : "\(value) \(word(unit))s"
    }

    static func word(_ unit: Product.SubscriptionPeriod.Unit) -> String {
        switch unit {
        case .day: return "day"
        case .week: return "week"
        case .month: return "month"
        case .year: return "year"
        @unknown default: return "period"
        }
    }
}

/// Whether this person may use the app: through the yearly plan on their Apple ID, or because
/// their SlipHappens account has been given free access.
enum PlanState: Equatable {
    /// Not yet asked the App Store.
    case checking
    case inactive
    /// `willRenew` is false once the person has cancelled; the plan then runs until `expires`.
    case active(expires: Date?, inFreeTrial: Bool, willRenew: Bool)
    /// The signed-in account is on the server's free-access list. Nothing is paid.
    case complimentary

    var isActive: Bool {
        switch self {
        case .active, .complimentary: return true
        case .checking, .inactive: return false
        }
    }

    /// A word or two for Settings.
    var name: String {
        switch self {
        case .checking: return "Checking"
        case .inactive: return "No plan"
        case .active(_, let inFreeTrial, _): return inFreeTrial ? "Free trial" : "Yearly plan"
        case .complimentary: return "Free access"
        }
    }

    /// What having, or not having, the plan means right now.
    var detail: String {
        switch self {
        case .checking:
            return "Asking the App Store about your plan."
        case .inactive:
            return "SlipHappens needs the yearly plan. Your saved receipts are kept and open again once it is active."
        case .active(let expires, let inFreeTrial, let willRenew):
            guard let expires else { return "Your plan is active." }
            let day = expires.formatted(date: .long, time: .omitted)
            if !willRenew { return "Cancelled. You keep the plan until \(day)." }
            return inFreeTrial
                ? "Your free trial runs until \(day). The yearly plan starts then unless you cancel first."
                : "Renews on \(day)."
        case .complimentary:
            return "This account has free access. No subscription is needed."
        }
    }
}

/// The paid plan: one yearly subscription bought through the App Store. The plan belongs to the
/// Apple ID, so the phone reads it from StoreKit and then shows the server Apple's signed copy
/// of the purchase. The server checks the signature itself and serves the account only while
/// that plan runs, so nothing here can be faked from the phone. A few accounts are let in
/// without a plan; that list is kept on the server too.
@MainActor
final class PlanStore: ObservableObject {
    /// The subscription's Product ID in App Store Connect.
    static let productID = "com.kyled.sliphappens.yearly"

    @Published private(set) var state: PlanState
    /// Nil until the App Store has answered.
    @Published private(set) var offer: PlanOffer?
    /// True when the App Store couldn't be asked for the plan's price.
    @Published private(set) var offerUnavailable = false
    /// Set when this Apple ID has the plan but the server wouldn't confirm it.
    @Published private(set) var problem: String?

    private var product: Product?
    private var updates: Task<Void, Never>?
    /// What the App Store says about this Apple ID.
    private var purchased: PlanState = .checking
    /// Whether the signed-in account is on the free-access list.
    private var freeAccess = false
    private var freeAccessCheck: Task<Void, Never>?
    private var freeAccessPending = false

    /// Where showing the purchase to the server has got to.
    private enum Registration {
        case notStarted, pending, confirmed
        /// The server couldn't be reached. Nothing else will work without a connection either.
        case unreachable
        case refused
    }

    private var registration = Registration.notStarted
    /// The signed-in account, lowercased. Nil when nobody is signed in.
    private var account: String?
    /// Apple's signed copy of the current purchase, as StoreKit holds it.
    private var signedPurchase: String?
    /// Sends a signed purchase to the server for the signed-in account.
    private var register: ((String) async throws -> Void)?
    /// The account and purchase the server last confirmed, and the pair now being sent.
    private var confirmedKey: String?
    private var sendingKey: String?
    private var sending: Task<Void, Never>?
    /// A plan that never asks the App Store. Used by the tests.
    private let fixed: Bool

    init() {
        state = .checking
        fixed = false
        // Renewals, cancellations and purchases made on another device arrive here.
        updates = Task { [weak self] in
            for await update in Transaction.updates {
                if case .verified(let transaction) = update { await transaction.finish() }
                await self?.refresh()
            }
        }
        Task { [weak self] in await self?.refresh() }
    }

    /// A plan in a set state, with nothing asked of the App Store.
    init(fixed state: PlanState, offer: PlanOffer? = nil) {
        self.state = state
        self.offer = offer
        purchased = state
        fixed = true
    }

    /// The account whose free access was last confirmed, so it still holds with no signal.
    private static let freeAccessKey = "free_access_account"

    /// Call when an account is signed in. `ask` puts the free-access question to the server;
    /// until it answers, the last answer for this account stands. `register` shows the server
    /// a signed purchase. Pass nil once nobody is signed in.
    func setAccount(
        _ email: String?,
        ask: (() async throws -> Bool)? = nil,
        register: ((String) async throws -> Void)? = nil
    ) {
        guard !fixed else { return }
        freeAccessCheck?.cancel()
        freeAccessCheck = nil
        freeAccessPending = false
        sending?.cancel()
        sending = nil
        sendingKey = nil
        registration = .notStarted
        problem = nil

        let signedIn = email?.lowercased() ?? ""
        account = signedIn.isEmpty ? nil : signedIn
        self.register = signedIn.isEmpty ? nil : register
        let remembered = UserDefaults.standard.string(forKey: Self.freeAccessKey)
        freeAccess = !signedIn.isEmpty && remembered == signedIn

        if !signedIn.isEmpty, let ask {
            freeAccessPending = true
            freeAccessCheck = Task { [weak self] in
                let answer = try? await ask()
                guard !Task.isCancelled, let self else { return }
                self.freeAccessPending = false
                // No answer (no signal, say) leaves what was remembered as it is.
                if let answer {
                    self.freeAccess = answer
                    if answer {
                        UserDefaults.standard.set(signedIn, forKey: Self.freeAccessKey)
                    } else if remembered == signedIn {
                        UserDefaults.standard.removeObject(forKey: Self.freeAccessKey)
                    }
                }
                self.settle()
            }
        }
        settle()
        Task { [weak self] in await self?.showPurchaseToServer() }
    }

    /// Works out what the person sees from what StoreKit, the free-access list and the server
    /// have said so far.
    private func settle() {
        let wasActive = state.isActive
        if purchased.isActive {
            if freeAccess {
                // Shown as the paid plan it is, so it can still be managed.
                state = purchased
            } else {
                switch registration {
                case .confirmed, .unreachable:
                    state = purchased
                case .notStarted, .pending:
                    // Someone already in the app stays in it while a renewal is confirmed.
                    state = wasActive ? purchased : .checking
                case .refused:
                    state = .inactive
                }
            }
        } else if freeAccess {
            state = .complimentary
        } else if purchased == .checking || freeAccessPending {
            state = wasActive ? state : .checking
        } else {
            state = .inactive
        }
    }

    /// Sends Apple's signed copy of the purchase to the server, which checks the signature and
    /// then serves this account until the plan ends. Once per account and purchase.
    private func showPurchaseToServer() async {
        guard !fixed, let account, let register, let signedPurchase, purchased.isActive else { return }
        let key = account + "|" + signedPurchase
        if confirmedKey == key {
            registration = .confirmed
            settle()
            return
        }
        if sendingKey == key, let sending {
            await sending.value
            return
        }

        sendingKey = key
        registration = .pending
        problem = nil
        settle()
        let task = Task { [weak self] in
            var outcome = Registration.confirmed
            do {
                try await register(signedPurchase)
            } catch is URLError {
                outcome = .unreachable
            } catch {
                outcome = .refused
            }
            guard !Task.isCancelled, let self, self.sendingKey == key else { return }
            self.sendingKey = nil
            self.sending = nil
            self.registration = outcome
            if outcome == .confirmed { self.confirmedKey = key }
            self.problem = outcome == .refused
                ? "This Apple ID has the plan, but our server couldn't confirm it. Check your internet and try again."
                : nil
            self.settle()
        }
        sending = task
        await task.value
    }

    /// True when the person may add or change receipts. Asks the App Store first if it hasn't
    /// answered yet.
    func isActive() async -> Bool {
        if purchased == .checking { await refresh() }
        // The server may not have answered yet about free access or about the purchase.
        if !state.isActive {
            await freeAccessCheck?.value
            await sending?.value
        }
        return state.isActive
    }

    /// Reads the plan from the purchases the App Store holds for this Apple ID.
    func refresh() async {
        guard !fixed else { return }
        var current: Transaction?
        var signed: String?
        for await entitlement in Transaction.currentEntitlements {
            guard case .verified(let transaction) = entitlement,
                  transaction.productID == Self.productID,
                  transaction.revocationDate == nil
            else { continue }
            current = transaction
            signed = entitlement.jwsRepresentation
        }
        guard let current else {
            purchased = .inactive
            signedPurchase = nil
            registration = .notStarted
            problem = nil
            settle()
            return
        }
        signedPurchase = signed

        var willRenew = true
        if let group = current.subscriptionGroupID,
           let statuses = try? await Product.SubscriptionInfo.status(for: group) {
            for status in statuses {
                if case .verified(let renewal) = status.renewalInfo, renewal.currentProductID == Self.productID {
                    willRenew = renewal.willAutoRenew
                }
            }
        }
        purchased = .active(
            expires: current.expirationDate,
            inFreeTrial: current.offerType == .introductory,
            willRenew: willRenew
        )
        settle()
        await showPurchaseToServer()
    }

    /// Asks the App Store for the plan's price and whether the free trial is still on offer.
    func loadOffer() async {
        guard !fixed else { return }
        offerUnavailable = false
        if product == nil {
            product = try? await Product.products(for: [Self.productID]).first
        }
        guard let product, let subscription = product.subscription else {
            offerUnavailable = true
            return
        }
        var freeTrial: String?
        if let intro = subscription.introductoryOffer, intro.paymentMode == .freeTrial {
            let eligible = await subscription.isEligibleForIntroOffer
            if eligible { freeTrial = PlanOffer.length(intro.period.value, intro.period.unit) }
        }
        offer = PlanOffer(
            price: product.displayPrice,
            period: PlanOffer.word(subscription.subscriptionPeriod.unit),
            freeTrial: freeTrial
        )
    }

    /// Opens Apple's purchase sheet. True when the plan is now active; false when the person
    /// backed out or the purchase is waiting for someone's approval.
    func buy() async throws -> Bool {
        if product == nil { await loadOffer() }
        guard let product else { throw AppError("The plan can't be reached right now. Check your internet and try again.") }
        switch try await product.purchase() {
        case .success(let result):
            guard case .verified(let transaction) = result else {
                throw AppError("The App Store couldn't confirm the purchase. Try again.")
            }
            await transaction.finish()
            await refresh()
            await loadOffer()
            return state.isActive
        case .userCancelled, .pending:
            return false
        @unknown default:
            return false
        }
    }

    /// Fetches this Apple ID's purchases again, for someone who paid on another phone. True when
    /// a plan was found.
    func restore() async throws -> Bool {
        guard !fixed else { return state.isActive }
        do {
            try await AppStore.sync()
        } catch StoreKitError.userCancelled {
            return state.isActive
        }
        await refresh()
        return state.isActive
    }
}
