import Foundation
import CoreGraphics

// MARK: - 文字处理模型

enum TextAlignmentKind: String {
    case left, center, right, justify
}

struct OfficeRun {
    var text: String
    var bold: Bool = false
    var italic: Bool = false
}

struct OfficeParagraph {
    var runs: [OfficeRun]
    var headingLevel: Int?
    var alignment: TextAlignmentKind = .left

    var text: String { runs.map { $0.text }.joined() }
}

struct OfficeTable {
    /// 行 -> 单元格文本
    var rows: [[String]]
    /// 可选列宽权重
    var columnWeights: [Double]?

    var columnCount: Int { rows.map { $0.count }.max() ?? 0 }

    func normalizedRows() -> [[String]] {
        let cols = columnCount
        return rows.map { row in
            if row.count >= cols { return row }
            return row + Array(repeating: "", count: cols - row.count)
        }
    }
}

enum OfficeBlock {
    case paragraph(OfficeParagraph)
    case table(OfficeTable)
    case image(Data)
}

struct OfficeDocumentModel {
    var blocks: [OfficeBlock] = []
    var warnings: [String] = []
    var imageCount: Int = 0
}

// MARK: - 电子表格模型

struct SpreadsheetCell {
    var text: String = ""
    var isNumeric: Bool = false
    var formula: String?
    var isFlagged: Bool = false
}

struct SpreadsheetSheet {
    var name: String
    var rows: [[SpreadsheetCell]] = []
}

struct WorkbookModel {
    var sheets: [SpreadsheetSheet] = []
}

// MARK: - 提取的文本行（用于 PDF/OCR 版面分析）

struct ExtractedWord {
    let text: String
    /// 页面坐标系（原点左上，单位 Point）
    let rect: CGRect
    let confidence: Float
}

struct ExtractedLine {
    let words: [ExtractedWord]
    /// 页面坐标系（原点左上，单位 Point）
    let rect: CGRect
    let fontSize: CGFloat
    let confidence: Float

    var text: String {
        words.map { $0.text }.joined(separator: " ")
    }
}

// MARK: - 转换结果

struct ConversionReport {
    var outputURL: URL
    var summary: String
    var warnings: [String]
    var flaggedCellCount: Int = 0
}
