import Foundation

extension Double {
    /// The amount as an exact decimal: 229.9 becomes 229.9, not 229.90000000000000568.
    var decimal: Decimal { Decimal(string: "\(self)", locale: posix) ?? Decimal(self) }

    /// "229.90", for the amount field.
    var moneyText: String { String(format: "%.2f", locale: posix, self) }
}

private let posix = Locale(identifier: "en_US_POSIX")

private let randFormatter: NumberFormatter = {
    let formatter = NumberFormatter()
    formatter.locale = Locale(identifier: "en_US")
    formatter.numberStyle = .decimal
    formatter.usesGroupingSeparator = true
    formatter.minimumFractionDigits = 2
    formatter.maximumFractionDigits = 2
    return formatter
}()

/// "R 1,100.00", like the claim form's Amount column.
func formatRand(_ amount: Decimal) -> String {
    "R " + (randFormatter.string(from: amount as NSDecimalNumber) ?? "\(amount)")
}

func formatRand(_ amount: Double) -> String {
    formatRand(amount.decimal)
}

/// Accepts "1100", "R 1 100.50", "1,100.50", "1,100" and "1100,50".
func parseAmount(_ text: String) -> Decimal? {
    var compact = text.trimmingCharacters(in: .whitespacesAndNewlines)
    if compact.hasPrefix("R") { compact.removeFirst() }
    compact = compact.replacingOccurrences(of: " ", with: "").replacingOccurrences(of: "\u{00A0}", with: "")

    let normalised: String
    if compact.contains(".") {
        normalised = compact.replacingOccurrences(of: ",", with: "")
    } else if compact.filter({ $0 == "," }).count == 1,
              compact.range(of: #",\d{1,2}$"#, options: .regularExpression) != nil {
        // A single comma followed by 1 or 2 digits at the end is a decimal comma; otherwise it groups thousands.
        normalised = compact.replacingOccurrences(of: ",", with: ".")
    } else {
        normalised = compact.replacingOccurrences(of: ",", with: "")
    }

    // Decimal(string:) accepts "12abc" as 12, so check the shape first.
    guard normalised.range(of: #"^[+-]?(\d+\.?\d*|\.\d+)$"#, options: .regularExpression) != nil else { return nil }
    return Decimal(string: normalised, locale: posix)
}

/// Dates travel as ISO strings (yyyy-MM-dd), the same as the database column.
enum ISODay {
    private static let utc: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? .gmt
        return calendar
    }()

    /// The device's time zone with the Gregorian calendar. The device's own calendar may be Buddhist
    /// or Japanese, where the year is a different number, and dates here are always Gregorian.
    static let local: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        return calendar
    }()

    /// Year, month and day of a valid ISO date, or nil.
    static func parts(_ iso: String) -> (year: Int, month: Int, day: Int)? {
        let trimmed = iso.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.range(of: #"^\d{4}-\d{2}-\d{2}$"#, options: .regularExpression) != nil else { return nil }
        let numbers = trimmed.split(separator: "-").compactMap { Int($0) }
        guard numbers.count == 3 else { return nil }
        let month = YearMonth(year: numbers[0], month: numbers[1])
        guard (1...12).contains(numbers[1]), (1...month.dayCount).contains(numbers[2]) else { return nil }
        return (numbers[0], numbers[1], numbers[2])
    }

    static func isValid(_ iso: String) -> Bool { parts(iso) != nil }

    /// "27 Oct 2026", or the raw text if it isn't a date.
    static func display(_ iso: String) -> String {
        guard let p = parts(iso) else { return iso }
        return "\(p.day) \(YearMonth.shortNames[p.month - 1]) \(p.year)"
    }

    /// The ISO date as a Date at midnight in the device's time zone, for the date picker.
    static func localDate(_ iso: String) -> Date? {
        guard let p = parts(iso) else { return nil }
        return local.date(from: DateComponents(year: p.year, month: p.month, day: p.day))
    }

    /// The ISO date for a Date chosen in the device's time zone.
    static func string(fromLocal date: Date) -> String {
        let p = local.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", p.year ?? 1970, p.month ?? 1, p.day ?? 1)
    }

    /// Excel's day number for the date: days since 30 December 1899.
    static func excelSerial(_ iso: String) -> Int? {
        guard let p = parts(iso),
              let day = utc.date(from: DateComponents(year: p.year, month: p.month, day: p.day)),
              let epoch = utc.date(from: DateComponents(year: 1899, month: 12, day: 30))
        else { return nil }
        return utc.dateComponents([.day], from: epoch, to: day).day
    }
}
