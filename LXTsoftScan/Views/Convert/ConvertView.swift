import SwiftUI
import UniformTypeIdentifiers

// MARK: - 转换类型

enum ConversionKind: String, CaseIterable, Identifiable {
    case pdfToWord
    case pdfToExcel
    case wordToPDF
    case excelToPDF

    var id: String { rawValue }

    var title: String {
        switch self {
        case .pdfToWord: return "PDF 转 Word"
        case .pdfToExcel: return "PDF 转 Excel"
        case .wordToPDF: return "Word 转 PDF"
        case .excelToPDF: return "Excel 转 PDF"
        }
    }

    var shortSubtitle: String {
        switch self {
        case .pdfToWord: return "输出可编辑 DOCX"
        case .pdfToExcel: return "输出可编辑 XLSX"
        case .wordToPDF: return "DOCX → PDF"
        case .excelToPDF: return "XLSX → PDF"
        }
    }

    var symbol: String {
        switch self {
        case .pdfToWord: return "doc.text"
        case .pdfToExcel: return "tablecells"
        case .wordToPDF: return "doc.richtext"
        case .excelToPDF: return "printer.dotmatrix"
        }
    }

    var tint: Color {
        switch self {
        case .pdfToWord: return Color(red: 0.16, green: 0.36, blue: 0.80)
        case .pdfToExcel: return Color(red: 0.12, green: 0.56, blue: 0.32)
        case .wordToPDF: return Color(red: 0.82, green: 0.30, blue: 0.24)
        case .excelToPDF: return Color(red: 0.55, green: 0.32, blue: 0.88)
        }
    }

    var allowedTypes: [UTType] {
        switch self {
        case .pdfToWord, .pdfToExcel: return [.pdf]
        case .wordToPDF: return [.docx]
        case .excelToPDF: return [.xlsx]
        }
    }

    var outputExtension: String {
        switch self {
        case .pdfToWord: return "docx"
        case .pdfToExcel: return "xlsx"
        case .wordToPDF, .excelToPDF: return "pdf"
        }
    }

    var outputKind: ExportKind {
        switch self {
        case .pdfToWord: return .docx
        case .pdfToExcel: return .xlsx
        case .wordToPDF, .excelToPDF: return .pdf
        }
    }

    var pickButtonTitle: String {
        switch self {
        case .pdfToWord, .pdfToExcel: return "选择 PDF 文件并开始转换"
        case .wordToPDF: return "选择 Word（.docx）并开始转换"
        case .excelToPDF: return "选择 Excel（.xlsx）并开始转换"
        }
    }

    var description: String {
        switch self {
        case .pdfToWord:
            return "把 PDF 还原为真正可编辑的 Word 文档（.docx），支持文字层直接提取与扫描件离线 OCR，自动识别段落、标题与表格。"
        case .pdfToExcel:
            return "自动检测 PDF 页面中的表格并按行、列写入 Excel（.xlsx）单元格，数字转为数值，低置信度内容用黄色标记。"
        case .wordToPDF:
            return "读取 Word（.docx）中的段落、标题、文字样式与表格，使用内置排版引擎生成 A4 纵向 PDF，长内容自动分页。"
        case .excelToPDF:
            return "读取 Excel（.xlsx）中各个工作表的内容，使用内置排版引擎按 A4 横向生成 PDF，长表格自动分页并重复表头。"
        }
    }

