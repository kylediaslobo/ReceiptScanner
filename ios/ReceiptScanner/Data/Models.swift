import Foundation

/// A saved receipt row from public.receipts: one line on the expense claim form.
struct Receipt: Codable, Identifiable, Hashable {
    let id: String
    /// ISO date, yyyy-MM-dd.
    let expenseDate: String
    let natureOfExpense: String
    /// The company that issued the receipt: the shop or restaurant. May be empty.
    let company: String
    let names: String
    let amount: Double
    let imagePath: String?
    let createdAt: String
    /// The reason for the expense, in the user's words. May be empty.
    var description = ""
    /// The company the claimant went to see. Empty on receipts saved before it was asked for.
    var visitedCompany = ""

    /// What goes in the claim form's "Company" column: the company visited, or for an older
    /// receipt without one, the company that issued the receipt.
    var formCompany: String { visitedCompany.isBlank ? company : visitedCompany }

    enum CodingKeys: String, CodingKey {
        case id, company, names, amount, description
        case visitedCompany = "visited_company"
        case expenseDate = "expense_date"
        case natureOfExpense = "nature_of_expense"
        case imagePath = "image_path"
        case createdAt = "created_at"
    }
}

extension Receipt {
    /// Written out so that a row without a description or a visited company still decodes. In an extension, so the
    /// member-by-member initialiser is kept.
    init(from decoder: Decoder) throws {
        let row = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            id: try row.decode(String.self, forKey: .id),
            expenseDate: try row.decode(String.self, forKey: .expenseDate),
            natureOfExpense: try row.decode(String.self, forKey: .natureOfExpense),
            company: try row.decode(String.self, forKey: .company),
            names: try row.decode(String.self, forKey: .names),
            amount: try row.decode(Double.self, forKey: .amount),
            imagePath: try row.decodeIfPresent(String.self, forKey: .imagePath),
            createdAt: try row.decode(String.self, forKey: .createdAt),
            description: try row.decodeIfPresent(String.self, forKey: .description) ?? "",
            visitedCompany: try row.decodeIfPresent(String.self, forKey: .visitedCompany) ?? ""
        )
    }
}

/// The prompted fields from earlier receipts, used to suggest values on the review screen.
struct PastChoice: Codable {
    let natureOfExpense: String
    let company: String
    let visitedCompany: String

    enum CodingKeys: String, CodingKey {
        case company
        case natureOfExpense = "nature_of_expense"
        case visitedCompany = "visited_company"
    }
}

/// A stored photo, for the "Recent photos" recovery screen.
struct StoredImage: Codable, Identifiable, Hashable {
    let name: String
    let createdAt: String

    var id: String { name }

    enum CodingKeys: String, CodingKey {
        case name
        case createdAt = "created_at"
    }
}

/// A calendar month, e.g. October 2026. Receipts are grouped and exported by month.
struct YearMonth: Hashable, Comparable, Identifiable {
    let year: Int
    let month: Int

    var id: Int { year * 100 + month }

    static func < (lhs: YearMonth, rhs: YearMonth) -> Bool {
        (lhs.year, lhs.month) < (rhs.year, rhs.month)
    }

    /// The month of an ISO date such as "2026-10-14".
    init?(isoDate: String) {
        let parts = isoDate.split(separator: "-")
        guard parts.count >= 2, let year = Int(parts[0]), let month = Int(parts[1]), (1...12).contains(month) else {
            return nil
        }
        self.year = year
        self.month = month
    }

    init(year: Int, month: Int) {
        self.year = year
        self.month = month
    }

    /// The month containing `date`, in the device's time zone.
    init(containing date: Date, calendar: Calendar = ISODay.local) {
        let parts = calendar.dateComponents([.year, .month], from: date)
        self.year = parts.year ?? 1970
        self.month = parts.month ?? 1
    }

    var previous: YearMonth {
        month == 1 ? YearMonth(year: year - 1, month: 12) : YearMonth(year: year, month: month - 1)
    }

    /// "2026-10-01"
    var firstDay: String { String(format: "%04d-%02d-01", year, month) }

    /// "2026-10-31"
    var lastDay: String { String(format: "%04d-%02d-%02d", year, month, dayCount) }

    var dayCount: Int {
        switch month {
        case 4, 6, 9, 11: return 30
        case 2: return (year % 4 == 0 && year % 100 != 0) || year % 400 == 0 ? 29 : 28
        default: return 31
        }
    }

    /// "October 2026"
    var label: String { "\(Self.longNames[month - 1]) \(year)" }

    /// "Oct 2026"
    var shortLabel: String { "\(Self.shortNames[month - 1]) \(year)" }

    static let longNames = [
        "January", "February", "March", "April", "May", "June",
        "July", "August", "September", "October", "November", "December",
    ]
    static let shortNames = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
}

/// One month's receipts, for the list sections and the export sheet.
struct MonthGroup: Identifiable {
    let month: YearMonth
    let receipts: [Receipt]

    var id: YearMonth { month }
    var total: Decimal { receipts.total }
}

extension Receipt {
    var month: YearMonth? { YearMonth(isoDate: expenseDate) }
}

extension Array where Element == Receipt {
    var total: Decimal { reduce(Decimal.zero) { $0 + $1.amount.decimal } }

    /// Receipts by the month of their expense date, newest month first.
    var byMonth: [MonthGroup] {
        var groups: [YearMonth: [Receipt]] = [:]
        for receipt in self {
            guard let month = receipt.month else { continue }
            groups[month, default: []].append(receipt)
        }
        return groups.keys.sorted(by: >).map { MonthGroup(month: $0, receipts: groups[$0] ?? []) }
    }
}

/// An error whose message is written for the person using the app.
struct AppError: LocalizedError, Equatable {
    let message: String

    init(_ message: String) {
        self.message = message
    }

    var errorDescription: String? { message }

    static let signedOut = AppError("You're signed out. Sign in again.")
}

/// True when a request stopped because its screen went away, which isn't worth telling anyone about.
func isCancellation(_ error: Error) -> Bool {
    error is CancellationError || (error as? URLError)?.code == .cancelled
}

/// Turns any error into a sentence the UI can show.
func userMessage(for error: Error) -> String {
    if let error = error as? AppError { return error.message }
    if let error = error as? HTTPError { return error.userMessage }
    if error is URLError { return "No connection. Check your internet and try again." }
    return "Something went wrong. Try again."
}
