//
//  ImageCrop.swift
//  shishanyouni
//
//  Rewritten — 2026/3/30
//

import SwiftUI

// MARK: - 裁剪视图

struct ImageCropperView: View {
    let normalizedImage: UIImage
    let onCrop: (UIImage) -> Void

    @Environment(\.dismiss) var dismiss

    @State private var offset: CGSize = .zero
    @State private var lastOffset: CGSize = .zero
    
    // 双指缩放相关的 State
    @State private var scale: CGFloat = 1.0
    @State private var lastScale: CGFloat = 1.0
    
    /// 由 GeometryReader 在 onAppear 写入，供裁图函数使用
    @State private var screenSize: CGSize = .zero

    init(image: UIImage, onCrop: @escaping (UIImage) -> Void) {
        // 关键修复：消除相机照片的默认旋转元数据，防止裁剪后图像方向错乱
        self.normalizedImage = image.normalized()
        self.onCrop = onCrop
    }

    var body: some View {
        NavigationStack {
            cropContent
                .navigationTitle("裁剪背景")
                .navigationBarTitleDisplayMode(.inline)
                .toolbarBackground(.hidden, for: .navigationBar)
                .toolbarColorScheme(.dark, for: .navigationBar)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("取消", role: .cancel) { dismiss() }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("使用", action: cropAndDismiss)
                    }
                }
        }
    }

    private var cropContent: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            
            // ── 1. 全屏裁剪手势区 ──────────────────────────────────────
            GeometryReader { geo in
                let sw = geo.size.width
                let sh = geo.size.height
                let cropRect = ImageCropGeometry.cropRect(for: geo.size)
                let cropW = cropRect.width
                let cropH = cropRect.height

                ZStack {
                    // 图片层
                    Image(uiImage: normalizedImage)
                        .resizable()
                        .scaledToFill()
                        .frame(width: sw, height: sh)
                        .scaleEffect(scale) // 关键：在此处应用缩放
                        .offset(offset)     // 偏移量
                        .allowsHitTesting(false)

                    // 半透明遮罩（中间镂空）
                    Color.black.opacity(0.52)
                        .reverseMask {
                            RoundedRectangle(cornerRadius: 14)
                                .frame(width: cropW, height: cropH)
                        }
                        .allowsHitTesting(false)

                    // 裁剪框描边
                    RoundedRectangle(cornerRadius: 14)
                        .strokeBorder(Color.white.opacity(0.85), lineWidth: 1.5)
                        .frame(width: cropW, height: cropH)
                        .allowsHitTesting(false)

                    // 三等分辅助线（帮助构图）
                    CropGridLines(width: cropW, height: cropH)
                        .allowsHitTesting(false)

                    // 手势捕获层
                    Color.clear
                        .contentShape(Rectangle())
                        .gesture(
                            DragGesture(minimumDistance: 0)
                                .onChanged { val in
                                    let proposed = CGSize(
                                        width:  lastOffset.width  + val.translation.width,
                                        height: lastOffset.height + val.translation.height
                                    )
                                    // 阻尼回弹计算
                                    offset = resistedOffset(
                                        proposed,
                                        screenW: sw, screenH: sh,
                                        cropW: cropW, cropH: cropH,
                                        currentScale: scale
                                    )
                                }
                                .onEnded { _ in
                                    withAnimation(.spring(response: 0.35, dampingFraction: 0.65)) {
                                        offset = clampedOffset(
                                            offset,
                                            screenW: sw, screenH: sh,
                                            cropW: cropW, cropH: cropH,
                                            currentScale: scale
                                        )
                                    }
                                    lastOffset = offset
                                }
                        )
                        .simultaneousGesture(
                            // 关键修复：加入缩放手势并允许与拖拽同时进行
                            MagnificationGesture()
                                .onChanged { val in
                                    scale = lastScale * val
                                }
                                .onEnded { _ in
                                    let minS = getMinScale(sw: sw, sh: sh)
                                    let maxS: CGFloat = 5.0
                                    
                                    withAnimation(.spring(response: 0.35, dampingFraction: 0.65)) {
                                        // 限制缩放比例
                                        if scale < minS { scale = minS }
                                        else if scale > maxS { scale = maxS }
                                        
                                        // 缩放结束后，需要重新校验偏移量，防止缩小后图像边缘脱离裁剪框
                                        offset = clampedOffset(
                                            offset,
                                            screenW: sw, screenH: sh,
                                            cropW: cropW, cropH: cropH,
                                            currentScale: scale
                                        )
                                    }
                                    lastScale = scale
                                    lastOffset = offset
                                }
                        )
                }
                .onAppear { screenSize = geo.size }
                .onChange(of: geo.size)
                { _, size in
                    // 旋转 / 分屏后同步裁剪坐标，并重新夹紧缩放与偏移（CQ-2）。
                    screenSize = size
                    let minScale = ImageCropGeometry.minScale(imageSize: normalizedImage.size, screenSize: size)
                    if scale < minScale
                    {
                        scale = minScale
                        lastScale = scale
                    }
                    offset = ImageCropGeometry.clampedOffset(
                        offset,
                        imageSize: normalizedImage.size,
                        screenSize: size,
                        currentScale: scale
                    )
                    lastOffset = offset
                }
            }
            .ignoresSafeArea()
            
            // 操作按钮由原生导航工具栏承载，图片上只保留手势说明。
            VStack {
                Spacer()
                
                Text("双指缩放调整大小，单指拖动位置")
                    .font(.caption)
                    .foregroundColor(.white.opacity(0.7))
                    .padding(.bottom, 60)
            }
        }
    }

    // MARK: - 执行裁剪

    private func cropAndDismiss() {
        if let cropped = cropImage(screenSize: screenSize) {
            onCrop(cropped)
        }
        dismiss()
    }

    // MARK: - 边界与缩放计算

    private func getMinScale(sw: CGFloat, sh: CGFloat) -> CGFloat {
        ImageCropGeometry.minScale(imageSize: normalizedImage.size, screenSize: CGSize(width: sw, height: sh))
    }

    private func clampedOffset(
        _ o: CGSize,
        screenW: CGFloat, screenH: CGFloat,
        cropW: CGFloat, cropH: CGFloat,
        currentScale: CGFloat
    ) -> CGSize {
        ImageCropGeometry.clampedOffset(
            o,
            imageSize: normalizedImage.size,
            screenSize: CGSize(width: screenW, height: screenH),
            currentScale: currentScale
        )
    }

    private func resistedOffset(
        _ o: CGSize,
        screenW: CGFloat, screenH: CGFloat,
        cropW: CGFloat, cropH: CGFloat,
        currentScale: CGFloat
    ) -> CGSize {
        ImageCropGeometry.resistedOffset(
            o,
            imageSize: normalizedImage.size,
            screenSize: CGSize(width: screenW, height: screenH),
            currentScale: currentScale
        )
    }

    // MARK: - 裁图核心算法

    private func cropImage(screenSize: CGSize) -> UIImage? {
        let s = normalizedImage.scale
        let rect = ImageCropGeometry.cropRectInImagePixels(
            imageSize: normalizedImage.size,
            screenSize: screenSize,
            scale: scale,
            offset: offset,
            imageScale: s
        )
        guard let cgImg = normalizedImage.cgImage?.cropping(to: rect) else { return nil }
        return UIImage(cgImage: cgImg, scale: s, orientation: .up) // 图像已被 normalized
    }
}

