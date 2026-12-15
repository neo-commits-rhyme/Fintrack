import Foundation

/// Minimal, dependency-free .xlsx writer: typed cells (text, number, day), a bold frozen header row with filters,
/// one or more sheets. Stored uncompressed, which every spreadsheet app reads. Same structure as the web app's
/// `web/src/core/xlsxWrite.ts`.
enum XlsxWriter {

    enum Cell: Equatable {
        case text(String)
        case number(Double)
        case day(Date)
        case empty
    }

    struct Sheet {
        var name: String
        var header: [String]
        var rows: [[Cell]]
        /// Column widths in characters.
        var widths: [Int]
    }

    static func write(_ sheets: [Sheet]) -> Data {
        func each(_ f: (Sheet, Int) -> String) -> String {
            sheets.enumerated().map { f($0.element, $0.offset + 1) }.joined()
        }
        let files: [(String, String)] = [
            ("[Content_Types].xml", "\(xml)<Types xmlns=\"\(pkg)/content-types\"><Default Extension=\"rels\" ContentType=\"application/vnd.openxmlformats-package.relationships+xml\"/><Default Extension=\"xml\" ContentType=\"application/xml\"/><Override PartName=\"/xl/workbook.xml\" ContentType=\"application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml\"/><Override PartName=\"/xl/styles.xml\" ContentType=\"application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml\"/>"
                + each { _, n in "<Override PartName=\"/xl/worksheets/sheet\(n).xml\" ContentType=\"application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml\"/>" } + "</Types>"),
            ("_rels/.rels", "\(xml)<Relationships xmlns=\"\(pkg)/relationships\"><Relationship Id=\"rId1\" Type=\"\(rel)/officeDocument\" Target=\"xl/workbook.xml\"/></Relationships>"),
            ("xl/workbook.xml", "\(xml)<workbook xmlns=\"\(ns)\" xmlns:r=\"\(rel)\"><sheets>"
                + each { s, n in "<sheet name=\"\(sheetName(s.name))\" sheetId=\"\(n)\" r:id=\"rId\(n)\"/>" } + "</sheets></workbook>"),
            ("xl/_rels/workbook.xml.rels", "\(xml)<Relationships xmlns=\"\(pkg)/relationships\">"
                + each { _, n in "<Relationship Id=\"rId\(n)\" Type=\"\(rel)/worksheet\" Target=\"worksheets/sheet\(n).xml\"/>" }
                + "<Relationship Id=\"rId\(sheets.count + 1)\" Type=\"\(rel)/styles\" Target=\"styles.xml\"/></Relationships>"),
            ("xl/styles.xml", styles),
        ] + sheets.enumerated().map { ("xl/worksheets/sheet\($0.offset + 1).xml", sheetXML($0.element)) }
        return zip(files)
    }

    /// Excel's day number for the local calendar day.
    static func excelDay(_ date: Date, calendar: Calendar = .current) -> Int {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(identifier: "UTC")!
        let day = utc.date(from: c)!
        let epoch = utc.date(from: DateComponents(year: 1899, month: 12, day: 30))!
        return Int((day.timeIntervalSince(epoch) / 86_400).rounded())
    }

    // MARK: XML

    private static let xml = "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>\n"
    private static let ns = "http://schemas.openxmlformats.org/spreadsheetml/2006/main"
    private static let rel = "http://schemas.openxmlformats.org/officeDocument/2006/relationships"
    private static let pkg = "http://schemas.openxmlformats.org/package/2006"

    /// Number formats: 14 = the reader's own short date, 3 = #,##0, 4 = #,##0.00 (separators follow their locale).
    private static let styles = "\(xml)<styleSheet xmlns=\"\(ns)\">"
        + "<fonts count=\"2\"><font><sz val=\"11\"/><name val=\"Calibri\"/></font><font><b/><sz val=\"11\"/><name val=\"Calibri\"/></font></fonts>"
        + "<fills count=\"2\"><fill><patternFill patternType=\"none\"/></fill><fill><patternFill patternType=\"gray125\"/></fill></fills>"
        + "<borders count=\"1\"><border><left/><right/><top/><bottom/><diagonal/></border></borders>"
        + "<cellStyleXfs count=\"1\"><xf numFmtId=\"0\" fontId=\"0\" fillId=\"0\" borderId=\"0\"/></cellStyleXfs>"
        + "<cellXfs count=\"5\"><xf numFmtId=\"0\" fontId=\"0\" fillId=\"0\" borderId=\"0\" xfId=\"0\"/>"
        + "<xf numFmtId=\"0\" fontId=\"1\" fillId=\"0\" borderId=\"0\" xfId=\"0\" applyFont=\"1\"/>"
        + [14, 3, 4].map { "<xf numFmtId=\"\($0)\" fontId=\"0\" fillId=\"0\" borderId=\"0\" xfId=\"0\" applyNumberFormat=\"1\"/>" }.joined()
        + "</cellXfs><cellStyles count=\"1\"><cellStyle name=\"Normal\" xfId=\"0\" builtinId=\"0\"/></cellStyles></styleSheet>"

