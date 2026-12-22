import UIKit

/// 页面图像读取与导出辅助：统一处理“原图 / 透视矫正图 / 增强图”三层非破坏性存储。
enum PageImageService {

    /// 透视矫正后的原图（未增强）
    static func baseImage(for page: ScannedPage, store: DocumentStore) -> UIImage? {
        store.loadImage(relativePath: page.baseFile)
    }

    /// 相机/相册导入的原始图片（永不被改写）
    static func rawImage(for page: ScannedPage, store: DocumentStore) -> UIImage? {
        store.loadImage(relativePath: page.rawOriginalFile)
    }

    /// 当前增强结果；若尚未落盘则实时计算（不写入磁盘）
    static func enhancedImage(for page: ScannedPage, store: DocumentStore) -> UIImage? {
        if let enhancedFile = page.enhancedFile,
           let image = store.loadImage(relativePath: enhancedFile) {
            return image
        }
        guard let base = store.loadImage(relativePath: page.baseFile) else { return nil }
        return ImageProcessingService.enhance(base, filter: page.filter, params: page.parameters)
    }

    /// 按文档逐页增强并排版导出 PDF
    @discardableResult
    static func exportPDF(document: ScanDocument,
                          layout: PrintLayout,
                          store: DocumentStore,
                          to url: URL) throws -> URL {
        var images: [UIImage] = []
        for page in document.pages {
            if let image = enhancedImage(for: page, store: store) {
                images.append(image)
            }
        }
        guard !images.isEmpty else { throw PDFExportError.noContent }
        return try PrintLayoutService.generatePDF(images: images, layout: layout, to: url)
    }
}
