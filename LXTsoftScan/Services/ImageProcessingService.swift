import UIKit
import Vision
import CoreImage

/// 图像处理核心：文档边缘检测、透视矫正、阴影去除、白平衡、降噪、锐化与多模式增强。
/// 全部基于系统 Vision / Core Image，本地离线运行。
enum ImageProcessingService {

    private static let ciContext = CIContext(options: [.useSoftwareRenderer: false])
    private static let rgbColorSpace = CGColorSpaceCreateDeviceRGB()

    // MARK: - 基础尺寸 / 方向

    static func pixelSize(of image: UIImage) -> CGSize {
        CGSize(width: image.size.width * image.scale, height: image.size.height * image.scale)
    }

    /// 将任意方向的 UIImage 规范化为 .up，并保持原始像素尺寸（scale = 1）。
    static func normalized(_ image: UIImage) -> UIImage {
        if image.imageOrientation == .up && image.scale == 1 {
            return image
        }
        let raw = pixelSize(of: image)
        let swapped: Bool
        switch image.imageOrientation {
        case .left, .right, .leftMirrored, .rightMirrored:
            swapped = true
        default:
            swapped = false
        }
        let target = swapped ? CGSize(width: raw.height, height: raw.width) : raw
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let renderer = UIGraphicsImageRenderer(size: target, format: format)
        return renderer.image { _ in
            image.draw(in: CGRect(origin: .zero, size: target))
        }
    }

    // MARK: - 文档边缘检测

    /// 返回 [左上, 右上, 右下, 左下]（原点左上，归一化坐标）及置信度。
    static func detectCorners(in image: UIImage) -> (corners: [NormalizedPoint], confidence: Float)? {
        let normalized = Self.normalized(image)
        guard let cgImage = normalized.cgImage else { return nil }

        // 1. iOS 15+ 文档分割
        let documentRequest = VNDetectDocumentSegmentationRequest()
        let handler = VNImageRequestHandler(cgImage: cgImage, orientation: .up, options: [:])
        do {
            try handler.perform([documentRequest])
        } catch {
            // 继续尝试矩形检测
        }
        if let obs = documentRequest.results?.first as? VNRectangleObservation {
            let points = [obs.topLeft, obs.topRight, obs.bottomRight, obs.bottomLeft].map {
                NormalizedPoint(x: Double($0.x), y: Double(1.0 - $0.y)).clamped
            }
            if isPlausibleQuad(points), obs.confidence >= 0.2 {
                return (points, obs.confidence)
            }
        }

        // 2. 回退：矩形检测
        let rectRequest = VNDetectRectanglesRequest()
        rectRequest.maximumObservations = 3
        rectRequest.minimumConfidence = 0.4
        rectRequest.minimumAspectRatio = 0.1
        rectRequest.maximumAspectRatio = 1.0
        rectRequest.quadratureTolerance = 40
        rectRequest.minimumSize = 0.2
        do {
            try handler.perform([rectRequest])
        } catch {
            return nil
        }
        if let obs = rectRequest.results?.first {
            let points = [obs.topLeft, obs.topRight, obs.bottomRight, obs.bottomLeft].map {
                NormalizedPoint(x: Double($0.x), y: Double(1.0 - $0.y)).clamped
            }
            if isPlausibleQuad(points) {
                return (points, obs.confidence)
            }
        }
        return nil
    }

    private static func isPlausibleQuad(_ points: [NormalizedPoint]) -> Bool {
        guard points.count == 4 else { return false }
        // 面积（鞋带公式）
        var area = 0.0
        for i in 0..<4 {
            let a = points[i]
            let b = points[(i + 1) % 4]
            area += a.x * b.y - b.x * a.y
        }
        area = abs(area) / 2.0
        return area > 0.03 && area <= 1.05
    }

    // MARK: - 透视矫正

