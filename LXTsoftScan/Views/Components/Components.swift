import SwiftUI
import UIKit
import PhotosUI
import PDFKit
import QuickLook
import VisionKit
import UniformTypeIdentifiers

// MARK: - 通用类型

extension UTType {
    static var docx: UTType { UTType(filenameExtension: "docx") ?? .data }
    static var xlsx: UTType { UTType(filenameExtension: "xlsx") ?? .data }
}

extension Int64 {
    var fileSizeText: String {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        formatter.allowedUnits = [.useKB, .useMB, .useGB]
        return formatter.string(fromByteCount: self)
    }
}

extension Date {
    var shortDateTimeText: String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "yyyy-MM-dd HH:mm"
        return formatter.string(from: self)
    }
}

// MARK: - 相册多选（PHPicker，无需相册写入权限）

struct PhotoPicker: UIViewControllerRepresentable {
    @Binding var isPresented: Bool
    var selectionLimit: Int = 0
    var onPick: ([UIImage]) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeUIViewController(context: Context) -> PHPickerViewController {
        var configuration = PHPickerConfiguration()
        configuration.filter = .images
        configuration.selectionLimit = selectionLimit
        let controller = PHPickerViewController(configuration: configuration)
        controller.delegate = context.coordinator
        return controller
    }

    func updateUIViewController(_ uiViewController: PHPickerViewController, context: Context) {}

    final class Coordinator: NSObject, PHPickerViewControllerDelegate {
        private let parent: PhotoPicker

        init(_ parent: PhotoPicker) {
            self.parent = parent
        }

        func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
            let onPick = parent.onPick
            let dismiss = parent.$isPresented
            DispatchQueue.main.async {
                dismiss.wrappedValue = false
            }
            guard !results.isEmpty else { return }

            let group = DispatchGroup()
            let lock = NSLock()
            var ordered = [UIImage?](repeating: nil, count: results.count)

            for (index, result) in results.enumerated() {
                let provider = result.itemProvider
                guard provider.canLoadObject(ofClass: UIImage.self) else { continue }
                group.enter()
                provider.loadObject(ofClass: UIImage.self) { object, _ in
                    let image = object as? UIImage
                    lock.lock()
                    ordered[index] = image
                    lock.unlock()
                    group.leave()
                }
            }
            group.notify(queue: .main) {
                let images = ordered.compactMap { $0 }
                if !images.isEmpty {
                    onPick(images)
                }
            }
        }
    }
}

// MARK: - 系统文档扫描仪（自动检测边缘）

struct DocumentCameraView: UIViewControllerRepresentable {
    var onFinish: ([UIImage]) -> Void
    var onCancel: () -> Void

    static var isCameraAvailable: Bool {
        UIImagePickerController.isSourceTypeAvailable(.camera)
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeUIViewController(context: Context) -> VNDocumentCameraViewController {
        let controller = VNDocumentCameraViewController()
        controller.delegate = context.coordinator
        return controller
    }

    func updateUIViewController(_ uiViewController: VNDocumentCameraViewController, context: Context) {}

    final class Coordinator: NSObject, VNDocumentCameraViewControllerDelegate {
        private let parent: DocumentCameraView

        init(_ parent: DocumentCameraView) {
            self.parent = parent
        }

        func documentCameraViewController(_ controller: VNDocumentCameraViewController,
                                         didFinishWith scan: VNDocumentCameraScan) {
            var images: [UIImage] = []
            for index in 0..<scan.pageCount {
                let image = ImageProcessingService.normalized(scan.imageOfPage(at: index))
                images.append(image)
            }
            parent.onFinish(images)
        }

        func documentCameraViewControllerDidCancel(_ controller: VNDocumentCameraViewController) {
            parent.onCancel()
        }

        func documentCameraViewController(_ controller: VNDocumentCameraViewController,
                                         didFailWithError error: Error) {
            parent.onCancel()
        }
    }
}

// MARK: - 系统分享

struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}

// MARK: - PDFKit 预览

struct PDFKitView: UIViewRepresentable {
    let url: URL

