import SwiftUI
import UIKit

/// 四角手动微调与自动检测：拖动四个角点贴合文档边缘，确认后由调用方执行透视矫正。
struct CornerEditorView: View {
    let rawImage: UIImage
    let initialCorners: [NormalizedPoint]?
    let onApply: ([NormalizedPoint]) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var corners: [NormalizedPoint] = []
    @State private var activeIndex: Int?
    @State private var isDetecting = false
    @State private var statusText: String = "拖动四个圆点，使其贴合文档的四个角。"
    @State private var didInitialize = false

    private var imageSize: CGSize {
        ImageProcessingService.pixelSize(of: rawImage)
    }

    private static let defaultCorners: [NormalizedPoint] = [
        NormalizedPoint(x: 0.04, y: 0.04),
        NormalizedPoint(x: 0.96, y: 0.04),
        NormalizedPoint(x: 0.96, y: 0.96),
        NormalizedPoint(x: 0.04, y: 0.96)
    ]

    var body: some View {
        NavigationView {
            VStack(spacing: 12) {
                GeometryReader { geo in
                    let fitted = fittedRect(for: geo.size)
                    ZStack {
                        Color.black
                        Image(uiImage: rawImage)
                            .resizable()
                            .frame(width: fitted.width, height: fitted.height)
                            .position(x: fitted.midX, y: fitted.midY)

                        // 四边形之外压暗
                        Path { path in
                            path.addRect(CGRect(origin: .zero, size: geo.size))
                            addQuad(to: &path, fitted: fitted)
                        }
                        .fill(Color.black.opacity(0.55), style: FillStyle(eoFill: true))

                        // 四边形边框
                        Path { path in
                            addQuad(to: &path, fitted: fitted)
                        }
                        .stroke(Color.yellow, lineWidth: 2.5)

                        // 角点手柄
                        ForEach(0..<min(4, corners.count), id: \.self) { index in
                            let point = viewPoint(corners[index], fitted: fitted)
                            Circle()
                                .fill(activeIndex == index ? Color.yellow : Color.white)
                                .frame(width: 30, height: 30)
                                .overlay(Circle().stroke(Color.black.opacity(0.55), lineWidth: 1.5))
                                .shadow(radius: 3)
                                .position(point)
                                .gesture(
                                    DragGesture(minimumDistance: 0, coordinateSpace: .named("cornerArea"))
                                        .onChanged { value in
                                            activeIndex = index
                                            updateCorner(index: index, location: value.location, fitted: fitted)
                                        }
                                        .onEnded { _ in
                                            activeIndex = nil
                                        }
                                )
                        }
                    }
                    .coordinateSpace(name: "cornerArea")
                    .cornerRadius(12)
                    .clipped()
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(.horizontal, 12)

                VStack(spacing: 10) {
                    Text(statusText)
                        .font(.footnote)
                        .foregroundColor(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 16)

                    HStack(spacing: 10) {
                        Button(action: { resetCorners() }) {
                            Label("重置", systemImage: "arrow.counterclockwise")
                                .font(.subheadline.weight(.medium))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 10)
                                .background(Color(.tertiarySystemFill))
                                .cornerRadius(10)
                        }
                        .foregroundColor(.primary)

                        Button(action: { autoDetect() }) {
                            HStack(spacing: 6) {
                                if isDetecting {
                                    ProgressView().scaleEffect(0.8)
                                } else {
                                    Image(systemName: "wand.and.stars")
                                }
                                Text(isDetecting ? "检测中…" : "自动检测")
                            }
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                            .background(Color(.tertiarySystemFill))
                            .cornerRadius(10)
                        }
                        .foregroundColor(.primary)
                        .disabled(isDetecting)
                    }
                    .padding(.horizontal, 16)
                }
                .padding(.bottom, 8)
            }
            .background(Color(.systemGroupedBackground).ignoresSafeArea())
            .navigationTitle("裁剪与透视矫正")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("应用") {
                        let sanitized = corners.map { $0.clamped }
                        onApply(sanitized)
                        dismiss()
                    }
                    .font(.body.weight(.semibold))
                    .disabled(corners.count != 4)
                }
            }
        }
        .navigationViewStyle(StackNavigationViewStyle())
        .onAppear {
            if !didInitialize {
                didInitialize = true
                if let initial = initialCorners, initial.count == 4 {
                    corners = initial
                    statusText = "可拖动角点微调；点击“自动检测”重新识别边缘。"
                } else {
                    corners = Self.defaultCorners
                }
            }
        }
    }

    // MARK: - 几何

    private func fittedRect(for container: CGSize) -> CGRect {
        let size = imageSize
        guard size.width > 0, size.height > 0, container.width > 0, container.height > 0 else {
            return .zero
        }
        let scale = min(container.width / size.width, container.height / size.height)
        let width = size.width * scale
        let height = size.height * scale
        return CGRect(x: (container.width - width) / 2,
                      y: (container.height - height) / 2,
                      width: width,
                      height: height)
    }

    private func viewPoint(_ normalized: NormalizedPoint, fitted: CGRect) -> CGPoint {
        CGPoint(x: fitted.minX + CGFloat(normalized.x) * fitted.width,
                y: fitted.minY + CGFloat(normalized.y) * fitted.height)
    }

    private func addQuad(to path: inout Path, fitted: CGRect) {
        for (index, corner) in corners.enumerated() {
            let point = viewPoint(corner, fitted: fitted)
            if index == 0 {
                path.move(to: point)
            } else {
                path.addLine(to: point)
            }
        }
        path.closeSubpath()
    }

    private func updateCorner(index: Int, location: CGPoint, fitted: CGRect) {
        guard index < corners.count, fitted.width > 0, fitted.height > 0 else { return }
        let x = Double((location.x - fitted.minX) / fitted.width)
        let y = Double((location.y - fitted.minY) / fitted.height)
        corners[index] = NormalizedPoint(x: x, y: y).clamped
    }

    // MARK: - 操作

    private func resetCorners() {
        corners = Self.defaultCorners
        statusText = "已重置为矩形选区，请拖动角点贴合文档边缘。"
    }

    private func autoDetect() {
        guard !isDetecting else { return }
        isDetecting = true
        statusText = "正在识别文档边缘…"
        let image = rawImage
        DispatchQueue.global(qos: .userInitiated).async {
            let result = ImageProcessingService.detectCorners(in: image)
            DispatchQueue.main.async {
                isDetecting = false
                if let result = result, result.corners.count == 4 {
                    corners = result.corners
                    let percent = Int((min(max(result.confidence, 0), 1) * 100).rounded())
                    statusText = "已自动识别边缘（置信度 \(percent)%），可继续拖动微调。"
                } else {
                    statusText = "未识别到明确边缘，请手动拖动四个角点贴合文档。"
                }
            }
        }
    }
}
