import Foundation
import UIKit
import Vision

/// A piece of print found on the receipt and where it sits.
struct PrintedLine: Equatable {
    var text: String
    /// As fractions of the photo, measured from the bottom left, the way Vision reports it.
    var box: CGRect
}

/// What could be worked out from the print. Any part may be missing.
struct ReceiptReading: Equatable {
    var company: String?
    var amount: Decimal?
    /// ISO, yyyy-MM-dd.
    var date: String?
}

/// Reads the date, the company and the total off a receipt photo, to save typing them.
///
/// The print is read by Apple's text recognition on the phone itself: no AI service, nothing sent
/// anywhere and nothing to pay. Working out which line is the company, which figure is the total
/// and which numbers are the date is done by the plain rules below, so it is a first guess for
/// the person to check, not something to trust blindly.
enum ReceiptReader {
    static func read(_ photo: UIImage, knownCompanies: [String]) async -> ReceiptReading {
        let lines = await Task.detached(priority: .userInitiated) { printedLines(in: photo) }.value
        return interpret(lines, knownCompanies: knownCompanies)
    }

    /// Every piece of print Vision can find in the photo. Empty if it finds none or can't run.
    static func printedLines(in photo: UIImage) -> [PrintedLine] {
        guard let image = ImageProcessing.upright(photo, maxEdge: 2400).cgImage else { return [] }
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        // Shop names and prices aren't dictionary words; "correcting" them only does harm.
        request.usesLanguageCorrection = false
        #if targetEnvironment(simulator)
        // A simulator on a build machine has no graphics chip for Vision to use.
        request.usesCPUOnly = true
        #endif
        do {
            try VNImageRequestHandler(cgImage: image, options: [:]).perform([request])
        } catch {
            return []
        }
        return (request.results ?? []).compactMap { observation in
            guard let text = observation.topCandidates(1).first?.string, !text.isBlank else { return nil }
            return PrintedLine(text: text, box: observation.boundingBox)
        }
    }

    /// `today` (ISO) and `monthFirst` are only passed by tests; the app uses the phone's own.
    static func interpret(
        _ lines: [PrintedLine],
        knownCompanies: [String] = [],
        today: String = ISODay.string(fromLocal: Date()),
        monthFirst: Bool = phoneWritesMonthFirst
    ) -> ReceiptReading {
        ReceiptReading(
            company: company(in: lines, known: knownCompanies),
            amount: total(in: lines),
            date: date(in: lines, today: today, monthFirst: monthFirst)
        )
    }

    // MARK: The date

    /// 25/12/2026, 25-12-26, 25.12.2026, 2026-12-25 and 2026/12/25. The same separator both times.
    private static let numericDate = try? NSRegularExpression(
        pattern: #"(?<!\d)(\d{1,4})([/.\-])(\d{1,2})\2(\d{1,4})(?!\d)"#
    )
    private static let monthPrefixes = ["jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec"]
    private static let monthPattern = monthPrefixes.joined(separator: "|")
    /// 25 Dec 2026, 25-Dec-26, 25 December 2026, 3rd Mar 2026 and 25Dec2026. A two-digit "year"
    /// followed by a colon is the hour of a time, as in "25 Dec 18:48".
    private static let dayMonthYear = try? NSRegularExpression(
        pattern: #"(?<!\d)(\d{1,2})(?:st|nd|rd|th)?[\s\-/.,]{0,3}("# + monthPattern + #")[a-z]*[\s\-/.,']{0,3}(\d{4}|\d{2})(?![\d:])"#,
        options: .caseInsensitive
    )
    /// Dec 25, 2026 and December 25 2026.
    private static let monthDayYear = try? NSRegularExpression(
        pattern: #"(?<![a-z])("# + monthPattern + #")[a-z]*\.?\s{0,2}(\d{1,2})(?:st|nd|rd|th)?,?\s{1,2}(\d{4})(?!\d)"#,
        options: .caseInsensitive
    )

