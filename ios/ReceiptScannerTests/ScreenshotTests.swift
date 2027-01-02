import SwiftUI
import XCTest
@testable import ReceiptScanner

/// Stands in for the server: answers every request the app makes with made-up receipts.
final class SampleBackend: URLProtocol {
    static var receipts: [[String: Any]] = []
    static var photo = Data()

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        guard let url = request.url else { return }
        var body = Data("[]".utf8)
        var type = "application/json"

        if url.path.contains("/storage/v1/object/") {
            body = Self.photo
            type = "image/jpeg"
        } else if url.path.hasSuffix("/rest/v1/receipts") {
            var rows = Self.receipts
            let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
            if let filter = query.first(where: { $0.name == "id" })?.value {
                let id = filter.replacingOccurrences(of: "eq.", with: "")
                rows = rows.filter { $0["id"] as? String == id }
            }
            body = (try? JSONSerialization.data(withJSONObject: rows)) ?? body
        } else if url.path.hasSuffix("/rpc/has_free_access") {
            body = Data("false".utf8)
        } else if url.path.hasSuffix("/rpc/latest_app_build") {
            body = Data("null".utf8)
        }

        guard let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: ["Content-Type": type]) else { return }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: body)
        client?.urlProtocolDidFinishLoading(self)
    }
}

/// Takes the App Store screenshots: the real screens, drawn by the real app, showing made-up
/// receipts. They land in SAMPLE_DIR/screenshots when the tests run on GitHub.
@MainActor
final class ScreenshotTests: XCTestCase {
    private let claimant = "Alex Morgan"

    /// ISO date for `daysAgo` days before today, so the list always shows recent months.
    private func day(_ daysAgo: Int) -> String {
        ISODay.string(fromLocal: Calendar.current.date(byAdding: .day, value: -daysAgo, to: Date()) ?? Date())
    }

    private func sampleReceipts() -> [[String: Any]] {
        // Days ago, nature of expense, bought from, company visited, names, amount, description.
        let rows: [(Int, String, String, String, String, Double, String)] = [
            (1, "Lunch", "Harbour Coffee Co", "Northwind Electrical", "Alex/Sam", 144.50, "Working lunch with the supplier"),
            (2, "Airport Parking", "Skyline Parking", "Northwind Electrical", "Alex", 310.00, ""),
            (4, "Supper", "The Corner Deli", "Bluegum Controls", "Alex/Sam/Thandi", 486.00, "Dinner after the site visit"),
            (6, "Accommodation", "Baobab Lodge", "Bluegum Controls", "Alex", 1895.00, "One night, client workshop"),
            (9, "Breakfast", "Sunrise Diner", "Karoo Switchgear", "Alex/Jo", 96.00, ""),
            (13, "Snack", "Harbour Coffee Co", "Northwind Electrical", "Alex", 52.00, ""),
            (34, "Lunch", "The Corner Deli", "Karoo Switchgear", "Alex/Jo", 268.50, ""),
            (37, "Supper", "Riverside Grill", "Bluegum Controls", "Alex/Thandi", 342.00, "Team dinner"),
            (40, "Airport Parking", "Skyline Parking", "Karoo Switchgear", "Alex", 465.00, ""),
            (44, "Accommodation", "Baobab Lodge", "Northwind Electrical", "Alex", 3790.00, "Two nights, regional meeting"),
        ]
        return rows.enumerated().map { index, row in
            [
                "id": "sample-\(index)",
                "expense_date": day(row.0),
                "nature_of_expense": row.1,
                "company": row.2,
                "visited_company": row.3,
                "names": row.4,
                "amount": row.5,
                "image_path": "sample/\(index).jpg",
                "created_at": "\(day(row.0))T12:00:00+00:00",
                "description": row.6,
            ]
        }
    }

    /// A made-up till slip, as it looks once the app has cropped it out of a photo.
    private func slip() -> UIImage {
        let size = CGSize(width: 900, height: 1500)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let stamp = DateFormatter()
        stamp.dateFormat = "dd/MM/yyyy"
        let today = stamp.string(from: Calendar.current.date(byAdding: .day, value: -1, to: Date()) ?? Date())

        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            UIColor(white: 0.96, alpha: 1).setFill()
            context.fill(CGRect(origin: .zero, size: size))

            func write(_ text: String, y: CGFloat, size fontSize: CGFloat = 40, bold: Bool = false, right: String? = nil) {
                let font = UIFont.monospacedSystemFont(ofSize: fontSize, weight: bold ? .bold : .regular)
                let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: UIColor(white: 0.12, alpha: 1)]
                if let right {
                    (text as NSString).draw(at: CGPoint(x: 80, y: y), withAttributes: attributes)
                    let width = (right as NSString).size(withAttributes: attributes).width
                    (right as NSString).draw(at: CGPoint(x: size.width - 80 - width, y: y), withAttributes: attributes)
                } else {
                    let width = (text as NSString).size(withAttributes: attributes).width
                    (text as NSString).draw(at: CGPoint(x: (size.width - width) / 2, y: y), withAttributes: attributes)
                }
            }

