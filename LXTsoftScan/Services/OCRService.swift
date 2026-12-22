import UIKit
import Vision

struct OCRLine {
    let text: String
    /// 归一化坐标，原点左上角
    let rect: CGRect
    let confidence: Float
}

/// 本地 OCR 适配层，基于 Vision（离线运行，不发送图片到任何服务器）。
enum OCRService {

    static func recognizeText(in image: UIImage,
                              languages: [String] = ["zh-Hans", "zh-Hant", "en-US"]) -> [OCRLine] {
        let normalized = ImageProcessingService.normalized(image)
        guard let cgImage = normalized.cgImage else { return [] }

        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        request.recognitionLanguages = languages
        request.minimumTextHeight = 0.008

        let handler = VNImageRequestHandler(cgImage: cgImage, orientation: .up, options: [:])
        do {
            try handler.perform([request])
        } catch {
            // 某些系统版本可能不支持部分语言包，回退到英文后重试
            request.recognitionLanguages = ["en-US"]
            do {
                try handler.perform([request])
            } catch {
                return []
            }
        }

        guard let observations = request.results else { return [] }
        var lines: [OCRLine] = []
        for observation in observations {
            guard let candidate = observation.topCandidates(1).first else { continue }
            let text = candidate.string.trimmingCharacters(in: .whitespacesAndNewlines)
            if text.isEmpty { continue }
            let box = observation.boundingBox
            let rect = CGRect(x: box.minX,
                              y: 1.0 - box.maxY,
                              width: box.width,
                              height: box.height)
            lines.append(OCRLine(text: text, rect: rect, confidence: candidate.confidence))
        }
        lines.sort { a, b in
            if abs(a.rect.minY - b.rect.minY) > 0.01 {
                return a.rect.minY < b.rect.minY
            }
            return a.rect.minX < b.rect.minX
        }
        return lines
    }
}
