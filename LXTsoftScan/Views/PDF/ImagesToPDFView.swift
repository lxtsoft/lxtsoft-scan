import SwiftUI

/// 图片转 PDF：从相册多选图片，可选增强滤镜与纸张排版，生成多页 PDF。
struct ImagesToPDFView: View {
    @EnvironmentObject private var store: DocumentStore

    @State private var items: [ImagePDFItem] = []
    @State private var thumbnails: [UUID: UIImage] = [:]
    @State private var selectedFilter: ScanFilter = .original
    @State private var layout = PrintLayout()
    @State private var showPhotoPicker = false
    @State private var isExporting = false
    @State private var errorMessage: String?
    @State private var resultExport: ExportFile?

    private let columns = [
        GridItem(.adaptive(minimum: 96), spacing: 10)
    ]

    var body: some View {
        ZStack {
            Color(.systemGroupedBackground).ignoresSafeArea()
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if let message = errorMessage {
                        ErrorBanner(message: message)
                    }

                    if items.isEmpty {
                        emptySection
                    } else {
                        photosSection
                        filterSection
                        layoutSection
                        exportSection
                    }
                }
                .padding(16)
            }
            .loadingOverlay(isExporting, title: "正在生成 PDF…")
        }
        .navigationTitle("图片转 PDF")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showPhotoPicker) {
            PhotoPicker(isPresented: $showPhotoPicker, selectionLimit: 0) { images in
                addImages(images)
            }
        }
        .sheet(item: $resultExport) { export in
            ExportResultView(export: export) {
                resultExport = nil
            }
            .environmentObject(store)
        }
    }

    // MARK: - 空状态

    private var emptySection: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(spacing: 12) {
                Image(systemName: "photo.on.rectangle.angled")
                    .font(.system(size: 44))
                    .foregroundColor(.accentColor)
                Text("选择图片生成 PDF")
                    .font(.headline)
                Text("支持一次选择多张图片，可按 A4、Letter、A3、A5、B5 等纸张排版，并选择是否应用文档增强滤镜。")
                    .font(.footnote)
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                Button(action: { showPhotoPicker = true }) {
                    Label("选择图片", systemImage: "photo.on.rectangle")
                        .font(.body.weight(.semibold))
                        .padding(.horizontal, 22)
                        .padding(.vertical, 12)
                        .background(Color.accentColor)
                        .foregroundColor(.white)
                        .cornerRadius(12)
                }
                .padding(.top, 4)
            }
            .padding(24)
            .frame(maxWidth: .infinity)
            .background(Color(.secondarySystemGroupedBackground))
            .cornerRadius(16)

            SectionCard(title: "说明") {
                VStack(alignment: .leading, spacing: 8) {
                    Label("每张图片生成一页 PDF，顺序与选择顺序一致。", systemImage: "1.circle")
                    Label("默认保持原图效果，也可切换为文档增强模式。", systemImage: "2.circle")
                    Label("生成的文件会自动保存到“我的文件 → 导出文件”。", systemImage: "3.circle")
                }
                .font(.footnote)
                .foregroundColor(.secondary)
            }
        }
    }

    // MARK: - 图片列表

    private var photosSection: some View {
        SectionCard(title: "已选图片（\(items.count) 张）") {
            VStack(alignment: .leading, spacing: 10) {
                LazyVGrid(columns: columns, spacing: 10) {
                    ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                        ZStack(alignment: .topTrailing) {
                            VStack(alignment: .leading, spacing: 5) {
                                ZStack {
                                    Color(.tertiarySystemFill)
                                    if let thumb = thumbnails[item.id] {
                                        Image(uiImage: thumb)
                                            .resizable()
                                            .scaledToFill()
                                    } else {
                                        ProgressView()
                                    }
                                }
                                .aspectRatio(0.72, contentMode: .fit)
                                .frame(maxWidth: .infinity)
                                .clipped()
                                .cornerRadius(8)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 8)
                                        .stroke(Color.black.opacity(0.08), lineWidth: 1)
                                )
                                Text("第 \(index + 1) 页")
                                    .font(.caption2)
                                    .foregroundColor(.secondary)
                            }

                            Button(action: { removeItem(item.id) }) {
                                Image(systemName: "xmark.circle.fill")
                                    .font(.system(size: 20))
                                    .foregroundColor(.white)
                                    .background(Circle().fill(Color.black.opacity(0.55)))
                            }
                            .buttonStyle(PlainButtonStyle())
                            .padding(5)
                            .accessibilityLabel("删除第 \(index + 1) 张图片")
                        }
                    }

                    Button(action: { showPhotoPicker = true }) {
                        VStack(spacing: 5) {
                            ZStack {
                                Color(.tertiarySystemFill)
                                VStack(spacing: 4) {
                                    Image(systemName: "plus.circle.fill")
                                        .font(.title2)
                                        .foregroundColor(.accentColor)
                                    Text("添加").font(.caption).foregroundColor(.secondary)
                                }
                            }
                            .aspectRatio(0.72, contentMode: .fit)
                            .frame(maxWidth: .infinity)
                            .cornerRadius(8)
                            .overlay(
                                RoundedRectangle(cornerRadius: 8)
                                    .stroke(Color.accentColor.opacity(0.35),
                                            style: StrokeStyle(lineWidth: 1, dash: [5, 4]))
                            )
                            Text(" ").font(.caption2)
                        }
                    }
                    .buttonStyle(PlainButtonStyle())
                }

                HStack {
                    Text("按选择顺序排列，每张图片对应 PDF 的一页。")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    Spacer()
                    Button("清空") {
                        items.removeAll()
                        thumbnails.removeAll()
                        errorMessage = nil
                    }
                    .font(.footnote.weight(.medium))
                    .foregroundColor(.red)
                }
            }
        }
    }

    // MARK: - 滤镜

    private var filterSection: some View {
        SectionCard(title: "图像处理") {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(ScanFilter.allCases) { filter in
                        Button(action: { selectedFilter = filter }) {
                            HStack(spacing: 5) {
                                Image(systemName: filter.symbolName)
                                    .font(.caption)
                                Text(filter.displayName)
                                    .font(.footnote.weight(selectedFilter == filter ? .semibold : .regular))
                            }
                            .foregroundColor(selectedFilter == filter ? .white : .primary)
                            .padding(.horizontal, 11)
                            .padding(.vertical, 7)
                            .background(selectedFilter == filter
                                        ? Color.accentColor
                                        : Color(.tertiarySystemFill))
                            .cornerRadius(15)
                        }
                        .buttonStyle(PlainButtonStyle())
                    }
                }
                .padding(.vertical, 1)
            }
            Text(selectedFilter == .original
                 ? "保留图片原始影调，适合照片、截图或已处理好的扫描件。"
                 : "导出前会按“\(selectedFilter.displayName)”模式对每张图片进行增强处理，原始图片不会被修改。")
                .font(.caption)
                .foregroundColor(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: - 排版

    private var layoutSection: some View {
        SectionCard(title: "纸张与排版") {
            PrintLayoutEditor(layout: $layout)
        }
    }

    // MARK: - 导出

    private var exportSection: some View {
        VStack(spacing: 8) {
            PrimaryActionButton(title: isExporting ? "正在生成 PDF…" : "生成 PDF",
                                symbol: "doc.badge.plus",
                                isLoading: isExporting,
                                disabled: items.isEmpty) {
                exportPDF()
            }
            Text("生成的 PDF 会保存到“我的文件 → 导出文件”。")
                .font(.caption)
                .foregroundColor(.secondary)
                .frame(maxWidth: .infinity, alignment: .center)
        }
    }

    // MARK: - 逻辑

    private func addImages(_ images: [UIImage]) {
        guard !images.isEmpty else { return }
        errorMessage = nil
        let newItems = images.map { ImagePDFItem(image: ImageProcessingService.normalized($0)) }
        items.append(contentsOf: newItems)
        let snapshot = newItems
        DispatchQueue.global(qos: .userInitiated).async {
            var thumbs: [UUID: UIImage] = [:]
            for item in snapshot {
                thumbs[item.id] = ImageProcessingService.thumbnail(item.image, maxDimension: 320)
            }
            DispatchQueue.main.async {
                for (key, value) in thumbs {
                    self.thumbnails[key] = value
                }
            }
        }
    }

    private func removeItem(_ id: UUID) {
        items.removeAll { $0.id == id }
        thumbnails.removeValue(forKey: id)
    }

    private func exportPDF() {
        guard !items.isEmpty else {
            errorMessage = "请先选择至少一张图片。"
            return
        }
        errorMessage = nil
        isExporting = true
        let snapshot = items
        let filter = selectedFilter
        let currentLayout = layout
        let storeRef = store
        let tempURL = store.makeTemporaryURL(name: "图片转PDF", ext: "pdf")

        BackgroundRunner.run({
            var images: [UIImage] = []
            images.reserveCapacity(snapshot.count)
            for item in snapshot {
                let base = ImageProcessingService.normalized(item.image)
                images.append(ImageProcessingService.enhance(base, filter: filter, params: .default))
            }
            return try PrintLayoutService.generatePDF(images: images, layout: currentLayout, to: tempURL)
        }, completion: { result in
            switch result {
            case .success(let url):
                let name = "图片转PDF_" + PDFImportHelper.timestampText() + ".pdf"
                let export = storeRef.addExport(from: url, name: name, kind: .pdf)
                try? FileManager.default.removeItem(at: url)
                isExporting = false
                if let export = export {
                    resultExport = export
                } else {
                    errorMessage = "保存导出文件失败，请检查设备存储空间。"
                }
            case .failure(let error):
                isExporting = false
                errorMessage = error.localizedDescription
            }
        })
    }
}

private struct ImagePDFItem: Identifiable {
    let id = UUID()
    let image: UIImage
}
