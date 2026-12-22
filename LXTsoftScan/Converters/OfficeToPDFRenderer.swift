import UIKit

/// Office → PDF 渲染器：使用系统 Core Graphics 排版输出，不依赖任何第三方引擎。
enum OfficeToPDFRenderer {

    // MARK: - DOCX → PDF

    static func render(document: OfficeDocumentModel, to url: URL) throws -> URL {
        let blocks = document.blocks.filter { block in
            switch block {
            case .paragraph(let p): return !p.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            case .table(let t): return !t.rows.isEmpty
            case .image: return false
            }
        }
        guard !blocks.isEmpty else { throw OfficeConversionError.emptyContent }

        let pageSize = PaperSize.a4.portraitSize
        let margin: CGFloat = 48
        let format = UIGraphicsPDFRendererFormat()
        format.documentInfo = [
            kCGPDFContextTitle as String: "LXTsoft全能扫描 - Word转PDF",
            kCGPDFContextCreator as String: "LXTsoft全能扫描 iOS"
        ]
        let renderer = UIGraphicsPDFRenderer(bounds: CGRect(origin: .zero, size: pageSize), format: format)
        try? FileManager.default.removeItem(at: url)
        do {
            try renderer.writePDF(to: url) { context in
                let flow = PDFFlow(context: context, pageSize: pageSize, margin: margin)
                for block in blocks {
                    switch block {
                    case .paragraph(let paragraph):
                        drawParagraph(paragraph, in: flow)
                    case .table(let table):
                        drawTable(table, in: flow)
                    case .image:
                        break
                    }
                }
            }
        } catch {
            throw OfficeConversionError.writeFailed
        }
        return url
    }

    private static func drawParagraph(_ paragraph: OfficeParagraph, in flow: PDFFlow) {
        let text = paragraph.text
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        let heading = paragraph.headingLevel
        let baseSize: CGFloat
        if let level = heading {
            switch level {
            case 1: baseSize = 22
            case 2: baseSize = 17
            case 3: baseSize = 14.5
            default: baseSize = 13
            }
        } else {
            baseSize = 11.5
        }

        let paragraphStyle = NSMutableParagraphStyle()
        paragraphStyle.alignment = nsAlignment(paragraph.alignment)
        paragraphStyle.lineSpacing = heading == nil ? 4 : 3
        paragraphStyle.lineBreakMode = .byWordWrapping

        let attributed = NSMutableAttributedString()
        let color = UIColor(white: 0.08, alpha: 1)
        for run in paragraph.runs {
            var font: UIFont
            if heading != nil {
                font = UIFont.systemFont(ofSize: baseSize, weight: .bold)
                if run.italic { font = italicFont(from: font) }
            } else if run.bold {
                font = UIFont.systemFont(ofSize: baseSize, weight: .semibold)
                if run.italic { font = italicFont(from: font) }
            } else if run.italic {
                font = italicFont(from: UIFont.systemFont(ofSize: baseSize))
            } else {
                font = UIFont.systemFont(ofSize: baseSize)
            }
            attributed.append(NSAttributedString(string: run.text, attributes: [
                .font: font,
                .paragraphStyle: paragraphStyle,
                .foregroundColor: color
            ]))
        }
        if attributed.length == 0 {
            attributed.append(NSAttributedString(string: text, attributes: [
                .font: UIFont.systemFont(ofSize: baseSize),
                .paragraphStyle: paragraphStyle,
                .foregroundColor: color
            ]))
        }

        let width = flow.contentWidth
        var height = ceil(attributed.boundingRect(with: CGSize(width: width, height: .greatestFiniteMagnitude),
                                                  options: [.usesLineFragmentOrigin, .usesFontLeading],
                                                  context: nil).height)
        let spacingAfter: CGFloat = heading != nil ? 10 : 6
        if height > flow.contentHeight {
            height = flow.contentHeight
        }
        flow.newPageIfNeeded(for: height)
        let rect = CGRect(x: flow.margin, y: flow.y, width: width, height: height)
        attributed.draw(with: rect, options: [.usesLineFragmentOrigin, .usesFontLeading], context: nil)
        flow.y += height + spacingAfter
    }

