import Foundation

/// One month of receipts as the "Entertainment & Expense Claims" form: same columns, merged cells,
/// shading, money format and formulas as the company's .xls template, with section B, totals,
/// signature and authorisation blocks left for filling in by hand.
enum ClaimForm {
    // Columns of the claim form.
    private static let A = 0, B = 1, C = 2, D = 3, E = 4, F = 5, G = 6, H = 7

    /// The form always has room for at least this many entries, like the blank template.
    private static let minEntryRows = 18
    private static let firstEntryRow = 8

    /// "Entertainment & Expense Claims Oct 2026.xlsx"
    static func fileName(for month: YearMonth) -> String {
        "Entertainment & Expense Claims \(month.shortLabel).xlsx"
    }

    /// The finished form as the bytes of an .xlsx file.
    static func xlsx(claimant: String, month: YearMonth, receipts: [Receipt], currency: Currency = .rand) -> Data {
        sheet(claimant: claimant, month: month, receipts: receipts, currency: currency).data()
    }

    static func sheet(claimant: String, month: YearMonth, receipts: [Receipt], currency: Currency = .rand) -> XlsxWriter {
        typealias Style = XlsxWriter.Style

        var x = XlsxWriter(sheetName: "Claims \(month.shortLabel)", currencySymbol: currency.symbol)
        for (col, width) in [10.8, 23.8, 22.8, 14.0, 10.8, 14.0, 13.9, 14.0].enumerated() {
            x.columnWidth(col, width)
        }

        let plain = Style()
        let bold = Style(bold: true)
        let right = Style(align: .right)
        let boldRight = Style(bold: true, align: .right)
        let header = Style(bold: true, shaded: true, borders: .box, align: .center)
        let box = Style(borders: .box, align: .left)
        let shadedLine = Style(shaded: true, borders: XlsxWriter.Borders(bottom: true), align: .center)
        let money = Style(borders: .box, format: .rand)
        let shadedMoney = Style(shaded: true, borders: .box, align: .right, format: .rand)
        let bar = Style(bold: true, shaded: true, borders: .box, align: .left)

        // Header
        x.rowHeight(2, 19.2)
        x.rowHeight(3, 19.2)
        x.text(2, A, "Name", right)
        x.merge(2, B, C, .text(claimant), shadedLine)
        x.text(2, F, "Month Ending", Style(align: .center))
        x.merge(2, G, H, .date(month.lastDay), shadedLine.with { $0.format = .month })
        x.text(5, A, "N.B. : VOUCHERS MUST BE ATTACHED", plain)
        x.merge(6, A, F, .text("A.   Entertainment"), bold.with { $0.align = .left })

        // Section A: one row per receipt
        x.text(7, A, "Date", header)
        x.merge(7, B, C, .text("Nature of Expense"), header)
        x.merge(7, D, E, .text("Company"), header)
        x.merge(7, F, G, .text("Names"), header)
        x.text(7, H, "Amount", header)

        let sorted = receipts.sorted { ($0.expenseDate, $0.createdAt) < ($1.expenseDate, $1.createdAt) }
        let entryRows = max(sorted.count, minEntryRows)
        let lastEntryRow = firstEntryRow + entryRows - 1
        let dateStyle = box.with {
            $0.align = .center
            $0.format = .date
        }
        for i in 0..<entryRows {
            let row = firstEntryRow + i
            let r: Receipt? = i < sorted.count ? sorted[i] : nil
            x.set(row, A, r.map { XlsxWriter.Value.date($0.expenseDate) }, dateStyle)
            x.merge(row, B, C, r.map { XlsxWriter.Value.text($0.natureOfExpense) }, box)
            // The company the claimant went to see.
            x.merge(row, D, E, r.map { XlsxWriter.Value.text($0.formCompany) }, box)
            x.merge(row, F, G, r.map { XlsxWriter.Value.text($0.names) }, box)
            x.set(row, H, r.map { XlsxWriter.Value.number($0.amount.decimal) }, money)
        }

        let subTotalA = sorted.total
        let sub = lastEntryRow + 1
        x.rowHeight(sub, 15.6)
        x.text(sub, G, "Ent. Sub Total A", right)
        x.set(sub, H, .formula("SUM(H\(firstEntryRow):H\(lastEntryRow))", cached: subTotalA), shadedMoney)

        // Section B: motor car, left blank for hand entry
        let zero = Decimal.zero
        x.merge(sub + 2, A, H, .text("B.   Motor Car Cash Disbursement/ (Private Mileage Costs)"), bar)
        x.rowHeight(sub + 3, 7.95)
        x.merge(sub + 4, B, C, .text("Company"), header)
        x.merge(sub + 4, E, F, .text("Private"), header)
        for (i, label) in ["Petrol", "Oil", "Other"].enumerated() {
            let row = sub + 5 + i
            x.text(row, A, label, right)
            x.merge(row, B, C, nil, money)
            x.merge(row, E, F, nil, money)
        }
        let carTotals = sub + 8
        x.merge(carTotals, B, C, .formula("B\(sub + 5)+B\(sub + 6)+B\(sub + 7)", cached: zero), shadedMoney)
        x.merge(carTotals, E, F, .formula("E\(sub + 5)+E\(sub + 6)+E\(sub + 7)", cached: zero), shadedMoney)
        let subTotalB = sub + 9
        x.text(subTotalB, G, "Car Sub Total B  ", right)
        x.set(subTotalB, H, .formula("B\(carTotals)+E\(carTotals)", cached: zero), shadedMoney)
        x.merge(sub + 10, A, H, nil, bar)

        // Totals
        let totalRow = sub + 11
        let advanceRow = sub + 12
        let dueRow = sub + 13
        x.text(totalRow, G, "Total (A+B)", right)
        x.set(totalRow, H, .formula("H\(sub)+H\(subTotalB)", cached: subTotalA), money.with {
            $0.bold = true
            $0.align = .right
        })
        x.text(advanceRow, G, "Less Advance", right)
        x.set(advanceRow, H, nil, money)
        x.text(dueRow, G, "Amount Due ", right)
        x.set(dueRow, H, .formula("H\(totalRow)-H\(advanceRow)", cached: subTotalA), shadedMoney.with { $0.bold = true })

        // Speedometer and exchange rate
        let reading = Style(borders: .box, align: .right, format: .decimal)
        x.text(dueRow, A, "Speedometer Reading.", bold.with { $0.align = .left })
        x.text(dueRow + 1, A, "Month End:", Style(align: .left))
        x.set(dueRow + 1, B, nil, reading.with { $0.bold = true })
        x.text(dueRow + 1, C, "Km", plain)
        x.text(dueRow + 1, G, "REO: US $ 1:00=", right)
        x.text(dueRow + 2, A, "Start Month:", Style(align: .left))
        x.set(dueRow + 2, B, nil, reading)
        x.text(dueRow + 2, C, "Km", plain)
        x.text(dueRow + 2, G, "US $ 1:00", right)
        x.set(dueRow + 3, B, .formula("B\(dueRow + 1)-B\(dueRow + 2)", cached: zero), reading.with {
            $0.bold = true
            $0.shaded = true
        })
        x.text(dueRow + 3, C, "Km", plain)

        // Signature and authorisation
        let signatureRow = dueRow + 6
        x.text(signatureRow, F, "Signature", boldRight)
        x.merge(signatureRow, G, H, nil, shadedLine)
        x.rowHeight(signatureRow + 1, 9.0)
        for col in A...H {
            x.set(signatureRow + 1, col, nil, Style(borders: XlsxWriter.Borders(bottom: true)))
        }
        let authRow = signatureRow + 2
        x.merge(authRow, A, H, .text("AUTHORISATION"), bar)
        for (i, label) in ["H.O.D", "Div. Man/Director", "MD", "Checked By: (Cash Book)"].enumerated() {
            x.merge(authRow + 1, i * 2, i * 2 + 1, .text(label), header.with { $0.bold = false })
            x.merge(authRow + 2, i * 2, i * 2 + 1, nil, Style(borders: .box))
        }
        x.rowHeight(authRow + 2, 43.95)

        return x
    }
}

extension XlsxWriter.Style {
    /// A copy with some properties changed.
    func with(_ change: (inout XlsxWriter.Style) -> Void) -> XlsxWriter.Style {
        var copy = self
        change(&copy)
        return copy
    }
}
