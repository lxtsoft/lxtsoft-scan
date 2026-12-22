import Foundation

/// 纯 Swift XLSX 生成器：输出真实单元格的 Excel 工作簿。
/// - 数值保留数值类型；文本使用 inlineStr；公式写入 <f>。
/// - 首行自动加粗作为表头；待校验单元格使用黄色底纹标记。
enum XLSXWriter {

    static func write(workbook: WorkbookModel, to url: URL) throws {
        guard !workbook.sheets.isEmpty else { throw OfficeConversionError.emptyContent }

        var sheets = workbook.sheets
        // 规范化工作表名称
        var usedNames = Set<String>()
        for index in 0..<sheets.count {
            var name = sanitizeSheetName(sheets[index].name, fallback: "Sheet\(index + 1)")
            var suffix = 1
            while usedNames.contains(name.lowercased()) {
                suffix += 1
                let base = String(name.prefix(28))
                name = "\(base)_\(suffix)"
            }
            usedNames.insert(name.lowercased())
            sheets[index].name = name
        }

        var entries: [(name: String, data: Data)] = []
        var contentOverrides = ""
        var workbookSheets = ""
        var rels = ""

        for (index, sheet) in sheets.enumerated() {
            let sheetNumber = index + 1
            let sheetXML = buildSheetXML(sheet)
            entries.append(("xl/worksheets/sheet\(sheetNumber).xml", Data(sheetXML.utf8)))
            contentOverrides += "<Override PartName=\"/xl/worksheets/sheet\(sheetNumber).xml\" ContentType=\"application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml\"/>"
            workbookSheets += "<sheet name=\"\(DOCXWriter.escapeXML(sheet.name))\" sheetId=\"\(sheetNumber)\" r:id=\"rId\(sheetNumber)\"/>"
            rels += "<Relationship Id=\"rId\(sheetNumber)\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet\" Target=\"worksheets/sheet\(sheetNumber).xml\"/>"
        }
        let styleRelID = "rId\(sheets.count + 1)"
        rels += "<Relationship Id=\"\(styleRelID)\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles\" Target=\"styles.xml\"/>"

        let contentTypes = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">
        <Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>
        <Default Extension="xml" ContentType="application/xml"/>
        <Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>
        <Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/>
        \(contentOverrides)
        </Types>
        """
        let rootRels = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
        <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/>
        </Relationships>
        """
        let workbookXML = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">
        <sheets>\(workbookSheets)</sheets>
        </workbook>
        """
        let workbookRels = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
        \(rels)
        </Relationships>
        """
        let stylesXML = buildStylesXML()

        entries.append(("[Content_Types].xml", Data(contentTypes.utf8)))
        entries.append(("_rels/.rels", Data(rootRels.utf8)))
        entries.append(("xl/workbook.xml", Data(workbookXML.utf8)))
        entries.append(("xl/_rels/workbook.xml.rels", Data(workbookRels.utf8)))
        entries.append(("xl/styles.xml", Data(stylesXML.utf8)))

        try? FileManager.default.removeItem(at: url)
        do {
            try ZipCodec.zip(entries: entries, to: url)
        } catch {
            throw OfficeConversionError.writeFailed
        }
    }

    // MARK: - Worksheet

    private static func buildSheetXML(_ sheet: SpreadsheetSheet) -> String {
        var rowsXML = ""
        for (rowIndex, row) in sheet.rows.enumerated() {
            let excelRow = rowIndex + 1
            var cellsXML = ""
            for (colIndex, cell) in row.enumerated() {
                let ref = columnLetter(colIndex) + "\(excelRow)"
                let style: Int
                if cell.isFlagged {
                    style = 2
                } else if rowIndex == 0 {
                    style = 1
                } else {
                    style = 0
                }
                let styleAttr = "<c r=\"\(ref)\" s=\"\(style)\""

                if let formula = cell.formula, !formula.isEmpty {
                    let rawFormula = formula.hasPrefix("=") ? String(formula.dropFirst()) : formula
                    var xml = "\(styleAttr)>"
                    xml += "<f>\(DOCXWriter.escapeXML(rawFormula))</f>"
                    if cell.isNumeric, !cell.text.isEmpty, Double(cell.text) != nil {
                        xml += "<v>\(DOCXWriter.escapeXML(cell.text))</v>"
                    }
                    xml += "</c>"
                    cellsXML += xml
                } else if cell.text.isEmpty {
                    continue
                } else if cell.isNumeric, Double(cell.text) != nil {
                    cellsXML += "\(styleAttr)><v>\(DOCXWriter.escapeXML(cell.text))</v></c>"
                } else {
                    cellsXML += "\(styleAttr) t=\"inlineStr\"><is><t xml:space=\"preserve\">\(DOCXWriter.escapeXML(cell.text))</t></is></c>"
                }
            }
            if cellsXML.isEmpty {
                continue
            }
            rowsXML += "<row r=\"\(excelRow)\">\(cellsXML)</row>"
        }
        let maxColumns = sheet.rows.map { $0.count }.max() ?? 0
        let dimension: String
        if maxColumns > 0, !sheet.rows.isEmpty {
            dimension = "A1:\(columnLetter(maxColumns - 1))\(sheet.rows.count)"
        } else {
            dimension = "A1"
        }
        return """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">
        <dimension ref="\(dimension)"/>
        <sheetViews><sheetView workbookViewId="0"/></sheetViews>
        <sheetFormatPr defaultRowHeight="15"/>
        <sheetData>\(rowsXML)</sheetData>
        </worksheet>
        """
    }

    private static func columnLetter(_ index: Int) -> String {
        var value = index
        var result = ""
        repeat {
            let remainder = value % 26
            if let scalar = UnicodeScalar(65 + remainder) {
                result = String(scalar) + result
            }
            value = value / 26 - 1
        } while value >= 0
        return result
    }

    private static func sanitizeSheetName(_ name: String, fallback: String) -> String {
        let invalid = CharacterSet(charactersIn: "[]:*?/\\")
        var cleaned = name.components(separatedBy: invalid).joined(separator: "_")
        cleaned = cleaned.trimmingCharacters(in: CharacterSet(charactersIn: "'")).trimmingCharacters(in: .whitespacesAndNewlines)
        if cleaned.isEmpty { cleaned = fallback }
        return String(cleaned.prefix(31))
    }

    // MARK: - styles.xml

    private static func buildStylesXML() -> String {
        """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <styleSheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">
        <fonts count="2"><font><sz val="11"/><name val="Calibri"/><family val="2"/></font><font><b/><sz val="11"/><name val="Calibri"/><family val="2"/></font></fonts>
        <fills count="3"><fill><patternFill patternType="none"/></fill><fill><patternFill patternType="gray125"/></fill><fill><patternFill patternType="solid"><fgColor rgb="FFFFFF00"/><bgColor indexed="64"/></patternFill></fill></fills>
        <borders count="1"><border><left/><right/><top/><bottom/><diagonal/></border></borders>
        <cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs>
        <cellXfs count="3"><xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0"/><xf numFmtId="0" fontId="1" fillId="0" borderId="0" xfId="0" applyFont="1"/><xf numFmtId="0" fontId="0" fillId="2" borderId="0" xfId="0" applyFill="1"/></cellXfs>
        <cellStyles count="1"><cellStyle name="Normal" xfId="0" builtinId="0"/></cellStyles>
        <dxfs count="0"/>
        <tableStyles count="0" defaultTableStyle="TableStyleMedium2" defaultPivotStyle="PivotStyleLight16"/>
        </styleSheet>
        """
    }
}
