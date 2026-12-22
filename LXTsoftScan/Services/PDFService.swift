import UIKit
import PDFKit

enum PDFServiceError: LocalizedError {
    case invalidPDF
    case pageOutOfRange
    case emptySelection
    case writeFailed
    case encryptionFailed

    var errorDescription: String? {
        switch self {
        case .invalidPDF: return "无法打开 PDF 文件，文件可能已损坏或受密码保护。"
        case .pageOutOfRange: return "页码超出范围。"
        case .emptySelection: return "没有选择任何页面。"
        case .writeFailed: return "PDF 写入失败。"
        case .encryptionFailed: return "PDF 加密失败，请确认密码非空。"
        }
    }
}

/// PDF 处理引擎：合并、拆分、排序、旋转、删除、压缩、密码保护与页面渲染。
enum PDFService {

    // MARK: - 基础信息

    static func pageCount(of url: URL) -> Int {
        PDFDocument(url: url)?.pageCount ?? 0
    }

    static func fileSize(of url: URL) -> Int64 {
        let attrs = try? FileManager.default.attributesOfItem(atPath: url.path)
        return (attrs?[.size] as? NSNumber)?.int64Value ?? 0
    }

    static func displayPageSize(of page: PDFPage) -> CGSize {
        let box = page.bounds(for: .mediaBox)
        let rotation = ((page.rotation % 360) + 360) % 360
        if rotation == 90 || rotation == 270 {
            return CGSize(width: box.height, height: box.width)
        }
        return box.size
    }

    // MARK: - 合并

    static func merge(urls: [URL], to output: URL) throws -> URL {
        guard !urls.isEmpty else { throw PDFServiceError.emptySelection }
        let result = PDFDocument()
        for url in urls {
            guard let doc = PDFDocument(url: url) else { throw PDFServiceError.invalidPDF }
            for index in 0..<doc.pageCount {
                guard let page = doc.page(at: index) else { continue }
                let copy = (page.copy() as? PDFPage) ?? page
                result.insert(copy, at: result.pageCount)
            }
        }
        guard result.pageCount > 0 else { throw PDFServiceError.emptySelection }
        return try write(result, to: output)
    }

    // MARK: - 重建页面（排序 / 删除 / 旋转）

    /// - Parameters:
    ///   - order: 原文档 0 基页索引数组，顺序即新页面顺序（可省略页面=删除）
    ///   - rotations: 原页索引 -> 额外顺时针旋转的 90° 次数
    static func rebuild(url: URL,
                        order: [Int],
                        rotations: [Int: Int] = [:],
                        to output: URL) throws -> URL {
        guard let source = PDFDocument(url: url) else { throw PDFServiceError.invalidPDF }
        guard !order.isEmpty else { throw PDFServiceError.emptySelection }
        let result = PDFDocument()
        if let attributes = source.documentAttributes {
            result.documentAttributes = attributes
        }
        for originalIndex in order {
            guard originalIndex >= 0, originalIndex < source.pageCount,
                  let page = source.page(at: originalIndex) else {
                throw PDFServiceError.pageOutOfRange
            }
            let copy = (page.copy() as? PDFPage) ?? page
            if let turns = rotations[originalIndex], turns != 0 {
                let current = ((copy.rotation % 360) + 360) % 360
                let next = ((current + turns * 90) % 360 + 360) % 360
                copy.rotation = next
            }
            result.insert(copy, at: result.pageCount)
        }
        return try write(result, to: output)
    }

    // MARK: - 拆分

    /// ranges 为 1 基页码闭区间，例如 [1...2, 4...5]
    static func split(url: URL, ranges: [ClosedRange<Int>], baseName: String, toDirectory directory: URL) throws -> [URL] {
        guard let source = PDFDocument(url: url) else { throw PDFServiceError.invalidPDF }
        guard !ranges.isEmpty else { throw PDFServiceError.emptySelection }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        var outputs: [URL] = []
        for (idx, range) in ranges.enumerated() {
            guard range.lowerBound >= 1, range.upperBound <= source.pageCount, range.lowerBound <= range.upperBound else {
                throw PDFServiceError.pageOutOfRange
            }
            let part = PDFDocument()
            for pageNumber in range {
                guard let page = source.page(at: pageNumber - 1) else { continue }
                let copy = (page.copy() as? PDFPage) ?? page
                part.insert(copy, at: part.pageCount)
            }
            let fileName = "\(baseName)_第\(range.lowerBound)-\(range.upperBound)页_\(idx + 1).pdf"
            let output = directory.appendingPathComponent(fileName)
            _ = try write(part, to: output)
            outputs.append(output)
        }
        return outputs
    }

    static func splitEveryPage(url: URL, baseName: String, toDirectory directory: URL) throws -> [URL] {
        let count = pageCount(of: url)
        guard count > 0 else { throw PDFServiceError.invalidPDF }
        let ranges = (1...count).map { $0...$0 }
        return try split(url: url, ranges: ranges, baseName: baseName, toDirectory: directory)
    }