    func makeUIView(context: Context) -> PDFView {
        let view = PDFView()
        view.autoScales = true
        view.displayMode = .singlePageContinuous
        view.displayDirection = .vertical
        view.backgroundColor = UIColor.secondarySystemBackground
        view.document = PDFDocument(url: url)
        return view
    }

    func updateUIView(_ uiView: PDFView, context: Context) {
        let current = uiView.document?.documentURL?.standardizedFileURL
        if current != url.standardizedFileURL {
            uiView.document = PDFDocument(url: url)
            uiView.autoScales = true
        }
    }
}

// MARK: - QuickLook 通用文件预览

struct QuickLookPreview: UIViewControllerRepresentable {
    let url: URL

    func makeCoordinator() -> Coordinator {
        let coordinator = Coordinator()
        coordinator.url = url
        return coordinator
    }

    func makeUIViewController(context: Context) -> QLPreviewController {
        let controller = QLPreviewController()
        controller.dataSource = context.coordinator
        return controller
    }

    func updateUIViewController(_ uiViewController: QLPreviewController, context: Context) {
        if context.coordinator.url != url {
            context.coordinator.url = url
            uiViewController.reloadData()
        }
    }

    final class Coordinator: NSObject, QLPreviewControllerDataSource {
        var url: URL?

        func numberOfPreviewItems(in controller: QLPreviewController) -> Int {
            url == nil ? 0 : 1
        }

        func previewController(_ controller: QLPreviewController, previewItemAt index: Int) -> QLPreviewItem {
            (url ?? URL(fileURLWithPath: NSTemporaryDirectory())) as NSURL
        }
    }
}

// MARK: - 通用文件预览页（PDF 使用 PDFKit，其余使用 QuickLook）

struct FilePreviewView: View {
    let url: URL
    let title: String
    @Environment(\.dismiss) private var dismiss

    private var isPDF: Bool {
        url.pathExtension.lowercased() == "pdf"
    }

    var body: some View {
        NavigationView {
            Group {
                if isPDF {
                    PDFKitView(url: url).ignoresSafeArea(edges: .bottom)
                } else {
                    QuickLookPreview(url: url).ignoresSafeArea(edges: .bottom)
                }
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("完成") { dismiss() }
                }
            }
        }
        .navigationViewStyle(StackNavigationViewStyle())
    }
}

// MARK: - 加载遮罩

struct LoadingOverlay: View {
    var title: String = "正在处理…"

    var body: some View {
        ZStack {
            Color.black.opacity(0.28).ignoresSafeArea()
            VStack(spacing: 14) {
                ProgressView()
                    .scaleEffect(1.2)
                Text(title)
                    .font(.subheadline)
                    .foregroundColor(.primary)
                    .multilineTextAlignment(.center)
            }
            .padding(24)
            .background(Color(.systemBackground))
            .cornerRadius(16)
            .shadow(color: Color.black.opacity(0.18), radius: 14, x: 0, y: 6)
            .padding(32)
        }
    }
}

extension View {
    @ViewBuilder
    func loadingOverlay(_ isLoading: Bool, title: String = "正在处理…") -> some View {
        if isLoading {
            overlay(LoadingOverlay(title: title))
        } else {
            self
        }
    }
}

// MARK: - 通用小组件

struct SectionCard<Content: View>: View {
    let title: String?
    let content: Content

    init(title: String? = nil, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let title = title {
                Text(title)
                    .font(.footnote.weight(.semibold))
                    .foregroundColor(.secondary)
            }
            content
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground))
        .cornerRadius(14)
    }
}

struct EmptyStateView: View {
    let symbol: String
    let title: String
    let message: String

    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 44))
                .foregroundColor(.secondary.opacity(0.7))
            Text(title)
                .font(.headline)
            Text(message)
                .font(.subheadline)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.vertical, 50)
    }
}

struct ErrorBanner: View {
    let message: String

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundColor(.orange)
            Text(message)
                .font(.footnote)
                .foregroundColor(.primary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.orange.opacity(0.12))
        .cornerRadius(10)
    }
}

