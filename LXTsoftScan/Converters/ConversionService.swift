import Foundation
import UIKit
import PDFKit

/// 转换编排服务：PDF ↔ Word / Excel 与 Word / Excel → PDF。
/// 全部在本机完成（PDFKit 文本提取 + Vision 离线 OCR + 自研版面分析 + OOXML 读写）。
enum ConversionService {

    // MARK: - PDF → Word

    static func convertPDFToDOCX(pdfURL: URL, outputURL: URL) throws -> ConversionReport {
        guard let document = PDFDocument(url: pdfURL) else {
            throw OfficeConversionError.invalidDocument
        }
        guard !document.isLocked else {
            throw OfficeConversionError.unsupported("该 PDF 已加密，请先移除密码后再转换。")
        }
        guard document.pageCount > 0 else {
            throw OfficeConversionError.unsupported("PDF 中没有页面。")
        }

        var blocks: [OfficeBlock] = []
        var warnings: [String] = []
        var ocrPages: [Int] = []
        var tableTotal = 0
        var paragraphTotal = 0

        for index in 0..<document.pageCount {
            guard let page = document.page(at: index) else { continue }
            let (lines, usedOCR) = extractLines(page: page, pdfURL: pdfURL, pageIndex: index)
            if usedOCR { ocrPages.append(index + 1) }
            let analysis = analyze(lines: lines)
            tableTotal += analysis.tables.count
            for block in analysis.blocks {
                if case .paragraph = block { paragraphTotal += 1 }
                blocks.append(block)
            }
        }

        guard !blocks.isEmpty else {
            throw OfficeConversionError.unsupported("未能从该 PDF 中提取到文字内容（可能是空白页，或纯图片且 OCR 未识别到文字）。")
        }

        if !ocrPages.isEmpty {
            warnings.append("\(pageNumbersText(ocrPages))未检测到文本层，已使用本地离线 OCR 识别，结果可能存在误差，请校对。")
        }
        if tableTotal > 0 {
            warnings.append("已识别 \(tableTotal) 个表格并输出为可编辑表格；合并单元格、复杂边框与跨页表格会转换为普通网格。")
        }
        warnings.append("标题级别依据字号与常见编号格式推断，生成后可在 Word/WPS 中自由调整。")

        var model = OfficeDocumentModel()
        model.blocks = blocks
        try DOCXWriter.write(document: model, to: outputURL)

        let ocrSuffix = ocrPages.isEmpty ? "" : "（其中 \(ocrPages.count) 页使用 OCR）"
        let summary = "共 \(document.pageCount) 页：\(paragraphTotal) 个段落、\(tableTotal) 个表格\(ocrSuffix)"
        return ConversionReport(outputURL: outputURL, summary: summary, warnings: warnings, flaggedCellCount: 0)
    }

    // MARK: - PDF → Excel

