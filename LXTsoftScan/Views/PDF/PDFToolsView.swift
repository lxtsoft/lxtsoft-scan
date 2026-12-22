import SwiftUI
import UniformTypeIdentifiers

/// PDF 工具箱：图片转 PDF、合并、拆分、页面管理、压缩、密码保护与格式转换入口。
struct PDFToolsView: View {
    var body: some View {
        NavigationView {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    SectionCard(title: "PDF 处理") {
                        VStack(spacing: 12) {
                            NavigationLink(destination: ImagesToPDFView()) {
                                PDFToolRow(symbol: "photo.on.rectangle.angled",
                                           title: "图片转 PDF",
                                           subtitle: "多张图片按纸张排版生成 PDF",
                                           tint: Color(red: 0.11, green: 0.42, blue: 0.94))
                            }
                            .buttonStyle(PlainButtonStyle())

                            Divider()

                            NavigationLink(destination: MergePDFView()) {
                                PDFToolRow(symbol: "doc.on.doc.fill",
                                           title: "合并 PDF",
                                           subtitle: "将多个 PDF 按顺序合并为一个",
                                           tint: Color(red: 0.15, green: 0.62, blue: 0.42))
                            }
                            .buttonStyle(PlainButtonStyle())

                            Divider()

                            NavigationLink(destination: SplitPDFView()) {
                                PDFToolRow(symbol: "scissors",
                                           title: "拆分 PDF",
                                           subtitle: "每页独立拆分，或按页码范围拆分",
                                           tint: Color(red: 0.93, green: 0.55, blue: 0.12))
                            }
                            .buttonStyle(PlainButtonStyle())

                            Divider()

                            NavigationLink(destination: OrganizePDFView()) {
                                PDFToolRow(symbol: "square.grid.2x2.fill",
                                           title: "页面管理",
                                           subtitle: "调整顺序、旋转或删除页面",
                                           tint: Color(red: 0.55, green: 0.32, blue: 0.88))
                            }
                            .buttonStyle(PlainButtonStyle())

                            Divider()

                            NavigationLink(destination: CompressPDFView()) {
                                PDFToolRow(symbol: "arrow.down.right.and.arrow.up.left",
                                           title: "压缩 PDF",
                                           subtitle: "降采样重编码，减小文件体积",
                                           tint: Color(red: 0.10, green: 0.55, blue: 0.62))
                            }
                            .buttonStyle(PlainButtonStyle())

                            Divider()

                            NavigationLink(destination: ProtectPDFView()) {
                                PDFToolRow(symbol: "lock.doc.fill",
                                           title: "PDF 密码保护",
                                           subtitle: "为 PDF 设置打开密码",
                                           tint: Color(red: 0.82, green: 0.24, blue: 0.30))
                            }
                            .buttonStyle(PlainButtonStyle())
                        }
                    }

                    SectionCard(title: "格式转换") {
                        NavigationLink(destination: ConvertView()) {
                            PDFToolRow(symbol: "arrow.triangle.2.circlepath",
                                       title: "PDF ⇄ Word / Excel",
                                       subtitle: "PDF 转可编辑 DOCX / XLSX，Office 转 PDF",
                                       tint: Color(red: 0.55, green: 0.32, blue: 0.88))
                        }
                        .buttonStyle(PlainButtonStyle())
                    }

                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: "lock.shield.fill")
                            .foregroundColor(Color(red: 0.15, green: 0.62, blue: 0.42))
                        Text("所有 PDF 处理均在本机离线完成，文件不会上传到任何服务器。处理结果会保存到“我的文件 → 导出文件”。")
                            .font(.caption)
                            .foregroundColor(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color(.secondarySystemGroupedBackground))
                    .cornerRadius(14)
                }
                .padding(16)
            }
            .background(Color(.systemGroupedBackground).ignoresSafeArea())
            .navigationTitle("PDF 工具箱")
            .navigationBarTitleDisplayMode(.inline)
        }
        .navigationViewStyle(StackNavigationViewStyle())
    }
}

struct PDFToolRow: View {
    let symbol: String
    let title: String
    let subtitle: String
    let tint: Color

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 17, weight: .semibold))
                .foregroundColor(tint)
                .frame(width: 38, height: 38)
                .background(tint.opacity(0.14))
                .cornerRadius(10)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(.primary)
                Text(subtitle)
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 4)
            Image(systemName: "chevron.right")
                .font(.caption.weight(.semibold))
                .foregroundColor(.secondary.opacity(0.6))
        }
        .contentShape(Rectangle())
    }
}

// MARK: - 已导入的本地 PDF 描述

struct LocalPDFFile: Identifiable, Equatable {
    let id = UUID()
    let url: URL
    let name: String
    let pageCount: Int
    let byteSize: Int64
}

