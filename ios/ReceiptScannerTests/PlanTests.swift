import StoreKit
import XCTest
@testable import ReceiptScanner

/// The wording of the yearly plan: what the plan screen and Settings say about it.
final class PlanTests: XCTestCase {
    func testDescribesTheOfferWithAFreeTrial() {
        let offer = PlanOffer(price: "R49.99", period: "year", freeTrial: "1 month")
        XCTAssertEqual(offer.headline, "1 month free, then R49.99 a year")
        XCTAssertEqual(offer.buttonTitle, "Start free trial")
        XCTAssertEqual(
            offer.terms,
            "Free for 1 month. If you don't cancel before the trial ends, the plan costs R49.99 a year and "
                + "renews automatically until you cancel. Cancel at any time in the App Store, at least a day before it renews."
        )
    }

    func testDescribesTheOfferOnceTheTrialIsUsed() {
        let offer = PlanOffer(price: "R49.99", period: "year", freeTrial: nil)
        XCTAssertEqual(offer.headline, "R49.99 a year")
        XCTAssertEqual(offer.buttonTitle, "Subscribe for R49.99 a year")
        XCTAssertEqual(
            offer.terms,
            "The plan costs R49.99 a year and renews automatically until you cancel. "
                + "Cancel at any time in the App Store, at least a day before it renews."
        )
    }

    func testWritesTrialLengths() {
        XCTAssertEqual(PlanOffer.length(1, .month), "1 month")
        XCTAssertEqual(PlanOffer.length(7, .day), "7 days")
        XCTAssertEqual(PlanOffer.length(2, .week), "2 weeks")
        XCTAssertEqual(PlanOffer.word(.year), "year")
    }

    func testOnlyAnActivePlanAllowsNewReceipts() {
        XCTAssertFalse(PlanState.checking.isActive)
        XCTAssertFalse(PlanState.inactive.isActive)
        XCTAssertTrue(PlanState.active(expires: nil, inFreeTrial: true, willRenew: true).isActive)
    }

    func testAnAccountWithFreeAccessNeedsNoPlan() {
        XCTAssertTrue(PlanState.complimentary.isActive)
        XCTAssertEqual(PlanState.complimentary.name, "Free access")
        XCTAssertEqual(PlanState.complimentary.detail, "This account has free access. No subscription is needed.")
    }

    func testSaysWhereThePlanStands() {
        let day = Date(timeIntervalSince1970: 1_800_000_000)
        let written = day.formatted(date: .long, time: .omitted)

        XCTAssertEqual(PlanState.inactive.name, "No plan")
        XCTAssertEqual(
            PlanState.inactive.detail,
            "SlipHappens needs the yearly plan. Your saved receipts are kept and open again once it is active."
        )
        XCTAssertEqual(PlanState.active(expires: day, inFreeTrial: true, willRenew: true).name, "Free trial")
        XCTAssertEqual(PlanState.active(expires: day, inFreeTrial: false, willRenew: true).name, "Yearly plan")

        XCTAssertEqual(
            PlanState.active(expires: day, inFreeTrial: true, willRenew: true).detail,
            "Your free trial runs until \(written). The yearly plan starts then unless you cancel first."
        )
        XCTAssertEqual(PlanState.active(expires: day, inFreeTrial: false, willRenew: true).detail, "Renews on \(written).")
        XCTAssertEqual(
            PlanState.active(expires: day, inFreeTrial: false, willRenew: false).detail,
            "Cancelled. You keep the plan until \(written)."
        )
        XCTAssertEqual(PlanState.active(expires: nil, inFreeTrial: false, willRenew: true).detail, "Your plan is active.")
    }

    @MainActor
    func testEachAccountKeepsItsOwnName() throws {
        let suite = "names-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        AppModel.saveName("Alex Morgan", for: "alex@example.com", in: defaults)
        XCTAssertEqual(AppModel.savedName(for: "alex@example.com", in: defaults), "Alex Morgan")
        // Someone else signing in on the same phone starts with no name, and setting theirs
        // leaves the first one alone.
        XCTAssertEqual(AppModel.savedName(for: "sam@example.com", in: defaults), "")
        AppModel.saveName("Sam Lee", for: "sam@example.com", in: defaults)
        XCTAssertEqual(AppModel.savedName(for: "alex@example.com", in: defaults), "Alex Morgan")
        XCTAssertEqual(AppModel.savedName(for: " Sam@Example.com ", in: defaults), "Sam Lee")
        XCTAssertEqual(AppModel.savedName(for: "", in: defaults), "")
    }

    func testExplainsARefusalFromTheDatabase() {
        let refused = HTTPError(
            status: 403,
            body: Data(#"{"code":"42501","message":"new row violates row-level security policy for table \"receipts\""}"#.utf8)
        )
        XCTAssertEqual(
            refused.userMessage,
            "Your plan couldn't be confirmed, so that didn't go through. Close SlipHappens, open it again, and try once more."
        )
        let other = HTTPError(status: 400, body: Data(#"{"message":"That date isn't valid"}"#.utf8))
        XCTAssertEqual(other.userMessage, "That date isn't valid")
    }

    @MainActor
    func testAFixedPlanNeverAsksTheAppStore() async {
        let paid = PlanStore(fixed: .active(expires: nil, inFreeTrial: false, willRenew: true))
        let unpaid = PlanStore(fixed: .inactive)
        await paid.refresh()
        await unpaid.loadOffer()
        let paidIsActive = await paid.isActive()
        let unpaidIsActive = await unpaid.isActive()
        XCTAssertTrue(paidIsActive)
        XCTAssertFalse(unpaidIsActive)
        XCTAssertNil(unpaid.offer)

        // A fixed plan doesn't take free access either, so tests never touch the device's settings.
        unpaid.setAccount("someone@example.com") { true }
        let stillUnpaid = await unpaid.isActive()
        XCTAssertFalse(stillUnpaid)
    }
}
