import UIKit

enum PDFExportError: LocalizedError {
    case noContent
    case writeFailed

    var errorDescription: String? {
        switch self {
        case .noContent: return "没有可导出的页面内容。"
        case .writeFailed: return "PDF 文件写入失败。"
        }
    }
}

/// 打印排版与 PDF 生成：支持 A4 / Letter / A3 / A5 / B5，自动/手动方向，适合页面 / 填满页面。
enum PrintLayoutService {

    static func pageSize(for layout: PrintLayout, image: UIImage?) -> CGSize {
        let base = layout.paper.portraitSize
        var landscape = false
        switch layout.orientation {
        case .portrait:
            landscape = false
        case .landscape:
            landscape = true
        case .auto:
            if let image = image {
                let size = ImageProcessingService.pixelSize(of: image)
                if size.width > size.height * 1.05 {
                    landscape = true
                }
            }
        }
        return landscape ? CGSize(width: base.height, height: base.width) : base
    }

    /// 生成多页 PDF，每一页一张图。
    @discardableResult
    static func generatePDF(images: [UIImage], layout: PrintLayout, to url: URL) throws -> URL {
        guard !images.isEmpty else { throw PDFExportError.noContent }
        let firstSize = pageSize(for: layout, image: images.first)
        let format = UIGraphicsPDFRendererFormat()
        format.documentInfo = [
            kCGPDFContextTitle as String: "LXTsoft全能扫描",
            kCGPDFContextCreator as String: "LXTsoft全能扫描 iOS"
        ]
        let renderer = UIGraphicsPDFRenderer(bounds: CGRect(origin: .zero, size: firstSize), format: format)
        try? FileManager.default.removeItem(at: url)
        do {
            try renderer.writePDF(to: url) { context in
                for image in images {
                    let size = pageSize(for: layout, image: image)
                    let pageRect = CGRect(origin: .zero, size: size)
                    context.beginPage(withBounds: pageRect, pageInfo: [:])
                    drawPage(image: image, pageRect: pageRect, layout: layout)
                }
            }
        } catch {
            throw PDFExportError.writeFailed
        }
        return url
    }

    static func drawPage(image: UIImage, pageRect: CGRect, layout: PrintLayout) {
        guard let cgContext = UIGraphicsGetCurrentContext() else { return }
        let flattened = ImageProcessingService.flattenedForExport(ImageProcessingService.normalized(image))
        // 按用户选择的 JPEG 质量重新编码（质量接近 1.0 时跳过，保持无损绘制）
        let quality = min(max(CGFloat(layout.jpegQuality), 0.3), 1.0)
        let drawable: UIImage
        if quality < 0.999,
           let data = flattened.jpegData(compressionQuality: quality),
           let decoded = UIImage(data: data) {
            drawable = decoded
        } else {
            drawable = flattened
        }
        let imageSize = drawable.size
        guard imageSize.width > 0, imageSize.height > 0 else { return }

        UIColor.white.setFill()
        UIRectFill(pageRect)

        let margin = max(0, CGFloat(layout.margin))
        let contentRect = pageRect.insetBy(dx: margin, dy: margin)
        guard contentRect.width > 1, contentRect.height > 1 else { return }

        let scaleX = contentRect.width / imageSize.width
        let scaleY = contentRect.height / imageSize.height
        let scale: CGFloat
        switch layout.fitMode {
        case .fit:
            scale = min(scaleX, scaleY)
        case .fill:
            scale = max(scaleX, scaleY)
        }
        let drawSize = CGSize(width: imageSize.width * scale, height: imageSize.height * scale)
        let drawRect = CGRect(x: contentRect.midX - drawSize.width / 2,
                              y: contentRect.midY - drawSize.height / 2,
                              width: drawSize.width,
                              height: drawSize.height)

        cgContext.saveGState()
        cgContext.clip(to: contentRect)
        drawable.draw(in: drawRect)
        cgContext.restoreGState()
    }
}
