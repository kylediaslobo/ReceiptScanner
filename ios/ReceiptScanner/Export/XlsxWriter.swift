import Foundation

/// A minimal .xlsx writer for one formatted sheet: styled cells, merged ranges, formulas, column
/// widths, row heights and A4 print setup. The same writer as the Android app's, so both produce
/// the same claim form.
///
/// Rows are 1-based like Excel's; columns are 0-based (0 = A).
struct XlsxWriter {
    enum Align: Hashable {
        case general, left, center, right
    }

    enum NumberFormat: Hashable, CaseIterable {
        case general, decimal, date, rand, month

        var id: Int {
            switch self {
            case .general: return 0
            case .decimal: return 4
            case .date: return 14
            case .rand: return 164
            case .month: return 165
            }
        }

        /// The format code for the two custom formats; nil for Excel's built-in ones.
        /// `.rand` is the money format: "R 1,100.00", with whichever currency symbol is given.
        func code(currencySymbol: String) -> String? {
            switch self {
            case .rand: return "\"\(currencySymbol)\"\\ #,##0.00"
            case .month: return #"mmm\-yy"#
            default: return nil
            }
        }
    }

    struct Borders: Hashable {
        var left = false
        var right = false
        var top = false
        var bottom = false

        static let none = Borders()
        static let box = Borders(left: true, right: true, top: true, bottom: true)
    }

    struct Style: Hashable {
        var bold = false
        /// The claim form's lavender shading.
        var shaded = false
        var borders = Borders.none
        var align = Align.general
        var format = NumberFormat.general
    }

    enum Value {
        case text(String)
        case number(Decimal)
        /// An ISO date, yyyy-MM-dd.
        case date(String)
        /// `cached` is shown by viewers that don't recalculate; Excel recalculates on open.
        case formula(String, cached: Decimal)
    }

    private struct Cell {
        let value: Value?
        let style: Style
    }

    private let sheetName: String
    /// Shown in front of amounts.
    private let currencySymbol: String
    private var rows: [Int: [Int: Cell]] = [:]
    private var rowHeights: [Int: Double] = [:]
    private var columnWidths: [Int: Double] = [:]
    private var merges: [String] = []

    init(sheetName: String, currencySymbol: String = "R") {
        self.sheetName = sheetName
        // A quote would end the symbol early in Excel's format code.
        self.currencySymbol = currencySymbol.replacingOccurrences(of: "\"", with: "")
    }

    mutating func set(_ row: Int, _ col: Int, _ value: Value?, _ style: Style = Style()) {
        rows[row, default: [:]][col] = Cell(value: value, style: style)
    }

    mutating func text(_ row: Int, _ col: Int, _ value: String, _ style: Style = Style()) {
        set(row, col, .text(value), style)
    }

    /// Merges `firstCol...lastCol` on one row. The style goes on every cell so borders and shading cover the range.
    mutating func merge(_ row: Int, _ firstCol: Int, _ lastCol: Int, _ value: Value?, _ style: Style = Style()) {
        for col in firstCol...lastCol {
            set(row, col, col == firstCol ? value : nil, style)
        }
        merges.append("\(Self.ref(firstCol, row)):\(Self.ref(lastCol, row))")
    }

    mutating func rowHeight(_ row: Int, _ points: Double) {
        rowHeights[row] = points
    }

    mutating func columnWidth(_ col: Int, _ characters: Double) {
        columnWidths[col] = characters
    }

    /// The finished workbook as the bytes of an .xlsx file.
    func data() -> Data {
        let styles = orderedStyles()
        var zip = ZipWriter()
        zip.add("[Content_Types].xml", Self.contentTypes)
        zip.add("_rels/.rels", Self.rootRels)
        zip.add("xl/workbook.xml", workbookXML())
        zip.add("xl/_rels/workbook.xml.rels", Self.workbookRels)
        zip.add("xl/styles.xml", stylesXML(styles))
        zip.add("xl/worksheets/sheet1.xml", worksheetXML())
        return zip.finish()
    }

    /// Every style in use, the default first, in the order cells first use them.
    private func orderedStyles() -> [Style] {
        var styles = [Style()]
        var seen: Set<Style> = [Style()]
        for row in rows.keys.sorted() {
            guard let cells = rows[row] else { continue }
            for col in cells.keys.sorted() {
                guard let style = cells[col]?.style, !seen.contains(style) else { continue }
                seen.insert(style)
                styles.append(style)
            }
        }
        return styles
    }