    private static func drawTable(_ table: OfficeTable, in flow: PDFFlow) {
        let rows = table.normalizedRows()
        guard !rows.isEmpty else { return }
        let columnCount = table.columnCount
        guard columnCount > 0 else { return }

        // 列宽：按内容长度加权
        var weights = [CGFloat](repeating: 1, count: columnCount)
        for col in 0..<columnCount {
            var maxLength = 4
            for row in rows where col < row.count {
                maxLength = max(maxLength, min(row[col].count, 48))
            }
            weights[col] = CGFloat(maxLength)
        }
        let weightSum = max(weights.reduce(0, +), 1)
        var widths = weights.map { max(CGFloat(34), flow.contentWidth * ($0 / weightSum)) }
        let widthSum = widths.reduce(0, +)
        if widthSum > flow.contentWidth {
            let factor = flow.contentWidth / widthSum
            widths = widths.map { $0 * factor }
        }

        let bodyFont = UIFont.systemFont(ofSize: 10.2)
        let headerFont = UIFont.systemFont(ofSize: 10.2, weight: .semibold)
        let padding: CGFloat = 5

        func attributed(_ text: String, bold: Bool) -> NSAttributedString {
            let style = NSMutableParagraphStyle()
            style.lineBreakMode = .byWordWrapping
            style.lineSpacing = 1.5
            return NSAttributedString(string: text, attributes: [
                .font: bold ? headerFont : bodyFont,
                .paragraphStyle: style,
                .foregroundColor: UIColor(white: 0.08, alpha: 1)
            ])
        }

        func rowHeight(_ row: [String], isHeader: Bool) -> CGFloat {
            var height: CGFloat = 22
            for (col, value) in row.enumerated() where col < widths.count {
                let attr = attributed(value, bold: isHeader)
                let cellWidth = max(widths[col] - padding * 2, 10)
                let measured = attr.boundingRect(with: CGSize(width: cellWidth, height: .greatestFiniteMagnitude),
                                                 options: [.usesLineFragmentOrigin, .usesFontLeading],
                                                 context: nil).height
                height = max(height, ceil(measured) + padding * 2)
            }
            return min(height, 260)
        }

        let tableWidth = widths.reduce(0, +)

        func drawRow(_ row: [String], isHeader: Bool, atY y: CGFloat, height: CGFloat) {
            var x = flow.margin
            for col in 0..<columnCount {
                let value = col < row.count ? row[col] : ""
                let cellRect = CGRect(x: x, y: y, width: widths[col], height: height)
                if isHeader {
                    UIColor(white: 0.93, alpha: 1).setFill()
                    UIRectFill(cellRect)
                }
                let attr = attributed(value, bold: isHeader)
                let textRect = cellRect.insetBy(dx: padding, dy: padding)
                attr.draw(with: textRect, options: [.usesLineFragmentOrigin, .usesFontLeading], context: nil)
                x += widths[col]
            }
            guard let ctx = UIGraphicsGetCurrentContext() else { return }
            ctx.saveGState()
            ctx.setStrokeColor(UIColor(white: 0.55, alpha: 1).cgColor)
            ctx.setLineWidth(0.5)
            var lineX = flow.margin
            for col in 0...columnCount {
                ctx.move(to: CGPoint(x: lineX, y: y))
                ctx.addLine(to: CGPoint(x: lineX, y: y + height))
                if col < widths.count { lineX += widths[col] }
            }
            ctx.move(to: CGPoint(x: flow.margin, y: y))
            ctx.addLine(to: CGPoint(x: flow.margin + tableWidth, y: y))
            ctx.move(to: CGPoint(x: flow.margin, y: y + height))
            ctx.addLine(to: CGPoint(x: flow.margin + tableWidth, y: y + height))
            ctx.strokePath()
            ctx.restoreGState()
        }

        for (rowIndex, row) in rows.enumerated() {
            let isHeader = rowIndex == 0
            let height = rowHeight(row, isHeader: isHeader)
            if flow.y + height > flow.bottom {
                flow.newPage()
                if !isHeader {
                    // 跨页时重复表头
                    let headerHeight = rowHeight(rows[0], isHeader: true)
                    if headerHeight + height <= flow.contentHeight {
                        drawRow(rows[0], isHeader: true, atY: flow.y, height: headerHeight)
                        flow.y += headerHeight
                    }
                }
                if flow.y + height > flow.bottom {
                    flow.newPage()
                }
            }
            drawRow(row, isHeader: isHeader, atY: flow.y, height: height)
            flow.y += height
        }
        flow.y += 8
    }

