import SwiftUI

// MARK: - 文档列表行（首页最近文档与“我的文件”共用）

struct DocumentRowView: View {
    @EnvironmentObject private var store: DocumentStore
    let document: ScanDocument

    @StateObject private var loader = ThumbnailLoader()

    private var coverPath: String? {
        guard let first = document.pages.first else { return nil }
        return first.enhancedFile ?? first.baseFile
    }

    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                Color.accentColor.opacity(0.10)
                if let image = loader.image {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                } else {
                    Image(systemName: "doc.viewfinder")
                        .font(.title3)
                        .foregroundColor(.accentColor)
                }
            }
            .frame(width: 46, height: 58)
            .clipped()
            .cornerRadius(8)
            .overlay(
                RoundedRectangle(cornerRadius: 8)
                    .stroke(Color.black.opacity(0.08), lineWidth: 1)
            )

            VStack(alignment: .leading, spacing: 4) {
                Text(document.name)
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(.primary)
                    .lineLimit(1)
                Text("\(document.pages.count) 页 · \(document.updatedAt.shortDateTimeText)")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }

            Spacer(minLength: 0)

            Image(systemName: "chevron.right")
                .font(.caption.weight(.semibold))
                .foregroundColor(.secondary.opacity(0.6))
        }
        .padding(.vertical, 2)
        .contentShape(Rectangle())
        .onAppear { reload() }
        .onChange(of: coverPath) { _ in reload() }
    }

    private func reload() {
        loader.load(store: store, relativePath: coverPath, maxPixel: 180)
    }
}

// MARK: - 文档详情页

struct DocumentDetailView: View {
    @EnvironmentObject private var store: DocumentStore
    let documentID: UUID
    @Environment(\.dismiss) private var dismiss

    private enum DetailSheet: Identifiable {
        case edit(UUID)
        case rename
        case exportPDF

        var id: String {
            switch self {
            case .edit(let pageID): return "edit-\(pageID.uuidString)"
            case .rename: return "rename"
            case .exportPDF: return "exportPDF"
            }
        }
    }

    @State private var activeSheet: DetailSheet?
    @State private var showDeleteConfirm = false
    @State private var noticeMessage: String?

    private let columns = [
        GridItem(.adaptive(minimum: 96), spacing: 10)
    ]

    private var document: ScanDocument? {
        store.document(withID: documentID)
    }

