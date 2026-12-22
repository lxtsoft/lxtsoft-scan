import Foundation

/// 纯 Swift XLSX 解析器：读取工作簿、共享字符串与各工作表的单元格内容/类型/公式。
enum XLSXReader {

    static func read(url: URL) throws -> WorkbookModel {
        let data = try Data(contentsOf: url)
        let files = try ZipCodec.unzip(data)
        guard let workbookData = files["xl/workbook.xml"] else {
            throw OfficeConversionError.missingContent("xl/workbook.xml")
        }

        // 1. 共享字符串
        var sharedStrings: [String] = []
        if let sharedData = files["xl/sharedStrings.xml"] {
            let parser = SharedStringsParser()
            let xml = XMLParser(data: sharedData)
            xml.shouldProcessNamespaces = true
            xml.delegate = parser
            if xml.parse() {
                sharedStrings = parser.strings
            }
        }

        // 2. 关系映射
        var relationships: [String: String] = [:]
        if let relsData = files["xl/_rels/workbook.xml.rels"] {
            let relParser = RelationshipsParser()
            let xml = XMLParser(data: relsData)
            xml.shouldProcessNamespaces = true
            xml.delegate = relParser
            if xml.parse() {
                relationships = relParser.map
            }
        }

        // 3. 工作簿中的工作表列表
        let bookParser = WorkbookParser()
        let bookXML = XMLParser(data: workbookData)
        bookXML.shouldProcessNamespaces = true
        bookXML.delegate = bookParser
        guard bookXML.parse(), !bookParser.sheets.isEmpty else {
            throw OfficeConversionError.invalidDocument
        }

        var model = WorkbookModel()
        for (index, sheetInfo) in bookParser.sheets.enumerated() {
            var target: String?
            if let rid = sheetInfo.relationshipID, let mapped = relationships[rid] {
                target = normalizeTarget(mapped)
            }
            if target == nil || files[target!] == nil {
                // 回退：按约定路径查找
                let fallback = "xl/worksheets/sheet\(index + 1).xml"
                if files[fallback] != nil {
                    target = fallback
                } else if let key = files.keys.sorted().first(where: { $0.hasPrefix("xl/worksheets/sheet") && $0.hasSuffix(".xml") && index == 0 }) {
                    target = key
                }
            }
            guard let path = target, let sheetData = files[path] else { continue }
            let sheetParser = SheetParser(sharedStrings: sharedStrings)
            let xml = XMLParser(data: sheetData)
            xml.shouldProcessNamespaces = true
            xml.delegate = sheetParser
            if xml.parse() {
                let sheet = SpreadsheetSheet(name: sheetInfo.name, rows: sheetParser.buildRows())
                model.sheets.append(sheet)
            }
        }

        if model.sheets.isEmpty {
            throw OfficeConversionError.emptyContent
        }
        return model
    }

    private static func normalizeTarget(_ target: String) -> String {
        if target.hasPrefix("/") {
            return String(target.dropFirst())
        }
        if target.hasPrefix("xl/") {
            return target
        }
        return "xl/" + target
    }
}

// MARK: - 共享字符串

private final class SharedStringsParser: NSObject, XMLParserDelegate {
    var strings: [String] = []
    private var current = ""
    private var inSI = false
    private var inText = false

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
        if elementName == "si" {
            inSI = true
            current = ""
        } else if elementName == "t", inSI {
            inText = true
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        if inText { current += string }
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
        if elementName == "t" {
            inText = false
        } else if elementName == "si" {
            inSI = false
            strings.append(current)
            current = ""
        }
    }
}

// MARK: - 关系

private final class RelationshipsParser: NSObject, XMLParserDelegate {
    var map: [String: String] = [:]

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
        guard elementName == "Relationship" else { return }
        let id = attributeDict["Id"] ?? attributeDict["id"] ?? ""
        let target = attributeDict["Target"] ?? attributeDict["target"] ?? ""
        if !id.isEmpty && !target.isEmpty {
            map[id] = target
        }
    }
}

// MARK: - 工作簿

private final class WorkbookParser: NSObject, XMLParserDelegate {
    struct SheetInfo {
        let name: String
        let relationshipID: String?
    }

    var sheets: [SheetInfo] = []

    private func attr(_ dict: [String: String], _ local: String) -> String? {
        if let value = dict[local] { return value }
        for (key, value) in dict {
            if let suffix = key.split(separator: ":").last, String(suffix) == local {
                return value
            }
        }
        return nil
    }

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
        guard elementName == "sheet" else { return }
        let name = attr(attributeDict, "name") ?? "工作表\(sheets.count + 1)"
        let rid = attr(attributeDict, "id")
        sheets.append(SheetInfo(name: name, relationshipID: rid))
    }
}

// MARK: - 工作表

private final class SheetParser: NSObject, XMLParserDelegate {
    private let sharedStrings: [String]

    private var cellsByRow: [Int: [Int: SpreadsheetCell]] = [:]
    private var currentRowIndex = 0
    private var currentColumnIndex = 0

