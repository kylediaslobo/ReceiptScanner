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