// MARK: - 裁剪几何（可单测的纯函数）

/// 背景裁剪的几何换算。裁剪框按 `min(可用宽, 可用高 × 比例)` 适配，
/// iPad 宽屏 / 横屏 / 分屏时都不会超出屏幕（CQ-2）。
enum ImageCropGeometry
{
    /// 裁剪框目标比例：9:19.5（iPhone 竖屏标准）。
    static let targetRatio: CGFloat = 9.0 / 19.5
    /// 裁剪框与屏幕边缘的最小留白（每边 20pt）。
    static let edgeMargin: CGFloat = 20

    /// 居中、始终落在 `screenSize` 内的裁剪框。
    static func cropRect(for screenSize: CGSize) -> CGRect
    {
        let usableWidth = max(screenSize.width - edgeMargin * 2, 0)
        let usableHeight = max(screenSize.height - edgeMargin * 2, 0)
        let width = min(usableWidth, usableHeight * targetRatio)
        let height = width / targetRatio
        return CGRect(
            x: (screenSize.width - width) / 2,
            y: (screenSize.height - height) / 2,
            width: width,
            height: height
        )
    }

    /// `.scaledToFill()` 把图片铺满屏幕时的基础缩放。
    static func fillScale(imageSize: CGSize, screenSize: CGSize) -> CGFloat
    {
        max(screenSize.width / max(imageSize.width, 1), screenSize.height / max(imageSize.height, 1))
    }