            write("HARBOUR COFFEE CO", y: 90, size: 60, bold: true)
            write("12 Quay Road", y: 185, size: 34)
            write("TAX INVOICE", y: 250, size: 36)
            write("\(today) 12:48:07", y: 330, size: 36)
            write("Flat White", y: 480, right: "38.00")
            write("Toasted Sandwich", y: 550, right: "74.00")
            write("Blueberry Muffin", y: 620, right: "32.50")
            write("TOTAL", y: 780, size: 50, bold: true, right: "144.50")
            write("Card", y: 880, right: "144.50")
            write("Includes VAT of 15%", y: 950, size: 34)
            write("Thank you for visiting", y: 1150, size: 34)
            write("See you again soon", y: 1210, size: 34)
        }
    }

    private func pause(_ seconds: Double) async throws {
        try await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
    }

    func testTakesTheAppStoreScreenshots() async throws {
        guard let sampleFolder = ProcessInfo.processInfo.environment["SAMPLE_DIR"], !sampleFolder.isEmpty else {
            throw XCTSkip("Only taken when SAMPLE_DIR says where to put them")
        }
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let folder = URL(fileURLWithPath: sampleFolder).appendingPathComponent("screenshots")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

        let photo = slip()
        SampleBackend.receipts = sampleReceipts()
        SampleBackend.photo = try XCTUnwrap(photo.jpegData(compressionQuality: 0.9))
        let receipts = try JSONDecoder().decode([Receipt].self, from: JSONSerialization.data(withJSONObject: SampleBackend.receipts))

        // Keep the "It's a new month" message off the list; the first screenshot is of the list.
        let defaults = UserDefaults.standard
        let reminderBefore = defaults.object(forKey: MonthlyReminder.lastShownKey)
        defaults.set(YearMonth(containing: Date()).id, forKey: MonthlyReminder.lastShownKey)
        defer {
            if let reminderBefore {
                defaults.set(reminderBefore, forKey: MonthlyReminder.lastShownKey)
            } else {
                defaults.removeObject(forKey: MonthlyReminder.lastShownKey)
            }
        }

        let session = Session(accessToken: "sample", refreshToken: "sample", expiresAt: .distantFuture, userID: "sample", email: "alex@example.com")
        let api = Supabase(
            baseURL: try XCTUnwrap(URL(string: "https://sample.invalid")),
            anonKey: "sample",
            session: session,
            protocolClasses: [SampleBackend.self]
        )
        let paid = PlanStore(fixed: .active(expires: nil, inFreeTrial: false, willRenew: true))
        let app = AppModel(api: api, email: session.email, fullName: claimant, currency: .rand, plan: paid)

        let window = UIWindow(windowScene: scene)
        window.overrideUserInterfaceStyle = .dark
        defer { window.isHidden = true }

        func show(_ screen: some View) {
            let dressed = screen
                .environmentObject(app)
                .environmentObject(app.plan)
                .tint(Theme.link)
                .preferredColorScheme(.dark)
            window.rootViewController = UIHostingController(rootView: dressed)
            window.makeKeyAndVisible()
        }

        func keep(_ name: String) throws {
            let format = UIGraphicsImageRendererFormat()
            format.scale = window.traitCollection.displayScale
            // The App Store refuses screenshots that have transparency.
            format.opaque = true
            let image = UIGraphicsImageRenderer(bounds: window.bounds, format: format).image { _ in
                window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
            }
            try XCTUnwrap(image.pngData()).write(to: folder.appendingPathComponent(name + ".png"))
        }

        // 1. The list of receipts.
        show(RootView())
        try await pause(4)
        try keep("1-receipts")

        // 2. A new receipt, with its details read off the photo.
        app.review = .capture(photo)
        try await pause(20)
        try keep("2-new-receipt")
        app.review = nil
        try await pause(2)

        // 3. One saved receipt with its photo.
        show(NavigationStack { ReceiptDetailView(receiptID: "sample-0") })
        try await pause(4)
        try keep("3-receipt")

        // 4. Exporting the claim form and the photos.
        show(ExportSheet(months: receipts.byMonth, fullName: claimant))
        try await pause(3)
        try keep("4-export")

        // 5. Settings.
        show(NavigationStack { SettingsView() })
        try await pause(3)
        try keep("5-settings")

        // 6. The plan screen, as someone who hasn't started the free trial sees it. App Review
        // asks for a picture of it with the subscription.
        let offered = PlanStore(
            fixed: .inactive,
            offer: PlanOffer(price: "R49.99", period: "year", freeTrial: "1 month")
        )
        show(PlanView(wall: true).environmentObject(offered))
        try await pause(3)
        try keep("6-plan")

        let size = window.bounds.size
        let scale = window.traitCollection.displayScale
        let summary = "Screenshots are \(Int(size.width * scale)) by \(Int(size.height * scale)) pixels"
        try summary.write(to: folder.appendingPathComponent("size.txt"), atomically: true, encoding: .utf8)
    }
}
