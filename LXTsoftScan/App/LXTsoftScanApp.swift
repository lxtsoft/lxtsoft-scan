import SwiftUI

@main
struct LXTsoftScanApp: App {
    @StateObject private var store = DocumentStore()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(store)
                .onAppear {
                    store.cleanTemporaryFiles()
                }
        }
    }
}
