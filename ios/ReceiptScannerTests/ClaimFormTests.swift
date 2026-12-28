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

    /// The slip's real corners in `photoOfAReceipt`, as Vision would report them.
    private var slipCorners: ReceiptCrop.Corners {
        func corner(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            let turned = CGPoint(x: 600 + x * cos(0.12) - y * sin(0.12), y: 800 + x * sin(0.12) + y * cos(0.12))
            // Vision measures from the bottom left, as a fraction of the photo.
            return CGPoint(x: turned.x / 1200, y: 1 - turned.y / 1600)
        }
        return ReceiptCrop.Corners(
            topLeft: corner(-230, -520), topRight: corner(230, -520),
            bottomRight: corner(230, 520), bottomLeft: corner(-230, 520)
        )
    }

    /// 0 for black, 1 for white, at a point counted from the top left of the image.
    private func brightness(of image: UIImage, x: CGFloat, y: CGFloat) throws -> CGFloat {
        let cgImage = try XCTUnwrap(image.cgImage)
        var pixel = [UInt8](repeating: 0, count: 4)
        try pixel.withUnsafeMutableBytes { bytes in
            let context = try XCTUnwrap(CGContext(
                data: bytes.baseAddress, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ))
            let fromBottom = CGFloat(cgImage.height - 1) - y.rounded()
            context.draw(cgImage, in: CGRect(x: -x.rounded(), y: -fromBottom, width: CGFloat(cgImage.width), height: CGFloat(cgImage.height)))
        }
        return (CGFloat(pixel[0]) + CGFloat(pixel[1]) + CGFloat(pixel[2])) / (3 * 255)
    }

    private func keep(_ image: UIImage?, as name: String) throws {
        guard let folder = ProcessInfo.processInfo.environment["SAMPLE_DIR"], !folder.isEmpty else { return }
        try image?.jpegData(compressionQuality: 0.8)?.write(to: URL(fileURLWithPath: folder).appendingPathComponent(name))
    }

    /// Given the slip's true corners, the result must be the slip alone, the right way up and not mirrored.
    func testStraightensTheSlipTheRightWayUp() throws {
        let photo = photoOfAReceipt()
        let result = try XCTUnwrap(ReceiptCrop.straighten(try XCTUnwrap(photo.cgImage), corners: slipCorners))
        try keep(photo, as: "receipt-photo.jpg")
        try keep(result, as: "receipt-straightened.jpg")

        XCTAssertEqual(result.size.width, 460, accuracy: 12)
        XCTAssertEqual(result.size.height, 1040, accuracy: 12)
        let across = result.size.width / 460
        let down = result.size.height / 1040
        func shade(_ x: CGFloat, _ y: CGFloat) throws -> CGFloat { try brightness(of: result, x: x * across, y: y * down) }

        // The first printed line runs the full width; the second stops short on the right.
        XCTAssertLessThan(try shade(400, 55), 0.4, "first line should reach the right-hand side")
        XCTAssertLessThan(try shade(100, 97), 0.4, "second line should start on the left")
        XCTAssertGreaterThan(try shade(400, 97), 0.7, "second line should stop short of the right-hand side")
        XCTAssertGreaterThan(try shade(100, 76), 0.7, "paper between the lines should be white")
        XCTAssertGreaterThan(try shade(20, 20), 0.7, "the corner should be paper, not table")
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

    /// The real thing: Vision has to find the slip in a made-up photo.
    ///
    /// On a simulator this only writes down what Vision said and is then skipped. Vision's document
    /// model runs there but its answers are useless: on GitHub's Mac it reported the bottom quarter
    /// of this photo as the document, with 97% confidence. Only a real iPhone can judge the detection.
    func testFindsAndCropsTheReceiptInAPhoto() throws {
        let photo = photoOfAReceipt()
        let result = ReceiptCrop.cropNow(photo)

        // Kept by the build, so the crop can be looked at without a phone.
        try keep(result, as: "receipt-cropped.jpg")
        if let folder = ProcessInfo.processInfo.environment["SAMPLE_DIR"], !folder.isEmpty {
            var outcome: String
            do {
                if let finding = try ReceiptCrop.find(in: try XCTUnwrap(photo.cgImage)) {
                    outcome = "Vision found a document: confidence \(finding.confidence), filling \(finding.corners.coverage) of the photo, corners \(finding.corners)"
                } else {
                    outcome = "Vision ran and found no document"
                }
            } catch {
                outcome = "Vision could not run: \(error)"
            }
            outcome += result.map { "\ncropped to \(Int($0.size.width)) x \(Int($0.size.height)) from 1200 x 1600" } ?? "\nnot cropped"
            try Data(outcome.utf8).write(to: URL(fileURLWithPath: folder).appendingPathComponent("receipt-crop.txt"))
        }

        #if targetEnvironment(simulator)
        throw XCTSkip("Vision's document model doesn't give usable answers on a simulator; see receipt-crop.txt")
        #else
        guard let result else {
            return XCTFail("Vision found no receipt in the made-up photo")
        }
        // The slip is 460 by 1040 in a 1200 by 1600 photo.
        XCTAssertEqual(result.size.width, 460, accuracy: 70)
        XCTAssertEqual(result.size.height, 1040, accuracy: 110)
        XCTAssertLessThan(result.size.width / result.size.height, 0.6)
        #endif
    }
}