    private func workbookXML() -> String {
        Self.xmlHeader
            + "<workbook xmlns=\"\(Self.mainNS)\" xmlns:r=\"\(Self.relNS)\"><sheets>"
            + "<sheet name=\"\(Self.escape(String(sheetName.prefix(31))))\" sheetId=\"1\" r:id=\"rId1\"/>"
            + "</sheets><calcPr calcId=\"191029\" fullCalcOnLoad=\"1\"/></workbook>"
    }

    /// The sheet part. Internal so the tests can check the layout without unzipping the file.
    func worksheetXML() -> String {
        let styles = orderedStyles()
        var styleIndex: [Style: Int] = [:]
        for (index, style) in styles.enumerated() { styleIndex[style] = index }

        var xml = Self.xmlHeader
        xml += "<worksheet xmlns=\"\(Self.mainNS)\" xmlns:r=\"\(Self.relNS)\">"
        xml += "<sheetPr><pageSetUpPr fitToPage=\"1\"/></sheetPr>"
        xml += "<sheetViews><sheetView workbookViewId=\"0\"/></sheetViews>"
        xml += "<sheetFormatPr defaultRowHeight=\"15\"/>"
        if !columnWidths.isEmpty {
            xml += "<cols>"
            for col in columnWidths.keys.sorted() {
                xml += "<col min=\"\(col + 1)\" max=\"\(col + 1)\" width=\"\(columnWidths[col] ?? 0)\" customWidth=\"1\"/>"
            }
            xml += "</cols>"
        }
        xml += "<sheetData>"
        for row in Set(rows.keys).union(rowHeights.keys).sorted() {
            let height = rowHeights[row].map { " ht=\"\($0)\" customHeight=\"1\"" } ?? ""
            xml += "<row r=\"\(row)\"\(height)>"
            if let cells = rows[row] {
                for col in cells.keys.sorted() {
                    guard let cell = cells[col] else { continue }
                    xml += cellXML(Self.ref(col, row), cell, styleIndex[cell.style] ?? 0)
                }
            }
            xml += "</row>"
        }
        xml += "</sheetData>"
        if !merges.isEmpty {
            xml += "<mergeCells count=\"\(merges.count)\">"
            for merge in merges { xml += "<mergeCell ref=\"\(merge)\"/>" }
            xml += "</mergeCells>"
        }
        xml += "<pageMargins left=\"0.5\" right=\"0.5\" top=\"0.6\" bottom=\"0.6\" header=\"0.3\" footer=\"0.3\"/>"
        xml += "<pageSetup paperSize=\"9\" orientation=\"portrait\" fitToWidth=\"1\" fitToHeight=\"0\"/>"
        xml += "</worksheet>"
        return xml
    }

    private func cellXML(_ ref: String, _ cell: Cell, _ style: Int) -> String {
        let open = "<c r=\"\(ref)\" s=\"\(style)\""
        switch cell.value {
        case .none:
            return open + "/>"
        case .text(let text):
            return open + " t=\"inlineStr\"><is><t xml:space=\"preserve\">\(Self.escape(text))</t></is></c>"
        case .number(let number):
            return open + "><v>\(number)</v></c>"
        case .date(let iso):
            return open + "><v>\(ISODay.excelSerial(iso) ?? 0)</v></c>"
        case .formula(let expression, let cached):
            return open + "><f>\(Self.escape(expression))</f><v>\(cached)</v></c>"
        }
    }

