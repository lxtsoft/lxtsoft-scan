import SwiftUI
import UniformTypeIdentifiers

/// PDF 密码保护：为 PDF 设置打开密码（用户密码）与可选的所有者密码。
struct ProtectPDFView: View {
    @EnvironmentObject private var store: DocumentStore

    @State private var file: LocalPDFFile?
    @State private var userPassword = ""
    @State private var ownerPassword = ""
    @State private var showImporter = false
    @State private var isWorking = false
    @State private var errorMessage: String?
    @State private var resultExport: ExportFile?

    private var trimmedUserPassword: String {
        userPassword.trimmingCharacters(in: .whitespacesAndNewlines)
    }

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
                            errorMessage = nil
                        }

                        SectionCard(title: "设置密码") {
                            VStack(alignment: .leading, spacing: 14) {
                                VStack(alignment: .leading, spacing: 6) {
                                    Text("打开密码（必填）")
                                        .font(.subheadline)
                                        .foregroundColor(.secondary)
                                    SecureField("打开 PDF 时需要输入的密码", text: $userPassword)
                                        .textFieldStyle(RoundedBorderTextFieldStyle())
                                        .autocapitalization(.none)
                                        .disableAutocorrection(true)
                                    Text("建议使用至少 6 位、包含字母与数字的密码。")
                                        .font(.caption)
                                        .foregroundColor(.secondary)
                                }

                                VStack(alignment: .leading, spacing: 6) {
                                    Text("所有者密码（可选）")
                                        .font(.subheadline)
                                        .foregroundColor(.secondary)
                                    SecureField("留空则与打开密码相同", text: $ownerPassword)
                                        .textFieldStyle(RoundedBorderTextFieldStyle())
                                        .autocapitalization(.none)
                                        .disableAutocorrection(true)
                                    Text("所有者密码用于限制打印、复制等权限，具体限制行为取决于阅读器实现。")
                                        .font(.caption)
                                        .foregroundColor(.secondary)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                            }
                        }

                        VStack(spacing: 8) {
                            PrimaryActionButton(title: isWorking ? "正在加密…" : "加密并保存",
                                                symbol: "lock.doc.fill",
                                                isLoading: isWorking,
                                                disabled: trimmedUserPassword.isEmpty) {
                                encrypt()
                            }
                            if trimmedUserPassword.isEmpty {
                                Text("请输入打开密码后再加密。")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                                    .frame(maxWidth: .infinity, alignment: .center)
                            } else {
                                Text("加密后的 PDF 会保存到“我的文件 → 导出文件”，原始 PDF 不会被修改。")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                                    .frame(maxWidth: .infinity, alignment: .center)
                                    .multilineTextAlignment(.center)
                            }
                        }

                        HStack(alignment: .top, spacing: 8) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .foregroundColor(.orange)
                                .font(.footnote)
                            Text("请务必牢记密码：本应用不会保存或上传你的密码，忘记密码后无法从加密文件中恢复。加密采用系统 PDFKit 标准加密，若在第三方阅读器中无法打开，可尝试使用系统“文件”或 PDFKit 预览。")
                                .font(.caption)
                                .foregroundColor(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(12)
                        .background(Color.orange.opacity(0.1))
                        .cornerRadius(12)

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
                            Image(systemName: "lock.doc.fill")
                                .font(.system(size: 44))
                                .foregroundColor(.accentColor)
                            Text("选择要加密的 PDF")
                                .font(.headline)
                            Text("为 PDF 设置打开密码，保护隐私文件不被他人直接查看。加密全程在本机离线完成。")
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
            .loadingOverlay(isWorking, title: "正在加密 PDF…")
        }
        .navigationTitle("PDF 密码保护")
        .navigationBarTitleDisplayMode(.inline)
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

    private func handleImport(_ result: Result<[URL], Error>) {
        switch result {
        case .failure(let error):
            errorMessage = "选择文件失败：\(error.localizedDescription)"
        case .success(let urls):
            guard let url = urls.first else { return }
            errorMessage = nil
            do {
                file = try PDFImportHelper.importPDF(from: url, store: store)
            } catch {
                errorMessage = (error as? LocalizedError)?.errorDescription
                    ?? "无法读取该 PDF 文件，文件可能已加密或已损坏。"
            }
        }
    }

    private func encrypt() {
        guard let file = file else { return }
        let user = trimmedUserPassword
        guard !user.isEmpty else {
            errorMessage = "请输入打开密码。"
            return
        }
        let owner = ownerPassword.trimmingCharacters(in: .whitespacesAndNewlines)
        errorMessage = nil
        isWorking = true
        let sourceURL = file.url
        let baseName = PDFImportHelper.baseName(file.name)
        let tempURL = store.makeTemporaryURL(name: baseName + "_加密", ext: "pdf")
        let storeRef = store

        BackgroundRunner.run({
            try PDFService.encrypt(url: sourceURL, userPassword: user, ownerPassword: owner, to: tempURL)
        }, completion: { result in
            self.isWorking = false
            switch result {
            case .success(let url):
                let export = storeRef.addExport(from: url, name: baseName + "_加密.pdf", kind: .pdf)
                try? FileManager.default.removeItem(at: url)
                if let export = export {
                    self.userPassword = ""
                    self.ownerPassword = ""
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
