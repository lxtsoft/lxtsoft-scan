import SwiftUI
import UniformTypeIdentifiers

/// 页面管理：调整 PDF 页面顺序、旋转页面、删除页面，另存为新的 PDF。
struct OrganizePDFView: View {
    @EnvironmentObject private var store: DocumentStore

    @State private var file: LocalPDFFile?
    @State private var pages: [OrganizedPage] = []
    @State private var showImporter = false
    @State private var isLoadingPages = false
    @State private var isSaving = false
    @State private var errorMessage: String?
    @State private var resultExport: ExportFile?

    private let columns = [
        GridItem(.adaptive(minimum: 104), spacing: 10)
    ]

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
                            reset()
                        }

                        if pages.isEmpty && !isLoadingPages {
                            Text("当前没有页面，请点击右上角按钮重新选择 PDF，或重置后重试。")
                                .font(.footnote)
                                .foregroundColor(.secondary)
                        } else {
                            SectionCard(title: "页面列表（共 \(pages.count) 页）") {
                                VStack(alignment: .leading, spacing: 10) {
                                    Text("使用左右箭头调整页面顺序；点击页面下方的旋转按钮可每次顺时针旋转 90°；点击垃圾桶可删除该页。")
                                        .font(.caption)
                                        .foregroundColor(.secondary)
                                        .fixedSize(horizontal: false, vertical: true)

                                    LazyVGrid(columns: columns, spacing: 12) {
                                        ForEach(Array(pages.enumerated()), id: \.element.id) { index, page in
                                            pageTile(index: index, page: page)
                                        }
                                    }
                                }
                            }

                            VStack(spacing: 8) {
                                PrimaryActionButton(title: isSaving ? "正在生成新 PDF…" : "保存为新 PDF",
                                                    symbol: "checkmark.circle.fill",
                                                    isLoading: isSaving,
                                                    disabled: pages.isEmpty || isLoadingPages) {
                                    save()
                                }
                                Text("将按当前顺序与旋转角度生成新的 PDF，原始文件不会被修改。")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                                    .frame(maxWidth: .infinity, alignment: .center)
                                    .multilineTextAlignment(.center)
                            }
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
                            Image(systemName: "square.grid.2x2.fill")
                                .font(.system(size: 44))
                                .foregroundColor(.accentColor)
                            Text("选择要管理的 PDF")
                                .font(.headline)
                            Text("可自由调整页面顺序、旋转方向并删除不需要的页面，然后另存为新的 PDF。")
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
            .loadingOverlay(isLoadingPages || isSaving, title: isLoadingPages ? "正在加载页面缩略图…" : "正在生成新 PDF…")
        }
        .navigationTitle("页面管理")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                if file != nil {
                    Button("重新选择") { showImporter = true }
                }
            }
        }
        .fileImporter(isPresented: $showImporter,
                      allowedContentTypes: [.pdf],
                      allowsMultipleSelection: false) { result in
            handleImport(result)
        }
        .sheet(item: $resultExport) { export in
            ExportResultView(export: export) {
                resultExport = nil
            }
            .environmentObject(store)
        }
    }

    // MARK: - 页面瓦片

    private func pageTile(index: Int, page: OrganizedPage) -> some View {
        VStack(spacing: 6) {
            ZStack {
                Color(.tertiarySystemFill)

                if let thumb = page.thumbnail {
                    Image(uiImage: previewImage(thumb, steps: page.rotationSteps))
                        .resizable()
                        .scaledToFit()
                } else {
                    ProgressView()
                }

                VStack {
                    HStack(alignment: .top) {
                        Text("\(index + 1)")
                            .font(.caption2.weight(.bold))
                            .foregroundColor(.white)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.accentColor)
                            .cornerRadius(6)
                        Spacer(minLength: 0)
                        if page.rotationSteps % 4 != 0 {
                            Text("\(((page.rotationSteps % 4) + 4) % 4 * 90)°")
                                .font(.caption2.weight(.semibold))
                                .foregroundColor(.white)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 2)
                                .background(Color.black.opacity(0.55))
                                .cornerRadius(6)
                        }
                    }
                    Spacer()
                    HStack {
                        overlayButton(symbol: "arrow.counterclockwise", label: "逆时针旋转") {
                            rotate(at: index, by: 3)
                        }
                        Spacer()
                        overlayButton(symbol: "trash", label: "删除页面") {
                            delete(at: index)
                        }
                        Spacer()
                        overlayButton(symbol: "arrow.clockwise", label: "顺时针旋转") {
                            rotate(at: index, by: 1)
                        }
                    }
                }
                .padding(5)
            }
            .frame(maxWidth: .infinity)
            .frame(height: 132)
            .clipped()
            .cornerRadius(8)
            .overlay(
                RoundedRectangle(cornerRadius: 8)
                    .stroke(Color.black.opacity(0.08), lineWidth: 1)
            )

            HStack(spacing: 6) {
                Button(action: { move(from: index, to: index - 1) }) {
                    Image(systemName: "arrow.left")
                        .font(.caption.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .frame(height: 28)
                        .background(Color(.tertiarySystemFill))
                        .cornerRadius(7)
                }
                .buttonStyle(BorderlessButtonStyle())
                .disabled(index == 0)
                .opacity(index == 0 ? 0.35 : 1)
                .accessibilityLabel("前移")

                Button(action: { move(from: index, to: index + 1) }) {
                    Image(systemName: "arrow.right")
                        .font(.caption.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .frame(height: 28)
                        .background(Color(.tertiarySystemFill))
                        .cornerRadius(7)
                }
                .buttonStyle(BorderlessButtonStyle())
                .disabled(index == pages.count - 1)
                .opacity(index == pages.count - 1 ? 0.35 : 1)
                .accessibilityLabel("后移")
            }
        }
    }

    private func overlayButton(symbol: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.caption.weight(.semibold))
                .foregroundColor(.white)
                .frame(width: 26, height: 26)
                .background(Color.black.opacity(0.55))
                .clipShape(Circle())
        }
        .buttonStyle(BorderlessButtonStyle())
        .accessibilityLabel(label)
    }

    private func previewImage(_ image: UIImage, steps: Int) -> UIImage {
        let normalized = ((steps % 4) + 4) % 4
        if normalized == 0 { return image }
        return ImageProcessingService.rotated(image, steps: normalized)
    }

    // MARK: - 逻辑

    private func reset() {
        file = nil
        pages = []
        errorMessage = nil
    }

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
                pages = []
                isLoadingPages = true
                loadThumbnails(for: imported)
            } catch {
                errorMessage = (error as? LocalizedError)?.errorDescription
                    ?? "无法读取该 PDF 文件，文件可能已加密或已损坏。"
            }
        }
    }

    private func loadThumbnails(for imported: LocalPDFFile) {
        let url = imported.url
        let count = imported.pageCount
        DispatchQueue.global(qos: .userInitiated).async {
            var loaded: [OrganizedPage] = []
            for index in 0..<count {
                let thumb = PDFService.renderPageImage(url: url, pageIndex: index, maxDimension: 260)
                loaded.append(OrganizedPage(originalIndex: index, rotationSteps: 0, thumbnail: thumb))
            }
            DispatchQueue.main.async {
                guard self.file?.id == imported.id else { return }
                self.pages = loaded
                self.isLoadingPages = false
            }
        }
    }

    private func move(from index: Int, to target: Int) {
        guard pages.indices.contains(index), target >= 0, target < pages.count, index != target else { return }
        let item = pages.remove(at: index)
        pages.insert(item, at: target)
    }

    private func rotate(at index: Int, by steps: Int) {
        guard pages.indices.contains(index) else { return }
        pages[index].rotationSteps = ((pages[index].rotationSteps + steps) % 4 + 4) % 4
    }

    private func delete(at index: Int) {
        guard pages.indices.contains(index) else { return }
        pages.remove(at: index)
    }

    private func save() {
        guard let file = file else { return }
        guard !pages.isEmpty else {
            errorMessage = "至少需要保留 1 页才能保存。"
            return
        }
        errorMessage = nil
        isSaving = true
        let order = pages.map { $0.originalIndex }
        var rotations: [Int: Int] = [:]
        for page in pages where page.rotationSteps % 4 != 0 {
            rotations[page.originalIndex] = page.rotationSteps % 4
        }
        let sourceURL = file.url
        let baseName = PDFImportHelper.baseName(file.name)
        let tempURL = store.makeTemporaryURL(name: baseName + "_已整理", ext: "pdf")
        let storeRef = store

        BackgroundRunner.run({
            try PDFService.rebuild(url: sourceURL, order: order, rotations: rotations, to: tempURL)
        }, completion: { result in
            self.isSaving = false
            switch result {
            case .success(let url):
                let export = storeRef.addExport(from: url, name: baseName + "_已整理.pdf", kind: .pdf)
                try? FileManager.default.removeItem(at: url)
                if let export = export {
                    self.resultExport = export
                } else {
                    self.errorMessage = "保存导出文件失败，请检查设备存储空间。"
                }
            case .failure(let error):
                self.errorMessage = error.localizedDescription
            }
        })
    }
}

private struct OrganizedPage: Identifiable {
    let originalIndex: Int
    var rotationSteps: Int
    let thumbnail: UIImage?

    var id: Int { originalIndex }
}