    static func convertPDFToXLSX(pdfURL: URL, outputURL: URL) throws -> ConversionReport {
        guard let document = PDFDocument(url: pdfURL) else {
            throw OfficeConversionError.invalidDocument
        }
        guard !document.isLocked else {
            throw OfficeConversionError.unsupported("该 PDF 已加密，请先移除密码后再转换。")
        }
        guard document.pageCount > 0 else {
            throw OfficeConversionError.unsupported("PDF 中没有页面。")
        }

        let flagThreshold: Float = 0.72
        var sheets: [SpreadsheetSheet] = []
        var warnings: [String] = []
        var ocrPages: [Int] = []
        var noTablePages: [Int] = []
        var flaggedCount = 0
        var tableCount = 0
        var totalRows = 0

        func makeCell(_ cell: AnalyzedCell) -> SpreadsheetCell {
            let text = normalizeCellText(cell.text)
            var result = SpreadsheetCell()
            if text.isEmpty { return result }
            if text.hasPrefix("="), text.count > 1 {
                result.formula = text
                result.text = ""
                result.isNumeric = false
                return result
            }
            result.text = text
            result.isNumeric = Double(text) != nil
            if cell.minConfidence < flagThreshold {
                result.isFlagged = true
            }
            return result
        }

        for index in 0..<document.pageCount {
            guard let page = document.page(at: index) else { continue }
            let (lines, usedOCR) = extractLines(page: page, pdfURL: pdfURL, pageIndex: index)
            if usedOCR { ocrPages.append(index + 1) }
            let analysis = analyze(lines: lines)

            var outputRows: [[SpreadsheetCell]] = []
            if analysis.tables.isEmpty {
                noTablePages.append(index + 1)
                for row in analysis.rows {
                    let cells = row.cells.map(makeCell)
                    if cells.contains(where: { !$0.text.isEmpty || $0.formula != nil }) {
                        outputRows.append(cells)
                    }
                }
            } else {
                tableCount += analysis.tables.count
                for (tableIndex, table) in analysis.tables.enumerated() {
                    if tableIndex > 0 {
                        outputRows.append([SpreadsheetCell()])
                    }
                    for row in table.rows {
                        let cells = row.map(makeCell)
                        if cells.contains(where: { !$0.text.isEmpty || $0.formula != nil }) {
                            outputRows.append(cells)
                        }
                    }
                }
            }

            while let last = outputRows.last,
                  last.allSatisfy({ $0.text.isEmpty && $0.formula == nil }) {
                outputRows.removeLast()
            }
            guard !outputRows.isEmpty else { continue }

            for row in outputRows {
                for cell in row where cell.isFlagged { flaggedCount += 1 }
            }
            totalRows += outputRows.count
            sheets.append(SpreadsheetSheet(name: "第\(index + 1)页", rows: outputRows))
        }

        guard !sheets.isEmpty else {
            throw OfficeConversionError.unsupported("未能从该 PDF 中提取到可写入表格的内容。")
        }

        if !ocrPages.isEmpty {
            warnings.append("\(pageNumbersText(ocrPages))未检测到文本层，已使用本地离线 OCR 识别，结果可能存在误差，请校对。")
        }
        if !noTablePages.isEmpty {
            warnings.append("\(pageNumbersText(noTablePages))未检测到规则表格，已按文本行输出为普通单元格，列的划分可能需要手动调整。")
        }
        if flaggedCount > 0 {
            warnings.append("有 \(flaggedCount) 个单元格识别置信度较低，已用黄色背景标记，请在 Excel / WPS 中重点校对。")
        }
        warnings.append("PDF 中没有原始公式信息，表格仅包含文本与数值；扫描件表格的跨行合并、斜线表头等复杂结构可能被拆分为普通网格。")

        var workbook = WorkbookModel()
        workbook.sheets = sheets
        try XLSXWriter.write(workbook: workbook, to: outputURL)

        let ocrSuffix = ocrPages.isEmpty ? "" : "（其中 \(ocrPages.count) 页使用 OCR）"
        let summary = "共 \(document.pageCount) 页：\(sheets.count) 个工作表、\(totalRows) 行、\(tableCount) 个识别表格\(ocrSuffix)"
        return ConversionReport(outputURL: outputURL, summary: summary, warnings: warnings, flaggedCellCount: flaggedCount)
    }

    // MARK: - Word → PDF

    static func convertDOCXToPDF(docxURL: URL, outputURL: URL) throws -> ConversionReport {
        let model = try DOCXReader.read(url: docxURL)
        guard !model.blocks.isEmpty else { throw OfficeConversionError.emptyContent }
        _ = try OfficeToPDFRenderer.render(document: model, to: outputURL)

        var paragraphCount = 0
        var tableCount = 0
        for block in model.blocks {
            switch block {
            case .paragraph: paragraphCount += 1
            case .table: tableCount += 1
            case .image: break
            }
        }
        var warnings = model.warnings
        warnings.append("Word 转 PDF 使用内置排版引擎：字体统一为系统字体，复杂页眉页脚、分栏、文本框、批注与精确分页可能与原文档略有差异。")

        let summary = "已转换 \(paragraphCount) 个段落、\(tableCount) 个表格为 PDF（A4 纵向，自动分页）。"
        return ConversionReport(outputURL: outputURL, summary: summary, warnings: warnings, flaggedCellCount: 0)
    }

    // MARK: - Excel → PDF

