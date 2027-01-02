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
        XCTAssertEqual(Currency.rand.format(1100.0), "R 1,100.00")
        XCTAssertEqual(Currency.rand.format(229.9), "R 229.90")
        XCTAssertEqual(Currency.withCode("USD")?.format(1100.5), "$ 1,100.50")
        XCTAssertNil(Currency.withCode("XXX"))
        XCTAssertEqual(Set(Currency.all.map(\.code)).count, Currency.all.count)
        XCTAssertEqual(parseAmount("$1,100.50"), Decimal(string: "1100.5"))
        XCTAssertEqual(parseAmount("KSh 250"), Decimal(250))
        XCTAssertNil(parseAmount("lots"))
        XCTAssertEqual(ISODay.display("2026-10-27"), "27 Oct 2026")
        XCTAssertEqual(ISODay.display("not a date"), "not a date")
        XCTAssertFalse(ISODay.isValid("2026-02-30"))
        XCTAssertEqual(YearMonth(year: 2028, month: 2).lastDay, "2028-02-29")
        XCTAssertEqual(YearMonth(year: 2026, month: 1).previous, YearMonth(year: 2025, month: 12))
    }

    func testValidatesADraft() {
        var draft = ReceiptDraft(date: "2026-10-14", natureOfExpense: "Supper", names: "Pedro", amount: "229.90", visitedCompany: "HellermannTyton")
        XCTAssertNil(draft.validate())
        draft.amount = "lots"
        XCTAssertEqual(draft.validate(), "The amount isn't a number")
        draft.amount = "229.90"
        draft.visitedCompany = "  "
        XCTAssertEqual(draft.validate(), "Add the company you visited")
    }

    func testTheCompanyVisitedIsNeededAndTheIssuerIsNot() throws {
        var draft = ReceiptDraft(date: "2026-10-14", natureOfExpense: "Supper", names: "Pedro", amount: "229.90")
        draft.company = "Ocean Basket"
        XCTAssertEqual(draft.validate(), "Add the company you visited")
        draft.visitedCompany = " Cabstrut "
        draft.company = ""
        XCTAssertNil(draft.validate())

        let sent = try XCTUnwrap(draft.saveParams["p_receipt"] as? [String: Any])
        XCTAssertEqual(sent["visited_company"] as? String, "Cabstrut")
        XCTAssertEqual(sent["company"] as? String, "")

        draft.visitedCompany = String(repeating: "x", count: 201)
        XCTAssertEqual(draft.validate(), "Company visited is too long")
    }

    func testTheFormsCompanyColumnIsTheCompanyVisited() throws {
        let json = """
        [{"id":"a","expense_date":"2026-10-14","nature_of_expense":"Supper","company":"Ocean Basket","names":"Pedro",
          "amount":229.9,"image_path":null,"created_at":"2026-10-14T12:00:00Z","visited_company":"Cabstrut"},
         {"id":"b","expense_date":"2026-10-15","nature_of_expense":"Lunch","company":"HellermannTyton","names":"Pedro",
          "amount":100,"image_path":null,"created_at":"2026-10-15T12:00:00Z"},
         {"id":"c","expense_date":"2026-10-16","nature_of_expense":"Snack","company":"","names":"Pedro",
          "amount":30,"image_path":null,"created_at":"2026-10-16T12:00:00Z","visited_company":"Voltex"}]
        """
        let rows = try JSONDecoder().decode([Receipt].self, from: Data(json.utf8))
        // A receipt saved before the question was asked falls back to the company on the receipt.
        XCTAssertEqual(rows.map(\.formCompany), ["Cabstrut", "HellermannTyton", "Voltex"])
        XCTAssertEqual(rows[0].draft.visitedCompany, "Cabstrut")
        XCTAssertEqual(rows[0].draft.company, "Ocean Basket")

        let form = String(decoding: ClaimForm.xlsx(claimant: "Pedro", month: YearMonth(year: 2026, month: 10), receipts: rows), as: UTF8.self)
        XCTAssertTrue(form.contains("Cabstrut"))
        XCTAssertTrue(form.contains("Voltex"))
        XCTAssertFalse(form.contains("Ocean Basket"))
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

final class UpdateCheckTests: XCTestCase {
    func testComparesVersionNumbersPieceByPiece() {
        XCTAssertTrue(UpdateCheck.isNewer("1.0.1", than: "1.0.0"))
        XCTAssertTrue(UpdateCheck.isNewer("1.10", than: "1.9"))
        XCTAssertTrue(UpdateCheck.isNewer("2", than: "1.9.9"))
        XCTAssertFalse(UpdateCheck.isNewer("1.0", than: "1.0.0"))
        XCTAssertFalse(UpdateCheck.isNewer("1.0.0", than: "1.0.1"))
        XCTAssertFalse(UpdateCheck.isNewer("", than: "1.0.0"))
    }

    func testReadsApplesAnswerAboutTheNewestVersion() {
        let answer = Data(#"{"resultCount":1,"results":[{"version":"1.1.0","trackViewUrl":"https://apps.apple.com/za/app/sliphappens/id1234567890?uo=4","trackId":1234567890}]}"#.utf8)
        let update = UpdateCheck.storeUpdate(in: answer, installed: "1.0.0")
        XCTAssertEqual(update?.version, "1.1.0")
        XCTAssertEqual(update?.url.host, "apps.apple.com")
        // Already on it, or ahead of it: no notice.
        XCTAssertNil(UpdateCheck.storeUpdate(in: answer, installed: "1.1.0"))
        XCTAssertNil(UpdateCheck.storeUpdate(in: answer, installed: "1.2"))
        // The app isn't on the App Store yet, or the answer is rubbish.
        XCTAssertNil(UpdateCheck.storeUpdate(in: Data(#"{"resultCount":0,"results":[]}"#.utf8), installed: "1.0.0"))
        XCTAssertNil(UpdateCheck.storeUpdate(in: Data("not json".utf8), installed: "1.0.0"))
    }
}

final class ReceiptDetailsTests: XCTestCase {
    func testADescriptionIsSavedAndLimited() throws {
        var draft = ReceiptDraft(date: "2026-10-14", natureOfExpense: "Supper", names: "Pedro", amount: "229.90", visitedCompany: "Cabstrut")
        draft.description = "  Dinner with the client after the site visit  "
        XCTAssertNil(draft.validate())
        let sent = try XCTUnwrap(draft.saveParams["p_receipt"] as? [String: Any])
        XCTAssertEqual(sent["description"] as? String, "Dinner with the client after the site visit")

        draft.description = String(repeating: "x", count: 501)
        XCTAssertEqual(draft.validate(), "Description is too long")
        // It's optional.
        draft.description = ""
        XCTAssertNil(draft.validate())
    }

    func testReadsReceiptsWithAndWithoutADescription() throws {
        let json = """
        [{"id":"a","expense_date":"2026-10-14","nature_of_expense":"Supper","company":"Cabstrut","names":"Pedro",
          "amount":229.9,"image_path":null,"created_at":"2026-10-14T12:00:00Z","description":"Client dinner"},
         {"id":"b","expense_date":"2026-10-15","nature_of_expense":"Lunch","company":"Cabstrut","names":"Pedro",
          "amount":100,"image_path":"u/p.jpg","created_at":"2026-10-15T12:00:00Z"}]
        """
        let rows = try JSONDecoder().decode([Receipt].self, from: Data(json.utf8))
        XCTAssertEqual(rows.map(\.description), ["Client dinner", ""])
        XCTAssertEqual(rows[0].draft.description, "Client dinner")
        XCTAssertEqual(rows[1].imagePath, "u/p.jpg")
        XCTAssertNil(rows[0].imagePath)
    }

    func testTheClaimFormUsesTheChosenCurrency() throws {
        let month = YearMonth(year: 2026, month: 10)
        let one = [Receipt(id: "a", expenseDate: "2026-10-14", natureOfExpense: "Supper", company: "Cabstrut", names: "Pedro", amount: 229.9, imagePath: nil, createdAt: "2026-10-14T12:00:00Z")]
        // The .xlsx is zipped without compression, so its text can be searched as it is.
        let inRand = String(decoding: ClaimForm.xlsx(claimant: "Pedro", month: month, receipts: one), as: UTF8.self)
        XCTAssertTrue(inRand.contains("&quot;R&quot;\\ #,##0.00"))
        let dollar = try XCTUnwrap(Currency.withCode("USD"))
        let inDollars = String(decoding: ClaimForm.xlsx(claimant: "Pedro", month: month, receipts: one, currency: dollar), as: UTF8.self)
        XCTAssertTrue(inDollars.contains("&quot;$&quot;\\ #,##0.00"))
        XCTAssertFalse(inDollars.contains("&quot;R&quot;"))
    }

    func testPutsReceiptPhotosInAPDF() throws {
        let photo = UIGraphicsImageRenderer(size: CGSize(width: 600, height: 900)).image { context in
            UIColor(white: 0.9, alpha: 1).setFill()
            context.fill(CGRect(x: 0, y: 0, width: 600, height: 900))
            UIColor(white: 0.2, alpha: 1).setFill()
            for row in 0..<12 { context.fill(CGRect(x: 60, y: 80 + row * 60, width: 480 - (row % 3) * 90, height: 14)) }
        }
        var first = Receipt(id: "a", expenseDate: "2026-10-14", natureOfExpense: "Supper", company: "Cabstrut", names: "Pedro/Victor", amount: 229.9, imagePath: "u/a.jpg", createdAt: "2026-10-14T12:00:00Z")
        first.description = "Dinner with the client after the site visit"
        let second = Receipt(id: "b", expenseDate: "2026-10-15", natureOfExpense: "Lunch", company: "HellermannTyton", names: "Pedro", amount: 100, imagePath: "u/b.jpg", createdAt: "2026-10-15T12:00:00Z")
        let pages = [ReceiptPDF.Page(receipt: first, photo: photo), ReceiptPDF.Page(receipt: second, photo: nil)]

        let data = ReceiptPDF.data(title: "Receipt photos October 2026", pages: pages, currency: .rand)
        XCTAssertEqual(Array(data.prefix(4)), Array("%PDF".utf8))
        let provider = try XCTUnwrap(CGDataProvider(data: data as CFData))
        XCTAssertEqual(CGPDFDocument(provider)?.numberOfPages, 2)
        XCTAssertEqual(ReceiptPDF.fileName(for: YearMonth(year: 2026, month: 10)), "Receipt photos Oct 2026.pdf")

        if let folder = ProcessInfo.processInfo.environment["SAMPLE_DIR"], !folder.isEmpty {
            try data.write(to: URL(fileURLWithPath: folder).appendingPathComponent("sample-receipt-photos.pdf"))
        }
    }
}

final class ReceiptReaderTests: XCTestCase {
    /// A piece of print at a place on the receipt. `top` is counted from the top, 0 to 1.
    private func line(_ text: String, left: CGFloat = 0.1, top: CGFloat, width: CGFloat = 0.8, height: CGFloat = 0.02) -> PrintedLine {
        PrintedLine(text: text, box: CGRect(x: left, y: 1 - top - height, width: width, height: height))
    }

    private var tillSlip: [PrintedLine] {
        [
            line("PICK N PAY", left: 0.3, top: 0.04, width: 0.4, height: 0.04),
            line("Family Store Sandton", top: 0.10),
            line("TAX INVOICE", top: 0.13),
            line("VAT No 4123456789", top: 0.16),
            line("Tel 011 555 1234", top: 0.19),
            line("14.10.2026 12:30", top: 0.22),
            line("Milk 2L          32.99", top: 0.30),
            line("Bread            18.50", top: 0.33),
            line("SUBTOTAL         51.49", top: 0.40),
            line("VAT 15.00%        6.72", top: 0.43),
            // The label and its figure read as two pieces on the same row.
            line("TOTAL", left: 0.1, top: 0.48, width: 0.2),
            line("58.21", left: 0.7, top: 0.481, width: 0.15),
            line("CASH TENDERED   100.00", top: 0.53),
            line("CHANGE           41.79", top: 0.56),
            line("THANK YOU FOR SHOPPING", top: 0.70),
        ]
    }

    func testFindsMoneyButNotPercentagesOrDates() {
        XCTAssertEqual(ReceiptReader.amounts(in: "TOTAL R 1 250.00"), [Decimal(1250)])
        XCTAssertEqual(ReceiptReader.amounts(in: "2 x 45.00   90.00"), [Decimal(45), Decimal(90)])
        XCTAssertEqual(ReceiptReader.amounts(in: "Total 229,90"), [Decimal(string: "229.9")])
        XCTAssertEqual(ReceiptReader.amounts(in: "VAT 15.00%"), [])
        XCTAssertEqual(ReceiptReader.amounts(in: "14.10.2026 12:30"), [])
        XCTAssertEqual(ReceiptReader.amounts(in: "Tel 011 555 1234"), [])
    }

    func testReadsTheCompanyAndTotalOffATillSlip() {
        let reading = ReceiptReader.interpret(tillSlip, today: "2026-12-29", monthFirst: false)
        XCTAssertEqual(reading.company, "Pick N Pay")
        XCTAssertEqual(reading.amount, Decimal(string: "58.21"))
        XCTAssertEqual(reading.date, "2026-10-14")
    }

    func testReadsDatesInTheirManyFormats() {
        let christmas = ["2026-12-25"]
        for written in [
            "25/12/2026", "25-12-2026", "25.12.2026", "25/12/26", "2026-12-25", "2026/12/25",
            "25 Dec 2026", "25-Dec-26", "25 December 2026", "25Dec2026", "25th Dec 2026",
            "Dec 25, 2026", "December 25 2026", "12/25/2026",
            "ORD #33-REG #18- 25/12/2026 18:48:56", "REG #18-25/12/2026 18:48:56", "DATE & TIME   25/12/2026  18:52:48",
        ] {
            XCTAssertEqual(ReceiptReader.dates(in: written), christmas, written)
        }
        XCTAssertEqual(ReceiptReader.dates(in: "3/4/2026"), ["2026-04-03"])
        XCTAssertEqual(ReceiptReader.dates(in: "3/4/2026", monthFirst: true), ["2026-03-04"])
        XCTAssertEqual(ReceiptReader.dates(in: "5 may 26"), ["2026-05-05"])

        for notADate in [
            "Tel: 021 557 1131. Vat: 4220257911", "25 Dec 18:48", "EXP 12/28", "TOTAL INCLUDES VAT OF 15% 18.75",
            "1 McF Pistachio KK 49.90", "31/02/2026", "25/13/2026", "AUTH & STAN 651110 254601", "Invoice 2026-000123",
        ] {
            XCTAssertEqual(ReceiptReader.dates(in: notADate), [], notADate)
        }
    }

    func testChoosesTheReceiptsDateFromSeveral() {
        // A fast-food slip as the phone really read it: the date twice, among other numbers.
        let fastFood = [
            line("1833", top: 0.05, height: 0.04),
            line("McDonald's South Africa", top: 0.09),
            line("Tel: 021 557 1131. Vat: 4220257911", top: 0.15),
            line("ORD #33-REG #18- 25/12/2026 18:48:56", top: 0.22),
            line("Take-Out Total (incl VAT)   143.70", top: 0.40),
            line("TOTAL INCLUDES VAT OF 15%    18.75", top: 0.46),
            line("DATE & TIME   25/12/2026  18:52:48", top: 0.60),
            line("TOTAL ZAR", left: 0.1, top: 0.80, width: 0.2),
            line("143.70", left: 0.75, top: 0.80, width: 0.15),
        ]
        let reading = ReceiptReader.interpret(fastFood, today: "2026-12-29", monthFirst: false)
        XCTAssertEqual(reading.date, "2026-12-25")
        XCTAssertEqual(reading.amount, Decimal(string: "143.7"))
        XCTAssertEqual(reading.company, "McDonald's South Africa")

        func date(_ texts: [String], today: String = "2026-12-29") -> String? {
            let lines = texts.enumerated().map { line($1, top: 0.1 + CGFloat($0) * 0.05) }
            return ReceiptReader.date(in: lines, today: today, monthFirst: false)
        }
        // A date after today is a "valid until" or an expiry, not the day of the purchase.
        XCTAssertEqual(date(["Valid until 31/01/2027", "24/12/2026 10:15"]), "2026-12-24")
        // A date from long ago is something like the year the shop opened.
        XCTAssertEqual(date(["Est. 01/03/1998", "24/12/2026"]), "2026-12-24")
        // The one printed most often wins; on a tie, the later one.
        XCTAssertEqual(date(["20/12/2026", "24/12/2026", "20/12/2026"]), "2026-12-20")
        XCTAssertEqual(date(["20/12/2026", "24/12/2026"]), "2026-12-24")
        XCTAssertNil(date(["No date here", "143.70"]))
        XCTAssertNil(date(["31/01/2027"]))
    }

    func testPrefersACompanyClaimedBefore() {
        let lines = [
            line("TAX INVOICE", top: 0.05),
            line("HELLERMANNTYTON (PTY) LTD", top: 0.10),
            line("TOTAL DUE R 1 250.00", top: 0.50),
            line("Amount tendered 1 300.00", top: 0.55),
        ]
        let reading = ReceiptReader.interpret(lines, knownCompanies: ["Cabstrut", "HellermannTyton"], today: "2026-12-29", monthFirst: false)
        XCTAssertEqual(reading.company, "HellermannTyton")
        XCTAssertEqual(reading.amount, Decimal(1250))
        // Without the history it takes the line as printed.
        XCTAssertEqual(ReceiptReader.interpret(lines).company?.hasPrefix("Hellermanntyton"), true)
    }

    func testFallsBackToTheLargestFigureThatIsNotPayment() {
        let lines = [
            line("The Daily Grind", top: 0.05),
            line("Coffee   35.00", top: 0.30),
            line("Muffin   28.00", top: 0.33),
            line("63.00", top: 0.40),
            line("CASH    100.00", top: 0.45),
        ]
        let reading = ReceiptReader.interpret(lines)
        XCTAssertEqual(reading.company, "The Daily Grind")
        XCTAssertEqual(reading.amount, Decimal(63))
    }

    func testGivesNothingWhenThereIsNothingToRead() {
        XCTAssertEqual(ReceiptReader.interpret([]), ReceiptReading(company: nil, amount: nil, date: nil))
        XCTAssertNil(ReceiptReader.interpret([line("4123456789", top: 0.1)]).company)
    }

    /// The real thing: Apple's text recognition reading a made-up slip. What it read is written
    /// down for the build to show. It isn't judged on a simulator, where Vision can't be trusted.
    func testReportsWhatTextRecognitionReads() throws {
        let size = CGSize(width: 900, height: 1300)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let photo = UIGraphicsImageRenderer(size: size, format: format).image { context in
            UIColor.white.setFill()
            context.fill(CGRect(origin: .zero, size: size))
            func write(_ text: String, x: CGFloat, y: CGFloat, size: CGFloat) {
                let font = UIFont.monospacedSystemFont(ofSize: size, weight: .semibold)
                NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: UIColor.black]).draw(at: CGPoint(x: x, y: y))
            }
            write("PICK N PAY", x: 250, y: 60, size: 64)
            write("TAX INVOICE", x: 310, y: 170, size: 36)
            write("25/12/2026 18:48:56", x: 220, y: 260, size: 36)
            write("Milk 2L", x: 80, y: 400, size: 40)
            write("32.99", x: 660, y: 400, size: 40)
            write("Bread", x: 80, y: 470, size: 40)
            write("18.50", x: 660, y: 470, size: 40)
            write("TOTAL", x: 80, y: 640, size: 48)
            write("51.49", x: 640, y: 640, size: 48)
            write("CASH", x: 80, y: 740, size: 40)
            write("100.00", x: 630, y: 740, size: 40)
        }
        let lines = ReceiptReader.printedLines(in: photo)
        let reading = ReceiptReader.interpret(lines, today: "2026-12-29", monthFirst: false)

        if let folder = ProcessInfo.processInfo.environment["SAMPLE_DIR"], !folder.isEmpty {
            let base = URL(fileURLWithPath: folder)
            try photo.jpegData(compressionQuality: 0.8)?.write(to: base.appendingPathComponent("receipt-to-read.jpg"))
            let amount = reading.amount.map { "\($0)" } ?? "none"
            let report = "Text recognition read \(lines.count) pieces: \(lines.map(\.text))\ncompany: \(reading.company ?? "none"), amount: \(amount), date: \(reading.date ?? "none")"
            try Data(report.utf8).write(to: base.appendingPathComponent("receipt-read.txt"))
        }

        #if targetEnvironment(simulator)
        throw XCTSkip("Reported only on a simulator; see receipt-read.txt")
        #else
        XCTAssertEqual(reading.company, "Pick N Pay")
        XCTAssertEqual(reading.amount, Decimal(string: "51.49"))
        XCTAssertEqual(reading.date, "2026-12-25")
        #endif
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