    /// 解析用户输入的范围字符串，如 "1-2,4,6-8"
    static func parseRanges(_ text: String, pageCount: Int) -> [ClosedRange<Int>] {
        var ranges: [ClosedRange<Int>] = []
        let tokens = text
            .replacingOccurrences(of: "，", with: ",")
            .replacingOccurrences(of: "、", with: ",")
            .replacingOccurrences(of: "；", with: ",")
            .replacingOccurrences(of: ";", with: ",")
            .components(separatedBy: ",")
        for token in tokens {
            let trimmed = token.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty { continue }
            let normalized = trimmed
                .replacingOccurrences(of: "—", with: "-")
                .replacingOccurrences(of: "–", with: "-")
                .replacingOccurrences(of: "~", with: "-")
            let parts = normalized.components(separatedBy: "-").map { $0.trimmingCharacters(in: .whitespaces) }
            if parts.count == 1, let n = Int(parts[0]), n >= 1, n <= pageCount {
                ranges.append(n...n)
            } else if parts.count == 2, let a = Int(parts[0]), let b = Int(parts[1]) {
                let low = max(1, min(a, b))
                let high = min(pageCount, max(a, b))
                if low <= high { ranges.append(low...high) }
            }
        }
        return ranges
    }

    // MARK: - 压缩

    /// 通过降采样 + JPEG 重编码重建 PDF。返回压缩前后字节数。
    @discardableResult
    static func compress(url: URL, quality: PDFCompressionQuality, to output: URL) throws -> (before: Int64, after: Int64) {
        guard let source = PDFDocument(url: url) else { throw PDFServiceError.invalidPDF }
        guard source.pageCount > 0 else { throw PDFServiceError.invalidPDF }
        let before = fileSize(of: url)

        var displaySizes: [CGSize] = []
        var renderedImages: [UIImage] = []

        for index in 0..<source.pageCount {
            guard let page = source.page(at: index) else { throw PDFServiceError.pageOutOfRange }
            let displaySize = displayPageSize(of: page)
            let target = CGSize(width: max(1, (displaySize.width * quality.renderScale).rounded()),
                                height: max(1, (displaySize.height * quality.renderScale).rounded()))
            var image = page.thumbnail(of: target, for: .mediaBox)
            if let jpeg = image.jpegData(compressionQuality: quality.jpegQuality),
               let decoded = UIImage(data: jpeg) {
                image = decoded
            }
            renderedImages.append(image)
            displaySizes.append(displaySize)
        }

        let firstRect = CGRect(origin: .zero, size: displaySizes.first ?? CGSize(width: 595, height: 842))
        let format = UIGraphicsPDFRendererFormat()
        format.documentInfo = [
            kCGPDFContextTitle as String: "LXTsoft全能扫描 压缩版",
            kCGPDFContextCreator as String: "LXTsoft全能扫描 iOS"
        ]
        let renderer = UIGraphicsPDFRenderer(bounds: firstRect, format: format)
        try? FileManager.default.removeItem(at: output)
        do {
            try renderer.writePDF(to: output) { context in
                for (index, image) in renderedImages.enumerated() {
                    let size = displaySizes[index]
                    let pageRect = CGRect(origin: .zero, size: size)
                    context.beginPage(withBounds: pageRect, pageInfo: [:])
                    UIColor.white.setFill()
                    UIRectFill(pageRect)
                    image.draw(in: pageRect)
                }
            }
        } catch {
            throw PDFServiceError.writeFailed
        }
        let after = fileSize(of: output)
        return (before, after)
    }

    // MARK: - 密码保护（实验性标准 PDF 加密）

    static func encrypt(url: URL, userPassword: String, ownerPassword: String, to output: URL) throws -> URL {
        let trimmedUser = userPassword.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedUser.isEmpty else { throw PDFServiceError.encryptionFailed }
        guard let doc = PDFDocument(url: url) else { throw PDFServiceError.invalidPDF }
        try? FileManager.default.removeItem(at: output)
        let owner = ownerPassword.isEmpty ? trimmedUser : ownerPassword
        let options: [PDFDocumentWriteOption: Any] = [
            .userPasswordOption: trimmedUser,
            .ownerPasswordOption: owner
        ]
        let ok = doc.write(to: output, withOptions: options)
        guard ok else { throw PDFServiceError.encryptionFailed }
        return output
    }

    // MARK: - 页面渲染（用于 OCR / 预览）

    static func renderPageImage(url: URL, pageIndex: Int, maxDimension: CGFloat) -> UIImage? {
        guard let doc = PDFDocument(url: url), let page = doc.page(at: pageIndex) else { return nil }
        let displaySize = displayPageSize(of: page)
        let longest = max(displaySize.width, displaySize.height)
        guard longest > 0 else { return nil }
        let scale = min(3.0, maxDimension / longest)
        let target = CGSize(width: max(1, (displaySize.width * scale).rounded()),
                            height: max(1, (displaySize.height * scale).rounded()))
        return page.thumbnail(of: target, for: .mediaBox)
    }

    // MARK: - 写入

    @discardableResult
    private static func write(_ document: PDFDocument, to output: URL) throws -> URL {
        try? FileManager.default.createDirectory(at: output.deletingLastPathComponent(), withIntermediateDirectories: true)
        if FileManager.default.fileExists(atPath: output.path) {
            try? FileManager.default.removeItem(at: output)
        }
        guard document.write(to: output) else { throw PDFServiceError.writeFailed }
        return output
    }
}
