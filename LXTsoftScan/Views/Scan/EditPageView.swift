import SwiftUI

enum CompareMode: String, CaseIterable, Identifiable {
    case split
    case sideBySide
    case result

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .split: return "滑动对比"
        case .sideBySide: return "左右并排"
        case .result: return "仅看增强"
        }
    }
}

/// 单页编辑与增强：滤镜模式、精细参数、旋转、重新裁剪、原图对比，保存时写入新的增强文件而不覆盖原图。
struct EditPageView: View {
    @EnvironmentObject private var store: DocumentStore
    let documentID: UUID
    let pageID: UUID

    @Environment(\.dismiss) private var dismiss

    @State private var filter: ScanFilter = .pro
    @State private var params: EnhancementParameters = .default
    @State private var baseImage: UIImage?
    @State private var originalImage: UIImage?
    @State private var enhancedImage: UIImage?
    @State private var compareMode: CompareMode = .split
    @State private var splitPosition: CGFloat = 0.5
    @State private var isRendering = false
    @State private var isSaving = false
    @State private var showCornerEditor = false
    @State private var showAdjustPanel = true
    @State private var errorMessage: String?
    @State private var didLoad = false

    @State private var renderToken = UUID()
    @State private var pendingWork: DispatchWorkItem?

    private var rawOriginalPath: String? {
        store.document(withID: documentID)?.pages.first(where: { $0.id == pageID })?.rawOriginalFile
    }

