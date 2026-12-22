import SwiftUI

enum AppTab: Hashable {
    case home
    case scan
    case printEnhance
    case pdfTools
    case files
}

struct RootView: View {
    @EnvironmentObject private var store: DocumentStore
    @State private var selectedTab: AppTab = .home

    var body: some View {
        TabView(selection: $selectedTab) {
            HomeView(selectedTab: $selectedTab)
                .tabItem {
                    Label("首页", systemImage: "house.fill")
                }
                .tag(AppTab.home)

            ScanTabView()
                .tabItem {
                    Label("文件扫描", systemImage: "doc.viewfinder")
                }
                .tag(AppTab.scan)

            PrintEnhanceView()
                .tabItem {
                    Label("打印增强", systemImage: "printer.fill")
                }
                .tag(AppTab.printEnhance)

            PDFToolsView()
                .tabItem {
                    Label("PDF工具", systemImage: "doc.on.doc.fill")
                }
                .tag(AppTab.pdfTools)

            FilesView()
                .tabItem {
                    Label("我的文件", systemImage: "folder.fill")
                }
                .tag(AppTab.files)
        }
        .accentColor(Color(red: 0.11, green: 0.42, blue: 0.94))
    }
}
