import Foundation

/// 纯 Swift DOCX 生成器：输出真正的可编辑 Word 文档（段落、标题、加粗/斜体、真实表格）。
enum DOCXWriter {

    static func write(document: OfficeDocumentModel, to url: URL) throws {
        guard !document.blocks.isEmpty else { throw OfficeConversionError.emptyContent }

        let documentXML = buildDocumentXML(blocks: document.blocks)
        let stylesXML = buildStylesXML()
        let contentTypes = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">
        <Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>
        <Default Extension="xml" ContentType="application/xml"/>
        <Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/>
        <Override PartName="/word/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.styles+xml"/>
        </Types>
        """
        let rootRels = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
        <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/>
        </Relationships>
        """
        let documentRels = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
        <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/>
        </Relationships>
        """

        let entries: [(name: String, data: Data)] = [
            ("[Content_Types].xml", Data(contentTypes.utf8)),
            ("_rels/.rels", Data(rootRels.utf8)),
            ("word/document.xml", Data(documentXML.utf8)),
            ("word/styles.xml", Data(stylesXML.utf8)),
            ("word/_rels/document.xml.rels", Data(documentRels.utf8))
        ]
        try? FileManager.default.removeItem(at: url)
        do {
            try ZipCodec.zip(entries: entries, to: url)
        } catch {
            throw OfficeConversionError.writeFailed
        }
    }

    // MARK: - document.xml

    private static func buildDocumentXML(blocks: [OfficeBlock]) -> String {
        var body = ""
        for block in blocks {
            switch block {
            case .paragraph(let paragraph):
                body += paragraphXML(paragraph)
            case .table(let table):
                body += tableXML(table)
            case .image:
                continue
            }
        }
        if body.isEmpty {
            body = "<w:p/>"
        }
        return """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">
        <w:body>\(body)<w:sectPr><w:pgSz w:w="11906" w:h="16838"/><w:pgMar w:top="1440" w:right="1440" w:bottom="1440" w:left="1440" w:header="720" w:footer="720" w:gutter="0"/></w:sectPr></w:body>
        </w:document>
        """
    }

    private static func paragraphXML(_ paragraph: OfficeParagraph, forceBold: Bool = false) -> String {
        var properties = ""
        if let level = paragraph.headingLevel {
            properties += "<w:pStyle w:val=\"Heading\(min(max(level, 1), 4))\"/>"
        }
        switch paragraph.alignment {
        case .center: properties += "<w:jc w:val=\"center\"/>"
        case .right: properties += "<w:jc w:val=\"right\"/>"
        case .justify: properties += "<w:jc w:val=\"both\"/>"
        case .left: break
        }
        var runsXML = ""
        for run in paragraph.runs {
            var runProps = ""
            if run.bold || forceBold { runProps += "<w:b/>" }
            if run.italic { runProps += "<w:i/>" }
            let propsTag = runProps.isEmpty ? "" : "<w:rPr>\(runProps)</w:rPr>"
            let content = runContentXML(run.text)
            runsXML += "<w:r>\(propsTag)\(content)</w:r>"
        }
        if runsXML.isEmpty {
            runsXML = "<w:r><w:t xml:space=\"preserve\"></w:t></w:r>"
        }
        let propsTag = properties.isEmpty ? "" : "<w:pPr>\(properties)</w:pPr>"
        return "<w:p>\(propsTag)\(runsXML)</w:p>"
    }

    private static func runContentXML(_ text: String) -> String {
        let parts = text.components(separatedBy: "\n")
        var output = ""
        for (partIndex, part) in parts.enumerated() {
            if partIndex > 0 {
                output += "<w:br/>"
            }
            let tabParts = part.components(separatedBy: "\t")
            for (tabIndex, tabPart) in tabParts.enumerated() {
                if tabIndex > 0 {
                    output += "<w:tab/>"
                }
                if !tabPart.isEmpty {
                    output += "<w:t xml:space=\"preserve\">\(escapeXML(tabPart))</w:t>"
                }
            }
        }
        if output.isEmpty {
            output = "<w:t xml:space=\"preserve\"></w:t>"
        }
        return output
    }

    private static func tableXML(_ table: OfficeTable) -> String {
        let rows = table.normalizedRows()
        let columnCount = max(table.columnCount, 1)
        let totalWidth = 9026
        let weights: [Double]
        if let provided = table.columnWeights, provided.count == columnCount {
            weights = provided
        } else {
            var computed = [Double](repeating: 1, count: columnCount)
            for col in 0..<columnCount {
                var maxLength = 4
                for row in rows {
                    maxLength = max(maxLength, row[col].count)
                }
                computed[col] = Double(min(maxLength, 40))
            }
            weights = computed
        }
        let weightSum = max(weights.reduce(0, +), 1)
        let widths = weights.map { max(600, Int(Double(totalWidth) * ($0 / weightSum))) }

        var grid = ""
        for width in widths {
            grid += "<w:gridCol w:w=\"\(width)\"/>"
        }

        var borders = ""
        for side in ["top", "left", "bottom", "right", "insideH", "insideV"] {
            borders += "<w:\(side) w:val=\"single\" w:sz=\"4\" w:space=\"0\" w:color=\"808080\"/>"
        }

        var rowsXML = ""
        for row in rows {
            var cellsXML = ""
            for (col, value) in row.enumerated() {
                let width = col < widths.count ? widths[col] : 1200
                let lines = value.components(separatedBy: "\n")
                var cellParagraphs = ""
                for line in lines {
                    let paragraph = OfficeParagraph(runs: [OfficeRun(text: line, bold: false)], headingLevel: nil, alignment: .left)
                    cellParagraphs += paragraphXML(paragraph)
                }
                if cellParagraphs.isEmpty {
                    cellParagraphs = "<w:p/>"
                }
                cellsXML += "<w:tc><w:tcPr><w:tcW w:w=\"\(width)\" w:type=\"dxa\"/><w:vAlign w:val=\"center\"/></w:tcPr>\(cellParagraphs)</w:tc>"
            }
            rowsXML += "<w:tr>\(cellsXML)</w:tr>"
        }

        return """
        <w:tbl><w:tblPr><w:tblW w:w="\(totalWidth)" w:type="dxa"/><w:tblBorders>\(borders)</w:tblBorders><w:tblCellMar><w:top w:w="80" w:type="dxa"/><w:left w:w="100" w:type="dxa"/><w:bottom w:w="80" w:type="dxa"/><w:right w:w="100" w:type="dxa"/></w:tblCellMar></w:tblPr><w:tblGrid>\(grid)</w:tblGrid>\(rowsXML)</w:tbl><w:p><w:pPr><w:spacing w:after="60"/></w:pPr></w:p>
        """
    }

    // MARK: - styles.xml

    private static func buildStylesXML() -> String {
        func heading(_ level: Int, size: Int, before: Int, after: Int) -> String {
            """
            <w:style w:type="paragraph" w:styleId="Heading\(level)"><w:name w:val="heading \(level)"/><w:basedOn w:val="Normal"/><w:next w:val="Normal"/><w:qFormat/><w:pPr><w:keepNext/><w:spacing w:before="\(before)" w:after="\(after)"/><w:outlineLvl w:val="\(level - 1)"/></w:pPr><w:rPr><w:b/><w:sz w:val="\(size)"/></w:rPr></w:style>
            """
        }
        let headings = [
            heading(1, size: 36, before: 240, after: 160),
            heading(2, size: 30, before: 200, after: 120),
            heading(3, size: 26, before: 160, after: 100),
            heading(4, size: 24, before: 120, after: 80)
        ].joined()

        return """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <w:styles xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">
        <w:docDefaults><w:rPrDefault><w:rPr><w:rFonts w:ascii="Calibri" w:hAnsi="Calibri" w:eastAsia="宋体" w:cs="Calibri"/><w:sz w:val="22"/><w:szCs w:val="22"/></w:rPr></w:rPrDefault><w:pPrDefault><w:pPr><w:spacing w:after="100" w:line="300" w:lineRule="auto"/></w:pPr></w:pPrDefault></w:docDefaults>
        <w:style w:type="paragraph" w:default="1" w:styleId="Normal"><w:name w:val="Normal"/><w:qFormat/></w:style>
        \(headings)
        </w:styles>
        """
    }

    // MARK: - XML 转义

    static func escapeXML(_ text: String) -> String {
        var result = ""
        result.reserveCapacity(text.count)
        for character in text {
            switch character {
            case "&": result += "&amp;"
            case "<": result += "&lt;"
            case ">": result += "&gt;"
            case "\"": result += "&quot;"
            case "'": result += "&apos;"
            default: result.append(character)
            }
        }
        return result
    }
}