    var body: some View {
        ZStack {
            Color(.systemGroupedBackground).ignoresSafeArea()
            if let doc = document {
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        if let notice = noticeMessage {
                            HStack(spacing: 8) {
                                Image(systemName: "checkmark.circle.fill")
                                    .foregroundColor(.green)
                                Text(notice)
                                    .font(.footnote)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            .padding(12)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Color.green.opacity(0.12))
                            .cornerRadius(10)
                        }

                        headerCard(doc)

                        VStack(alignment: .leading, spacing: 10) {
                            Text("页面（共 \(doc.pages.count) 页）")
                                .font(.footnote.weight(.semibold))
                                .foregroundColor(.secondary)
                                .padding(.horizontal, 2)

                            if doc.pages.isEmpty {
                                SectionCard {
                                    VStack(spacing: 8) {
                                        Image(systemName: "photo.on.rectangle")
                                            .font(.title2)
                                            .foregroundColor(.secondary)
                                        Text("这个文档还没有页面")
                                            .font(.subheadline)
                                            .foregroundColor(.secondary)
                                    }
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 16)
                                }
                            } else {
                                LazyVGrid(columns: columns, spacing: 12) {
                                    ForEach(Array(doc.pages.enumerated()), id: \.element.id) { index, page in
                                        DetailPageTile(page: page, index: index) {
                                            activeSheet = .edit(page.id)
                                        }
                                    }
                                }
                                Text("轻点页面可编辑滤镜、参数、旋转、裁剪矫正并与原图对比。")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                                    .frame(maxWidth: .infinity, alignment: .center)
                                    .multilineTextAlignment(.center)
                            }
                        }

                        SectionCard(title: "文档操作") {
                            VStack(spacing: 12) {
                                Button(action: { activeSheet = .rename }) {
                                    actionRow(symbol: "pencil", title: "重命名", tint: .accentColor)
                                }
                                .buttonStyle(PlainButtonStyle())

                                Divider()

                                Button(action: { duplicateDocument() }) {
                                    actionRow(symbol: "plus.square.on.square", title: "创建副本", tint: Color(red: 0.15, green: 0.62, blue: 0.42))
                                }
                                .buttonStyle(PlainButtonStyle())

                                Divider()

                                Button(action: { activeSheet = .exportPDF }) {
                                    actionRow(symbol: "arrow.down.doc.fill", title: "导出 PDF / 打印排版", tint: Color(red: 0.93, green: 0.55, blue: 0.12))
                                }
                                .buttonStyle(PlainButtonStyle())
                                .disabled(doc.pages.isEmpty)
                                .opacity(doc.pages.isEmpty ? 0.45 : 1)
                            }
                        }

                        Button(action: { showDeleteConfirm = true }) {
                            Label("删除文档", systemImage: "trash")
                                .font(.body.weight(.medium))
                                .foregroundColor(.red)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 13)
                                .background(Color.red.opacity(0.1))
                                .cornerRadius(12)
                        }

                        Text("原始图片、矫正图与增强图分开保存，编辑与导出不会覆盖原始素材。")
                            .font(.caption)
                            .foregroundColor(.secondary)
                            .frame(maxWidth: .infinity, alignment: .center)
                            .multilineTextAlignment(.center)
                    }
                    .padding(16)
                }
            } else {
                EmptyStateView(symbol: "doc.questionmark",
                               title: "文档不存在",
                               message: "该文档可能已被删除。")
            }
        }
        .navigationTitle("文档详情")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $activeSheet) { sheet in
            switch sheet {
            case .edit(let pageID):
                EditPageView(documentID: documentID, pageID: pageID)
                    .environmentObject(store)
            case .rename:
                RenameDocumentSheet(name: document?.name ?? "") { newName in
                    store.renameDocument(id: documentID, to: newName)
                    showNotice("已重命名为“\(newName.trimmingCharacters(in: .whitespacesAndNewlines))”")
                }
                .environmentObject(store)
            case .exportPDF:
                ExportPDFSheet(documentID: documentID)
                    .environmentObject(store)
            }
        }
        .alert("删除文档？", isPresented: $showDeleteConfirm) {
            Button("取消", role: .cancel) {}
            Button("删除", role: .destructive) {
                store.deleteDocument(id: documentID)
                dismiss()
            }
        } message: {
            Text("删除后，该文档的原始图片、矫正图与增强结果都会从本机移除，且无法恢复。已导出的文件不受影响。")
        }
    }

    // MARK: - 子视图

    private func headerCard(_ doc: ScanDocument) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: "doc.viewfinder.fill")
                    .font(.title2)
                    .foregroundColor(.accentColor)
                VStack(alignment: .leading, spacing: 4) {
                    Text(doc.name)
                        .font(.headline)
                        .fixedSize(horizontal: false, vertical: true)
                    Text("\(doc.pages.count) 页 · 创建于 \(doc.createdAt.shortDateTimeText) · 更新于 \(doc.updatedAt.shortDateTimeText)")
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }

            HStack(spacing: 10) {
                Button(action: { activeSheet = .exportPDF }) {
                    Label("导出 PDF", systemImage: "arrow.down.doc.fill")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 11)
                        .background(Color.accentColor)
                        .foregroundColor(.white)
                        .cornerRadius(11)
                }
                .disabled(doc.pages.isEmpty)
                .opacity(doc.pages.isEmpty ? 0.5 : 1)

                Button(action: { activeSheet = .rename }) {
                    Label("重命名", systemImage: "pencil")
                        .font(.subheadline.weight(.medium))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 11)
                        .background(Color(.tertiarySystemFill))
                        .foregroundColor(.primary)
                        .cornerRadius(11)
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground))
        .cornerRadius(14)
    }

    private func actionRow(symbol: String, title: String, tint: Color) -> some View {
        HStack(spacing: 10) {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .semibold))
                .foregroundColor(tint)
                .frame(width: 28, height: 28)
                .background(tint.opacity(0.13))
                .cornerRadius(8)
            Text(title)
                .font(.subheadline.weight(.medium))
                .foregroundColor(.primary)
            Spacer()
            Image(systemName: "chevron.right")
                .font(.caption.weight(.semibold))
                .foregroundColor(.secondary.opacity(0.6))
        }
        .contentShape(Rectangle())
    }

    // MARK: - 操作

    private func duplicateDocument() {
        store.duplicateDocument(id: documentID)
        showNotice("已创建副本，可在“我的文件”中查看。")
    }

    private func showNotice(_ text: String) {
        noticeMessage = text
        DispatchQueue.main.asyncAfter(deadline: .now() + 3.0) {
            if self.noticeMessage == text {
                self.noticeMessage = nil
            }
        }
    }
}

