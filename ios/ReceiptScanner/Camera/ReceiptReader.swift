import Foundation
import UIKit
import Vision

/// A piece of print found on the receipt and where it sits.
struct PrintedLine: Equatable {
    var text: String
    /// As fractions of the photo, measured from the bottom left, the way Vision reports it.
    var box: CGRect
}

/// What could be worked out from the print. Either part may be missing.
struct ReceiptReading: Equatable {
    var company: String?
    var amount: Decimal?
}

/// Reads the company and the total off a receipt photo, to save typing them.
///
/// The print is read by Apple's text recognition on the phone itself: no AI service, nothing sent
/// anywhere and nothing to pay. Working out which line is the company and which figure is the
/// total is done by the plain rules below, so it is a first guess for the person to check, not
/// something to trust blindly.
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

    static func interpret(_ lines: [PrintedLine], knownCompanies: [String] = []) -> ReceiptReading {
        ReceiptReading(company: company(in: lines, known: knownCompanies), amount: total(in: lines))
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
