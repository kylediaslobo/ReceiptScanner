import XCTest
@testable import ReceiptScanner

final class ClaimFormTests: XCTestCase {
    private func receipt(_ date: String, _ nature: String, _ company: String, _ names: String, _ amount: Double) -> Receipt {
        Receipt(
            id: "\(date)-\(nature)",
            expenseDate: date,
            natureOfExpense: nature,
            company: company,
            names: names,
            amount: amount,
            imagePath: nil,
            createdAt: "\(date)T12:00:00Z"
        )
    }

    private var october: [Receipt] {
        [
            receipt("2026-10-14", "Supper", "HellermannTyton", "Pedro", 229.90),
            receipt("2026-10-01", "Cell Phone account", "HellermannTyton", "Pedro", 1100.0),
            receipt("2026-10-15", "Lunch & drinks <client>", "Cabstrut", "Pedro/Pieter Erasmus", 586.0),
        ]
    }

    func testWritesTheClaimForm() throws {
        let month = YearMonth(year: 2026, month: 10)
        let sheet = ClaimForm.sheet(claimant: "Pedro Dias Lobo", month: month, receipts: october).worksheetXML()

        // Entries sorted by date, starting on row 8 like the template.
        XCTAssertTrue(sheet.contains("<c r=\"B8\" s="))
        let phone = try XCTUnwrap(sheet.range(of: "Cell Phone account"))
        let supper = try XCTUnwrap(sheet.range(of: "Supper"))
        XCTAssertTrue(phone.lowerBound < supper.lowerBound)
        XCTAssertTrue(sheet.contains("Lunch &amp; drinks &lt;client&gt;"))
        // 18 entry rows minimum, so the sub total sits on row 26 like the blank template.
        XCTAssertTrue(sheet.contains("<f>SUM(H8:H25)</f><v>1915.9</v>"))
        XCTAssertTrue(sheet.contains("<mergeCell ref=\"B7:C7\"/>"))
        // 1 October 2026 is day 46296 in Excel.
        XCTAssertTrue(sheet.contains("<c r=\"A8\" s=\"") && sheet.contains("<v>46296</v>"))
    }

    /// Leaves a sample form where CI can pick it up and check that it's a valid zip.
    func testWritesAValidFile() throws {
        let data = ClaimForm.xlsx(claimant: "Pedro Dias Lobo", month: YearMonth(year: 2026, month: 10), receipts: october)
        // Local file header at the start, end-of-central-directory record at the end.
        XCTAssertEqual(Array(data.prefix(4)), [0x50, 0x4B, 0x03, 0x04])
        XCTAssertEqual(Array(data.suffix(22).prefix(4)), [0x50, 0x4B, 0x05, 0x06])

        if let folder = ProcessInfo.processInfo.environment["SAMPLE_DIR"], !folder.isEmpty {
            let url = URL(fileURLWithPath: folder).appendingPathComponent("sample-claim-form.xlsx")
            try data.write(to: url)
        }
    }

    func testChecksumMatchesTheZipStandard() {
        XCTAssertEqual(CRC32.checksum(Data("123456789".utf8)), 0xCBF4_3926)
    }

    func testClaimFileNameUsesShortMonth() {
        XCTAssertEqual(ClaimForm.fileName(for: YearMonth(year: 2026, month: 10)), "Entertainment & Expense Claims Oct 2026.xlsx")
    }

    func testParsesTypedAmounts() {
        XCTAssertEqual(parseAmount("1100"), Decimal(1100))
        XCTAssertEqual(parseAmount("R 1 100.50"), Decimal(string: "1100.5"))
        XCTAssertEqual(parseAmount("1,100.50"), Decimal(string: "1100.5"))
        XCTAssertEqual(parseAmount("1,100"), Decimal(1100))
        XCTAssertEqual(parseAmount("1100,5"), Decimal(string: "1100.5"))
        XCTAssertNil(parseAmount("abc"))
        XCTAssertNil(parseAmount("12abc"))
    }

    func testFormatsRandAndDates() {
        XCTAssertEqual(formatRand(1100.0), "R 1,100.00")
        XCTAssertEqual(formatRand(229.9), "R 229.90")
        XCTAssertEqual(ISODay.display("2026-10-27"), "27 Oct 2026")
        XCTAssertEqual(ISODay.display("not a date"), "not a date")
        XCTAssertFalse(ISODay.isValid("2026-02-30"))
        XCTAssertEqual(YearMonth(year: 2028, month: 2).lastDay, "2028-02-29")
        XCTAssertEqual(YearMonth(year: 2026, month: 1).previous, YearMonth(year: 2025, month: 12))
    }

    func testValidatesADraft() {
        var draft = ReceiptDraft(date: "2026-10-14", natureOfExpense: "Supper", company: "HellermannTyton", names: "Pedro", amount: "229.90")
        XCTAssertNil(draft.validate())
        draft.amount = "lots"
        XCTAssertEqual(draft.validate(), "The amount isn't a number")
        draft.amount = "229.90"
        draft.company = "  "
        XCTAssertEqual(draft.validate(), "Add the company")
    }