private struct DetailPageTile: View {
    @EnvironmentObject private var store: DocumentStore
    let page: ScannedPage
    let index: Int
    let onTap: () -> Void

    @StateObject private var loader = ThumbnailLoader()

    var body: some View {
        ThumbnailTile(image: loader.image,
                      caption: "第 \(index + 1) 页 · \(page.filter.displayName)",
                      trailingSymbol: "slider.horizontal.3",
                      onTap: onTap)
            .onAppear { reload() }
            .onChange(of: page.enhancedFile) { _ in reload() }
            .onChange(of: page.filter) { _ in reload() }
    }

    private func reload() {
        let path = page.enhancedFile ?? page.baseFile
        loader.load(store: store, relativePath: path, maxPixel: 420)
    }
}

// MARK: - 重命名弹窗（iOS 15 兼容：使用独立 Sheet 而非带输入框的 Alert）

struct RenameDocumentSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    let onSave: (String) -> Void

    init(name: String, onSave: @escaping (String) -> Void) {
        _name = State(initialValue: name)
        self.onSave = onSave
    }

    private var trimmedName: String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        NavigationView {
            Form {
                Section(header: Text("文档名称"),
                        footer: Text("名称最多 120 个字符，用于在“我的文件”和导出 PDF 时识别文档。")) {
                    TextField("请输入文档名称", text: $name)
                        .autocapitalization(.none)
                        .disableAutocorrection(true)
                }
            }
            .navigationTitle("重命名文档")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("保存") {
                        onSave(trimmedName)
                        dismiss()
                    }
                    .font(.body.weight(.semibold))
                    .disabled(trimmedName.isEmpty)
                }
            }
        }
        .navigationViewStyle(StackNavigationViewStyle())
    }
}

// MARK: - 我的文件

struct FilesView: View {
    @EnvironmentObject private var store: DocumentStore

    @State private var segment = 0
    @State private var exportSheet: ExportSheetAction?
    @State private var exportToDelete: ExportFile?

    private enum ExportSheetAction: Identifiable {
        case preview(ExportFile)
        case share(ExportFile)

        var id: String {
            switch self {
            case .preview(let export): return "preview-\(export.id.uuidString)"
            case .share(let export): return "share-\(export.id.uuidString)"
            }
        }
    }

    private var deleteExportBinding: Binding<Bool> {
        Binding(get: { exportToDelete != nil },
                set: { newValue in
                    if !newValue { exportToDelete = nil }
                })
    }

    var body: some View {
        NavigationView {
            ZStack {
                Color(.systemGroupedBackground).ignoresSafeArea()
                VStack(spacing: 0) {
                    Picker("文件类型", selection: $segment) {
                        Text("扫描文档（\(store.documents.count)）").tag(0)
                        Text("导出文件（\(store.exports.count)）").tag(1)
                    }
                    .pickerStyle(SegmentedPickerStyle())
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                    .padding(.bottom, 10)

                    ScrollView {
                        if segment == 0 {
                            documentsList
                        } else {
                            exportsList
                        }
                    }
                }
            }
            .navigationTitle("我的文件")
            .navigationBarTitleDisplayMode(.inline)
        }
        .navigationViewStyle(StackNavigationViewStyle())
        .sheet(item: $exportSheet) { action in
            switch action {
            case .preview(let export):
                FilePreviewView(url: store.absoluteURL(for: export.relativePath), title: export.name)
                    .environmentObject(store)
            case .share(let export):
                ShareSheet(items: [store.absoluteURL(for: export.relativePath)])
            }
        }
        .alert("删除导出文件？", isPresented: deleteExportBinding) {
            Button("取消", role: .cancel) {
                exportToDelete = nil
            }
            Button("删除", role: .destructive) {
                if let export = exportToDelete {
                    store.deleteExport(id: export.id)
                }
                exportToDelete = nil
            }
        } message: {
            if let export = exportToDelete {
                Text("将删除“\(export.name)”，此操作无法恢复。")
            }
        }
    }