    /// Escapes text and drops characters XML 1.0 forbids (stray control codes would make Excel refuse the file).
    private static func escape(_ s: String) -> String {
        var out = ""
        for u in s.unicodeScalars {
            switch u {
            case "&": out += "&amp;"
            case "<": out += "&lt;"
            case ">": out += "&gt;"
            case "\"": out += "&quot;"
            case "\t", "\n", "\r": out.unicodeScalars.append(u)
            default:
                if u.value >= 0x20, u.value != 0xFFFE, u.value != 0xFFFF { out.unicodeScalars.append(u) }
            }
        }
        return out
    }

    /// Sheet names: at most 31 characters, none of \ / ? * [ ] :
    private static func sheetName(_ name: String) -> String {
        escape(String(name.map { "\\/?*[]:".contains($0) ? " " : $0 }.prefix(31)))
    }

    /// 0 → "A", 26 → "AA".
    private static func column(_ index: Int) -> String {
        var s = "", n = index + 1
        while n > 0 {
            s = String(UnicodeScalar(UInt8(65 + (n - 1) % 26))) + s
            n = (n - 1) / 26
        }
        return s
    }

    private static func cellXML(_ cell: Cell, ref: String, header: Bool) -> String {
        switch cell {
        case .empty: return ""
        case .text(let s):
            // Inline strings are always text, so a note like "=1+1" never runs as a formula.
            return s.isEmpty ? "" : "<c r=\"\(ref)\"\(header ? " s=\"1\"" : "") t=\"inlineStr\"><is><t xml:space=\"preserve\">\(escape(s))</t></is></c>"
        case .number(let v):
            guard v.isFinite else { return "" }
            let whole = v == v.rounded()
            return "<c r=\"\(ref)\" s=\"\(whole ? 3 : 4)\"><v>\(v)</v></c>"
        case .day(let d): return "<c r=\"\(ref)\" s=\"2\"><v>\(excelDay(d))</v></c>"
        }
    }

    private static func sheetXML(_ s: Sheet) -> String {
        let all = [s.header.map(Cell.text)] + s.rows
        let rows = all.enumerated().map { r, cells in
            "<row r=\"\(r + 1)\">" + cells.enumerated().map { cellXML($1, ref: "\(column($0))\(r + 1)", header: r == 0) }.joined() + "</row>"
        }.joined()
        let cols = s.widths.enumerated().map { "<col min=\"\($0 + 1)\" max=\"\($0 + 1)\" width=\"\($1)\" customWidth=\"1\"/>" }.joined()
        return "\(xml)<worksheet xmlns=\"\(ns)\"><sheetViews><sheetView workbookViewId=\"0\"><pane ySplit=\"1\" topLeftCell=\"A2\" activePane=\"bottomLeft\" state=\"frozen\"/></sheetView></sheetViews>"
            + "<cols>\(cols)</cols><sheetData>\(rows)</sheetData><autoFilter ref=\"A1:\(column(s.header.count - 1))\(s.rows.count + 1)\"/></worksheet>"
    }

    // MARK: Zip

    private static let crcTable: [UInt32] = (0..<256).map { n in
        (0..<8).reduce(UInt32(n)) { c, _ in c & 1 == 1 ? 0xEDB8_8320 ^ (c >> 1) : c >> 1 }
    }

    static func crc32(_ bytes: [UInt8]) -> UInt32 {
        ~bytes.reduce(~UInt32(0)) { crcTable[Int(($0 ^ UInt32($1)) & 0xFF)] ^ ($0 >> 8) }
    }

    private static func zip(_ files: [(String, String)]) -> Data {
        var out = Data(), directory = Data()
        func u16(_ v: Int, _ d: inout Data) { d.append(contentsOf: [UInt8(v & 0xFF), UInt8(v >> 8 & 0xFF)]) }
        func u32(_ v: UInt32, _ d: inout Data) { withUnsafeBytes(of: v.littleEndian) { d.append(contentsOf: $0) } }
        for (name, text) in files {
            let nameBytes = Array(name.utf8), body = Array(text.utf8)
            // Version 2.0, UTF-8 names, stored, 1 Jan 1980, then CRC and sizes: shared by both headers.
            var common = Data()
            for v in [20, 0x0800, 0, 0, 0x21] { u16(v, &common) }
            u32(crc32(body), &common)
            u32(UInt32(body.count), &common); u32(UInt32(body.count), &common)
            u16(nameBytes.count, &common); u16(0, &common)

            let offset = UInt32(out.count)
            u32(0x0403_4B50, &out); out += common; out.append(contentsOf: nameBytes); out.append(contentsOf: body)
            u32(0x0201_4B50, &directory); u16(20, &directory); directory += common
            for _ in 0..<3 { u16(0, &directory) }
            u32(0, &directory); u32(offset, &directory); directory.append(contentsOf: nameBytes)
        }
        let start = UInt32(out.count)
        out += directory
        u32(0x0605_4B50, &out); u16(0, &out); u16(0, &out); u16(files.count, &out); u16(files.count, &out)
        u32(UInt32(directory.count), &out); u32(start, &out); u16(0, &out)
        return out
    }
}