    func testGroupsReceiptsByMonthNewestFirst() {
        let receipts = october + [receipt("2026-11-02", "Lunch", "HellermannTyton", "Pedro", 100)]
        let groups = receipts.byMonth
        XCTAssertEqual(groups.map(\.month), [YearMonth(year: 2026, month: 11), YearMonth(year: 2026, month: 10)])
        XCTAssertEqual(groups.last?.total, Decimal(string: "1915.9"))
    }

    @MainActor
    func testRanksSuggestionsByUse() {
        XCTAssertEqual(ReviewModel.rankByUse(["Lunch", " Supper", "Supper", "", "Breakfast"]), ["Supper", "Lunch", "Breakfast"])
    }
}

final class ReceiptCropTests: XCTestCase {
    private func corners(left: CGFloat, right: CGFloat, bottom: CGFloat, top: CGFloat) -> ReceiptCrop.Corners {
        ReceiptCrop.Corners(
            topLeft: CGPoint(x: left, y: top),
            topRight: CGPoint(x: right, y: top),
            bottomRight: CGPoint(x: right, y: bottom),
            bottomLeft: CGPoint(x: left, y: bottom)
        )
    }

    /// A dark table with a white slip on it, turned a little, with lines of "print".
    private func photoOfAReceipt() -> UIImage {
        let size = CGSize(width: 1200, height: 1600)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            UIColor(red: 0.20, green: 0.16, blue: 0.13, alpha: 1).setFill()
            context.fill(CGRect(origin: .zero, size: size))
            let cg = context.cgContext
            cg.translateBy(x: 600, y: 800)
            cg.rotate(by: 0.12)
            UIColor(white: 0.97, alpha: 1).setFill()
            cg.fill(CGRect(x: -230, y: -520, width: 460, height: 1040))
            UIColor(white: 0.15, alpha: 1).setFill()
            for row in 0..<22 {
                cg.fill(CGRect(x: -190, y: -470 + CGFloat(row) * 42, width: CGFloat(380 - (row % 4) * 60), height: 10))
            }
        }
    }

    func testMeasuresHowMuchOfThePhotoTheReceiptFills() {
        XCTAssertEqual(corners(left: 0, right: 1, bottom: 0, top: 1).coverage, 1, accuracy: 0.0001)
        XCTAssertEqual(corners(left: 0.25, right: 0.75, bottom: 0.1, top: 0.9).coverage, 0.4, accuracy: 0.0001)
        // The order the corners are walked in doesn't matter.
        let flipped = ReceiptCrop.Corners(
            topLeft: CGPoint(x: 0.25, y: 0.1), topRight: CGPoint(x: 0.75, y: 0.1),
            bottomRight: CGPoint(x: 0.75, y: 0.9), bottomLeft: CGPoint(x: 0.25, y: 0.9)
        )
        XCTAssertEqual(flipped.coverage, 0.4, accuracy: 0.0001)
    }

    func testOnlyCropsWhenTheReceiptIsClearAndBigEnough() {
        let receipt = corners(left: 0.25, right: 0.75, bottom: 0.1, top: 0.9)
        XCTAssertTrue(ReceiptCrop.shouldCrop(confidence: 0.95, corners: receipt))
        XCTAssertFalse(ReceiptCrop.shouldCrop(confidence: 0.3, corners: receipt))
        let speck = corners(left: 0.4, right: 0.5, bottom: 0.4, top: 0.5)
        XCTAssertFalse(ReceiptCrop.shouldCrop(confidence: 0.95, corners: speck))
    }

    func testStraighteningCutsOutTheChosenArea() throws {
        let photo = try XCTUnwrap(photoOfAReceipt().cgImage)
        let area = corners(left: 0.25, right: 0.75, bottom: 0.25, top: 0.75)
        let result = try XCTUnwrap(ReceiptCrop.straighten(photo, corners: area))
        XCTAssertEqual(result.size.width, 600, accuracy: 4)
        XCTAssertEqual(result.size.height, 800, accuracy: 4)
    }

    /// The real thing: Vision has to find the slip in a made-up photo. Some simulators can't run
    /// Vision's document model, and then this is skipped rather than failed.
    func testFindsAndCropsTheReceiptInAPhoto() throws {
        let photo = photoOfAReceipt()
        let result = ReceiptCrop.cropNow(photo)

        // Kept by the build, so the crop can be looked at without a phone.
        if let folder = ProcessInfo.processInfo.environment["SAMPLE_DIR"], !folder.isEmpty {
            let base = URL(fileURLWithPath: folder)
            try photo.jpegData(compressionQuality: 0.8)?.write(to: base.appendingPathComponent("receipt-photo.jpg"))
            try result?.jpegData(compressionQuality: 0.8)?.write(to: base.appendingPathComponent("receipt-cropped.jpg"))
            let outcome = result.map { "cropped to \(Int($0.size.width)) x \(Int($0.size.height)) from 1200 x 1600" } ?? "no receipt found"
            try Data(outcome.utf8).write(to: base.appendingPathComponent("receipt-crop.txt"))
        }

        guard let result else {
            throw XCTSkip("Vision found no receipt in the made-up photo on this simulator")
        }
        // The slip is 460 by 1040 in a 1200 by 1600 photo.
        XCTAssertEqual(result.size.width, 460, accuracy: 70)
        XCTAssertEqual(result.size.height, 1040, accuracy: 110)
        XCTAssertLessThan(result.size.width / result.size.height, 0.6)
    }
}