    static func convertXLSXToPDF(xlsxURL: URL, outputURL: URL) throws -> ConversionReport {
        let workbook = try XLSXReader.read(url: xlsxURL)
        let sheets = workbook.sheets.filter { !$0.rows.isEmpty }
        guard !sheets.isEmpty else { throw OfficeConversionError.emptyContent }
        _ = try OfficeToPDFRenderer.render(workbook: workbook, to: outputURL)

        let rowCount = sheets.reduce(0) { $0 + $1.rows.count }
        let flaggedCount = sheets.reduce(0) { partial, sheet in
            partial + sheet.rows.reduce(0) { $0 + $1.filter { $0.isFlagged }.count }
        }
        var warnings = [
            "Excel 转 PDF 使用内置排版引擎：按单元格文本与数值渲染，列宽按内容估算，不包含图表、图片、批注、条件格式与精确列宽。",
            "仅包含有内容的工作表；公式单元格按其显示文本输出。"
        ]
        if flaggedCount > 0 {
            warnings.append("原表格中有 \(flaggedCount) 个待校验单元格，在 PDF 中保留浅黄色底色。")
        }
        let summary = "已转换 \(sheets.count) 个工作表、\(rowCount) 行数据为 PDF（A4 横向，长表格自动分页）。"
        return ConversionReport(outputURL: outputURL, summary: summary, warnings: warnings, flaggedCellCount: flaggedCount)
    }

    // MARK: - PDF 文本/OCR 提取