    private var inCell = false
    private var cellType = ""
    private var cellRow = 0
    private var cellColumn = 0
    private var valueBuffer = ""
    private var inlineBuffer = ""
    private var formulaBuffer = ""

    private var inValue = false
    private var inInlineString = false
    private var inInlineText = false
    private var inFormula = false

    init(sharedStrings: [String]) {
        self.sharedStrings = sharedStrings
    }

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
        switch elementName {
        case "row":
            if let r = attributeDict["r"], let value = Int(r) {
                currentRowIndex = max(0, value - 1)
            }
            currentColumnIndex = 0
        case "c":
            inCell = true
            cellType = attributeDict["t"] ?? ""
            valueBuffer = ""
            inlineBuffer = ""
            formulaBuffer = ""
            if let ref = attributeDict["r"], let parsed = parseReference(ref) {
                cellRow = parsed.row
                cellColumn = parsed.col
            } else {
                cellRow = currentRowIndex
                cellColumn = currentColumnIndex
            }
            currentColumnIndex = cellColumn + 1
        case "v":
            if inCell {
                inValue = true
                valueBuffer = ""
            }
        case "is":
            if inCell {
                inInlineString = true
                inlineBuffer = ""
            }
        case "t":
            if inInlineString {
                inInlineText = true
            }
        case "f":
            if inCell {
                inFormula = true
                formulaBuffer = ""
            }
        default:
            break
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        if inValue {
            valueBuffer += string
        }
        if inInlineText {
            inlineBuffer += string
        }
        if inFormula {
            formulaBuffer += string
        }
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
        switch elementName {
        case "v":
            inValue = false
        case "is":
            inInlineString = false
            inInlineText = false
        case "t":
            inInlineText = false
        case "f":
            inFormula = false
        case "c":
            guard inCell else { return }
            inCell = false
            let cell = makeCell()
            var row = cellsByRow[cellRow] ?? [:]
            row[cellColumn] = cell
            cellsByRow[cellRow] = row
        default:
            break
        }
    }

    private func makeCell() -> SpreadsheetCell {
        var cell = SpreadsheetCell()
        let trimmedValue = valueBuffer.trimmingCharacters(in: .whitespacesAndNewlines)
        switch cellType {
        case "s":
            if let index = Int(trimmedValue), index >= 0, index < sharedStrings.count {
                cell.text = sharedStrings[index]
            }
        case "inlineStr":
            cell.text = inlineBuffer
        case "str":
            cell.text = valueBuffer
        case "b":
            cell.text = trimmedValue == "1" ? "TRUE" : "FALSE"
        case "e":
            cell.text = trimmedValue
        default:
            if let number = Double(trimmedValue), trimmedValue.range(of: "^[+-]?([0-9]+\\.?[0-9]*|\\.[0-9]+)([eE][+-]?[0-9]+)?$", options: .regularExpression) != nil {
                cell.isNumeric = true
                cell.text = formatNumber(number, original: trimmedValue)
            } else {
                cell.text = trimmedValue
            }
        }
        let formula = formulaBuffer.trimmingCharacters(in: .whitespacesAndNewlines)
        if !formula.isEmpty {
            cell.formula = formula.hasPrefix("=") ? formula : "=" + formula
        }
        return cell
    }

    private func formatNumber(_ value: Double, original: String) -> String {
        if value.isNaN || value.isInfinite { return original }
        if value == value.rounded(), abs(value) < 1e15 {
            return String(Int64(value))
        }
        return String(format: "%.10g", value)
    }

    private func parseReference(_ ref: String) -> (row: Int, col: Int)? {
        var letters = ""
        var digits = ""
        for character in ref.uppercased() {
            if character.isLetter {
                letters.append(character)
            } else if character.isNumber {
                digits.append(character)
            }
        }
        guard !letters.isEmpty, !digits.isEmpty, let rowNumber = Int(digits) else { return nil }
        var column = 0
        for character in letters {
            let ascii = Int(character.asciiValue ?? 65)
            column = column * 26 + (ascii - 64)
        }
        return (max(0, rowNumber - 1), max(0, column - 1))
    }

    func buildRows() -> [[SpreadsheetCell]] {
        guard let maxRow = cellsByRow.keys.max() else { return [] }
        var rows: [[SpreadsheetCell]] = []
        for rowIndex in 0...maxRow {
            let rowDict = cellsByRow[rowIndex] ?? [:]
            let maxCol = rowDict.keys.max() ?? -1
            if maxCol < 0 {
                rows.append([])
                continue
            }
            var row: [SpreadsheetCell] = []
            for col in 0...maxCol {
                row.append(rowDict[col] ?? SpreadsheetCell())
            }
            rows.append(row)
        }
        // 去掉末尾全空行
        while let last = rows.last, last.allSatisfy({ $0.text.isEmpty && $0.formula == nil }) {
            rows.removeLast()
        }
        return rows
    }
}
