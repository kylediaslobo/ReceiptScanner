import Foundation

/// The editable state of a receipt on the review screen. Text fields stay Strings so the user can
/// type freely; `validate` and `saveParams` convert back to typed values.
struct ReceiptDraft: Equatable {
    var id: String?
    /// ISO date, yyyy-MM-dd. Blank until picked.
    var date = ""
    var natureOfExpense = ""
    /// The company that issued the receipt. Optional.
    var company = ""
    var names = ""
    var amount = ""
    var imagePath: String?
    /// The reason for the expense. Optional.
    var description = ""
    /// The company the claimant went to see. It is the claim form's "Company" column.
    var visitedCompany = ""

    /// A message describing the first problem, or nil if the draft can be saved.
    func validate() -> String? {
        if date.isBlank { return "Pick the date" }
        if !ISODay.isValid(date) { return "That date isn't valid" }
        if natureOfExpense.isBlank { return "Add the nature of expense" }
        if visitedCompany.isBlank { return "Add the company you visited" }
        if names.isBlank { return "Add the names" }
        if amount.isBlank { return "Add the amount" }
        if parseAmount(amount) == nil { return "The amount isn't a number" }
        let limited = [
            ("Nature of expense", natureOfExpense), ("Company visited", visitedCompany),
            ("Names", names), ("Bought from", company),
        ]
        if let tooLong = limited.first(where: { $0.1.trimmed.count > 200 }) {
            return "\(tooLong.0) is too long"
        }
        if description.trimmed.count > 500 { return "Description is too long" }
        return nil
    }

    /// Arguments for the save_receipt database function.
    var saveParams: [String: Any] {
        var receipt: [String: Any] = [
            "expense_date": date.trimmed,
            "nature_of_expense": natureOfExpense.trimmed,
            "company": company.trimmed,
            "visited_company": visitedCompany.trimmed,
            "names": names.trimmed,
            "description": description.trimmed,
            "amount": NSNull(),
            "image_path": NSNull(),
        ]
        if let value = parseAmount(amount) { receipt["amount"] = NSDecimalNumber(decimal: value) }
        if let imagePath { receipt["image_path"] = imagePath }
        if let id { receipt["id"] = id }
        return ["p_receipt": receipt]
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
            imagePath: imagePath,
            description: description,
            visitedCompany: visitedCompany
        )
    }
}

extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
    var isBlank: Bool { trimmed.isEmpty }
}