    var notes: [String] {
        switch self {
        case .pdfToWord:
            return [
                "包含文字层的 PDF 直接提取文本，不经过 OCR，文字准确度取决于原 PDF。",
                "扫描件或图片型 PDF 会自动调用本地离线 OCR（中文简体 / 繁体 / 英文）。",
                "合并单元格、复杂分栏、图片、页眉页脚与精确字号可能无法完全还原，生成后可在 Word / WPS 中调整。"
            ]
        case .pdfToExcel:
            return [
                "每一页生成一个工作表，自动识别规整的多行多列表格。",
                "纯数字自动识别为数值；以“=”开头的内容会作为公式写入。",
                "OCR 置信度较低的单元格会以黄色背景标记，并在结果中提示数量，请重点校对。",
                "PDF 不保留原始公式、合并单元格与斜线表头，复杂表格可能需要手动调整。"
            ]
        case .wordToPDF:
            return [
                "支持段落、标题、加粗 / 斜体、对齐方式、行内换行与表格。",
                "字体统一为系统字体；页眉页脚、分栏、文本框、批注与精确分页可能简化或忽略。",
                "文档中的图片暂不支持还原到 PDF。"
            ]
        case .excelToPDF:
            return [
                "只处理有内容的工作表，每个工作表从新的一页开始。",
                "公式按缓存的计算结果显示为文本，不重新计算。",
                "图表、图片、批注、条件格式、精确列宽与合并单元格不会保留。",
                "原表格中带黄色待校验标记的单元格会在 PDF 中保留浅黄色底色。"
            ]
        }
    }

    /// 执行转换（同步、耗时，应在后台线程调用）
    func convert(input: URL, output: URL) throws -> ConversionReport {
        switch self {
        case .pdfToWord:
            return try ConversionService.convertPDFToDOCX(pdfURL: input, outputURL: output)
        case .pdfToExcel:
            return try ConversionService.convertPDFToXLSX(pdfURL: input, outputURL: output)
        case .wordToPDF:
            return try ConversionService.convertDOCXToPDF(docxURL: input, outputURL: output)
        case .excelToPDF:
            return try ConversionService.convertXLSXToPDF(xlsxURL: input, outputURL: output)
        }
    }
}

// MARK: - 格式转换主页

/// PDF ⇄ Word / Excel 格式转换页面（由首页或 PDF 工具箱通过 NavigationLink 推入）。
struct ConvertView: View {
    @EnvironmentObject private var store: DocumentStore

    @State private var selectedKind: ConversionKind = .pdfToWord
    @State private var showImporter = false
    @State private var isWorking = false
    @State private var processingText = "正在转换，请稍候…"
    @State private var errorMessage: String?
    @State private var outcome: ReportOutcome?

    private let columns = [
        GridItem(.flexible(), spacing: 12),
        GridItem(.flexible(), spacing: 12)
    ]