    private func stylesXML(_ styles: [Style]) -> String {
        let fonts = Self.distinct([false] + styles.map(\.bold))
        let borders = Self.distinct([Borders.none] + styles.map(\.borders))
        let formats = NumberFormat.allCases.filter { $0.code(currencySymbol: currencySymbol) != nil }

        var xml = Self.xmlHeader
        xml += "<styleSheet xmlns=\"\(Self.mainNS)\">"
        xml += "<numFmts count=\"\(formats.count)\">"
        for format in formats {
            xml += "<numFmt numFmtId=\"\(format.id)\" formatCode=\"\(Self.escape(format.code(currencySymbol: currencySymbol) ?? ""))\"/>"
        }
        xml += "</numFmts>"

        xml += "<fonts count=\"\(fonts.count)\">"
        for bold in fonts {
            xml += "<font>" + (bold ? "<b/>" : "") + "<sz val=\"9\"/><name val=\"Segoe UI\"/><family val=\"2\"/></font>"
        }
        xml += "</fonts>"

        // 0 and 1 are required by Excel; 2 is the form's lavender (#CCCCFF).
        xml += "<fills count=\"3\"><fill><patternFill patternType=\"none\"/></fill><fill><patternFill patternType=\"gray125\"/></fill>"
        xml += "<fill><patternFill patternType=\"solid\"><fgColor rgb=\"FFCCCCFF\"/><bgColor indexed=\"64\"/></patternFill></fill></fills>"

        xml += "<borders count=\"\(borders.count)\">"
        for border in borders {
            xml += "<border>"
            for (side, on) in [("left", border.left), ("right", border.right), ("top", border.top), ("bottom", border.bottom)] {
                xml += on ? "<\(side) style=\"thin\"><color auto=\"1\"/></\(side)>" : "<\(side)/>"
            }
            xml += "<diagonal/></border>"
        }
        xml += "</borders>"

        xml += "<cellStyleXfs count=\"1\"><xf numFmtId=\"0\" fontId=\"0\" fillId=\"0\" borderId=\"0\"/></cellStyleXfs>"
        xml += "<cellXfs count=\"\(styles.count)\">"
        for style in styles {
            let align: String
            switch style.align {
            case .general: align = ""
            case .left: align = " horizontal=\"left\""
            case .center: align = " horizontal=\"center\""
            case .right: align = " horizontal=\"right\""
            }
            let fontID = fonts.firstIndex(of: style.bold) ?? 0
            let borderID = borders.firstIndex(of: style.borders) ?? 0
            xml += "<xf numFmtId=\"\(style.format.id)\" fontId=\"\(fontID)\" fillId=\"\(style.shaded ? 2 : 0)\" "
            xml += "borderId=\"\(borderID)\" xfId=\"0\" applyNumberFormat=\"1\" applyFont=\"1\" "
            xml += "applyFill=\"1\" applyBorder=\"1\" applyAlignment=\"1\"><alignment\(align) vertical=\"center\"/></xf>"
        }
        xml += "</cellXfs>"
        xml += "<cellStyles count=\"1\"><cellStyle name=\"Normal\" xfId=\"0\" builtinId=\"0\"/></cellStyles>"
        xml += "</styleSheet>"
        return xml
    }

    private static func distinct<T: Hashable>(_ values: [T]) -> [T] {
        var seen: Set<T> = []
        return values.filter { seen.insert($0).inserted }
    }

    /// "A1"-style reference for a 0-based column and 1-based row.
    static func ref(_ col: Int, _ row: Int) -> String {
        var n = col + 1
        var letters = ""
        while n > 0 {
            let remainder = (n - 1) % 26
            letters = String(UnicodeScalar(UInt8(65 + remainder))) + letters
            n = (n - 1) / 26
        }
        return "\(letters)\(row)"
    }

    static func escape(_ text: String) -> String {
        var out = ""
        for scalar in text.unicodeScalars {
            switch scalar {
            case "&": out += "&amp;"
            case "<": out += "&lt;"
            case ">": out += "&gt;"
            case "\"": out += "&quot;"
            default:
                // XML can't hold control characters other than tab and line breaks.
                if scalar == "\t" || scalar == "\n" || scalar == "\r" || scalar.value >= 0x20 {
                    out.unicodeScalars.append(scalar)
                }
            }
        }
        return out
    }

    private static let xmlHeader = #"<?xml version="1.0" encoding="UTF-8" standalone="yes"?>"#
    private static let mainNS = "http://schemas.openxmlformats.org/spreadsheetml/2006/main"
    private static let relNS = "http://schemas.openxmlformats.org/officeDocument/2006/relationships"

    private static let contentTypes = #"<?xml version="1.0" encoding="UTF-8" standalone="yes"?><Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/><Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/><Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/><Override PartName="/xl/worksheets/sheet1.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/></Types>"#

    private static let rootRels = #"<?xml version="1.0" encoding="UTF-8" standalone="yes"?><Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/></Relationships>"#

    private static let workbookRels = #"<?xml version="1.0" encoding="UTF-8" standalone="yes"?><Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet1.xml"/><Relationship Id="rId2" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/></Relationships>"#
}
