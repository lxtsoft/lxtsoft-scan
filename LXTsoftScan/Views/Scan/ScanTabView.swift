import SwiftUI
import VisionKit

/// 文件扫描：相机连续拍摄 / 相册多选导入 → 自动边缘检测 → 透视矫正 → 专业增强 → 逐页编辑 → 导出 PDF。
struct ScanTabView: View {
    @EnvironmentObject private var store: DocumentStore

    @State private var activeDocumentID: UUID?
    @State private var showCamera = false
    @State private var showPhotoPicker = false
    @State private var showCameraUnavailableAlert = false
    @State private var isProcessing = false
    @State private var processingText = "正在检测文档边缘…"
    @State private var errorMessage: String?
    @State private var editingPageID: UUID?
    @State private var showExportSheet = false

    private let columns = [
        GridItem(.adaptive(minimum: 96), spacing: 10)
    ]

    private var activeDocument: ScanDocument? {
        guard let id = activeDocumentID else { return nil }
        return store.document(withID: id)
    }

    private var editingBinding: Binding<Bool> {
        Binding(get: { editingPageID != nil },
                set: { newValue in
                    if !newValue { editingPageID = nil }
                })
    }

    var body: some View {
        NavigationView {
            ZStack {
                Color(.systemGroupedBackground).ignoresSafeArea()
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        if let message = errorMessage {
                            ErrorBanner(message: message)
                        }
                        if let doc = activeDocument, !doc.pages.isEmpty {
                            activePagesContent(doc)
                        } else {
                            startContent
                        }
                    }
                    .padding(16)
                }
                .loadingOverlay(isProcessing, title: processingText)
            }
            .navigationTitle("文件扫描")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    if activeDocument != nil {
                        Button("新建") {
                            activeDocumentID = nil
                            errorMessage = nil
                        }
                    }
                }
            }
        }
        .navigationViewStyle(StackNavigationViewStyle())
        .sheet(isPresented: $showPhotoPicker) {
            PhotoPicker(isPresented: $showPhotoPicker, selectionLimit: 0) { images in
                handleNewImages(images)
            }
        }
        .fullScreenCover(isPresented: $showCamera) {
            DocumentCameraView(onFinish: { images in
                showCamera = false
                handleNewImages(images)
            }, onCancel: {
                showCamera = false
            })
            .ignoresSafeArea()
        }
        .sheet(isPresented: editingBinding) {
            if let docID = activeDocumentID, let pageID = editingPageID {
                EditPageView(documentID: docID, pageID: pageID)
                    .environmentObject(store)
            }
        }
        .sheet(isPresented: $showExportSheet) {
            if let docID = activeDocumentID {
                ExportPDFSheet(documentID: docID)
                    .environmentObject(store)
            }
        }
        .alert("无法使用相机", isPresented: $showCameraUnavailableAlert) {
            Button("好", role: .cancel) {}
        } message: {
            Text("当前设备没有可用相机（模拟器不支持），请从相册导入图片进行扫描。")
        }
    }

    // MARK: - 起始页

    private var startContent: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 8) {
                Text("开始扫描")
                    .font(.title2.weight(.bold))
                Text("拍照或从相册导入图片，应用会自动检测纸张边缘、完成透视矫正并生成专业增强效果。原始图片始终保留，可随时对比与撤销。")
                    .font(.footnote)
                    .foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(.secondarySystemGroupedBackground))
            .cornerRadius(16)

            VStack(spacing: 12) {
                Button(action: { openCamera() }) {
                    HStack(spacing: 10) {
                        Image(systemName: "camera.viewfinder")
                            .font(.title3)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("拍照扫描").font(.body.weight(.semibold))
                            Text("连续拍摄多页，自动检测边缘").font(.caption).opacity(0.85)
                        }
                        Spacer()
                        Image(systemName: "chevron.right").font(.footnote).opacity(0.8)
                    }
                    .padding(16)
                    .background(
                        LinearGradient(colors: [Color(red: 0.08, green: 0.30, blue: 0.80),
                                                Color(red: 0.16, green: 0.52, blue: 0.96)],
                                       startPoint: .topLeading, endPoint: .bottomTrailing)
                    )
                    .foregroundColor(.white)
                    .cornerRadius(16)
                }
                .buttonStyle(PlainButtonStyle())

                Button(action: { showPhotoPicker = true }) {
                    HStack(spacing: 10) {
                        Image(systemName: "photo.on.rectangle.angled")
                            .font(.title3)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("从相册导入").font(.body.weight(.semibold))
                            Text("支持一次选择多张图片").font(.caption).opacity(0.85)
                        }
                        Spacer()
                        Image(systemName: "chevron.right").font(.footnote).opacity(0.8)
                    }
                    .padding(16)
                    .background(Color(.secondarySystemGroupedBackground))
                    .foregroundColor(.primary)
                    .cornerRadius(16)
                }
                .buttonStyle(PlainButtonStyle())
            }

            SectionCard(title: "扫描流程") {
                VStack(alignment: .leading, spacing: 10) {
                    stepRow("1", "拍照或导入图片", "直接保留原始像素，不压缩、不覆盖")
                    stepRow("2", "自动检测与矫正", "Vision 文档分割 + 透视矫正，可手动拖动四角")
                    stepRow("3", "专业增强", "去阴影、白平衡、背景净化、降噪与锐化")
                    stepRow("4", "原图对比与微调", "滑动 / 并排对比，参数实时预览，可保存")
                    stepRow("5", "导出与转换", "导出 PDF、按纸张排版，或转换为 Word / Excel")
                }
            }
        }
    }

    private func stepRow(_ number: String, _ title: String, _ detail: String) -> some View {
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

    // MARK: - 当前文档页面

    private func activePagesContent(_ doc: ScanDocument) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            SectionCard(title: "当前文档") {
                HStack(spacing: 10) {
                    Image(systemName: "doc.viewfinder")
                        .font(.title3)
                        .foregroundColor(.accentColor)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(doc.name).font(.subheadline.weight(.semibold)).lineLimit(1)
                        Text("共 \(doc.pages.count) 页 · 已自动保存到“我的文件”")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                    Spacer()
                }
            }

            LazyVGrid(columns: columns, spacing: 12) {
                ForEach(Array(doc.pages.enumerated()), id: \.element.id) { index, page in
                    PageTile(page: page, index: index) {
                        editingPageID = page.id
                    }
                }
            }

            HStack(spacing: 10) {
                Button(action: { openCamera() }) {
                    Label("继续拍照", systemImage: "camera.fill")
                        .font(.subheadline.weight(.medium))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 11)
                        .background(Color(.secondarySystemGroupedBackground))
                        .foregroundColor(.primary)
                        .cornerRadius(12)
                }
                Button(action: { showPhotoPicker = true }) {
                    Label("继续导入", systemImage: "photo.on.rectangle")
                        .font(.subheadline.weight(.medium))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 11)
                        .background(Color(.secondarySystemGroupedBackground))
                        .foregroundColor(.primary)
                        .cornerRadius(12)
                }
            }

            Button(action: { showExportSheet = true }) {
                Label("导出 PDF / 打印排版", systemImage: "arrow.down.doc.fill")
                    .font(.body.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                    .background(Color.accentColor)
                    .foregroundColor(.white)
                    .cornerRadius(13)
            }

            Text("轻点任意页面可进入编辑：切换扫描模式、调节参数、旋转、重新裁剪，并与原图对比。")
                .font(.caption)
                .foregroundColor(.secondary)
                .frame(maxWidth: .infinity, alignment: .center)
                .multilineTextAlignment(.center)
        }
    }

    // MARK: - 操作

    private func openCamera() {
        if DocumentCameraView.isCameraAvailable && VNDocumentCameraViewController.isSupported {
            showCamera = true
        } else {
            showCameraUnavailableAlert = true
        }
    }

    private func handleNewImages(_ images: [UIImage]) {
        guard !images.isEmpty else { return }
        errorMessage = nil
        isProcessing = true
        let total = images.count
        processingText = "正在检测边缘并处理 1/\(total)…"

        let targetID: UUID
        if let existing = activeDocumentID, store.document(withID: existing) != nil {
            targetID = existing
        } else {
            let doc = store.createDocument(name: DocumentStore.defaultDocumentName())
            activeDocumentID = doc.id
            targetID = doc.id
        }

        DispatchQueue.global(qos: .userInitiated).async {
            struct Prepared {
                var page: ScannedPage
                var raw: UIImage
                var corrected: UIImage?
                var enhanced: UIImage
            }
            var prepared: [Prepared] = []
            for (index, image) in images.enumerated() {
                let normalized = ImageProcessingService.normalized(image)
                let pageID = UUID()
                var corners: [NormalizedPoint]?
                var confidence: Float = 0
                var corrected: UIImage?
                if let detection = ImageProcessingService.detectCorners(in: normalized) {
                    corners = detection.corners
                    confidence = detection.confidence
                    corrected = ImageProcessingService.perspectiveCorrect(normalized, corners: detection.corners)
                }
                let base = corrected ?? normalized
                let enhanced = ImageProcessingService.enhance(base, filter: .pro, params: EnhancementParameters.default)
                let page = ScannedPage(id: pageID,
                                       rawOriginalFile: "",
                                       correctedFile: nil,
                                       enhancedFile: nil,
                                       corners: corners,
                                       detectionConfidence: confidence,
                                       filter: .pro,
                                       parameters: EnhancementParameters.default)
                prepared.append(Prepared(page: page, raw: normalized, corrected: corrected, enhanced: enhanced))
                DispatchQueue.main.async {
                    self.processingText = "正在处理 \(index + 1)/\(total)…"
                }
            }

            DispatchQueue.main.async {
                var failed = 0
                for item in prepared {
                    let id = item.page.id.uuidString
                    guard let rawRel = self.store.saveJPEG(item.raw,
                                                           docID: targetID,
                                                           folder: "originals",
                                                           fileName: "raw_\(id).jpg",
                                                           quality: 0.97) else {
                        failed += 1
                        continue
                    }
                    let correctedRel = item.corrected.flatMap {
                        self.store.saveJPEG($0, docID: targetID, folder: "corrected",
                                            fileName: "corrected_\(id).jpg", quality: 0.96)
                    }
                    let enhancedRel = self.store.saveJPEG(item.enhanced,
                                                          docID: targetID,
                                                          folder: "enhanced",
                                                          fileName: "enhanced_\(id).jpg",
                                                          quality: 0.93)
                    var page = item.page
                    page.rawOriginalFile = rawRel
                    page.correctedFile = correctedRel
                    page.enhancedFile = enhancedRel
                    self.store.mutateDocument(id: targetID) { doc in
                        doc.pages.append(page)
                    }
                }
                self.isProcessing = false
                if failed > 0 {
                    self.errorMessage = "有 \(failed) 张图片保存失败，请检查设备存储空间。"
                }
            }
        }
    }
}

private struct PageTile: View {
    @EnvironmentObject private var store: DocumentStore
    let page: ScannedPage
    let index: Int
    let onTap: () -> Void

    @StateObject private var loader = ThumbnailLoader()

    var body: some View {
        ThumbnailTile(image: loader.image,
                      caption: "第 \(index + 1) 页",
                      trailingSymbol: "slider.horizontal.3",
                      onTap: onTap)
            .onAppear { reload() }
            .onChange(of: page.enhancedFile) { _ in reload() }
    }

    private func reload() {
        let path = page.enhancedFile ?? page.baseFile
        loader.load(store: store, relativePath: path, maxPixel: 420)
    }
}