    // MARK: - XLSX → PDF

    static func render(workbook: WorkbookModel, to url: URL) throws -> URL {
        let sheets = workbook.sheets.filter { !$0.rows.isEmpty }
        guard !sheets.isEmpty else { throw OfficeConversionError.emptyContent }

        let pageSize = CGSize(width: PaperSize.a4.portraitSize.height, height: PaperSize.a4.portraitSize.width)
        let margin: CGFloat = 32
        let format = UIGraphicsPDFRendererFormat()
        format.documentInfo = [
            kCGPDFContextTitle as String: "LXTsoft全能扫描 - Excel转PDF",
            kCGPDFContextCreator as String: "LXTsoft全能扫描 iOS"
        ]
        let renderer = UIGraphicsPDFRenderer(bounds: CGRect(origin: .zero, size: pageSize), format: format)
        try? FileManager.default.removeItem(at: url)
        do {
            try renderer.writePDF(to: url) { context in
                for sheet in sheets {
                    context.beginPage()
                    let title = NSAttributedString(string: sheet.name, attributes: [
                        .font: UIFont.systemFont(ofSize: 15, weight: .semibold),
                        .foregroundColor: UIColor(white: 0.08, alpha: 1)
                    ])
                    title.draw(at: CGPoint(x: margin, y: margin))
                    drawWorksheet(sheet,
                                  pageSize: pageSize,
                                  margin: margin,
                                  startY: margin + 28,
                                  pdfContext: context)
                }
            }
        } catch {
            throw OfficeConversionError.writeFailed
        }
        return url
    }

