import UIKit

/// A month's receipt photos as one PDF: a photo to a page, with the receipt's details above it.
enum ReceiptPDF {
    struct Page {
        let receipt: Receipt
        /// Nil when the photo couldn't be downloaded; the page then says so.
        let photo: UIImage?
    }

    /// "Receipt photos Oct 2026.pdf"
    static func fileName(for month: YearMonth) -> String {
        "Receipt photos \(month.shortLabel).pdf"
    }

    /// A4, in points.
    private static let paper = CGRect(x: 0, y: 0, width: 595, height: 842)
    private static let margin: CGFloat = 36

    static func data(title: String, pages: [Page], currency: Currency) -> Data {
        let format = UIGraphicsPDFRendererFormat()
        format.documentInfo = [kCGPDFContextTitle as String: title]
        return UIGraphicsPDFRenderer(bounds: paper, format: format).pdfData { context in
            for page in pages {
                context.beginPage()
                draw(page, currency: currency)
            }
        }
    }

    private static func draw(_ page: Page, currency: Currency) {
        let receipt = page.receipt
        let width = paper.width - margin * 2
        var top = margin

        let heading = [ISODay.display(receipt.expenseDate), receipt.natureOfExpense, currency.format(receipt.amount)]
            .joined(separator: "  ·  ")
        top += write(heading, font: .boldSystemFont(ofSize: 13), color: .black, top: top, width: width) + 4
        var who = [receipt.formCompany, receipt.names]
        if !receipt.visitedCompany.isBlank, !receipt.company.isBlank {
            who.append("Bought from \(receipt.company.trimmed)")
        }
        top += write(who.filter { !$0.isBlank }.joined(separator: "  ·  "), font: .systemFont(ofSize: 11), color: .darkGray, top: top, width: width)
        if !receipt.description.isBlank {
            top += 4 + write(receipt.description.trimmed, font: .systemFont(ofSize: 11), color: .black, top: top + 4, width: width)
        }
        top += 14

        let space = CGRect(x: margin, y: top, width: width, height: paper.height - margin - top)
        guard let photo = page.photo, photo.size.width > 0, photo.size.height > 0 else {
            _ = write("This photo couldn't be downloaded.", font: .italicSystemFont(ofSize: 11), color: .darkGray, top: top, width: width)
            return
        }
        // As large as fits, never enlarged past a point per pixel, and kept at the top of the space.
        let scale = min(space.width / photo.size.width, space.height / photo.size.height, 1)
        let size = CGSize(width: photo.size.width * scale, height: photo.size.height * scale)
        photo.draw(in: CGRect(x: space.midX - size.width / 2, y: space.minY, width: size.width, height: size.height))
    }

    /// Draws wrapped text and returns the height it took.
    private static func write(_ text: String, font: UIFont, color: UIColor, top: CGFloat, width: CGFloat) -> CGFloat {
        let styled = NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: color])
        let limit = CGSize(width: width, height: 200)
        let needed = styled.boundingRect(with: limit, options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine], context: nil)
        let height = min(ceil(needed.height), limit.height)
        styled.draw(with: CGRect(x: margin, y: top, width: width, height: height), options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine], context: nil)
        return height
    }
}