    var body: some View {
        ZStack {
            Color(.systemGroupedBackground).ignoresSafeArea()
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if let message = errorMessage {
                        ErrorBanner(message: message)
                    }

                    SectionCard(title: "选择转换类型") {
                        LazyVGrid(columns: columns, spacing: 12) {
                            ForEach(ConversionKind.allCases) { kind in
                                Button(action: {
                                    selectedKind = kind
                                    errorMessage = nil
                                }) {
                                    conversionTile(kind)
                                }
                                .buttonStyle(PlainButtonStyle())
                            }
                        }
                    }

                    SectionCard(title: selectedKind.title + " 说明") {
                        VStack(alignment: .leading, spacing: 10) {
                            Text(selectedKind.description)
                                .font(.footnote)
                                .foregroundColor(.primary)
                                .fixedSize(horizontal: false, vertical: true)

                            Divider()

                            VStack(alignment: .leading, spacing: 7) {
                                ForEach(Array(selectedKind.notes.enumerated()), id: \.offset) { _, note in
                                    HStack(alignment: .top, spacing: 7) {
                                        Image(systemName: "circle.fill")
                                            .font(.system(size: 4))
                                            .foregroundColor(.secondary)
                                            .padding(.top, 6)
                                        Text(note)
                                            .font(.caption)
                                            .foregroundColor(.secondary)
                                            .fixedSize(horizontal: false, vertical: true)
                                    }
                                }
                            }
                        }
                    }

                    VStack(spacing: 8) {
                        PrimaryActionButton(title: selectedKind.pickButtonTitle,
                                            symbol: "folder.fill",
                                            isLoading: isWorking) {
                            errorMessage = nil
                            showImporter = true
                        }
                        Text("转换结果会保存到“我的文件 → 导出文件”，原始文件不会被修改。")
                            .font(.caption)
                            .foregroundColor(.secondary)
                            .frame(maxWidth: .infinity, alignment: .center)
                            .multilineTextAlignment(.center)
                    }

                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: "lock.shield.fill")
                            .foregroundColor(Color(red: 0.15, green: 0.62, blue: 0.42))
                        Text("整个转换过程在本机离线完成：不依赖第三方库、不上传文件、不需要网络连接。扫描件转换较慢时请耐心等待。")
                            .font(.caption)
                            .foregroundColor(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color(.secondarySystemGroupedBackground))
                    .cornerRadius(14)
                }
                .padding(16)
            }
            .loadingOverlay(isWorking, title: processingText)
        }
        .navigationTitle("格式转换")
        .navigationBarTitleDisplayMode(.inline)
        .fileImporter(isPresented: $showImporter,
                      allowedContentTypes: selectedKind.allowedTypes,
                      allowsMultipleSelection: false) { result in
            handleImport(result)
        }
        .sheet(item: $outcome) { item in
            ConversionResultSheet(export: item.export, report: item.report) {
                outcome = nil
            }
            .environmentObject(store)
        }
    }

    private func conversionTile(_ kind: ConversionKind) -> some View {
        let selected = kind == selectedKind
        return HStack(spacing: 10) {
            Image(systemName: kind.symbol)
                .font(.system(size: 16, weight: .semibold))
                .foregroundColor(kind.tint)
                .frame(width: 34, height: 34)
                .background(kind.tint.opacity(0.14))
                .cornerRadius(9)
            VStack(alignment: .leading, spacing: 2) {
                Text(kind.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Text(kind.shortSubtitle)
                    .font(.caption2)
                    .foregroundColor(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            Spacer(minLength: 0)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(selected ? Color.accentColor.opacity(0.10) : Color(.tertiarySystemGroupedBackground))
        .cornerRadius(12)
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(selected ? Color.accentColor : Color.clear, lineWidth: 1.5)
        )
    }

    // MARK: - 逻辑

    private func handleImport(_ result: Result<[URL], Error>) {
        switch result {
        case .failure(let error):
            // 用户取消选择时不提示错误
            let ns = error as NSError
            if ns.code == NSUserCancelledError { return }
            errorMessage = "选择文件失败：\(error.localizedDescription)"
        case .success(let urls):
            guard let url = urls.first else { return }
            startConversion(from: url)
        }
    }

    private func startConversion(from externalURL: URL) {
        errorMessage = nil
        isWorking = true
        let kind = selectedKind
        processingText = kind == .pdfToWord || kind == .pdfToExcel
            ? "正在解析 PDF 并转换，扫描件需要 OCR，请稍候…"
            : "正在读取并排版，请稍候…"

        let originalName = externalURL.lastPathComponent
        let baseName = PDFImportHelper.baseName(originalName)
        let storeRef = store
        let tempURL = store.makeTemporaryURL(name: baseName, ext: kind.outputExtension)

        BackgroundRunner.run({
            let local = try storeRef.importExternalFile(from: externalURL)
            defer {
                let rel = storeRef.relativePath(for: local)
                if rel.hasPrefix("Imports/") {
                    storeRef.removeFile(relativePath: rel)
                }
            }
            return try kind.convert(input: local, output: tempURL)
        }, completion: { result in
            switch result {
            case .success(let report):
                let exportName = baseName + "." + kind.outputExtension
                let export = storeRef.addExport(from: report.outputURL, name: exportName, kind: kind.outputKind)
                try? FileManager.default.removeItem(at: report.outputURL)
                self.isWorking = false
                if let export = export {
                    self.outcome = ReportOutcome(export: export, report: report)
                } else {
                    self.errorMessage = "保存转换结果失败，请检查设备存储空间。"
                }
            case .failure(let error):
                try? FileManager.default.removeItem(at: tempURL)
                self.isWorking = false
                if let localized = error as? LocalizedError, let description = localized.errorDescription {
                    self.errorMessage = description
                } else {
                    self.errorMessage = "转换失败：\(error.localizedDescription)"
                }
            }
        })
    }
}

private struct ReportOutcome: Identifiable {
    let id = UUID()
    let export: ExportFile
    let report: ConversionReport
}

// MARK: - 转换结果页

struct ConversionResultSheet: View {
    @EnvironmentObject private var store: DocumentStore
    let export: ExportFile
    let report: ConversionReport
    var onDone: () -> Void

    @State private var showPreview = false
    @State private var showShare = false

    private var fileURL: URL {
        store.absoluteURL(for: export.relativePath)
    }

    var body: some View {
        NavigationView {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    VStack(spacing: 10) {
                        ZStack {
                            Circle()
                                .fill(Color.green.opacity(0.14))
                                .frame(width: 78, height: 78)
                            Image(systemName: "checkmark.circle.fill")
                                .font(.system(size: 48))
                                .foregroundColor(.green)
                        }
                        Text("转换完成")
                            .font(.headline)
                        Text("文件已保存到“我的文件 → 导出文件”")
                            .font(.footnote)
                            .foregroundColor(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 8)

                    SectionCard(title: "输出文件") {
                        HStack(spacing: 12) {
                            Image(systemName: export.kind.symbolName)
                                .font(.title2)
                                .foregroundColor(.accentColor)
                                .frame(width: 34)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(export.name)
                                    .font(.subheadline.weight(.semibold))
                                    .lineLimit(2)
                                Text("\(export.kind.displayName) · \(export.byteSize.fileSizeText)")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                            Spacer(minLength: 0)
                        }
                    }

                    SectionCard(title: "转换摘要") {
                        Text(report.summary)
                            .font(.subheadline)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    if report.flaggedCellCount > 0 {
                        HStack(alignment: .top, spacing: 8) {
                            Image(systemName: "highlighter")
                                .foregroundColor(.yellow)
                            Text("有 \(report.flaggedCellCount) 个单元格识别置信度较低，已在 Excel 中以黄色背景标记，请在 Excel / WPS 中重点校对。")
                                .font(.footnote)
                                .foregroundColor(.primary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.yellow.opacity(0.16))
                        .cornerRadius(12)
                    }

                    if !report.warnings.isEmpty {
                        SectionCard(title: "注意事项与已知限制") {
                            VStack(alignment: .leading, spacing: 8) {
                                ForEach(Array(report.warnings.enumerated()), id: \.offset) { _, warning in
                                    HStack(alignment: .top, spacing: 7) {
                                        Image(systemName: "exclamationmark.triangle.fill")
                                            .font(.caption)
                                            .foregroundColor(.orange)
                                            .padding(.top, 1)
                                        Text(warning)
                                            .font(.footnote)
                                            .foregroundColor(.secondary)
                                            .fixedSize(horizontal: false, vertical: true)
                                    }
                                }
                            }
                        }
                    }

                    VStack(spacing: 12) {
                        Button(action: { showPreview = true }) {
                            Label("预览文件", systemImage: "eye")
                                .font(.body.weight(.semibold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 13)
                                .background(Color.accentColor)
                                .foregroundColor(.white)
                                .cornerRadius(12)
                        }
                        Button(action: { showShare = true }) {
                            Label("分享 / 发送到其他应用", systemImage: "square.and.arrow.up")
                                .font(.body.weight(.medium))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 13)
                                .background(Color(.secondarySystemGroupedBackground))
                                .foregroundColor(.primary)
                                .cornerRadius(12)
                        }
                    }
                }
                .padding(16)
            }
            .background(Color(.systemGroupedBackground).ignoresSafeArea())
            .navigationTitle("转换结果")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("完成") { onDone() }
                        .font(.body.weight(.semibold))
                }
            }
        }
        .navigationViewStyle(StackNavigationViewStyle())
        .sheet(isPresented: $showPreview) {
            FilePreviewView(url: fileURL, title: export.name)
                .environmentObject(store)
        }
        .sheet(isPresented: $showShare) {
            ShareSheet(items: [fileURL])
        }
    }
}
