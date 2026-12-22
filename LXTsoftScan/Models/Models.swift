import Foundation
import CoreGraphics

// MARK: - 归一化坐标点（原点左上角，取值 0...1）

struct NormalizedPoint: Codable, Equatable, Hashable {
    var x: Double
    var y: Double

    init(x: Double, y: Double) {
        self.x = x
        self.y = y
    }

    init(_ point: CGPoint) {
        self.x = Double(point.x)
        self.y = Double(point.y)
    }

    var cgPoint: CGPoint { CGPoint(x: x, y: y) }

    var clamped: NormalizedPoint {
        NormalizedPoint(x: min(max(x, 0), 1), y: min(max(y, 0), 1))
    }
}

// MARK: - 扫描模式

enum ScanFilter: String, Codable, CaseIterable, Identifiable {
    case original
    case pro
    case color
    case grayscale
    case blackWhite

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .original: return "原图"
        case .pro: return "专业增强"
        case .color: return "增强彩色"
        case .grayscale: return "灰度"
        case .blackWhite: return "黑白"
        }
    }

    var symbolName: String {
        switch self {
        case .original: return "photo"
        case .pro: return "wand.and.stars"
        case .color: return "camera.filters"
        case .grayscale: return "circle.lefthalf.filled"
        case .blackWhite: return "doc.text"
        }
    }
}

// MARK: - 增强参数

struct EnhancementParameters: Codable, Equatable {
    /// 亮度 -0.5 ... 0.5
    var brightness: Double = 0.0
    /// 对比度 0.5 ... 2.0
    var contrast: Double = 1.0
    /// 饱和度 0 ... 2
    var saturation: Double = 1.0
    /// 锐化强度 0 ... 2
    var sharpness: Double = 0.45
    /// 降噪强度 0 ... 1
    var denoise: Double = 0.12
    /// 阴影去除强度 0 ... 1
    var shadowRemoval: Double = 0.7
    /// 背景清理强度 0 ... 1
    var backgroundCleanup: Double = 0.5
    /// 自动白平衡
    var autoWhiteBalance: Bool = true
    /// 顺时针旋转 90 度的次数 0...3
    var rotationSteps: Int = 0
    /// 伽马 0.6 ... 1.6
    var gamma: Double = 1.0

    static let `default` = EnhancementParameters()
}

// MARK: - 页面

struct ScannedPage: Codable, Identifiable, Equatable {
    var id: UUID = UUID()
    /// 永不覆盖的原始图片（相册导入或相机拍摄的原始帧）
    var rawOriginalFile: String
    /// 经透视/裁剪后的原图版本（可选）
    var correctedFile: String?
    /// 当前增强结果（可为空，由 raw/corrected 实时生成）
    var enhancedFile: String?
    /// 四点坐标：[左上, 右上, 右下, 左下]，原点左上
    var corners: [NormalizedPoint]?
    var detectionConfidence: Float = 0
    var filter: ScanFilter = .pro
    var parameters: EnhancementParameters = .default
    var createdAt: Date = Date()

    /// 增强与对比使用的基准图（不会修改 rawOriginalFile）
    var baseFile: String { correctedFile ?? rawOriginalFile }
}

// MARK: - 文档

struct ScanDocument: Codable, Identifiable, Equatable {
    var id: UUID = UUID()
    var name: String
    var createdAt: Date = Date()
    var updatedAt: Date = Date()
    var pages: [ScannedPage] = []
}

enum ExportKind: String, Codable {
    case pdf
    case docx
    case xlsx
    case image
    case text

    var displayName: String {
        switch self {
        case .pdf: return "PDF"
        case .docx: return "Word 文档"
        case .xlsx: return "Excel 表格"
        case .image: return "图片"
        case .text: return "文本"
        }
    }

    var symbolName: String {
        switch self {
        case .pdf: return "doc.richtext"
        case .docx: return "doc.text"
        case .xlsx: return "tablecells"
        case .image: return "photo"
        case .text: return "text.alignleft"
        }
    }
}

struct ExportFile: Codable, Identifiable, Equatable {
    var id: UUID = UUID()
    var name: String
    var relativePath: String
    var kind: ExportKind
    var createdAt: Date = Date()
    var byteSize: Int64 = 0
}

struct LibraryIndex: Codable {
    var documents: [ScanDocument] = []
    var exports: [ExportFile] = []
}

// MARK: - 纸张与排版

enum PaperSize: String, Codable, CaseIterable, Identifiable {
    case a4, letter, a3, a5, b5

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .a4: return "A4 (210×297mm)"
        case .letter: return "Letter (8.5×11in)"
        case .a3: return "A3 (297×420mm)"
        case .a5: return "A5 (148×210mm)"
        case .b5: return "B5 (176×250mm)"
        }
    }

    var shortName: String {
        switch self {
        case .a4: return "A4"
        case .letter: return "Letter"
        case .a3: return "A3"
        case .a5: return "A5"
        case .b5: return "B5"
        }
    }

    /// 纵向页面尺寸（Point，1pt = 1/72in）
    var portraitSize: CGSize {
        switch self {
        case .a4: return CGSize(width: 595.28, height: 841.89)
        case .letter: return CGSize(width: 612, height: 792)
        case .a3: return CGSize(width: 841.89, height: 1190.55)
        case .a5: return CGSize(width: 419.53, height: 595.28)
        case .b5: return CGSize(width: 498.90, height: 708.66)
        }
    }
}

enum PageFitMode: String, Codable, CaseIterable, Identifiable {
    case fit
    case fill

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .fit: return "适合页面"
        case .fill: return "填满页面"
        }
    }
}

enum PageOrientation: String, Codable, CaseIterable, Identifiable {
    case auto
    case portrait
    case landscape

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .auto: return "自动"
        case .portrait: return "纵向"
        case .landscape: return "横向"
        }
    }
}

struct PrintLayout: Codable, Equatable {
    var paper: PaperSize = .a4
    var orientation: PageOrientation = .auto
    var fitMode: PageFitMode = .fit
    /// 页边距（Point）
    var margin: Double = 18
    /// JPEG 质量 0.3 ... 1.0
    var jpegQuality: Double = 0.92
}

// MARK: - PDF 压缩选项

enum PDFCompressionQuality: String, CaseIterable, Identifiable {
    case low
    case medium
    case high

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .low: return "小体积（画质较低）"
        case .medium: return "均衡（推荐）"
        case .high: return "高画质"
        }
    }

    /// 相对原页面的渲染比例
    var renderScale: CGFloat {
        switch self {
        case .low: return 0.7
        case .medium: return 1.1
        case .high: return 1.6
        }
    }

    var jpegQuality: CGFloat {
        switch self {
        case .low: return 0.4
        case .medium: return 0.62
        case .high: return 0.82
        }
    }
}