enum PDFImportHelper {
    /// 将文件选择器返回的外部 URL 复制进沙盒，并读取页数与大小。
    static func importPDF(from externalURL: URL, store: DocumentStore) throws -> LocalPDFFile {
        let originalName = externalURL.lastPathComponent
        let local = try store.importExternalFile(from: externalURL)
        let count = PDFService.pageCount(of: local)
        guard count > 0 else {
            try? FileManager.default.removeItem(at: local)
            throw PDFServiceError.invalidPDF
        }
        let size = PDFService.fileSize(of: local)
        let displayName = originalName.isEmpty ? local.lastPathComponent : originalName
        return LocalPDFFile(url: local, name: displayName, pageCount: count, byteSize: size)
    }

    static func baseName(_ name: String) -> String {
        let base = (name as NSString).deletingPathExtension
        return base.isEmpty ? "PDF" : base
    }

    static func timestampText() -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "yyyy-MM-dd_HH.mm.ss"
        return formatter.string(from: Date())
    }

    static func formattedSize(_ bytes: Int64) -> String {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        formatter.allowedUnits = [.useKB, .useMB, .useGB]
        return formatter.string(fromByteCount: bytes)
    }
}

// MARK: - 多文件导出结果页

struct ExportsResultSheet: View {
    @EnvironmentObject private var store: DocumentStore
    let title: String
    let exports: [ExportFile]
    var onDone: () -> Void

    @State private var previewExport: ExportFile?
    @State private var shareExport: ExportFile?

    var body: some View {
        NavigationView {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text("已生成 \(exports.count) 个文件，并保存到“我的文件 → 导出文件”。")
                        .font(.footnote)
                        .foregroundColor(.secondary)
                    ForEach(exports) { export in
                        HStack(spacing: 12) {
                            Image(systemName: export.kind.symbolName)
                                .font(.title3)
                                .foregroundColor(.accentColor)
                                .frame(width: 30)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(export.name)
                                    .font(.subheadline.weight(.medium))
                                    .lineLimit(2)
                                Text("\(export.kind.displayName) · \(export.byteSize.fileSizeText)")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                            Spacer(minLength: 4)
                            Button(action: { previewExport = export }) {
                                Image(systemName: "eye")
                                    .font(.body)
                                    .padding(6)
                            }
                            .buttonStyle(BorderlessButtonStyle())
                            .accessibilityLabel("预览")

                            Button(action: { shareExport = export }) {
                                Image(systemName: "square.and.arrow.up")
                                    .font(.body)
                                    .padding(6)
                            }
                            .buttonStyle(BorderlessButtonStyle())
                            .accessibilityLabel("分享")
                        }
                        .padding(12)
                        .background(Color(.secondarySystemGroupedBackground))
                        .cornerRadius(12)
                    }
                }
                .padding(16)
            }
            .background(Color(.systemGroupedBackground).ignoresSafeArea())
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("完成") { onDone() }
                        .font(.body.weight(.semibold))
                }
            }
        }
        .navigationViewStyle(StackNavigationViewStyle())
        .sheet(item: $previewExport) { export in
            FilePreviewView(url: store.absoluteURL(for: export.relativePath), title: export.name)
                .environmentObject(store)
        }
        .sheet(item: $shareExport) { export in
            ShareSheet(items: [store.absoluteURL(for: export.relativePath)])
        }
    }
}

// MARK: - 选中的 PDF 文件信息卡片

struct SelectedPDFCard: View {
    let file: LocalPDFFile
    var onRemove: (() -> Void)?

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "doc.fill")
                .font(.title2)
                .foregroundColor(.red)
                .frame(width: 36)
            VStack(alignment: .leading, spacing: 3) {
                Text(file.name)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(2)
                Text("\(file.pageCount) 页 · \(file.byteSize.fileSizeText)")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            Spacer(minLength: 4)
            if let onRemove = onRemove {
                Button(action: onRemove) {
                    Image(systemName: "xmark.circle.fill")
                        .font(.title3)
                        .foregroundColor(.secondary.opacity(0.7))
                }
                .buttonStyle(BorderlessButtonStyle())
                .accessibilityLabel("移除文件")
            }
        }
        .padding(12)
        .background(Color(.secondarySystemGroupedBackground))
        .cornerRadius(14)
    }
}

// MARK: - 选择 PDF 的通用按钮

struct PickPDFButton: View {
    var title: String = "选择 PDF 文件"
    var symbol: String = "folder.fill"
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
                .font(.body.weight(.semibold))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
                .background(Color.accentColor)
                .foregroundColor(.white)
                .cornerRadius(13)
        }
    }
}

// MARK: - 主操作按钮样式

struct PrimaryActionButton: View {
    let title: String
    var symbol: String? = nil
    var isLoading: Bool = false
    var disabled: Bool = false
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if isLoading {
                    ProgressView().progressViewStyle(CircularProgressViewStyle(tint: .white))
                } else if let symbol = symbol {
                    Image(systemName: symbol)
                }
                Text(title)
                    .font(.body.weight(.semibold))
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 14)
            .background(disabled ? Color.accentColor.opacity(0.45) : Color.accentColor)
            .foregroundColor(.white)
            .cornerRadius(13)
        }
        .disabled(disabled || isLoading)
    }
}