    var body: some View {
        NavigationView {
            ScrollView {
                VStack(spacing: 16) {
                    if let message = errorMessage {
                        ErrorBanner(message: message)
                    }
                    previewCard
                    filterSection
                    actionsRow
                    adjustSection
                }
                .padding(16)
            }
            .background(Color(.systemGroupedBackground).ignoresSafeArea())
            .navigationTitle("编辑与增强")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button(action: { saveChanges() }) {
                        if isSaving {
                            ProgressView()
                        } else {
                            Text("保存").font(.body.weight(.semibold))
                        }
                    }
                    .disabled(isSaving || isRendering || enhancedImage == nil)
                }
            }
        }
        .navigationViewStyle(StackNavigationViewStyle())
        .onAppear {
            if !didLoad {
                didLoad = true
                loadPage()
            }
        }
        .onChange(of: filter) { _ in
            scheduleRender()
        }
        .onChange(of: params) { _ in
            scheduleRender()
        }
        .onDisappear {
            pendingWork?.cancel()
        }
        .sheet(isPresented: $showCornerEditor) {
            if let path = rawOriginalPath, let raw = store.loadImage(relativePath: path) {
                CornerEditorView(rawImage: raw, initialCorners: currentPage?.corners) { newCorners in
                    applyCorners(newCorners)
                }
            }
        }
    }

    private var currentPage: ScannedPage? {
        store.document(withID: documentID)?.pages.first(where: { $0.id == pageID })
    }

    // MARK: - 预览卡片

    private var previewCard: some View {
        VStack(spacing: 10) {
            Picker("预览模式", selection: $compareMode) {
                ForEach(CompareMode.allCases) { mode in
                    Text(mode.displayName).tag(mode)
                }
            }
            .pickerStyle(SegmentedPickerStyle())

            ZStack {
                RoundedRectangle(cornerRadius: 12)
                    .fill(Color(.secondarySystemGroupedBackground))
                if let enhanced = enhancedImage {
                    switch compareMode {
                    case .split:
                        splitCompareView(enhanced: enhanced)
                    case .sideBySide:
                        sideBySideView(enhanced: enhanced)
                    case .result:
                        Image(uiImage: enhanced)
                            .resizable()
                            .scaledToFit()
                            .frame(maxWidth: .infinity, maxHeight: 440)
                            .padding(8)
                    }
                } else {
                    VStack(spacing: 10) {
                        ProgressView()
                        Text("正在加载页面…").font(.footnote).foregroundColor(.secondary)
                    }
                    .padding(40)
                }

                if isRendering && enhancedImage != nil {
                    VStack {
                        HStack {
                            Spacer()
                            HStack(spacing: 6) {
                                ProgressView().scaleEffect(0.7)
                                Text("处理中").font(.caption2).foregroundColor(.secondary)
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 5)
                            .background(Color(.systemBackground).opacity(0.92))
                            .cornerRadius(10)
                            .padding(8)
                        }
                        Spacer()
                    }
                }
            }
            .frame(minHeight: 280)
            .cornerRadius(12)
        }
        .padding(12)
        .background(Color(.secondarySystemGroupedBackground))
        .cornerRadius(16)
    }

    private func splitCompareView(enhanced: UIImage) -> some View {
        GeometryReader { geo in
            let width = geo.size.width
            let height = geo.size.height
            let splitX = width * splitPosition
            ZStack {
                Image(uiImage: originalImage ?? enhanced)
                    .resizable()
                    .scaledToFit()
                    .frame(width: width, height: height)

                Image(uiImage: enhanced)
                    .resizable()
                    .scaledToFit()
                    .frame(width: width, height: height)
                    .mask(
                        HStack(spacing: 0) {
                            Color.clear.frame(width: splitX)
                            Color.black
                        }
                    )

                Rectangle()
                    .fill(Color.white)
                    .frame(width: 2.5)
                    .shadow(color: Color.black.opacity(0.5), radius: 2)
                    .position(x: splitX, y: height / 2)

                Circle()
                    .fill(Color.white)
                    .frame(width: 30, height: 30)
                    .overlay(Image(systemName: "arrow.left.and.right").font(.caption.weight(.bold)).foregroundColor(.black))
                    .shadow(radius: 3)
                    .position(x: splitX, y: height / 2)

                VStack {
                    HStack {
                        tagLabel("原图")
                        Spacer()
                        tagLabel("增强后")
                    }
                    Spacer()
                }
                .padding(8)
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        guard width > 0 else { return }
                        splitPosition = min(max(value.location.x / width, 0.02), 0.98)
                    }
            )
        }
        .frame(height: 440)
        .clipped()
    }

    private func sideBySideView(enhanced: UIImage) -> some View {
        HStack(spacing: 8) {
            VStack(spacing: 6) {
                Image(uiImage: originalImage ?? enhanced)
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: .infinity, maxHeight: 250)
                    .background(Color.white)
                    .cornerRadius(6)
                Text("原图").font(.caption2).foregroundColor(.secondary)
            }
            VStack(spacing: 6) {
                Image(uiImage: enhanced)
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: .infinity, maxHeight: 250)
                    .background(Color.white)
                    .cornerRadius(6)
                Text("增强后").font(.caption2).foregroundColor(.secondary)
            }
        }
        .padding(10)
    }

    private func tagLabel(_ text: String) -> some View {
        Text(text)
            .font(.caption2.weight(.semibold))
            .foregroundColor(.white)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(Color.black.opacity(0.55))
            .cornerRadius(8)
    }

    // MARK: - 滤镜选择

    private var filterSection: some View {
        SectionCard(title: "扫描模式") {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(ScanFilter.allCases) { item in
                        Button(action: { filter = item }) {
                            VStack(spacing: 6) {
                                Image(systemName: item.symbolName)
                                    .font(.system(size: 18, weight: .medium))
                                Text(item.displayName)
                                    .font(.caption)
                                    .lineLimit(1)
                            }
                            .foregroundColor(filter == item ? .white : .primary)
                            .frame(width: 76, height: 64)
                            .background(filter == item ? Color.accentColor : Color(.tertiarySystemGroupedBackground))
                            .cornerRadius(12)
                        }
                        .buttonStyle(PlainButtonStyle())
                    }
                }
                .padding(.vertical, 2)
            }
            Text(filterDescription)
                .font(.caption)
                .foregroundColor(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var filterDescription: String {
        switch filter {
        case .original: return "保留矫正后的原始色彩，仅应用旋转。"
        case .pro: return "去阴影 + 自动白平衡 + 背景净化 + 降噪锐化，适合合同、书籍、票据。"
        case .color: return "增强彩色模式，保留彩色印章、批注与图片，同时提升对比与清晰度。"
        case .grayscale: return "灰度模式，适合文字较多的文档，边缘更干净。"
        case .blackWhite: return "高对比黑白模式，去色并强化明暗反差，适合打印与归档，文字最突出。"
        }
    }

    // MARK: - 操作按钮

    private var actionsRow: some View {
        HStack(spacing: 10) {
            actionButton(symbol: "rotate.right", title: "旋转 90°") {
                params.rotationSteps = (params.rotationSteps + 1) % 4
            }
            actionButton(symbol: "crop.rotate", title: "裁剪矫正") {
                showCornerEditor = true
            }
            actionButton(symbol: "arrow.counterclockwise", title: "重置") {
                filter = .pro
                params = .default
            }
        }
    }

    private func actionButton(symbol: String, title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 5) {
                Image(systemName: symbol).font(.system(size: 17, weight: .medium))
                Text(title).font(.caption)
            }
            .foregroundColor(.primary)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
            .background(Color(.secondarySystemGroupedBackground))
            .cornerRadius(12)
        }
        .buttonStyle(PlainButtonStyle())
    }

    // MARK: - 精细调节

    private var adjustSection: some View {
        SectionCard(title: "精细调节") {
            DisclosureGroup(isExpanded: $showAdjustPanel) {
                VStack(spacing: 12) {
                    Toggle(isOn: Binding(
                        get: { params.autoWhiteBalance },
                        set: { params.autoWhiteBalance = $0 }
                    )) {
                        Text("自动白平衡").font(.subheadline)
                    }
                    .toggleStyle(SwitchToggleStyle(tint: .accentColor))

                    parameterSlider(title: "去阴影", value: $params.shadowRemoval, range: 0...1)
                    parameterSlider(title: "背景清理", value: $params.backgroundCleanup, range: 0...1)
                    parameterSlider(title: "亮度", value: $params.brightness, range: -0.5...0.5)
                    parameterSlider(title: "对比度", value: $params.contrast, range: 0.5...2.0)
                    parameterSlider(title: "饱和度", value: $params.saturation, range: 0...2.0)
                    parameterSlider(title: "伽马", value: $params.gamma, range: 0.6...1.6)
                    parameterSlider(title: "降噪", value: $params.denoise, range: 0...1)
                    parameterSlider(title: "锐化", value: $params.sharpness, range: 0...2)
                }
                .padding(.top, 10)
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "slider.horizontal.3")
                    Text("调整参数")
                        .font(.subheadline.weight(.medium))
                    Spacer()
                    Text(showAdjustPanel ? "收起" : "展开")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                .foregroundColor(.primary)
            }
            .accentColor(.secondary)
        }
    }

    private func parameterSlider(title: String, value: Binding<Double>, range: ClosedRange<Double>) -> some View {
        VStack(spacing: 2) {
            HStack {
                Text(title).font(.subheadline)
                Spacer()
                Text(String(format: "%.2f", value.wrappedValue))
                    .font(.caption.monospacedDigit())
                    .foregroundColor(.secondary)
            }
            Slider(value: value, in: range)
                .accentColor(.accentColor)
        }
    }

    // MARK: - 加载与渲染

    private func loadPage() {
        guard let page = currentPage else {
            errorMessage = "页面不存在或已被删除。"
            return
        }
        filter = page.filter
        params = page.parameters
        guard let base = store.loadImage(relativePath: page.baseFile) else {
            errorMessage = "无法读取页面原图文件。"
            return
        }
        baseImage = base
        originalImage = ImageProcessingService.rotated(base, steps: page.parameters.rotationSteps)
        if let enhancedFile = page.enhancedFile, let cached = store.loadImage(relativePath: enhancedFile) {
            enhancedImage = cached
            isRendering = false
        } else {
            scheduleRender(immediate: true)
        }
    }

    private func scheduleRender(immediate: Bool = false) {
        guard baseImage != nil else { return }
        pendingWork?.cancel()
        let token = UUID()
        renderToken = token
        isRendering = true

        let currentFilter = filter
        let currentParams = params
        let base = baseImage

        let work = DispatchWorkItem {
            guard self.renderToken == token else { return }
            DispatchQueue.global(qos: .userInitiated).async {
                var result: UIImage?
                var rotatedOriginal: UIImage?
                if let base = base {
                    rotatedOriginal = ImageProcessingService.rotated(base, steps: currentParams.rotationSteps)
                    if currentFilter == .original {
                        result = rotatedOriginal
                    } else {
                        result = ImageProcessingService.enhance(base, filter: currentFilter, params: currentParams)
                    }
                }
                DispatchQueue.main.async {
                    guard self.renderToken == token else { return }
                    if let rotatedOriginal = rotatedOriginal {
                        self.originalImage = rotatedOriginal
                    }
                    if let result = result {
                        self.enhancedImage = result
                    }
                    self.isRendering = false
                }
            }
        }
        pendingWork = work
        if immediate {
            DispatchQueue.main.async(execute: work)
        } else {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.14, execute: work)
        }
    }

    private func applyCorners(_ corners: [NormalizedPoint]) {
        guard let page = currentPage,
              let raw = store.loadImage(relativePath: page.rawOriginalFile) else {
            errorMessage = "无法读取原始图片，无法重新裁剪。"
            return
        }
        let docID = documentID
        let targetPageID = pageID
        let oldCorrected = page.correctedFile
        let oldEnhanced = page.enhancedFile
        errorMessage = nil
        isRendering = true
        DispatchQueue.global(qos: .userInitiated).async {
            let corrected = ImageProcessingService.perspectiveCorrect(raw, corners: corners)
            DispatchQueue.main.async {
                guard let corrected = corrected else {
                    self.isRendering = false
                    self.errorMessage = "透视矫正失败，请重新调整四角位置。"
                    return
                }
                let newRel = self.store.saveJPEG(corrected,
                                                docID: docID,
                                                folder: "corrected",
                                                fileName: "corrected_\(targetPageID.uuidString)_\(Int(Date().timeIntervalSince1970)).jpg",
                                                quality: 0.96)
                self.store.mutateDocument(id: docID) { doc in
                    guard let idx = doc.pages.firstIndex(where: { $0.id == targetPageID }) else { return }
                    doc.pages[idx].corners = corners
                    if let newRel = newRel {
                        doc.pages[idx].correctedFile = newRel
                        // 旧的增强文件是基于旧底图生成的，需要作废后重新生成
                        doc.pages[idx].enhancedFile = nil
                    }
                }
                if let newRel = newRel {
                    if let old = oldCorrected, old != newRel {
                        self.store.removeFile(relativePath: old)
                    }
                    if let oldEnhanced = oldEnhanced {
                        self.store.removeFile(relativePath: oldEnhanced)
                    }
                    self.baseImage = corrected
                    self.scheduleRender(immediate: true)
                } else {
                    self.isRendering = false
                    self.errorMessage = "保存矫正结果失败，请检查存储空间。"
                }
            }
        }
    }

    private func saveChanges() {
        guard let page = currentPage, let image = enhancedImage else { return }
        isSaving = true
        let docID = documentID
        let targetPageID = pageID
        let oldEnhanced = page.enhancedFile
        let newRel = store.saveJPEG(image,
                                    docID: docID,
                                    folder: "enhanced",
                                    fileName: "enhanced_\(targetPageID.uuidString)_\(Int(Date().timeIntervalSince1970)).jpg",
                                    quality: 0.94)
        store.mutateDocument(id: docID) { doc in
            guard let idx = doc.pages.firstIndex(where: { $0.id == targetPageID }) else { return }
            doc.pages[idx].filter = filter
            doc.pages[idx].parameters = params
            if let newRel = newRel {
                doc.pages[idx].enhancedFile = newRel
            }
        }
        if let newRel = newRel, let old = oldEnhanced, old != newRel {
            store.removeFile(relativePath: old)
        }
        ThumbnailCache.shared.removeAll()
        isSaving = false
        dismiss()
    }
}
