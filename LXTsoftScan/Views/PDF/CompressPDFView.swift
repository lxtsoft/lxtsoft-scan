import SwiftUI
import UniformTypeIdentifiers

/// PDF 压缩：通过降采样与 JPEG 重编码减小文件体积。
struct CompressPDFView: View {
    @EnvironmentObject private var store: DocumentStore

    @State private var file: LocalPDFFile?
    @State private var quality: PDFCompressionQuality = .medium
    @State private var showImporter = false
    @State private var isWorking = false
    @State private var errorMessage: String?
    @State private var outcome: CompressionOutcome?
    @State private var showPreview = false
    @State private var showShare = false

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
                            outcome = nil
                            errorMessage = nil
                        }

                        SectionCard(title: "压缩质量") {
                            VStack(alignment: .leading, spacing: 10) {
                                ForEach(PDFCompressionQuality.allCases) { option in
                                    Button(action: {
                                        quality = option
                                        outcome = nil
                                    }) {
                                        HStack(alignment: .top, spacing: 10) {
                                            Image(systemName: quality == option ? "largecircle.fill.circle" : "circle")
                                                .foregroundColor(quality == option ? .accentColor : .secondary)
                                                .font(.body)
                                            VStack(alignment: .leading, spacing: 2) {
                                                Text(option.displayName)
                                                    .font(.subheadline.weight(.medium))
                                                    .foregroundColor(.primary)
                                                Text(description(for: option))
                                                    .font(.caption)
                                                    .foregroundColor(.secondary)
                                                    .fixedSize(horizontal: false, vertical: true)
                                            }
                                            Spacer(minLength: 0)
                                        }
                                        .padding(10)
                                        .background(quality == option
                                                    ? Color.accentColor.opacity(0.08)
                                                    : Color(.tertiarySystemGroupedBackground))
                                        .cornerRadius(10)
                                    }
                                    .buttonStyle(PlainButtonStyle())
                                }

                                Text("压缩会重新渲染每一页并重新编码图片，因此压缩后的文字将无法选中或搜索，也不支持表单与链接。请保留原始 PDF 以便后续编辑。")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }

                        if let outcome = outcome {
                            resultCard(outcome)
                        }

                        VStack(spacing: 8) {
                            PrimaryActionButton(title: isWorking ? "正在压缩…" : "开始压缩",
                                                symbol: "arrow.down.right.and.arrow.up.left",
                                                isLoading: isWorking) {
                                compress()
                            }
                            Text("压缩结果会保存到“我的文件 → 导出文件”，原始 PDF 不会被修改。")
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
                            Image(systemName: "arrow.down.right.and.arrow.up.left")
                                .font(.system(size: 44))
                                .foregroundColor(.accentColor)
                            Text("选择要压缩的 PDF")
                                .font(.headline)
                            Text("通过降低渲染分辨率并重新编码图片来减小 PDF 体积，提供小体积、均衡、高画质三档。")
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
            .loadingOverlay(isWorking, title: "正在压缩 PDF…")
        }
        .navigationTitle("压缩 PDF")
        .navigationBarTitleDisplayMode(.inline)
        .fileImporter(isPresented: $showImporter,
                      allowedContentTypes: [.pdf],
                      allowsMultipleSelection: false) { result in
            handleImport(result)
        }
        .sheet(isPresented: $showPreview) {
            if let outcome = outcome {
                FilePreviewView(url: store.absoluteURL(for: outcome.export.relativePath),
                                title: outcome.export.name)
                    .environmentObject(store)
            }
        }
        .sheet(isPresented: $showShare) {
            if let outcome = outcome {
                ShareSheet(items: [store.absoluteURL(for: outcome.export.relativePath)])
            }
        }
    }

    // MARK: - 结果卡片

    private func resultCard(_ outcome: CompressionOutcome) -> some View {
        SectionCard(title: "压缩结果") {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundColor(.green)
                    Text(outcome.after < outcome.before ? "压缩完成" : "处理完成")
                        .font(.subheadline.weight(.semibold))
                }

                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("压缩前").font(.caption).foregroundColor(.secondary)
                        Text(outcome.before.fileSizeText)
                            .font(.subheadline.weight(.semibold))
                            .foregroundColor(.secondary)
                    }
                    Image(systemName: "arrow.right")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("压缩后").font(.caption).foregroundColor(.secondary)
                        Text(outcome.after.fileSizeText)
                            .font(.subheadline.weight(.bold))
                            .foregroundColor(.accentColor)
                    }
                    Spacer()
                    if outcome.before > 0 {
                        Text(savedText(before: outcome.before, after: outcome.after))
                            .font(.footnote.weight(.semibold))
                            .foregroundColor(outcome.after < outcome.before ? .green : .orange)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 5)
                            .background((outcome.after < outcome.before ? Color.green : Color.orange).opacity(0.12))
                            .cornerRadius(8)
                    }
                }

                if outcome.after >= outcome.before {
                    Text("该文件本身已高度压缩，当前档位未能进一步减小体积。可尝试“小体积”档位，或保留原文件。")
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Text(outcome.export.name)
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .lineLimit(2)

                HStack(spacing: 10) {
                    Button(action: { showPreview = true }) {
                        Label("预览", systemImage: "eye")
                            .font(.subheadline.weight(.medium))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                            .background(Color(.tertiarySystemFill))
                            .cornerRadius(10)
                    }
                    Button(action: { showShare = true }) {
                        Label("分享", systemImage: "square.and.arrow.up")
                            .font(.subheadline.weight(.medium))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                            .background(Color(.tertiarySystemFill))
                            .cornerRadius(10)
                    }
                }
            }
        }
    }

    private func savedText(before: Int64, after: Int64) -> String {
        if before <= 0 { return "" }
        let ratio = (1.0 - Double(after) / Double(before)) * 100.0
        if ratio >= 0 {
            return String(format: "减少 %.0f%%", ratio)
        } else {
            return String(format: "增加 %.0f%%", -ratio)
        }
    }

    private func description(for option: PDFCompressionQuality) -> String {
        switch option {
        case .low:
            return "低分辨率 + 较低 JPEG 质量，体积最小，适合屏幕阅读与即时通讯发送。"
        case .medium:
            return "中等分辨率 + 均衡 JPEG 质量，适合大多数文档归档与分享。"
        case .high:
            return "较高分辨率 + 较高 JPEG 质量，接近打印品质，体积减少幅度相对较小。"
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
            outcome = nil
            do {
                file = try PDFImportHelper.importPDF(from: url, store: store)
            } catch {
                errorMessage = (error as? LocalizedError)?.errorDescription
                    ?? "无法读取该 PDF 文件，文件可能已加密或已损坏。"
            }
        }
    }

    private func compress() {
        guard let file = file else { return }
        errorMessage = nil
        outcome = nil
        isWorking = true
        let sourceURL = file.url
        let selectedQuality = quality
        let baseName = PDFImportHelper.baseName(file.name)
        let tempURL = store.makeTemporaryURL(name: baseName + "_压缩", ext: "pdf")
        let storeRef = store

        BackgroundRunner.run({
            try PDFService.compress(url: sourceURL, quality: selectedQuality, to: tempURL)
        }, completion: { result in
            self.isWorking = false
            switch result {
            case .success(let sizes):
                let export = storeRef.addExport(from: tempURL, name: baseName + "_压缩.pdf", kind: .pdf)
                try? FileManager.default.removeItem(at: tempURL)
                if let export = export {
                    self.outcome = CompressionOutcome(export: export, before: sizes.before, after: sizes.after)
                } else {
                    self.errorMessage = "保存导出文件失败，请检查设备存储空间。"
                }
            case .failure(let error):
                self.errorMessage = error.localizedDescription
            }
        })
    }
}

private struct CompressionOutcome: Identifiable {
    let id = UUID()
    let export: ExportFile
    let before: Int64
    let after: Int64
}