    static func perspectiveCorrect(_ image: UIImage, corners: [NormalizedPoint]) -> UIImage? {
        guard corners.count == 4 else { return nil }
        let normalized = Self.normalized(image)
        guard let input = CIImage(image: normalized) else { return nil }
        let extent = input.extent

        func ciVector(_ point: NormalizedPoint) -> CIVector {
            let x = extent.minX + CGFloat(point.x) * extent.width
            let y = extent.minY + (1.0 - CGFloat(point.y)) * extent.height
            return CIVector(x: x, y: y)
        }

        guard let filter = CIFilter(name: "CIPerspectiveCorrection") else { return nil }
        filter.setValue(input, forKey: kCIInputImageKey)
        filter.setValue(ciVector(corners[0]), forKey: "inputTopLeft")
        filter.setValue(ciVector(corners[1]), forKey: "inputTopRight")
        filter.setValue(ciVector(corners[3]), forKey: "inputBottomLeft")
        filter.setValue(ciVector(corners[2]), forKey: "inputBottomRight")

        guard let output = filter.outputImage else { return nil }
        let outExtent = output.extent.integral
        guard outExtent.width >= 4, outExtent.height >= 4 else { return nil }
        guard let cgImage = ciContext.createCGImage(output, from: outExtent) else { return nil }
        return UIImage(cgImage: cgImage, scale: 1, orientation: .up)
    }

    // MARK: - 旋转