    private static func extractLines(page: PDFPage, pdfURL: URL, pageIndex: Int) -> (lines: [ExtractedLine], usedOCR: Bool) {
        let bounds = page.bounds(for: .mediaBox)
        let pageHeight = bounds.height
        var nativeLines: [ExtractedLine] = []
        var nativeCharCount = 0

        // PDFKit 的 PDFSelection 只有按行拆分（selectionsByLine），没有按词拆分。
        // 这里用 page.string 与 page.characterBounds(at:) 建立逐字符坐标，再按所属行与空白字符切分成词。
        let pageText = page.string ?? ""
        let nsPageText = pageText as NSString
        let maxChars = min(page.numberOfCharacters, nsPageText.length)
        var pageChars: [(text: String, rect: CGRect)] = []
        if maxChars > 0 && bounds.width > 0 && bounds.height > 0 {
            pageChars.reserveCapacity(maxChars)
            for charIndex in 0..<maxChars {
                let charBounds = page.characterBounds(at: charIndex)
                if charBounds.isNull || charBounds.isEmpty || charBounds.isInfinite { continue }
                let charText = nsPageText.substring(with: NSRange(location: charIndex, length: 1))
                let charRect = CGRect(x: charBounds.minX,
                                      y: pageHeight - charBounds.maxY,
                                      width: charBounds.width,
                                      height: charBounds.height)
                pageChars.append((text: charText, rect: charRect))
            }
        }

        if pageChars.isEmpty, let wholeSelection = page.selection(for: bounds) {
            let wholeText = (wholeSelection.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if !wholeText.isEmpty {
                let wholeBounds = wholeSelection.bounds(for: page)
                if !wholeBounds.isNull && !wholeBounds.isEmpty && !wholeBounds.isInfinite {
                    let rect = CGRect(x: wholeBounds.minX,
                                      y: pageHeight - wholeBounds.maxY,
                                      width: wholeBounds.width,
                                      height: wholeBounds.height)
                    let font = max(6, rect.height * 0.8)
                    let word = ExtractedWord(text: wholeText, rect: rect, confidence: 1.0)
                    nativeLines.append(ExtractedLine(words: [word], rect: rect, fontSize: font, confidence: 1.0))
                    nativeCharCount += wholeText.count
                }
            }
        } else if let selection = page.selection(for: bounds) {
            for lineSelection in selection.selectionsByLine() {
                let text = (lineSelection.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                if text.isEmpty { continue }
                let lineBounds = lineSelection.bounds(for: page)
                if lineBounds.isNull || lineBounds.isEmpty || lineBounds.isInfinite { continue }
                let rect = CGRect(x: lineBounds.minX,
                                  y: pageHeight - lineBounds.maxY,
                                  width: lineBounds.width,
                                  height: lineBounds.height)
                let fontSize = max(6, rect.height * 0.8)

                // 收集中心点落在当前行范围内的字符，按空白字符切分成词。
                let hitRect = rect.insetBy(dx: -1, dy: -1)
                var words: [ExtractedWord] = []
                var wordText = ""
                var wordRect = CGRect.null
                func flushWord() {
                    let trimmed = wordText.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !trimmed.isEmpty, !wordRect.isNull, !wordRect.isEmpty {
                        words.append(ExtractedWord(text: trimmed, rect: wordRect, confidence: 1.0))
                    }
                    wordText = ""
                    wordRect = .null
                }
                for pageChar in pageChars {
                    let center = CGPoint(x: pageChar.rect.midX, y: pageChar.rect.midY)
                    if hitRect.contains(center) {
                        if pageChar.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            flushWord()
                        } else {
                            wordText += pageChar.text
                            wordRect = wordRect.isNull ? pageChar.rect : wordRect.union(pageChar.rect)
                        }
                    } else {
                        flushWord()
                    }
                }
                flushWord()
                words.sort { $0.rect.minX < $1.rect.minX }
                if words.isEmpty {
                    words = [ExtractedWord(text: text, rect: rect, confidence: 1.0)]
                }
                nativeLines.append(ExtractedLine(words: words, rect: rect, fontSize: fontSize, confidence: 1.0))
                nativeCharCount += text.count
            }
        }

        // 有足够文本层时直接使用原生文本
        if nativeCharCount >= 6 {
            return (nativeLines, false)
        }

        // 扫描件 / 图片型 PDF：渲染后走本地离线 OCR
        let displaySize = PDFService.displayPageSize(of: page)
        guard displaySize.width > 0, displaySize.height > 0,
              let image = PDFService.renderPageImage(url: pdfURL, pageIndex: pageIndex, maxDimension: 2200) else {
            return (nativeLines, false)
        }
        let ocrLines = OCRService.recognizeText(in: image)
        if ocrLines.isEmpty {
            return (nativeLines, false)
        }

        var lines: [ExtractedLine] = []
        for ocr in ocrLines {
            let rect = CGRect(x: ocr.rect.minX * displaySize.width,
                              y: ocr.rect.minY * displaySize.height,
                              width: ocr.rect.width * displaySize.width,
                              height: ocr.rect.height * displaySize.height)
            guard rect.width > 0, rect.height > 0 else { continue }
            let fontSize = max(6, rect.height * 0.8)
            let word = ExtractedWord(text: ocr.text, rect: rect, confidence: ocr.confidence)
            lines.append(ExtractedLine(words: [word], rect: rect, fontSize: fontSize, confidence: ocr.confidence))
        }
        if lines.isEmpty {
            return (nativeLines, false)
        }
        return (lines, true)
    }

    // MARK: - 版面分析

    private struct AnalyzedCell {
        var text: String
        var rect: CGRect
        var minConfidence: Float
    }

    private struct AnalyzedRow {
        var cells: [AnalyzedCell]
        var rect: CGRect
        var fontSize: CGFloat
        var confidence: Float
    }

    private struct AnalyzedTable {
        var rows: [[AnalyzedCell]]
        var columnCount: Int
        var columnWeights: [Double]
        var rowRange: Range<Int>
    }

    private struct PageAnalysis {
        var rows: [AnalyzedRow]
        var blocks: [OfficeBlock]
        var tables: [AnalyzedTable]
    }

    private static func analyze(lines: [ExtractedLine]) -> PageAnalysis {
        let rows = makeRows(from: lines)
        let tables = detectTables(in: rows)
        let tableRanges = tables.map { $0.rowRange }

        var paragraphFontSizes: [CGFloat] = []
        for (index, row) in rows.enumerated() {
            if tableRanges.contains(where: { $0.contains(index) }) { continue }
            paragraphFontSizes.append(row.fontSize)
        }
        paragraphFontSizes.sort()
        let medianFont: CGFloat = paragraphFontSizes.isEmpty ? 10 : paragraphFontSizes[paragraphFontSizes.count / 2]

        var tableByStart: [Int: AnalyzedTable] = [:]
        for table in tables { tableByStart[table.rowRange.lowerBound] = table }

        var blocks: [OfficeBlock] = []
        var index = 0
        while index < rows.count {
            if let table = tableByStart[index] {
                let stringRows: [[String]] = table.rows.map { row in
                    row.map { normalizeCellText($0.text) }
                }
                let hasContent = stringRows.contains { row in row.contains { !$0.isEmpty } }
                if hasContent {
                    blocks.append(.table(OfficeTable(rows: stringRows, columnWeights: table.columnWeights)))
                }
                index = table.rowRange.upperBound
                continue
            }
            let row = rows[index]
            let text = joinCellsAsParagraph(row.cells)
            if !text.isEmpty {
                let heading = headingLevel(for: text, fontSize: row.fontSize, medianFont: medianFont)
                let paragraph = OfficeParagraph(runs: [OfficeRun(text: text)],
                                                headingLevel: heading,
                                                alignment: .left)
                blocks.append(.paragraph(paragraph))
            }
            index += 1
        }
        return PageAnalysis(rows: rows, blocks: blocks, tables: tables)
    }

    private static func makeRows(from lines: [ExtractedLine]) -> [AnalyzedRow] {
        let sorted = lines.sorted { a, b in
            if abs(a.rect.midY - b.rect.midY) > 2 {
                return a.rect.midY < b.rect.midY
            }
            return a.rect.minX < b.rect.minX
        }

        var rows: [AnalyzedRow] = []
        for line in sorted {
            let cells = makeCells(for: line)
            if cells.isEmpty { continue }
            let lineRect = cells.reduce(CGRect.null) { $0.union($1.rect) }

            let matchingIndex = rows.firstIndex { row in
                let overlap = min(row.rect.maxY, lineRect.maxY) - max(row.rect.minY, lineRect.minY)
                let minHeight = max(1, min(row.rect.height, lineRect.height))
                return overlap > minHeight * 0.45
            }

            if let idx = matchingIndex {
                var row = rows[idx]
                let originalCells = row.cells
                var mergedCells: [AnalyzedCell] = originalCells.map { existing in
                    var cell = existing
                    for candidate in cells {
                        let overlap = min(cell.rect.maxX, candidate.rect.maxX) - max(cell.rect.minX, candidate.rect.minX)
                        let minWidth = max(1, min(cell.rect.width, candidate.rect.width))
                        if overlap > minWidth * 0.5 {
                            if candidate.text.count > cell.text.count {
                                cell.text = candidate.text
                            }
                            cell.rect = cell.rect.union(candidate.rect)
                            cell.minConfidence = min(cell.minConfidence, candidate.minConfidence)
                        }
                    }
                    return cell
                }
                for candidate in cells {
                    let overlapsExisting = originalCells.contains { existing in
                        let overlap = min(existing.rect.maxX, candidate.rect.maxX) - max(existing.rect.minX, candidate.rect.minX)
                        let minWidth = max(1, min(existing.rect.width, candidate.rect.width))
                        return overlap > minWidth * 0.5
                    }
                    if !overlapsExisting {
                        mergedCells.append(candidate)
                    }
                }
                mergedCells.sort { $0.rect.minX < $1.rect.minX }
                row.cells = mergedCells
                row.rect = row.rect.union(lineRect)
                row.fontSize = max(row.fontSize, line.fontSize)
                row.confidence = min(row.confidence, line.confidence)
                rows[idx] = row
            } else {
                rows.append(AnalyzedRow(cells: cells,
                                        rect: lineRect,
                                        fontSize: line.fontSize,
                                        confidence: line.confidence))
            }
        }
        rows.sort { $0.rect.midY < $1.rect.midY }
        return rows
    }

    private static func makeCells(for line: ExtractedLine) -> [AnalyzedCell] {
        let fontSize = max(line.fontSize, 6)

        if line.words.count <= 1 {
            let word = line.words.first ?? ExtractedWord(text: "", rect: line.rect, confidence: line.confidence)
            let text = word.text.trimmingCharacters(in: .whitespacesAndNewlines)
            if text.isEmpty { return [] }
            let parts = splitByWideSpaces(text)
            if parts.count <= 1 {
                return [AnalyzedCell(text: text, rect: word.rect, minConfidence: word.confidence)]
            }
            let container = word.rect.width > 0 ? word.rect : line.rect
            let weights = parts.map { max(1, $0.count) }
            let total = CGFloat(weights.reduce(0, +))
            var x = container.minX
            var cells: [AnalyzedCell] = []
            for (index, part) in parts.enumerated() {
                let width = container.width * CGFloat(weights[index]) / total
                let rect = CGRect(x: x, y: container.minY, width: width, height: container.height)
                cells.append(AnalyzedCell(text: part, rect: rect, minConfidence: word.confidence))
                x += width
            }
            return cells
        }

        let sortedWords = line.words.sorted { $0.rect.minX < $1.rect.minX }
        let gapThreshold = max(fontSize * 1.5, 14)
        var cells: [AnalyzedCell] = []
        var bucket: [ExtractedWord] = []
        var bucketMaxX: CGFloat = -.greatestFiniteMagnitude

        func flushBucket() {
            guard !bucket.isEmpty else { return }
            let rect = bucket.reduce(CGRect.null) { $0.union($1.rect) }
            let text = joinWords(bucket, fontSize: fontSize)
            let confidence = bucket.map { $0.confidence }.min() ?? 1.0
            if !text.isEmpty {
                cells.append(AnalyzedCell(text: text, rect: rect, minConfidence: confidence))
            }
            bucket = []
            bucketMaxX = -.greatestFiniteMagnitude
        }

        for word in sortedWords {
            if bucket.isEmpty {
                bucket = [word]
                bucketMaxX = word.rect.maxX
                continue
            }
            let gap = word.rect.minX - bucketMaxX
            if gap > gapThreshold {
                flushBucket()
                bucket = [word]
                bucketMaxX = word.rect.maxX
            } else {
                bucket.append(word)
                bucketMaxX = max(bucketMaxX, word.rect.maxX)
            }
        }
        flushBucket()
        return cells
    }

    private static func detectTables(in rows: [AnalyzedRow]) -> [AnalyzedTable] {
        var tables: [AnalyzedTable] = []
        var index = 0
        while index < rows.count {
            if rows[index].cells.count < 2 {
                index += 1
                continue
            }
            var end = index
            while end < rows.count, rows[end].cells.count >= 2 {
                end += 1
            }
            let rowCount = end - index
            let maxCells = (index..<end).map { rows[$0].cells.count }.max() ?? 0
            if rowCount >= 2 || maxCells >= 3 {
                let slice = Array(rows[index..<end])
                if let table = buildTable(from: slice, range: index..<end) {
                    tables.append(table)
                }
            }
            index = end
        }
        return tables
    }

    private static func buildTable(from rows: [AnalyzedRow], range: Range<Int>) -> AnalyzedTable? {
        let fontSize = rows.map { $0.fontSize }.max() ?? 10
        let tolerance = max(16, fontSize * 1.6)

        struct Cluster {
            var sum: CGFloat
            var count: Int
            var minX: CGFloat
            var maxX: CGFloat
            var mean: CGFloat { sum / CGFloat(max(count, 1)) }
        }

        var clusters: [Cluster] = []
        let allCells = rows.flatMap { $0.cells }.sorted { $0.rect.midX < $1.rect.midX }
        for cell in allCells {
            let centerX = cell.rect.midX
            let nearest = clusters.indices.min { a, b in
                abs(clusters[a].mean - centerX) < abs(clusters[b].mean - centerX)
            }
            if let idx = nearest, abs(clusters[idx].mean - centerX) <= tolerance {
                clusters[idx].sum += centerX
                clusters[idx].count += 1
                clusters[idx].minX = min(clusters[idx].minX, cell.rect.minX)
                clusters[idx].maxX = max(clusters[idx].maxX, cell.rect.maxX)
            } else {
                clusters.append(Cluster(sum: centerX, count: 1, minX: cell.rect.minX, maxX: cell.rect.maxX))
            }
        }
        clusters.sort { $0.mean < $1.mean }
        guard clusters.count >= 2 else { return nil }

        var tableRows: [[AnalyzedCell]] = []
        for row in rows {
            var line = [AnalyzedCell?](repeating: nil, count: clusters.count)
            for cell in row.cells {
                let centerX = cell.rect.midX
                let column = clusters.indices.min { a, b in
                    abs(clusters[a].mean - centerX) < abs(clusters[b].mean - centerX)
                } ?? 0
                if let existing = line[column] {
                    var merged = existing
                    if cell.text.count > existing.text.count {
                        merged.text = cell.text
                    }
                    merged.rect = existing.rect.union(cell.rect)
                    merged.minConfidence = min(existing.minConfidence, cell.minConfidence)
                    line[column] = merged
                } else {
                    line[column] = cell
                }
            }
            let resolved: [AnalyzedCell] = line.map { cell in
                cell ?? AnalyzedCell(text: "", rect: .zero, minConfidence: 1.0)
            }
            tableRows.append(resolved)
        }

        let weights = clusters.map { Double(max(0.3, $0.maxX - $0.minX)) }
        return AnalyzedTable(rows: tableRows,
                             columnCount: clusters.count,
                             columnWeights: weights,
                             rowRange: range)
    }

    // MARK: - 文本辅助

    private static func joinWords(_ words: [ExtractedWord], fontSize: CGFloat) -> String {
        var result = ""
        var previous: ExtractedWord?
        for word in words {
            let text = word.text
            if text.isEmpty { continue }
            if let prev = previous, let lastChar = result.last, let firstChar = text.first {
                let gap = word.rect.minX - prev.rect.maxX
                let isCJKPair = isCJK(lastChar) && isCJK(firstChar)
                let tight = gap < fontSize * 0.12
                if !isCJKPair && !tight && lastChar != " " && firstChar != " " {
                    result += " "
                }
            }
            result += text
            previous = word
        }
        return result.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func joinCellsAsParagraph(_ cells: [AnalyzedCell]) -> String {
        var result = ""
        for cell in cells {
            let text = cell.text.trimmingCharacters(in: .whitespacesAndNewlines)
            if text.isEmpty { continue }
            if let lastChar = result.last, let firstChar = text.first {
                let isCJKPair = isCJK(lastChar) && isCJK(firstChar)
                if !isCJKPair && lastChar != " " {
                    result += " "
                }
            }
            result += text
        }
        return result.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func splitByWideSpaces(_ text: String) -> [String] {
        guard let regex = try? NSRegularExpression(pattern: "\\s{2,}|\\t") else { return [text] }
        let nsText = text as NSString
        let matches = regex.matches(in: text, range: NSRange(location: 0, length: nsText.length))
        if matches.isEmpty { return [text] }
        var parts: [String] = []
        var location = 0
        for match in matches {
            let length = match.range.location - location
            if length > 0 {
                let part = nsText.substring(with: NSRange(location: location, length: length))
                    .trimmingCharacters(in: .whitespaces)
                if !part.isEmpty { parts.append(part) }
            }
            location = match.range.location + match.range.length
        }
        if location < nsText.length {
            let tail = nsText.substring(from: location).trimmingCharacters(in: .whitespaces)
            if !tail.isEmpty { parts.append(tail) }
        }
        return parts.isEmpty ? [text] : parts
    }

    private static func normalizeCellText(_ text: String) -> String {
        let collapsed = text
            .replacingOccurrences(of: "\r\n", with: " ")
            .replacingOccurrences(of: "\n", with: " ")
            .replacingOccurrences(of: "\r", with: " ")
            .replacingOccurrences(of: "\t", with: " ")
        return collapsed.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func headingLevel(for text: String, fontSize: CGFloat, medianFont: CGFloat) -> Int? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= 60 else { return nil }

        if medianFont > 0 {
            let ratio = fontSize / medianFont
            if ratio >= 1.65 { return 1 }
            if ratio >= 1.35 { return 2 }
            if ratio >= 1.15 { return 3 }
        }

        guard trimmed.count <= 40 else { return nil }
        let patterns: [(String, Int)] = [
            ("^第[一二三四五六七八九十百千0-9]+[章节部分篇卷]", 1),
            ("^[一二三四五六七八九十]+、", 2),
            ("^（[一二三四五六七八九十]+）", 3),
            ("^\\([一二三四五六七八九十]+\\)", 3),
            ("^\\d+(\\.\\d+)+[、.\\s]", 3),
            ("^\\d+、", 3)
        ]
        for (pattern, level) in patterns {
            if trimmed.range(of: pattern, options: .regularExpression) != nil {
                return level
            }
        }
        return nil
    }

    private static func isCJK(_ character: Character) -> Bool {
        for scalar in character.unicodeScalars {
            switch scalar.value {
            case 0x2E80...0x9FFF, 0xF900...0xFAFF, 0xFE30...0xFE4F, 0xFF00...0xFFEF, 0x3000...0x303F:
                return true
            default:
                continue
            }
        }
        return false
    }

    private static func pageNumbersText(_ pages: [Int]) -> String {
        if pages.count <= 8 {
            return pages.map { "第\($0)页" }.joined(separator: "、")
        }
        let head = pages.prefix(6).map { "第\($0)页" }.joined(separator: "、")
        return "\(head)等共 \(pages.count) 页"
    }
}