    // MARK: - 扫描文档列表

    @ViewBuilder
    private var documentsList: some View {
        if store.documents.isEmpty {
            EmptyStateView(symbol: "doc.badge.plus",
                           title: "还没有扫描文档",
                           message: "前往“扫描”拍摄或导入图片，处理完成后文档会自动保存在这里。")
        } else {
            VStack(spacing: 10) {
                ForEach(store.documents) { doc in
                    NavigationLink(destination: DocumentDetailView(documentID: doc.id)) {
                        DocumentRowView(document: doc)
                            .padding(12)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Color(.secondarySystemGroupedBackground))
                            .cornerRadius(14)
                    }
                    .buttonStyle(PlainButtonStyle())
                }
            }
            .padding(16)
        }
    }

    // MARK: - 导出文件列表

    @ViewBuilder
    private var exportsList: some View {
        if store.exports.isEmpty {
            EmptyStateView(symbol: "tray",
                           title: "还没有导出文件",
                           message: "导出 PDF、使用 PDF 工具或格式转换后，生成的文件会保存在这里，可随时预览、分享或删除。")
        } else {
            VStack(spacing: 10) {
                ForEach(store.exports) { export in
                    exportRow(export)
                }
            }
            .padding(16)
        }
    }

    private func exportRow(_ export: ExportFile) -> some View {
        HStack(spacing: 12) {
            Button(action: { exportSheet = .preview(export) }) {
                HStack(spacing: 12) {
                    Image(systemName: export.kind.symbolName)
                        .font(.title3)
                        .foregroundColor(tint(for: export.kind))
                        .frame(width: 36, height: 36)
                        .background(tint(for: export.kind).opacity(0.13))
                        .cornerRadius(9)

                    VStack(alignment: .leading, spacing: 3) {
                        Text(export.name)
                            .font(.subheadline.weight(.medium))
                            .foregroundColor(.primary)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                        Text("\(export.kind.displayName) · \(export.byteSize.fileSizeText) · \(export.createdAt.shortDateTimeText)")
                            .font(.caption)
                            .foregroundColor(.secondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(BorderlessButtonStyle())

            Button(action: { exportSheet = .share(export) }) {
                Image(systemName: "square.and.arrow.up")
                    .font(.body)
                    .foregroundColor(.accentColor)
                    .frame(width: 34, height: 34)
                    .background(Color.accentColor.opacity(0.10))
                    .cornerRadius(9)
            }
            .buttonStyle(BorderlessButtonStyle())
            .accessibilityLabel("分享")

            Button(action: { exportToDelete = export }) {
                Image(systemName: "trash")
                    .font(.body)
                    .foregroundColor(.red)
                    .frame(width: 34, height: 34)
                    .background(Color.red.opacity(0.10))
                    .cornerRadius(9)
            }
            .buttonStyle(BorderlessButtonStyle())
            .accessibilityLabel("删除")
        }
        .padding(12)
        .background(Color(.secondarySystemGroupedBackground))
        .cornerRadius(14)
    }

    private func tint(for kind: ExportKind) -> Color {
        switch kind {
        case .pdf: return Color(red: 0.82, green: 0.24, blue: 0.30)
        case .docx: return Color(red: 0.16, green: 0.36, blue: 0.80)
        case .xlsx: return Color(red: 0.12, green: 0.56, blue: 0.32)
        case .image: return Color(red: 0.93, green: 0.55, blue: 0.12)
        case .text: return Color(red: 0.45, green: 0.45, blue: 0.50)
        }
    }
}
