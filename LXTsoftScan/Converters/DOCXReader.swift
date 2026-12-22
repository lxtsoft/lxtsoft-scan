import Foundation

enum OfficeConversionError: LocalizedError {
    case invalidDocument
    case missingContent(String)
    case emptyContent
    case writeFailed
    case unsupported(String)

    var errorDescription: String? {
        switch self {
        case .invalidDocument: return "文件格式无效或已损坏。"
        case .missingContent(let name): return "文件中缺少必要内容：\(name)"
        case .emptyContent: return "文档中没有可转换的文本或表格内容。"
        case .writeFailed: return "输出文件写入失败。"
        case .unsupported(let reason): return reason
        }
    }
}

/// 纯 Swift DOCX 解析器：读取 word/document.xml，提取段落、标题、加粗/斜体与表格结构。
enum DOCXReader {

    static func read(url: URL) throws -> OfficeDocumentModel {
        let data = try Data(contentsOf: url)
        let files = try ZipCodec.unzip(data)
        guard let documentXML = files["word/document.xml"] else {
            throw OfficeConversionError.missingContent("word/document.xml")
        }
        let delegate = DOCXParserDelegate()
        let parser = XMLParser(data: documentXML)
        parser.shouldProcessNamespaces = true
        parser.delegate = delegate
        guard parser.parse() else {
            throw OfficeConversionError.invalidDocument
        }
        var model = OfficeDocumentModel()
        model.blocks = delegate.blocks
        model.imageCount = delegate.imageCount
        model.warnings = delegate.warnings
        if delegate.imageCount > 0 {
            model.warnings.append("文档中包含 \(delegate.imageCount) 个图片/图形对象，当前版本仅转换文字与表格，图片未渲染到 PDF。")
        }
        return model
    }
}

private final class DOCXParserDelegate: NSObject, XMLParserDelegate {

    var blocks: [OfficeBlock] = []
    var warnings: [String] = []
    var imageCount = 0

    // 段落状态
    private var paragraphDepth = 0
    private var currentRuns: [OfficeRun] = []
    private var paragraphStyle = ""
    private var paragraphAlignment: TextAlignmentKind = .left

    // 运行（run）状态
    private var inRun = false
    private var runBold = false
    private var runItalic = false
    private var runText = ""
    private var inRunProperties = false

    private var inTextElement = false
    private var textBuffer = ""

    // 表格状态
    private var tableDepth = 0
    private var tableRows: [[String]] = []
    private var currentRow: [String]?
    private var cellParagraphs: [String] = []

    private var inDrawing = false

    private func attr(_ dict: [String: String], _ local: String) -> String? {
        if let value = dict[local] { return value }
        for (key, value) in dict {
            if let suffix = key.split(separator: ":").last, String(suffix) == local {
                return value
            }
        }
        return nil
    }