    /// True where people write the month before the day (12/25/2026), as in the United States.
    /// It only decides dates that could be read either way, such as 03/04/2026.
    static var phoneWritesMonthFirst: Bool {
        DateFormatter.dateFormat(fromTemplate: "Md", options: 0, locale: .current)?.first == "M"
    }

    /// Every real calendar date written in `text`, as ISO strings.
    static func dates(in text: String, monthFirst: Bool = false) -> [String] {
        var found: [String] = []

        for parts in groups(numericDate, in: text) where parts.count == 5 {
            let (first, second, third) = (parts[1], parts[3], parts[4])
            if first.count == 4 {
                // Year first: 2026-12-25.
                if let iso = isoDate(year: first, month: Int(second), day: Int(third)) { found.append(iso) }
            } else if first.count <= 2, let a = Int(first), let b = Int(second) {
                let monthLeads = a > 12 ? false : (b > 12 ? true : monthFirst)
                if let iso = isoDate(year: third, month: monthLeads ? a : b, day: monthLeads ? b : a) { found.append(iso) }
            }
        }
        for parts in groups(dayMonthYear, in: text) where parts.count == 4 {
            if let iso = isoDate(year: parts[3], month: monthNumber(parts[2]), day: Int(parts[1])) { found.append(iso) }
        }
        for parts in groups(monthDayYear, in: text) where parts.count == 4 {
            if let iso = isoDate(year: parts[3], month: monthNumber(parts[1]), day: Int(parts[2])) { found.append(iso) }
        }
        return found
    }

    /// The receipt's date: the one printed most often, and the latest of those on a tie. Dates
    /// after today or more than five years back are something else, such as a card's expiry or
    /// the year the shop opened.
    static func date(in lines: [PrintedLine], today: String, monthFirst: Bool) -> String? {
        guard let thisYear = ISODay.parts(today)?.year else { return nil }
        let earliest = String(format: "%04d-01-01", thisYear - 5)
        var counts: [String: Int] = [:]
        for iso in lines.flatMap({ dates(in: $0.text, monthFirst: monthFirst) }) where iso <= today && iso >= earliest {
            counts[iso, default: 0] += 1
        }
        return counts.max { ($0.value, $0.key) < ($1.value, $1.key) }?.key
    }

    /// The pieces each match captured; index 0 is the whole match.
    private static func groups(_ pattern: NSRegularExpression?, in text: String) -> [[String]] {
        guard let pattern else { return [] }
        let whole = NSRange(text.startIndex..., in: text)
        return pattern.matches(in: text, range: whole).map { match in
            (0..<match.numberOfRanges).map { index in
                Range(match.range(at: index), in: text).map { String(text[$0]) } ?? ""
            }
        }
    }

    private static func monthNumber(_ name: String) -> Int? {
        monthPrefixes.firstIndex(of: String(name.lowercased().prefix(3))).map { $0 + 1 }
    }

    /// An ISO date if the pieces make a real day. A two-digit year is taken as 20xx.
    private static func isoDate(year: String, month: Int?, day: Int?) -> String? {
        guard let month, let day, var fullYear = Int(year), year.count == 4 || year.count == 2 else { return nil }
        if year.count == 2 { fullYear += 2000 }
        let iso = String(format: "%04d-%02d-%02d", fullYear, month, day)
        return ISODay.isValid(iso) ? iso : nil
    }

    // MARK: The total

    /// Figures with two decimals, such as 229.90, 1,100.50, 1 100.50 and 229,90. Not percentages,
    /// and not the first part of a date such as 14.10.2026.
    private static let moneyPattern = try? NSRegularExpression(
        pattern: #"(?<![\d.,])(?:\d{1,3}(?:[ ,]\d{3})+|\d+)[.,]\d{2}(?![\d%])(?!\s?%)(?![.,/-]\d)"#
    )

    static func amounts(in text: String) -> [Decimal] {
        guard let moneyPattern else { return [] }
        let whole = NSRange(text.startIndex..., in: text)
        return moneyPattern.matches(in: text, range: whole).compactMap { match in
            Range(match.range, in: text).flatMap { parseAmount(String(text[$0])) }
        }
    }

