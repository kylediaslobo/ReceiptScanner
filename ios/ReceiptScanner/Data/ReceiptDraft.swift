import Foundation

/// The editable state of a receipt on the review screen. Text fields stay Strings so the user can
/// type freely; `validate` and `saveParams` convert back to typed values.
struct ReceiptDraft: Equatable {
    var id: String?
    /// ISO date, yyyy-MM-dd. Blank until read from the receipt or picked.
    var date = ""
    var natureOfExpense = ""
    var company = ""
    var names = ""
    var amount = ""
    var imagePath: String?

    /// A message describing the first problem, or nil if the draft can be saved.
    func validate() -> String? {
        if date.isBlank { return "Pick the date" }
        if !ISODay.isValid(date) { return "That date isn't valid" }
        if natureOfExpense.isBlank { return "Add the nature of expense" }
        if company.isBlank { return "Add the company" }
        if names.isBlank { return "Add the names" }
        if amount.isBlank { return "Add the amount" }
        if parseAmount(amount) == nil { return "The amount isn't a number" }
        let limited = [("Nature of expense", natureOfExpense), ("Company", company), ("Names", names)]
        if let tooLong = limited.first(where: { $0.1.trimmed.count > 200 }) {
            return "\(tooLong.0) is too long"
        }
        return nil
    }

    /// Arguments for the save_receipt database function.
    var saveParams: [String: Any] {
        var receipt: [String: Any] = [
            "expense_date": date.trimmed,
            "nature_of_expense": natureOfExpense.trimmed,
            "company": company.trimmed,
            "names": names.trimmed,
            "amount": NSNull(),
            "image_path": NSNull(),
        ]
        if let value = parseAmount(amount) { receipt["amount"] = NSDecimalNumber(decimal: value) }
        if let imagePath { receipt["image_path"] = imagePath }
        if let id { receipt["id"] = id }
        return ["p_receipt": receipt]
    }
}

extension ExtractedReceipt {
    /// `names` is the claimant's default for the Names column; receipts don't print it.
    func draft(names: String) -> ReceiptDraft {
        ReceiptDraft(
            date: expenseDate.flatMap { ISODay.isValid($0) ? $0.trimmed : nil } ?? "",
            names: names,
            amount: amount?.moneyText ?? "",
            imagePath: imagePath
        )
    }
}

extension Receipt {
    var draft: ReceiptDraft {
        ReceiptDraft(
            id: id,
            date: expenseDate,
            natureOfExpense: natureOfExpense,
            company: company,
            names: names,
            amount: amount.moneyText,
            imagePath: imagePath
        )
    }
}

extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
    var isBlank: Bool { trimmed.isEmpty }

    /// "Pedro Dias Lobo" -> "Pedro".
    var firstName: String { trimmed.split(separator: " ").first.map(String.init) ?? "" }
}