    func parser(_ parser: XMLParser,
                didStartElement elementName: String,
                namespaceURI: String?,
                qualifiedName qName: String?,
                attributes attributeDict: [String: String] = [:]) {
        switch elementName {
        case "p":
            paragraphDepth += 1
            if paragraphDepth == 1 {
                currentRuns = []
                paragraphStyle = ""
                paragraphAlignment = .left
            }
        case "pStyle":
            if paragraphDepth == 1 {
                paragraphStyle = attr(attributeDict, "val") ?? ""
            }
        case "jc":
            if paragraphDepth == 1, !inRun {
                let value = attr(attributeDict, "val")?.lowercased() ?? ""
                switch value {
                case "center": paragraphAlignment = .center
                case "right", "end": paragraphAlignment = .right
                case "both", "distribute": paragraphAlignment = .justify
                default: paragraphAlignment = .left
                }
            }
        case "r":
            if paragraphDepth > 0 && !inDrawing {
                inRun = true
                runBold = false
                runItalic = false
                runText = ""
            }
        case "rPr":
            if inRun {
                inRunProperties = true
            }
        case "b":
            if inRunProperties && inRun {
                let value = attr(attributeDict, "val")?.lowercased()
                if value == nil || (value != "0" && value != "false" && value != "off") {
                    runBold = true
                }
            }
        case "i":
            if inRunProperties && inRun {
                let value = attr(attributeDict, "val")?.lowercased()
                if value == nil || (value != "0" && value != "false" && value != "off") {
                    runItalic = true
                }
            }
        case "t":
            if inRun {
                inTextElement = true
                textBuffer = ""
            }
        case "tab":
            if inRun { runText += "\t" }
        case "br", "cr":
            if inRun { runText += "\n" }
        case "noBreakHyphen":
            if inRun { runText += "-" }
        case "drawing", "pict", "object":
            if !inDrawing {
                imageCount += 1
            }
            inDrawing = true
        case "tbl":
            tableDepth += 1
            if tableDepth == 1 {
                tableRows = []
            }
        case "tr":
            if tableDepth == 1 {
                currentRow = []
            }
        case "tc":
            if tableDepth == 1 {
                cellParagraphs = []
            }
        default:
            break
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        if inTextElement {
            textBuffer += string
        }
    }

    func parser(_ parser: XMLParser,
                didEndElement elementName: String,
                namespaceURI: String?,
                qualifiedName qName: String?) {
        switch elementName {
        case "t":
            if inTextElement {
                inTextElement = false
                runText += textBuffer
                textBuffer = ""
            }
        case "rPr":
            inRunProperties = false
        case "r":
            if inRun {
                if !runText.isEmpty {
                    currentRuns.append(OfficeRun(text: runText, bold: runBold, italic: runItalic))
                }
                inRun = false
                runText = ""
            }
        case "p":
            guard paragraphDepth == 1 else {
                paragraphDepth = max(0, paragraphDepth - 1)
                return
            }
            let paragraph = makeParagraph()
            if tableDepth == 1 && currentRow != nil {
                if !paragraph.text.isEmpty {
                    cellParagraphs.append(paragraph.text)
                }
            } else if tableDepth == 0 {
                if !paragraph.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    blocks.append(.paragraph(paragraph))
                }
            }
            paragraphDepth = 0
        case "tc":
            if tableDepth == 1, currentRow != nil {
                let cellText = cellParagraphs.joined(separator: "\n")
                currentRow?.append(cellText)
                cellParagraphs = []
            }
        case "tr":
            if tableDepth == 1, let row = currentRow {
                tableRows.append(row)
                currentRow = nil
            }
        case "tbl":
            tableDepth = max(0, tableDepth - 1)
            if tableDepth == 0 {
                let columnCount = tableRows.map { $0.count }.max() ?? 0
                if columnCount > 0 {
                    let normalized = tableRows.map { row -> [String] in
                        if row.count >= columnCount { return row }
                        return row + Array(repeating: "", count: columnCount - row.count)
                    }
                    blocks.append(.table(OfficeTable(rows: normalized)))
                }
                tableRows = []
            }
        case "drawing", "pict", "object":
            inDrawing = false
        default:
            break
        }
    }

    private func makeParagraph() -> OfficeParagraph {
        let headingLevel = parseHeadingLevel(paragraphStyle)
        var runs = currentRuns
        if runs.isEmpty {
            runs = []
        }
        return OfficeParagraph(runs: runs, headingLevel: headingLevel, alignment: paragraphAlignment)
    }

    private func parseHeadingLevel(_ style: String) -> Int? {
        let lower = style.lowercased()
        if lower == "title" { return 1 }
        if lower == "subtitle" { return 2 }
        if lower.hasPrefix("heading") {
            let digits = lower.drop { !$0.isNumber }
            if let level = Int(digits), level >= 1 {
                return min(level, 4)
            }
            return 1
        }
        if lower.contains("标题") {
            if lower.contains("1") { return 1 }
            if lower.contains("2") { return 2 }
            return 1
        }
        return nil
    }
}