    private static func drawWorksheet(_ sheet: SpreadsheetSheet,
                                      pageSize: CGSize,
                                      margin: CGFloat,
                                      startY: CGFloat,
                                      pdfContext: UIGraphicsPDFRendererContext) {
        let rows = sheet.rows
        guard !rows.isEmpty else { return }
        let contentWidth = pageSize.width - margin * 2
        let bottom = pageSize.height - margin
        let columnCount = rows.map { $0.count }.max() ?? 0
        guard columnCount > 0 else { return }

        func displayLength(_ text: String) -> CGFloat {
            var length: CGFloat = 0
            for scalar in text.unicodeScalars {
                length += scalar.value > 0x2E80 ? 1.8 : 1.0
            }
            return length
        }

        // 列宽
        var naturalWidths = [CGFloat](repeating: 46, count: columnCount)
        for col in 0..<columnCount {
            var maxLength: CGFloat = 3
            for row in rows where col < row.count {
                maxLength = max(maxLength, min(displayLength(row[col].text), 42))
            }
            naturalWidths[col] = max(40, min(240, maxLength * 6.6 + 12))
        }
        let totalNatural = naturalWidths.reduce(0, +)
        let scale = totalNatural > contentWidth ? contentWidth / totalNatural : 1.0
        let widths = naturalWidths.map { $0 * scale }
        let tableWidth = widths.reduce(0, +)

        let font = UIFont.systemFont(ofSize: 9.0)
        let boldFont = UIFont.systemFont(ofSize: 9.0, weight: .semibold)
        let padding: CGFloat = 4

        func cellAttributed(_ cell: SpreadsheetCell, bold: Bool) -> NSAttributedString {
            let style = NSMutableParagraphStyle()
            style.lineBreakMode = .byWordWrapping
            style.alignment = cell.isNumeric ? .right : .left
            let textColor: UIColor
            if cell.isFlagged {
                textColor = UIColor(red: 0.55, green: 0.18, blue: 0, alpha: 1)
            } else {
                textColor = UIColor(white: 0.08, alpha: 1)
            }
            return NSAttributedString(string: cell.text, attributes: [
                .font: bold ? boldFont : font,
                .paragraphStyle: style,
                .foregroundColor: textColor
            ])
        }

        func rowHeight(_ row: [SpreadsheetCell], isHeader: Bool) -> CGFloat {
            var height: CGFloat = 18
            for (col, cell) in row.enumerated() where col < widths.count {
                let attr = cellAttributed(cell, bold: isHeader)
                let cellWidth = max(widths[col] - padding * 2, 8)
                let measured = attr.boundingRect(with: CGSize(width: cellWidth, height: .greatestFiniteMagnitude),
                                                 options: [.usesLineFragmentOrigin, .usesFontLeading],
                                                 context: nil).height
                height = max(height, ceil(measured) + padding * 2)
            }
            return min(height, 120)
        }

        func drawRow(_ row: [SpreadsheetCell], isHeader: Bool, y: CGFloat, height: CGFloat) {
            var x = margin
            for col in 0..<columnCount {
                let cell = col < row.count ? row[col] : SpreadsheetCell()
                let rect = CGRect(x: x, y: y, width: widths[col], height: height)
                if cell.isFlagged {
                    UIColor(red: 1.0, green: 0.95, blue: 0.6, alpha: 1).setFill()
                    UIRectFill(rect)
                } else if isHeader {
                    UIColor(white: 0.93, alpha: 1).setFill()
                    UIRectFill(rect)
                }
                let attr = cellAttributed(cell, bold: isHeader)
                attr.draw(with: rect.insetBy(dx: padding, dy: padding),
                          options: [.usesLineFragmentOrigin, .usesFontLeading],
                          context: nil)
                x += widths[col]
            }
            guard let ctx = UIGraphicsGetCurrentContext() else { return }
            ctx.saveGState()
            ctx.setStrokeColor(UIColor(white: 0.72, alpha: 1).cgColor)
            ctx.setLineWidth(0.4)
            var lineX = margin
            for col in 0...columnCount {
                ctx.move(to: CGPoint(x: lineX, y: y))
                ctx.addLine(to: CGPoint(x: lineX, y: y + height))
                if col < widths.count { lineX += widths[col] }
            }
            ctx.move(to: CGPoint(x: margin, y: y))
            ctx.addLine(to: CGPoint(x: margin + tableWidth, y: y))
            ctx.move(to: CGPoint(x: margin, y: y + height))
            ctx.addLine(to: CGPoint(x: margin + tableWidth, y: y + height))
            ctx.strokePath()
            ctx.restoreGState()
        }

        var y = startY
        for (rowIndex, row) in rows.enumerated() {
            let isHeader = rowIndex == 0
            let height = rowHeight(row, isHeader: isHeader)
            if y + height > bottom {
                pdfContext.beginPage()
                y = margin
                if !isHeader {
                    let headerHeight = rowHeight(rows[0], isHeader: true)
                    if y + headerHeight + height <= bottom {
                        drawRow(rows[0], isHeader: true, y: y, height: headerHeight)
                        y += headerHeight
                    }
                }
                if y + height > bottom {
                    pdfContext.beginPage()
                    y = margin
                }
            }
            drawRow(row, isHeader: isHeader, y: y, height: height)
            y += height
        }
    }

    // MARK: - 公共辅助

    private static func italicFont(from font: UIFont) -> UIFont {
        let traits = font.fontDescriptor.symbolicTraits.union(.traitItalic)
        if let descriptor = font.fontDescriptor.withSymbolicTraits(traits) {
            return UIFont(descriptor: descriptor, size: font.pointSize)
        }
        return font
    }

    private static func nsAlignment(_ alignment: TextAlignmentKind) -> NSTextAlignment {
        switch alignment {
        case .left: return .left
        case .center: return .center
        case .right: return .right
        case .justify: return .justified
        }
    }
}

// MARK: - 分页流

private final class PDFFlow {
    let context: UIGraphicsPDFRendererContext
    let pageSize: CGSize
    let margin: CGFloat
    var y: CGFloat

    init(context: UIGraphicsPDFRendererContext, pageSize: CGSize, margin: CGFloat) {
        self.context = context
        self.pageSize = pageSize
        self.margin = margin
        self.y = margin
        context.beginPage()
    }

    var contentWidth: CGFloat { pageSize.width - margin * 2 }
    var contentHeight: CGFloat { pageSize.height - margin * 2 }
    var bottom: CGFloat { pageSize.height - margin }

    func newPageIfNeeded(for height: CGFloat) {
        if y + height > bottom && y > margin + 1 {
            newPage()
        }
    }

    func newPage() {
        context.beginPage()
        y = margin
    }
}
