import SwiftUI
import UniformTypeIdentifiers

/// PDF 拆分：每页拆分为独立 PDF，或按自定义页码范围拆分为多个 PDF。
struct SplitPDFView: View {
    @EnvironmentObject private var store: DocumentStore

    enum SplitMode: String, CaseIterable, Identifiable {
        case everyPage
        case custom

        var id: String { rawValue }
        var displayName: String {
            switch self {
            case .everyPage: return "每页单独拆分"
            case .custom: return "按页码范围"
            }
        }
    }

    @State private var file: LocalPDFFile?
    @State private var showImporter = false
    @State private var mode: SplitMode = .everyPage
    @State private var rangeText = ""
    @State private var isWorking = false
    @State private var errorMessage: String?
    @State private var resultBatch: ResultBatch?

    var body: some View {
        ZStack {
            Color(.systemGroupedBackground).ignoresSafeArea()
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if let message = errorMessage {
                        ErrorBanner(message: message)
                    }

                    if let file = file {
                        SelectedPDFCard(file: file) {
                            self.file = nil
                            errorMessage = nil
                            rangeText = ""
                        }

                        SectionCard(title: "拆分方式") {
                            VStack(alignment: .leading, spacing: 12) {
                                Picker("拆分方式", selection: $mode) {
                                    ForEach(SplitMode.allCases) { item in
                                        Text(item.displayName).tag(item)
                                    }
                                }
                                .pickerStyle(SegmentedPickerStyle())

                                if mode == .everyPage {
                                    Text("将把全部 \(file.pageCount) 页拆分为 \(file.pageCount) 个独立的单页 PDF 文件。")
                                        .font(.footnote)
                                        .foregroundColor(.secondary)
                                        .fixedSize(horizontal: false, vertical: true)
                                } else {
                                    VStack(alignment: .leading, spacing: 6) {
                                        Text("页码范围")
                                            .font(.subheadline)
                                            .foregroundColor(.secondary)
                                        TextField("例如：1-3,5,8-10", text: $rangeText)
                                            .textFieldStyle(RoundedBorderTextFieldStyle())
                                            .keyboardType(.numbersAndPunctuation)
                                            .autocapitalization(.none)
                                            .disableAutocorrection(true)
                                        Text("用逗号分隔多个范围，每个范围生成一个 PDF。本文件共 \(file.pageCount) 页，有效页码为 1–\(file.pageCount)。")
                                            .font(.caption)
                                            .foregroundColor(.secondary)
                                            .fixedSize(horizontal: false, vertical: true)
                                    }
                                }

                                if !previewTexts.isEmpty {
                                    Divider()
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text("将生成以下文件（共 \(previewTexts.count) 个）：")
                                            .font(.caption.weight(.semibold))
                                            .foregroundColor(.secondary)
                                        ForEach(Array(previewTexts.enumerated()), id: \.offset) { _, name in
                                            HStack(spacing: 6) {
                                                Image(systemName: "doc.text")
                                                    .font(.caption2)
                                                    .foregroundColor(.accentColor)
                                                Text(name)
                                                    .font(.caption)
                                                    .lineLimit(1)
                                                    .truncationMode(.middle)
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        VStack(spacing: 8) {
                            PrimaryActionButton(title: isWorking ? "正在拆分…" : "开始拆分",
                                                symbol: "scissors",
                                                isLoading: isWorking,
                                                disabled: !canSplit) {
                                split()
                            }
                            Text("拆分结果会保存到“我的文件 → 导出文件”，原始 PDF 不会被修改。")
                                .font(.caption)
                                .foregroundColor(.secondary)
                                .frame(maxWidth: .infinity, alignment: .center)
                                .multilineTextAlignment(.center)
                        }

                        Button(action: { showImporter = true }) {
                            Label("更换其他 PDF", systemImage: "arrow.triangle.2.circlepath")
                                .font(.subheadline.weight(.medium))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 12)
                                .background(Color(.secondarySystemGroupedBackground))
                                .foregroundColor(.accentColor)
                                .cornerRadius(12)
                        }
                    } else {
                        VStack(spacing: 12) {
                            Image(systemName: "scissors")
                                .font(.system(size: 44))
                                .foregroundColor(.accentColor)
                            Text("选择要拆分的 PDF")
                                .font(.headline)
                            Text("支持把每一页拆成独立 PDF，或按“1-3,5,8-10”这样的页码范围拆分。")
                                .font(.footnote)
                                .foregroundColor(.secondary)
                                .multilineTextAlignment(.center)
                                .fixedSize(horizontal: false, vertical: true)
                            PickPDFButton(title: "选择 PDF 文件", symbol: "folder.fill") {
                                showImporter = true
                            }
                            .padding(.top, 4)
                        }
                        .padding(24)
                        .frame(maxWidth: .infinity)
                        .background(Color(.secondarySystemGroupedBackground))
                        .cornerRadius(16)
                    }
                }
                .padding(16)
            }
            .loadingOverlay(isWorking, title: "正在拆分 PDF…")
        }
        .navigationTitle("拆分 PDF")
        .navigationBarTitleDisplayMode(.inline)
        .fileImporter(isPresented: $showImporter,
                      allowedContentTypes: [.pdf],
                      allowsMultipleSelection: false) { result in
            handleImport(result)
        }
        .sheet(item: $resultBatch) { batch in
            ExportsResultSheet(title: "拆分完成", exports: batch.exports) {
                resultBatch = nil
            }
            .environmentObject(store)
        }
    }

    // MARK: - 计算属性

    private var parsedRanges: [ClosedRange<Int>] {
        guard let file = file else { return [] }
        return PDFService.parseRanges(rangeText, pageCount: file.pageCount)
    }

    private var canSplit: Bool {
        guard let file = file else { return false }
        switch mode {
        case .everyPage:
            return file.pageCount > 0
        case .custom:
            return !parsedRanges.isEmpty
        }
    }

    private var previewTexts: [String] {
        guard let file = file else { return [] }
        let base = PDFImportHelper.baseName(file.name)
        switch mode {
        case .everyPage:
            if file.pageCount > 40 {
                return (1...3).map { "\(base)_第\($0)-\($0)页_\($0).pdf" } + ["…… 共 \(file.pageCount) 个文件"]
            }
            return (1...max(1, file.pageCount)).map { "\(base)_第\($0)-\($0)页_\($0).pdf" }
        case .custom:
            let ranges = parsedRanges
            guard !ranges.isEmpty else { return [] }
            return ranges.enumerated().map { idx, range in
                "\(base)_第\(range.lowerBound)-\(range.upperBound)页_\(idx + 1).pdf"
            }
        }
    }

    // MARK: - 逻辑

    private func handleImport(_ result: Result<[URL], Error>) {
        switch result {
        case .failure(let error):
            errorMessage = "选择文件失败：\(error.localizedDescription)"
        case .success(let urls):
            guard let url = urls.first else { return }
            errorMessage = nil
            do {
                let imported = try PDFImportHelper.importPDF(from: url, store: store)
                file = imported
                rangeText = ""
            } catch {
                errorMessage = (error as? LocalizedError)?.errorDescription
                    ?? "无法读取该 PDF 文件，文件可能已加密或已损坏。"
            }
        }
    }

    private func split() {
        guard let file = file else { return }
        let ranges: [ClosedRange<Int>]
        switch mode {
        case .everyPage:
            ranges = (1...file.pageCount).map { $0...$0 }
        case .custom:
            ranges = PDFService.parseRanges(rangeText, pageCount: file.pageCount)
            guard !ranges.isEmpty else {
                errorMessage = "请输入有效的页码范围，例如 1-3,5,8-10（本文件共 \(file.pageCount) 页）。"
                return
            }
        }
        errorMessage = nil
        isWorking = true
        let baseName = PDFImportHelper.baseName(file.name)
        let dirURL = store.makeTemporaryURL(name: "拆分", ext: "dir")
        let url = file.url
        let useEveryPage = (mode == .everyPage)
        let storeRef = store

        BackgroundRunner.run({
            try FileManager.default.createDirectory(at: dirURL, withIntermediateDirectories: true)
            if useEveryPage {
                return try PDFService.splitEveryPage(url: url, baseName: baseName, toDirectory: dirURL)
            } else {
                return try PDFService.split(url: url, ranges: ranges, baseName: baseName, toDirectory: dirURL)
            }
        }, completion: { result in
            self.isWorking = false
            switch result {
            case .success(let urls):
                var exports: [ExportFile] = []
                for out in urls {
                    if let export = storeRef.addExport(from: out, name: out.lastPathComponent, kind: .pdf) {
                        exports.append(export)
                    }
                }
                try? FileManager.default.removeItem(at: dirURL)
                if exports.isEmpty {
                    self.errorMessage = "保存拆分结果失败，请检查设备存储空间。"
                } else {
                    self.resultBatch = ResultBatch(exports: exports)
                }
            case .failure(let error):
                try? FileManager.default.removeItem(at: dirURL)
                self.errorMessage = error.localizedDescription
            }
        })
    }
}

struct ResultBatch: Identifiable {
    let id = UUID()
    let exports: [ExportFile]
}