    private static let totalWords = ["total", "amount due", "balance due", "amount payable", "to pay"]
    /// Lines that mention a total but aren't the amount paid.
    private static let notTheTotal = [
        "sub", "excl", "discount", "saving", "point", "item", "qty", "tender", "change", "rounding",
        "vat total", "total vat", "tax total", "total tax",
    ]
    /// What was handed over and what came back, which can both be bigger than the total.
    private static let paymentWords = ["tender", "change", "cash", "paid", "payment"]

    static func isTotalLabel(_ text: String) -> Bool {
        let lowered = text.lowercased()
        return totalWords.contains { lowered.contains($0) } && !notTheTotal.contains { lowered.contains($0) }
    }

    /// The amount paid: the figure on a line labelled as the total, and failing that the largest
    /// figure on the receipt that isn't money handed over or change.
    static func total(in lines: [PrintedLine]) -> Decimal? {
        var labelled: [Decimal] = []
        for line in lines where isTotalLabel(line.text) {
            var figures = amounts(in: line.text)
            if figures.isEmpty {
                // The label and its figure are often read as two separate pieces on one row.
                figures = lines
                    .filter { $0 != line && onSameRow($0, line) && $0.box.minX > line.box.minX }
                    .flatMap { amounts(in: $0.text) }
            }
            if let biggest = figures.max() { labelled.append(biggest) }
        }
        if let total = labelled.max() { return total }

        return lines
            .filter { line in !paymentWords.contains { line.text.lowercased().contains($0) } }
            .flatMap { amounts(in: $0.text) }
            .max()
    }

    private static func onSameRow(_ a: PrintedLine, _ b: PrintedLine) -> Bool {
        abs(a.box.midY - b.box.midY) < max(a.box.height, b.box.height) * 0.6
    }

    // MARK: The company

    /// Whole words that mark a line near the top as something other than the shop's name.
    private static let notANameWords: Set<String> = [
        "invoice", "receipt", "slip", "vat", "tel", "fax", "welcome", "thank", "thanks", "cashier",
        "copy", "customer", "date", "time", "reg", "box", "street", "road", "avenue",
    ]
    /// The same, for web and email addresses, which aren't separate words.
    private static let notANameFragments = ["www", "http", "@"]

    /// A company claimed before, if its name is printed anywhere on the receipt. Otherwise the
    /// first line from the top that reads like a name, or a clearly bigger one just below it.
    static func company(in lines: [PrintedLine], known: [String]) -> String? {
        let printed = lines.map { $0.text.lowercased() }
        for name in known where name.trimmed.count >= 3 {
            let pattern = "\\b" + NSRegularExpression.escapedPattern(for: name.trimmed.lowercased()) + "\\b"
            if printed.contains(where: { $0.range(of: pattern, options: .regularExpression) != nil }) {
                return name
            }
        }

        let fromTheTop = lines.sorted { $0.box.maxY > $1.box.maxY }
        let candidates = Array(fromTheTop.filter { looksLikeAName($0.text) }.prefix(4))
        guard let first = candidates.first else { return nil }
        // Shop names are usually printed biggest.
        let tallest = candidates.max { $0.box.height < $1.box.height } ?? first
        let chosen = tallest.box.height > first.box.height * 1.25 ? tallest : first
        return tidyName(chosen.text)
    }

    static func looksLikeAName(_ text: String) -> Bool {
        let visible = text.filter { !$0.isWhitespace }
        let letters = visible.filter(\.isLetter).count
        guard letters >= 3, Double(letters) / Double(visible.count) >= 0.6 else { return false }
        let lowered = text.lowercased()
        if notANameFragments.contains(where: { lowered.contains($0) }) { return false }
        let words = lowered.split(whereSeparator: { !$0.isLetter }).map(String.init)
        return !words.contains { notANameWords.contains($0) }
    }

    /// "PICK N PAY" becomes "Pick N Pay"; anything already in mixed case is left as printed.
    static func tidyName(_ text: String) -> String {
        let name = text.trimmed
        let tidied = name == name.uppercased() ? name.capitalized : name
        return String(tidied.prefix(200))
    }
}
