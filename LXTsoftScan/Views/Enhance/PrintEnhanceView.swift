import SwiftUI

/// 一键打印增强：批量选择照片 → 自动检测边缘并透视矫正 → 统一专业增强 → 按纸张排版 → 生成可打印 PDF 或增强图片。
struct PrintEnhanceView: View {
    @EnvironmentObject private var store: DocumentStore

    @State private var items: [EnhanceItem] = []
    @State private var selectedFilter: ScanFilter = .pro
    @State private var layout = PrintLayout()
    @State private var thumbnails: [UUID: UIImage] = [:]
    @State private var thumbToken = UUID()
    @State private var showPhotoPicker = false
    @State private var isExporting = false
    @State private var processingText = "正在增强图片…"
    @State private var errorMessage: String?
    @State private var result: EnhanceResult?

    private let columns = [
        GridItem(.adaptive(minimum: 100), spacing: 10)
    ]

    var body: some View {
        NavigationView {
            ZStack {
                Color(.systemGroupedBackground).ignoresSafeArea()
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        if let message = errorMessage {
                            ErrorBanner(message: message)
                        }

                        if items.isEmpty {
                            emptyContent
                        } else {
                            photosCard
                            filterCard
                            layoutCard
                            exportButton
                        }
                    }
                    .padding(16)
                }
                .loadingOverlay(isExporting, title: processingText)
            }
            .navigationTitle("一键打印增强")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button(action: { showPhotoPicker = true }) {
                        Label("添加照片", systemImage: "plus")
                    }
                }
            }
        }
        .navigationViewStyle(StackNavigationViewStyle())
        .onChange(of: selectedFilter) { _ in
            if !items.isEmpty {
                regenerateThumbnails()
            }
        }
        .sheet(isPresented: $showPhotoPicker) {
            PhotoPicker(isPresented: $showPhotoPicker, selectionLimit: 0) { images in
                addImages(images)
            }
        }
        .sheet(item: $result) { outcome in
            switch outcome {
            case .single(let export):
                ExportResultView(export: export) {
                    result = nil
                }
                .environmentObject(store)
            case .batch(let exports):
                ExportsResultSheet(title: "导出完成", exports: exports) {
                    result = nil
                }
                .environmentObject(store)
            }
        }
    }

    // MARK: - 空状态

    private var emptyContent: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(spacing: 12) {
                Image(systemName: "printer.dotmatrix.fill")
                    .font(.system(size: 44))
                    .foregroundColor(.accentColor)
                Text("批量增强，一键排版打印")
                    .font(.headline)
                Text("从相册选择多张文档或证件照片，应用会自动识别纸张边缘、透视矫正、去阴影、校正白平衡并锐化文字，再按 A4 / Letter 等纸张尺寸生成可直接打印的 PDF，或导出增强后的图片。")
                    .font(.footnote)
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                Button(action: { showPhotoPicker = true }) {
                    Label("选择照片", systemImage: "photo.on.rectangle.angled")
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

            SectionCard(title: "三步完成") {
                VStack(alignment: .leading, spacing: 10) {
                    tipRow("1", "选择照片", "支持一次选择多张，随时可继续添加或删除")
                    tipRow("2", "选择增强模式", "自动检测边缘并透视矫正；专业增强 / 增强彩色 / 灰度 / 黑白，可实时预览缩略图")
                    tipRow("3", "设置纸张并导出", "A4、A3、A5、B5、Letter，纵向 / 横向，适合或填满页面；可导出 PDF 或增强图片")
                }
            }
        }
    }

    private func tipRow(_ number: String, _ title: String, _ detail: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text(number)
                .font(.caption.weight(.bold))
                .foregroundColor(.white)
                .frame(width: 22, height: 22)
                .background(Color.accentColor)
                .clipShape(Circle())
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline.weight(.semibold))
                Text(detail).font(.caption).foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    // MARK: - 照片列表

    private var photosCard: some View {
        SectionCard(title: "待处理照片（\(items.count) 张）") {
            VStack(alignment: .leading, spacing: 12) {
                LazyVGrid(columns: columns, spacing: 12) {
                    ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                        ZStack(alignment: .topTrailing) {
                            VStack(alignment: .leading, spacing: 6) {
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
                                Text("第 \(index + 1) 张")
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
                            .accessibilityLabel("删除第 \(index + 1) 张照片")
                        }
                    }

                    Button(action: { showPhotoPicker = true }) {
                        VStack(spacing: 6) {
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
                    Text("缩略图为“自动裁边 + 当前增强模式”的预览效果，导出时按原始分辨率处理。")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    Spacer()
                    Button("清空") { removeAll() }
                        .font(.footnote.weight(.medium))
                        .foregroundColor(.red)
                        .disabled(items.isEmpty)
                }
            }
        }
    }

    // MARK: - 增强模式

    private var filterCard: some View {
        SectionCard(title: "增强模式") {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(ScanFilter.allCases) { filter in
                        Button(action: {
                            selectedFilter = filter
                        }) {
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
            Text(filterDescription)
                .font(.caption)
                .foregroundColor(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var filterDescription: String {
        switch selectedFilter {
        case .original:
            return "保留原始影调，不做颜色与对比度增强。"
        case .pro:
            return "去阴影 + 自动白平衡 + 背景净化 + 降噪锐化，适合合同、书籍、票据等大多数文档。"
        case .color:
            return "增强色彩与对比度，适合彩色海报、地图、带印章或照片的页面。"
        case .grayscale:
            return "转为高对比灰度，适合打印和阅读纯文字资料。"
        case .blackWhite:
            return "高对比黑白模式，去除色彩、压白背景并强化黑色文字，适合纯文字打印件。"
        }
    }

    // MARK: - 打印排版

    private var layoutCard: some View {
        SectionCard(title: "打印排版") {
            PrintLayoutEditor(layout: $layout)
        }
    }

    private var exportButton: some View {
        VStack(spacing: 10) {
            Button(action: { generatePDF() }) {
                HStack(spacing: 8) {
                    if isExporting {
                        ProgressView().progressViewStyle(CircularProgressViewStyle(tint: .white))
                    } else {
                        Image(systemName: "printer.fill")
                    }
                    Text(isExporting ? "正在处理…" : "一键增强并生成 PDF")
                        .font(.body.weight(.semibold))
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
                .background(Color.accentColor)
                .foregroundColor(.white)
                .cornerRadius(13)
            }
            .disabled(isExporting || items.isEmpty)

            Button(action: { exportImages() }) {
                Label("仅导出增强图片（JPG）", systemImage: "photo.fill")
                    .font(.subheadline.weight(.medium))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .background(Color(.secondarySystemGroupedBackground))
                    .foregroundColor(.accentColor)
                    .cornerRadius(12)
            }
            .disabled(isExporting || items.isEmpty)

            Text("生成的文件会保存到“我的文件 → 导出文件”，可直接打印、预览或分享。")
                .font(.caption)
                .foregroundColor(.secondary)
                .frame(maxWidth: .infinity, alignment: .center)
                .multilineTextAlignment(.center)
        }
    }

    // MARK: - 数据操作

    private func addImages(_ images: [UIImage]) {
        guard !images.isEmpty else { return }
        errorMessage = nil
        let newItems = images.map { EnhanceItem(image: ImageProcessingService.normalized($0)) }
        items.append(contentsOf: newItems)
        regenerateThumbnails()
    }

    private func removeItem(_ id: UUID) {
        items.removeAll { $0.id == id }
        thumbnails.removeValue(forKey: id)
    }

    private func removeAll() {
        items.removeAll()
        thumbnails.removeAll()
        errorMessage = nil
    }

    private func regenerateThumbnails() {
        let token = UUID()
        thumbToken = token
        let snapshot = items
        let filter = selectedFilter
        thumbnails = [:]
        DispatchQueue.global(qos: .userInitiated).async {
            var result: [UUID: UIImage] = [:]
            for item in snapshot {
                let small = ImageProcessingService.thumbnail(ImageProcessingService.normalized(item.image), maxDimension: 900)
                let prepared = Self.prepareImage(small)
                let enhanced = ImageProcessingService.enhance(prepared, filter: filter, params: .default)
                result[item.id] = ImageProcessingService.thumbnail(enhanced, maxDimension: 320)
            }
            DispatchQueue.main.async {
                guard self.thumbToken == token else { return }
                self.thumbnails = result
            }
        }
    }

    /// 自动检测文档边界并透视矫正；未检测到可信边缘、或边缘几乎覆盖整张图时保持原图。
    private static func prepareImage(_ image: UIImage) -> UIImage {
        let normalized = ImageProcessingService.normalized(image)
        guard let detected = ImageProcessingService.detectCorners(in: normalized),
              detected.confidence >= 0.45,
              detected.corners.count == 4 else {
            return normalized
        }
        let coverage = quadArea(detected.corners)
        guard coverage > 0.05, coverage < 0.985 else {
            return normalized
        }
        return ImageProcessingService.perspectiveCorrect(normalized, corners: detected.corners) ?? normalized
    }

    private static func quadArea(_ corners: [NormalizedPoint]) -> Double {
        guard corners.count >= 3 else { return 0 }
        var sum = 0.0
        for index in 0..<corners.count {
            let a = corners[index]
            let b = corners[(index + 1) % corners.count]
            sum += a.x * b.y - b.x * a.y
        }
        return abs(sum) / 2.0
    }

    private func generatePDF() {
        guard !items.isEmpty else {
            errorMessage = "请先选择至少一张照片。"
            return
        }
        errorMessage = nil
        isExporting = true
        processingText = "正在增强图片 1/\(items.count)…"

        let snapshot = items
        let filter = selectedFilter
        let currentLayout = layout
        let total = snapshot.count
        let storeRef = store
        let tempURL = store.makeTemporaryURL(name: "打印增强", ext: "pdf")

        BackgroundRunner.run({
            var enhanced: [UIImage] = []
            enhanced.reserveCapacity(total)
            for (index, item) in snapshot.enumerated() {
                DispatchQueue.main.async {
                    self.processingText = "正在检测边缘并增强图片 \(index + 1)/\(total)…"
                }
                let base = Self.prepareImage(item.image)
                enhanced.append(ImageProcessingService.enhance(base, filter: filter, params: .default))
            }
            DispatchQueue.main.async {
                self.processingText = "正在按 \(currentLayout.paper.shortName) 排版生成 PDF…"
            }
            return try PrintLayoutService.generatePDF(images: enhanced, layout: currentLayout, to: tempURL)
        }, completion: { result in
            switch result {
            case .success(let url):
                let exportName = "打印增强_" + Self.timestampText() + ".pdf"
                let export = storeRef.addExport(from: url, name: exportName, kind: .pdf)
                try? FileManager.default.removeItem(at: url)
                isExporting = false
                if let export = export {
                    self.result = .single(export)
                } else {
                    errorMessage = "保存导出文件失败，请检查设备存储空间。"
                }
            case .failure(let error):
                isExporting = false
                errorMessage = error.localizedDescription
            }
        })
    }

    private func exportImages() {
        guard !items.isEmpty else {
            errorMessage = "请先选择至少一张照片。"
            return
        }
        errorMessage = nil
        isExporting = true
        processingText = "正在增强图片 1/\(items.count)…"

        let snapshot = items
        let filter = selectedFilter
        let total = snapshot.count
        let storeRef = store
        let stamp = Self.timestampText()

        BackgroundRunner.run({
            var tempURLs: [URL] = []
            for (index, item) in snapshot.enumerated() {
                DispatchQueue.main.async {
                    self.processingText = "正在检测边缘并增强图片 \(index + 1)/\(total)…"
                }
                let base = Self.prepareImage(item.image)
                let enhanced = ImageProcessingService.enhance(base, filter: filter, params: .default)
                guard let data = enhanced.jpegData(compressionQuality: 0.94) else { continue }
                let tempURL = storeRef.makeTemporaryURL(name: "打印增强_\(index + 1)", ext: "jpg")
                do {
                    try data.write(to: tempURL, options: .atomic)
                    tempURLs.append(tempURL)
                } catch {
                    continue
                }
            }
            return tempURLs
        }, completion: { result in
            self.isExporting = false
            switch result {
            case .success(let tempURLs):
                var exports: [ExportFile] = []
                for (index, tempURL) in tempURLs.enumerated() {
                    let name = "打印增强_\(stamp)_\(index + 1).jpg"
                    if let export = storeRef.addExport(from: tempURL, name: name, kind: .image) {
                        exports.append(export)
                    }
                    try? FileManager.default.removeItem(at: tempURL)
                }
                if exports.isEmpty {
                    self.errorMessage = "保存导出图片失败，请检查设备存储空间。"
                } else {
                    self.result = .batch(exports)
                }
            case .failure(let error):
                self.errorMessage = error.localizedDescription
            }
        })
    }

    private static func timestampText() -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "yyyy-MM-dd_HH.mm.ss"
        return formatter.string(from: Date())
    }
}

private struct EnhanceItem: Identifiable {
    let id = UUID()
    let image: UIImage
}

private enum EnhanceResult: Identifiable {
    case single(ExportFile)
    case batch([ExportFile])

    var id: String {
        switch self {
        case .single(let export): return export.id.uuidString
        case .batch(let exports): return exports.map { $0.id.uuidString }.joined(separator: ",")
        }
    }
}
