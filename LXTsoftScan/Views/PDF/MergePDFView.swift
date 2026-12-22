import SwiftUI
import UniformTypeIdentifiers

/// PDF 合并：按列表顺序把多个 PDF 合并为一个文件。
struct MergePDFView: View {
    @EnvironmentObject private var store: DocumentStore

    @State private var files: [LocalPDFFile] = []
    @State private var showImporter = false
    @State private var isWorking = false
    @State private var workingText = "正在导入 PDF…"
    @State private var isMerging = false
    @State private var errorMessage: String?
    @State private var resultExport: ExportFile?

    var body: some View {
        ZStack {
            Color(.systemGroupedBackground).ignoresSafeArea()
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if let message = errorMessage {
                        ErrorBanner(message: message)
                    }

                    if files.isEmpty {
                        VStack(spacing: 12) {
                            Image(systemName: "doc.on.doc.fill")
                                .font(.system(size: 44))
                                .foregroundColor(.accentColor)
                            Text("选择要合并的 PDF")
                                .font(.headline)
                            Text("可一次选择多个 PDF，也可多次添加。使用右侧箭头调整合并顺序。")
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
                    } else {
                        SectionCard(title: "合并顺序（共 \(files.count) 个文件，\(totalPages) 页）") {
                            VStack(spacing: 10) {
                                ForEach(Array(files.enumerated()), id: \.element.id) { index, file in
                                    mergeRow(index: index, file: file)
                                    if index < files.count - 1 {
                                        Divider()
                                    }
                                }
                            }
                        }

                        Button(action: { showImporter = true }) {
                            Label("继续添加 PDF", systemImage: "plus")
                                .font(.subheadline.weight(.medium))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 12)
                                .background(Color(.secondarySystemGroupedBackground))
                                .foregroundColor(.accentColor)
                                .cornerRadius(12)
                        }

                        VStack(spacing: 8) {
                            PrimaryActionButton(title: isMerging ? "正在合并…" : "合并并保存",
                                                symbol: "square.stack.3d.up.fill",
                                                isLoading: isMerging,
                                                disabled: files.count < 2) {
                                merge()
                            }
                            Text(files.count < 2 ? "至少添加 2 个 PDF 文件才能合并。" : "按以上顺序合并为一个 PDF，并保存到“我的文件 → 导出文件”。")
                                .font(.caption)
                                .foregroundColor(.secondary)
                                .frame(maxWidth: .infinity, alignment: .center)
                                .multilineTextAlignment(.center)
                        }
                    }
                }
                .padding(16)
            }
            .loadingOverlay(isWorking || isMerging, title: workingText)
        }
        .navigationTitle("合并 PDF")
        .navigationBarTitleDisplayMode(.inline)
        .fileImporter(isPresented: $showImporter,
                      allowedContentTypes: [.pdf],
                      allowsMultipleSelection: true) { result in
            handleImport(result)
        }
        .sheet(item: $resultExport) { export in
            ExportResultView(export: export) {
                resultExport = nil
            }
            .environmentObject(store)
        }
    }

    private var totalPages: Int {
        files.reduce(0) { $0 + $1.pageCount }
    }

    private func mergeRow(index: Int, file: LocalPDFFile) -> some View {
        HStack(spacing: 10) {
            Text("\(index + 1)")
                .font(.caption.weight(.bold))
                .foregroundColor(.white)
                .frame(width: 24, height: 24)
                .background(Color.accentColor)
                .clipShape(Circle())

            VStack(alignment: .leading, spacing: 2) {
                Text(file.name)
                    .font(.subheadline.weight(.medium))
                    .lineLimit(2)
                Text("\(file.pageCount) 页 · \(file.byteSize.fileSizeText)")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }

            Spacer(minLength: 4)

            Button(action: { move(from: index, to: index - 1) }) {
                Image(systemName: "arrow.up")
                    .font(.footnote.weight(.semibold))
                    .frame(width: 30, height: 30)
                    .background(Color(.tertiarySystemFill))
                    .cornerRadius(8)
            }
            .buttonStyle(BorderlessButtonStyle())
            .disabled(index == 0)
            .opacity(index == 0 ? 0.35 : 1)
            .accessibilityLabel("上移")

            Button(action: { move(from: index, to: index + 1) }) {
                Image(systemName: "arrow.down")
                    .font(.footnote.weight(.semibold))
                    .frame(width: 30, height: 30)
                    .background(Color(.tertiarySystemFill))
                    .cornerRadius(8)
            }
            .buttonStyle(BorderlessButtonStyle())
            .disabled(index == files.count - 1)
            .opacity(index == files.count - 1 ? 0.35 : 1)
            .accessibilityLabel("下移")

            Button(action: { remove(at: index) }) {
                Image(systemName: "trash")
                    .font(.footnote.weight(.semibold))
                    .foregroundColor(.red)
                    .frame(width: 30, height: 30)
                    .background(Color.red.opacity(0.1))
                    .cornerRadius(8)
            }
            .buttonStyle(BorderlessButtonStyle())
            .accessibilityLabel("移除")
        }
        .padding(.vertical, 2)
    }

    // MARK: - 逻辑

    private func handleImport(_ result: Result<[URL], Error>) {
        switch result {
        case .failure(let error):
            errorMessage = "选择文件失败：\(error.localizedDescription)"
        case .success(let urls):
            guard !urls.isEmpty else { return }
            errorMessage = nil
            isWorking = true
            workingText = "正在导入 PDF…"
            let storeRef = store
            DispatchQueue.global(qos: .userInitiated).async {
                var imported: [LocalPDFFile] = []
                var failed = 0
                for url in urls {
                    do {
                        imported.append(try PDFImportHelper.importPDF(from: url, store: storeRef))
                    } catch {
                        failed += 1
                    }
                }
                DispatchQueue.main.async {
                    self.isWorking = false
                    self.files.append(contentsOf: imported)
                    if failed > 0 {
                        self.errorMessage = "有 \(failed) 个文件无法读取（可能已加密、损坏或不是标准 PDF）。"
                    }
                }
            }
        }
    }

    private func move(from index: Int, to target: Int) {
        guard target >= 0, target < files.count, index != target else { return }
        let item = files.remove(at: index)
        files.insert(item, at: target)
    }

    private func remove(at index: Int) {
        guard files.indices.contains(index) else { return }
        let file = files.remove(at: index)
        let rel = store.relativePath(for: file.url)
        if rel.hasPrefix("Imports/") {
            store.removeFile(relativePath: rel)
        }
    }

    private func merge() {
        guard files.count >= 2 else {
            errorMessage = "请至少添加 2 个 PDF 文件。"
            return
        }
        errorMessage = nil
        isMerging = true
        workingText = "正在合并 PDF…"
        let urls = files.map { $0.url }
        let snapshot = files
        let storeRef = store
        let tempURL = store.makeTemporaryURL(name: "合并PDF", ext: "pdf")

        BackgroundRunner.run({
            try PDFService.merge(urls: urls, to: tempURL)
        }, completion: { result in
            switch result {
            case .success(let url):
                let name = "合并PDF_" + PDFImportHelper.timestampText() + ".pdf"
                let export = storeRef.addExport(from: url, name: name, kind: .pdf)
                try? FileManager.default.removeItem(at: url)
                self.isMerging = false
                if let export = export {
                    for file in snapshot {
                        let rel = storeRef.relativePath(for: file.url)
                        if rel.hasPrefix("Imports/") {
                            storeRef.removeFile(relativePath: rel)
                        }
                    }
                    self.files.removeAll()
                    self.resultExport = export
                } else {
                    self.errorMessage = "保存导出文件失败，请检查设备存储空间。"
                }
            case .failure(let error):
                self.isMerging = false
                self.errorMessage = error.localizedDescription
            }
        })
    }
}