    static func rotated(_ image: UIImage, steps: Int) -> UIImage {
        let normalizedSteps = ((steps % 4) + 4) % 4
        if normalizedSteps == 0 { return image }
        let size = image.size
        let swap = normalizedSteps % 2 == 1
        let target = swap ? CGSize(width: size.height, height: size.width) : size
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: target, format: format).image { context in
            let cg = context.cgContext
            cg.translateBy(x: target.width / 2, y: target.height / 2)
            cg.rotate(by: CGFloat(normalizedSteps) * .pi / 2)
            cg.translateBy(x: -size.width / 2, y: -size.height / 2)
            image.draw(in: CGRect(origin: .zero, size: size))
        }
    }

    // MARK: - 增强

    /// 非破坏性增强：输入基准图，输出新的增强图。
    static func enhance(_ image: UIImage, filter: ScanFilter, params: EnhancementParameters) -> UIImage {
        let normalized = Self.normalized(image)
        let rotatedImage = rotated(normalized, steps: params.rotationSteps)
        if filter == .original {
            return rotatedImage
        }
        guard let input = CIImage(image: rotatedImage) else { return rotatedImage }
        let extent = input.extent
        guard extent.width > 1, extent.height > 1 else { return rotatedImage }

        var current = input

        // 1. 阴影 / 不均匀照明校正：大半径高斯背景估计 + 除法归一化
        let effectiveShadow = filter == .blackWhite
            ? max(params.shadowRemoval, 0.85)
            : params.shadowRemoval
        if effectiveShadow > 0.01 {
            let corrected = removeShadows(current)
            if let blended = blend(from: current, to: corrected, amount: effectiveShadow) {
                current = blended.cropped(to: extent)
            }
        }

        // 2. 自动白平衡（灰世界假设，增益做限幅避免偏色）
        if params.autoWhiteBalance {
            current = autoWhiteBalance(current).cropped(to: extent)
        }

        // 3. 基础影调
        var brightness = params.brightness
        var contrast = params.contrast
        var saturation = params.saturation
        var vibrance: Double = 0

        switch filter {
        case .original:
            break
        case .pro:
            brightness += 0.02
            contrast *= 1.26
            saturation *= 1.12
            vibrance = 0.18
        case .color:
            brightness += 0.02
            contrast *= 1.16
            saturation *= 1.15
            vibrance = 0.08
        case .grayscale:
            brightness += 0.02
            contrast *= 1.28
            saturation = 0
        case .blackWhite:
            brightness += 0.08
            contrast *= 2.35
            saturation = 0
        }

        // 背景清理：进一步提高纸面白度与文字对比
        let cleanup = max(0, min(params.backgroundCleanup, 1))
        if cleanup > 0.01 && filter != .original {
            let factor = filter == .blackWhite ? 0.25 : 0.35
            contrast *= 1.0 + cleanup * factor
            brightness += cleanup * (filter == .blackWhite ? 0.02 : 0.045)
        }

        current = applyColorControls(current,
                                     brightness: brightness,
                                     contrast: max(0.2, contrast),
                                     saturation: max(0, saturation),
                                     vibrance: vibrance)

        if abs(params.gamma - 1.0) > 0.01 {
            current = applyGamma(current, gamma: params.gamma)
        }

        // 4. 降噪
        if params.denoise > 0.01 {
            let strength = min(0.75, params.denoise)
            if let denoised = applyNoiseReduction(current, strength: strength),
               let blended = blend(from: current, to: denoised, amount: strength) {
                current = blended.cropped(to: extent)
            }
        }

        // 5. 锐化
        if params.sharpness > 0.01 {
            current = applyUnsharpMask(current, intensity: params.sharpness * 1.35)
        }

        let output = current.cropped(to: extent)
        guard let cgImage = ciContext.createCGImage(output, from: extent) else {
            return rotatedImage
        }
        return UIImage(cgImage: cgImage, scale: 1, orientation: .up)
    }

    // MARK: - Core Image 管道细节

    private static func removeShadows(_ image: CIImage) -> CIImage {
        let extent = image.extent
        let minSide = min(extent.width, extent.height)
        let radius = max(minSide * 0.055, 8.0)
        let blurred = image
            .clampedToExtent()
            .applyingGaussianBlur(sigma: Double(radius))
            .cropped(to: extent)

        guard let filter = CIFilter(name: "CIDivideBlendMode") else { return image }
        // 除法混合：background / foreground。让背景(f) = 原图，source = 模糊背景，
        // 结果 = 原图 / 模糊背景，从而抵消缓慢变化的照明。
        filter.setValue(blurred, forKey: kCIInputImageKey)
        filter.setValue(image, forKey: kCIInputBackgroundImageKey)
        guard let divided = filter.outputImage else { return image }
        return clamp(divided.cropped(to: extent))
    }

    private static func autoWhiteBalance(_ image: CIImage) -> CIImage {
        let extent = image.extent
        guard extent.width > 1, extent.height > 1 else { return image }
        guard let area = CIFilter(name: "CIAreaAverage", parameters: [
            kCIInputImageKey: image,
            kCIInputExtentKey: CIVector(cgRect: extent)
        ])?.outputImage else { return image }

        var bitmap = [UInt8](repeating: 0, count: 4)
        ciContext.render(area,
                         toBitmap: &bitmap,
                         rowBytes: 4,
                         bounds: CGRect(x: 0, y: 0, width: 1, height: 1),
                         format: .RGBA8,
                         colorSpace: rgbColorSpace)
        let r = max(Double(bitmap[0]), 1)
        let g = max(Double(bitmap[1]), 1)
        let b = max(Double(bitmap[2]), 1)
        let gray = (r + g + b) / 3.0
        func gain(_ channel: Double) -> CGFloat {
            let value = gray / channel
            return CGFloat(min(max(value, 0.86), 1.18))
        }
        let gr = gain(r), gg = gain(g), gb = gain(b)
        guard abs(gr - 1) > 0.005 || abs(gg - 1) > 0.005 || abs(gb - 1) > 0.005 else { return image }
        guard let matrix = CIFilter(name: "CIColorMatrix") else { return image }
        matrix.setValue(image, forKey: kCIInputImageKey)
        matrix.setValue(CIVector(x: gr, y: 0, z: 0, w: 0), forKey: "inputRVector")
        matrix.setValue(CIVector(x: 0, y: gg, z: 0, w: 0), forKey: "inputGVector")
        matrix.setValue(CIVector(x: 0, y: 0, z: gb, w: 0), forKey: "inputBVector")
        matrix.setValue(CIVector(x: 0, y: 0, z: 0, w: 1), forKey: "inputAVector")
        matrix.setValue(CIVector(x: 0, y: 0, z: 0, w: 0), forKey: "inputBiasVector")
        return matrix.outputImage?.cropped(to: extent) ?? image
    }

    private static func applyColorControls(_ image: CIImage,
                                           brightness: Double,
                                           contrast: Double,
                                           saturation: Double,
                                           vibrance: Double) -> CIImage {
        var current = image
        if let controls = CIFilter(name: "CIColorControls") {
            controls.setValue(current, forKey: kCIInputImageKey)
            controls.setValue(NSNumber(value: brightness), forKey: kCIInputBrightnessKey)
            controls.setValue(NSNumber(value: contrast), forKey: kCIInputContrastKey)
            controls.setValue(NSNumber(value: saturation), forKey: kCIInputSaturationKey)
            if let output = controls.outputImage {
                current = output
            }
        }
        if abs(vibrance) > 0.001, let vib = CIFilter(name: "CIVibrance") {
            vib.setValue(current, forKey: kCIInputImageKey)
            vib.setValue(NSNumber(value: vibrance), forKey: "inputAmount")
            if let output = vib.outputImage {
                current = output
            }
        }
        return current
    }

    private static func applyGamma(_ image: CIImage, gamma: Double) -> CIImage {
        guard let filter = CIFilter(name: "CIGammaAdjust") else { return image }
        filter.setValue(image, forKey: kCIInputImageKey)
        // CIGammaAdjust 的 power < 1 提亮，因此取倒数映射用户 gamma（>1 提亮）。
        let safeGamma = min(max(gamma, 0.4), 2.5)
        filter.setValue(NSNumber(value: 1.0 / safeGamma), forKey: "inputPower")
        return filter.outputImage ?? image
    }

    private static func applyNoiseReduction(_ image: CIImage, strength: Double) -> CIImage? {
        guard let filter = CIFilter(name: "CINoiseReduction") else { return nil }
        filter.setValue(image, forKey: kCIInputImageKey)
        filter.setValue(NSNumber(value: 0.02 + 0.06 * strength), forKey: "inputNoiseLevel")
        filter.setValue(NSNumber(value: 0.4), forKey: kCIInputSharpnessKey)
        return filter.outputImage
    }

    private static func applyUnsharpMask(_ image: CIImage, intensity: Double) -> CIImage {
        guard let filter = CIFilter(name: "CIUnsharpMask") else { return image }
        filter.setValue(image, forKey: kCIInputImageKey)
        filter.setValue(NSNumber(value: 2.2), forKey: kCIInputRadiusKey)
        filter.setValue(NSNumber(value: min(max(intensity, 0), 3.0)), forKey: kCIInputIntensityKey)
        return filter.outputImage ?? image
    }

    private static func clamp(_ image: CIImage) -> CIImage {
        guard let filter = CIFilter(name: "CIColorClamp") else { return image }
        filter.setValue(image, forKey: kCIInputImageKey)
        filter.setValue(CIVector(x: 0, y: 0, z: 0, w: 0), forKey: "inputMinComponents")
        filter.setValue(CIVector(x: 1, y: 1, z: 1, w: 1), forKey: "inputMaxComponents")
        return filter.outputImage ?? image
    }

    private static func blend(from original: CIImage, to target: CIImage, amount: Double) -> CIImage? {
        guard let filter = CIFilter(name: "CIDissolveTransition") else { return nil }
        filter.setValue(original, forKey: kCIInputImageKey)
        filter.setValue(target, forKey: "inputTargetImage")
        filter.setValue(NSNumber(value: min(max(amount, 0), 1)), forKey: kCIInputTimeKey)
        return filter.outputImage
    }

    // MARK: - 缩略图

    static func thumbnail(_ image: UIImage, maxDimension: CGFloat) -> UIImage {
        let size = pixelSize(of: image)
        guard max(size.width, size.height) > maxDimension, max(size.width, size.height) > 1 else {
            return normalized(image)
        }
        let scale = maxDimension / max(size.width, size.height)
        let target = CGSize(width: max(1, (size.width * scale).rounded()),
                            height: max(1, (size.height * scale).rounded()))
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: target, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: target))
        }
    }

    /// 统一把图片写入带白色背景的 JPEG 数据（避免透明 PNG 转 PDF 时变黑）。
    static func flattenedForExport(_ image: UIImage) -> UIImage {
        let size = image.size
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: size, format: format).image { _ in
            UIColor.white.setFill()
            UIRectFill(CGRect(origin: .zero, size: size))
            image.draw(in: CGRect(origin: .zero, size: size))
        }
    }
}
