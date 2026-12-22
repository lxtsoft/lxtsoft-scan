import SwiftUI

// MARK: - 打印排版选项（纸张 / 方向 / 适配 / 边距 / 质量）

struct PrintLayoutEditor: View {
    @Binding var layout: PrintLayout
    var showsQuality: Bool = true

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 6) {
                Text("纸张尺寸").font(.subheadline).foregroundColor(.secondary)
                Picker("纸张尺寸", selection: $layout.paper) {
                    ForEach(PaperSize.allCases) { paper in
                        Text(paper.displayName).tag(paper)
                    }
                }
                .pickerStyle(MenuPickerStyle())
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color(.tertiarySystemGroupedBackground))
                .cornerRadius(10)
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("页面方向").font(.subheadline).foregroundColor(.secondary)
                Picker("页面方向", selection: $layout.orientation) {
                    ForEach(PageOrientation.allCases) { orientation in
                        Text(orientation.displayName).tag(orientation)
                    }
                }
                .pickerStyle(SegmentedPickerStyle())
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("缩放方式").font(.subheadline).foregroundColor(.secondary)
                Picker("缩放方式", selection: $layout.fitMode) {
                    ForEach(PageFitMode.allCases) { mode in
                        Text(mode.displayName).tag(mode)
                    }
                }
                .pickerStyle(SegmentedPickerStyle())
                Text(layout.fitMode == .fit
                     ? "完整显示整页内容，不裁切，可能出现留白。"
                     : "铺满整页，超出页面的边缘会被裁切。")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }

            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text("页边距").font(.subheadline).foregroundColor(.secondary)
                    Spacer()
                    Text("\(Int(layout.margin)) pt").font(.caption.monospacedDigit()).foregroundColor(.secondary)
                }
                Slider(value: $layout.margin, in: 0...64, step: 2)
            }

            if showsQuality {
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("图像质量").font(.subheadline).foregroundColor(.secondary)
                        Spacer()
                        Text("\(Int((layout.jpegQuality * 100).rounded()))%")
                            .font(.caption.monospacedDigit())
                            .foregroundColor(.secondary)
                    }
                    Slider(value: $layout.jpegQuality, in: 0.5...1.0, step: 0.02)
                }
            }
        }
    }
}

// MARK: - 导出结果页

struct ExportResultView: View {
    @EnvironmentObject private var store: DocumentStore
    let export: ExportFile
    var onDone: () -> Void

    @State private var showPreview = false
    @State private var showShare = false

    private var fileURL: URL {
        store.absoluteURL(for: export.relativePath)
    }

    var body: some View {
        NavigationView {
            VStack(spacing: 20) {
                Spacer()
                ZStack {
                    Circle()
                        .fill(Color.green.opacity(0.14))
                        .frame(width: 86, height: 86)
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 54))
                        .foregroundColor(.green)
                }
                Text("已保存到“我的文件”")
                    .font(.headline)
                VStack(spacing: 4) {
                    Text(export.name)
                        .font(.subheadline)
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                    Text("\(export.kind.displayName) · \(export.byteSize.fileSizeText)")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                .padding(.horizontal, 32)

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
                            .background(Color(.tertiarySystemFill))
                            .foregroundColor(.primary)
                            .cornerRadius(12)
                    }
                }
                .padding(.horizontal, 24)
                Spacer()
            }
            .background(Color(.systemGroupedBackground).ignoresSafeArea())
            .navigationTitle("导出完成")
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

// MARK: - 按文档导出 PDF 的设置页

struct ExportPDFSheet: View {
    @EnvironmentObject private var store: DocumentStore
    let documentID: UUID
    @Environment(\.dismiss) private var dismiss

    @State private var layout = PrintLayout()
    @State private var isExporting = false
    @State private var errorMessage: String?
    @State private var resultExport: ExportFile?

    private var document: ScanDocument? {
        store.document(withID: documentID)
    }

    var body: some View {
        NavigationView {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if let message = errorMessage {
                        ErrorBanner(message: message)
                    }

                    if let doc = document {
                        SectionCard(title: "导出内容") {
                            HStack(spacing: 10) {
                                Image(systemName: "doc.richtext")
                                    .font(.title3)
                                    .foregroundColor(.accentColor)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(doc.name).font(.subheadline.weight(.semibold)).lineLimit(1)
                                    Text("共 \(doc.pages.count) 页 · 每页使用当前增强结果")
                                        .font(.caption)
                                        .foregroundColor(.secondary)
                                }
                                Spacer()
                            }
                        }
                    }

                    SectionCard(title: "打印与排版") {
                        PrintLayoutEditor(layout: $layout)
                    }

                    VStack(spacing: 8) {
                        Button(action: { exportPDF() }) {
                            HStack(spacing: 8) {
                                if isExporting {
                                    ProgressView().progressViewStyle(CircularProgressViewStyle(tint: .white))
                                } else {
                                    Image(systemName: "arrow.down.doc.fill")
                                }
                                Text(isExporting ? "正在生成 PDF…" : "导出 PDF")
                                    .font(.body.weight(.semibold))
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                            .background(Color.accentColor)
                            .foregroundColor(.white)
                            .cornerRadius(13)
                        }
                        .disabled(isExporting || (document?.pages.isEmpty ?? true))
                    }

                    Text("导出文件会保存到“我的文件 → 导出文件”，原文档与原始图片保持不变。")
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .frame(maxWidth: .infinity, alignment: .center)
                        .multilineTextAlignment(.center)
                }
                .padding(16)
            }
            .background(Color(.systemGroupedBackground).ignoresSafeArea())
            .navigationTitle("导出 PDF")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("取消") { dismiss() }
                }
            }
            .loadingOverlay(isExporting, title: "正在增强并排版 PDF…")
        }
        .navigationViewStyle(StackNavigationViewStyle())
        .sheet(item: $resultExport) { export in
            ExportResultView(export: export) {
                dismiss()
            }
            .environmentObject(store)
        }
    }

    private func exportPDF() {
        guard let doc = document, !doc.pages.isEmpty else {
            errorMessage = "文档中没有可导出的页面。"
            return
        }
        errorMessage = nil
        isExporting = true
        let currentLayout = layout
        let storeRef = store
        let tempURL = store.makeTemporaryURL(name: doc.name, ext: "pdf")
        let docSnapshot = doc
        BackgroundRunner.run({
            try PageImageService.exportPDF(document: docSnapshot, layout: currentLayout, store: storeRef, to: tempURL)
        }, completion: { result in
            switch result {
            case .success(let url):
                let export = storeRef.addExport(from: url, name: doc.name + ".pdf", kind: .pdf)
                try? FileManager.default.removeItem(at: url)
                isExporting = false
                if let export = export {
                    resultExport = export
                } else {
                    errorMessage = "保存导出文件失败，请检查存储空间。"
                }
            case .failure(let error):
                isExporting = false
                errorMessage = error.localizedDescription
            }
        })
    }
}
