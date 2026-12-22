import SwiftUI

struct HomeView: View {
    @EnvironmentObject private var store: DocumentStore
    @Binding var selectedTab: AppTab

    private let columns = [
        GridItem(.flexible(), spacing: 12),
        GridItem(.flexible(), spacing: 12)
    ]

    var body: some View {
        NavigationView {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    heroCard

                    SectionCard(title: "快捷入口") {
                        LazyVGrid(columns: columns, spacing: 12) {
                            Button(action: { selectedTab = .scan }) {
                                QuickActionTile(symbol: "camera.viewfinder",
                                                title: "文件扫描",
                                                subtitle: "拍照 / 相册导入",
                                                tint: Color(red: 0.11, green: 0.42, blue: 0.94))
                            }
                            .buttonStyle(PlainButtonStyle())

                            Button(action: { selectedTab = .printEnhance }) {
                                QuickActionTile(symbol: "printer.fill",
                                                title: "一键打印增强",
                                                subtitle: "批量增强并排版 PDF",
                                                tint: Color(red: 0.93, green: 0.36, blue: 0.16))
                            }
                            .buttonStyle(PlainButtonStyle())

                            Button(action: { selectedTab = .pdfTools }) {
                                QuickActionTile(symbol: "doc.on.doc.fill",
                                                title: "PDF 工具箱",
                                                subtitle: "合并 / 拆分 / 压缩",
                                                tint: Color(red: 0.15, green: 0.62, blue: 0.42))
                            }
                            .buttonStyle(PlainButtonStyle())

                            NavigationLink(destination: ConvertView()) {
                                QuickActionTile(symbol: "arrow.triangle.2.circlepath",
                                                title: "格式转换",
                                                subtitle: "PDF ⇄ Word / Excel",
                                                tint: Color(red: 0.55, green: 0.32, blue: 0.88))
                            }
                            .buttonStyle(PlainButtonStyle())
                        }
                    }

                    recentSection

                    privacyCard
                }
                .padding(16)
            }
            .background(Color(.systemGroupedBackground).ignoresSafeArea())
            .navigationTitle("LXTsoft全能扫描")
            .navigationBarTitleDisplayMode(.inline)
        }
        .navigationViewStyle(StackNavigationViewStyle())
    }

    // MARK: - 顶部卡片

    private var heroCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "doc.viewfinder.fill")
                    .font(.title2)
                Text("扫描，清晰如原件")
                    .font(.title3.weight(.bold))
            }
            .foregroundColor(.white)

            Text("智能边缘检测、透视矫正、阴影去除与离线 OCR，全部在本机完成。")
                .font(.footnote)
                .foregroundColor(.white.opacity(0.9))
                .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 8) {
                heroTag("离线处理")
                heroTag("原图不覆盖")
                heroTag("可编辑转换")
            }
            .padding(.top, 2)
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            LinearGradient(colors: [Color(red: 0.08, green: 0.30, blue: 0.80),
                                    Color(red: 0.16, green: 0.52, blue: 0.96)],
                           startPoint: .topLeading,
                           endPoint: .bottomTrailing)
        )
        .cornerRadius(18)
    }

    private func heroTag(_ text: String) -> some View {
        Text(text)
            .font(.caption2.weight(.medium))
            .foregroundColor(.white)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(Color.white.opacity(0.18))
            .cornerRadius(8)
    }

    // MARK: - 最近文档

    private var recentSection: some View {
        SectionCard(title: "最近文档") {
            if store.documents.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "doc.badge.plus")
                        .font(.system(size: 30))
                        .foregroundColor(.secondary)
                    Text("还没有扫描文档")
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                    Button("开始第一次扫描") { selectedTab = .scan }
                        .font(.footnote.weight(.semibold))
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 16)
            } else {
                VStack(spacing: 10) {
                    ForEach(Array(store.documents.prefix(4))) { doc in
                        NavigationLink(destination: DocumentDetailView(documentID: doc.id)) {
                            DocumentRowView(document: doc)
                        }
                        .buttonStyle(PlainButtonStyle())
                        if doc.id != store.documents.prefix(4).last?.id {
                            Divider()
                        }
                    }
                    if store.documents.count > 4 {
                        Button("查看全部 \(store.documents.count) 个文档") {
                            selectedTab = .files
                        }
                        .font(.footnote.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.top, 4)
                    }
                }
            }
        }
    }

    private var privacyCard: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "lock.shield.fill")
                .foregroundColor(Color(red: 0.15, green: 0.62, blue: 0.42))
            VStack(alignment: .leading, spacing: 3) {
                Text("隐私优先")
                    .font(.footnote.weight(.semibold))
                Text("扫描、增强、OCR、PDF 与 Office 转换全部在本机离线运行，不上传任何文件，不收集个人信息。")
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground))
        .cornerRadius(14)
    }
}

private struct QuickActionTile: View {
    let symbol: String
    let title: String
    let subtitle: String
    let tint: Color

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: symbol)
                .font(.system(size: 16, weight: .semibold))
                .foregroundColor(tint)
                .frame(width: 34, height: 34)
                .background(tint.opacity(0.14))
                .cornerRadius(9)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                Text(subtitle)
                    .font(.caption2)
                    .foregroundColor(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            Spacer(minLength: 0)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.tertiarySystemGroupedBackground))
        .cornerRadius(11)
    }
}