struct TagChip: View {
    let text: String
    var selected: Bool = false
    var action: (() -> Void)?

    var body: some View {
        Group {
            if let action = action {
                Button(action: action) { label }
                    .buttonStyle(PlainButtonStyle())
            } else {
                label
            }
        }
    }

    private var label: some View {
        Text(text)
            .font(.footnote.weight(selected ? .semibold : .regular))
            .foregroundColor(selected ? .white : .primary)
            .padding(.horizontal, 11)
            .padding(.vertical, 6)
            .background(selected ? Color.accentColor : Color(.tertiarySystemFill))
            .cornerRadius(14)
    }
}

struct ThumbnailTile: View {
    let image: UIImage?
    var caption: String?
    var trailingSymbol: String?
    var onTap: (() -> Void)?

    var body: some View {
        Button(action: { onTap?() }) {
            VStack(alignment: .leading, spacing: 6) {
                ZStack(alignment: .topTrailing) {
                    Group {
                        if let image = image {
                            Image(uiImage: image)
                                .resizable()
                                .scaledToFill()
                        } else {
                            ZStack {
                                Color(.tertiarySystemFill)
                                Image(systemName: "photo")
                                    .font(.title2)
                                    .foregroundColor(.secondary)
                            }
                        }
                    }
                    .aspectRatio(0.72, contentMode: .fit)
                    .frame(maxWidth: .infinity)
                    .clipped()
                    .cornerRadius(8)
                    .overlay(
                        RoundedRectangle(cornerRadius: 8)
                            .stroke(Color.black.opacity(0.08), lineWidth: 1)
                    )

                    if let symbol = trailingSymbol {
                        Image(systemName: symbol)
                            .font(.caption.weight(.semibold))
                            .foregroundColor(.white)
                            .padding(6)
                            .background(Color.accentColor)
                            .clipShape(Circle())
                            .padding(5)
                    }
                }
                if let caption = caption {
                    Text(caption)
                        .font(.caption2)
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                }
            }
        }
        .buttonStyle(PlainButtonStyle())
        .disabled(onTap == nil)
    }
}

/// 基于 UIKit 的图片加载（读取本地文件路径）
final class ThumbnailLoader: ObservableObject {
    @Published var image: UIImage?

    func load(store: DocumentStore, relativePath: String?, maxPixel: CGFloat = 480) {
        guard let path = relativePath else {
            image = nil
            return
        }
        let key = path
        if let cached = ThumbnailCache.shared.image(forKey: key, maxPixel: maxPixel) {
            image = cached
            return
        }
        DispatchQueue.global(qos: .userInitiated).async {
            let loaded: UIImage? = {
                guard let full = store.loadImage(relativePath: path) else { return nil }
                return ImageProcessingService.thumbnail(full, maxDimension: maxPixel)
            }()
            DispatchQueue.main.async {
                if let loaded = loaded {
                    ThumbnailCache.shared.set(loaded, forKey: key, maxPixel: maxPixel)
                }
                self.image = loaded
            }
        }
    }
}

final class ThumbnailCache {
    static let shared = ThumbnailCache()
    private let cache = NSCache<NSString, UIImage>()

    private init() {
        cache.countLimit = 200
    }

    func image(forKey key: String, maxPixel: CGFloat) -> UIImage? {
        cache.object(forKey: "\(key)_\(Int(maxPixel))" as NSString)
    }

    func set(_ image: UIImage, forKey key: String, maxPixel: CGFloat) {
        cache.setObject(image, forKey: "\(key)_\(Int(maxPixel))" as NSString)
    }

    func removeAll() {
        cache.removeAllObjects()
    }
}

/// 远程/本地进度辅助：把耗时任务放到后台线程，完成后回到主线程
enum BackgroundRunner {
    static func run<T>(_ work: @escaping () throws -> T,
                       completion: @escaping (Result<T, Error>) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            let result: Result<T, Error>
            do {
                let value = try work()
                result = .success(value)
            } catch {
                result = .failure(error)
            }
            DispatchQueue.main.async {
                completion(result)
            }
        }
    }
}