    /// 保证图片缩小到极限时，依然能盖住中间的裁剪框。
    static func minScale(imageSize: CGSize, screenSize: CGSize) -> CGFloat
    {
        let crop = cropRect(for: screenSize)
        let fill = fillScale(imageSize: imageSize, screenSize: screenSize)
        let baseWidth = imageSize.width * fill
        let baseHeight = imageSize.height * fill
        return max(crop.width / max(baseWidth, 1), crop.height / max(baseHeight, 1))
    }

    static func maxOffset(imageSize: CGSize, screenSize: CGSize, currentScale: CGFloat) -> CGSize
    {
        let crop = cropRect(for: screenSize)
        let fill = fillScale(imageSize: imageSize, screenSize: screenSize)
        let renderedWidth = imageSize.width * fill * currentScale
        let renderedHeight = imageSize.height * fill * currentScale
        return CGSize(
            width: max(0, (renderedWidth - crop.width) / 2),
            height: max(0, (renderedHeight - crop.height) / 2)
        )
    }

    static func clampedOffset(
        _ offset: CGSize,
        imageSize: CGSize,
        screenSize: CGSize,
        currentScale: CGFloat
    ) -> CGSize
    {
        let limit = maxOffset(imageSize: imageSize, screenSize: screenSize, currentScale: currentScale)
        return CGSize(
            width: min(limit.width, max(-limit.width, offset.width)),
            height: min(limit.height, max(-limit.height, offset.height))
        )
    }

    static func resistedOffset(
        _ offset: CGSize,
        imageSize: CGSize,
        screenSize: CGSize,
        currentScale: CGFloat
    ) -> CGSize
    {
        let limit = maxOffset(imageSize: imageSize, screenSize: screenSize, currentScale: currentScale)
        func resist(_ value: CGFloat, limit: CGFloat) -> CGFloat
        {
            if value > limit { return limit + (value - limit) * 0.25 }
            if value < -limit { return -limit + (value + limit) * 0.25 }
            return value
        }
        return CGSize(
            width: resist(offset.width, limit: limit.width),
            height: resist(offset.height, limit: limit.height)
        )
    }

    /// 把屏幕坐标中的裁剪框换算为原图像素坐标。
    static func cropRectInImagePixels(
        imageSize: CGSize,
        screenSize: CGSize,
        scale: CGFloat,
        offset: CGSize,
        imageScale: CGFloat = 1
    ) -> CGRect
    {
        let crop = cropRect(for: screenSize)
        let fill = fillScale(imageSize: imageSize, screenSize: screenSize)
        let renderedWidth = imageSize.width * fill * scale
        let renderedHeight = imageSize.height * fill * scale
        let imageLeft = (screenSize.width - renderedWidth) / 2 + offset.width
        let imageTop = (screenSize.height - renderedHeight) / 2 + offset.height
        let toPixel = imageSize.width / max(renderedWidth, 1)
        return CGRect(
            x: (crop.minX - imageLeft) * toPixel * imageScale,
            y: (crop.minY - imageTop) * toPixel * imageScale,
            width: crop.width * toPixel * imageScale,
            height: crop.height * toPixel * imageScale
        )
    }
}

// MARK: - 三等分辅助线

private struct CropGridLines: View {
    let width: CGFloat
    let height: CGFloat

    var body: some View {
        ZStack {
            ForEach(1..<3) { i in
                Rectangle()
                                .fill(AdaptiveColors.cropGridOverlay)
                    .frame(width: 0.5, height: height)
                    .offset(x: width / 3 * CGFloat(i) - width / 2)
            }
            ForEach(1..<3) { i in
                Rectangle()
                                .fill(AdaptiveColors.cropGridOverlay)
                    .frame(width: width, height: 0.5)
                    .offset(y: height / 3 * CGFloat(i) - height / 2)
            }
        }
        .frame(width: width, height: height)
        .clipShape(RoundedRectangle(cornerRadius: 14))
    }
}

// MARK: - 扩展方法

extension View {
    /// 正确挖洞遮罩
    @ViewBuilder
    func reverseMask<M: View>(
        alignment: Alignment = .center,
        @ViewBuilder _ mask: () -> M
    ) -> some View {
        self.mask(
            ZStack(alignment: alignment) {
                Rectangle()
                mask().blendMode(.destinationOut)
            }
            .compositingGroup()
        )
    }
}

extension UIImage {
    /// 标准化图像方向，消除元数据旋转（关键！防止裁剪结果横向错乱）
    func normalized() -> UIImage {
        if imageOrientation == .up { return self }
        let format = UIGraphicsImageRendererFormat()
        format.scale = scale
        let renderer = UIGraphicsImageRenderer(size: size, format: format)
        return renderer.image { _ in
            draw(in: CGRect(origin: .zero, size: size))
        }
    }
}
