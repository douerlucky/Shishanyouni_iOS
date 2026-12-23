import CoreGraphics
import Testing
@testable import shishanyouni

/// CQ-2：裁剪框自适应与旋转后的几何。
struct AppAccountCropGeometryTests
{
    private let ratio = 9.0 / 19.5

    @Test("iPhone 竖屏：裁剪框保持 9:19.5，居中且不越界")
    func iPhonePortrait()
    {
        let screen = CGSize(width: 393, height: 852)
        let rect = ImageCropGeometry.cropRect(for: screen)
        #expect(abs(rect.width / rect.height - ratio) < 0.0001)
        #expect(rect.width == 353)
        #expect(rect.minX >= 0 && rect.maxX <= screen.width)
        #expect(rect.minY >= 0 && rect.maxY <= screen.height)
        #expect(abs(rect.midX - screen.width / 2) < 0.001)
        #expect(abs(rect.midY - screen.height / 2) < 0.001)
    }

    @Test("iPad 竖屏：裁剪框受可用高度限制，不再超出屏幕")
    func iPadPortraitFits()
    {
        let screen = CGSize(width: 834, height: 1194)
        let rect = ImageCropGeometry.cropRect(for: screen)
        #expect(rect.height <= screen.height - ImageCropGeometry.edgeMargin * 2 + 0.001)
        #expect(rect.width <= screen.width - ImageCropGeometry.edgeMargin * 2 + 0.001)
        #expect(rect.minY >= ImageCropGeometry.edgeMargin - 0.001)
        #expect(rect.maxY <= screen.height - ImageCropGeometry.edgeMargin + 0.001)
        #expect(rect.height > rect.width)
    }

    @Test("横屏 / 旋转后的新尺寸：裁剪框仍居中并落在屏幕内")
    func landscapeFits()
    {
        for screen in [CGSize(width: 1194, height: 834), CGSize(width: 852, height: 393)]
        {
            let rect = ImageCropGeometry.cropRect(for: screen)
            #expect(rect.minX >= 0 && rect.maxX <= screen.width)
            #expect(rect.minY >= 0 && rect.maxY <= screen.height)
            #expect(abs(rect.midX - screen.width / 2) < 0.001)
            #expect(abs(rect.midY - screen.height / 2) < 0.001)
        }
    }

    @Test("minScale 保证图片缩小到极限仍能盖住裁剪框")
    func minScaleCoversCrop()
    {
        let screen = CGSize(width: 393, height: 852)
        let image = CGSize(width: 4000, height: 3000)
        let crop = ImageCropGeometry.cropRect(for: screen)
        let fill = ImageCropGeometry.fillScale(imageSize: image, screenSize: screen)
        let minScale = ImageCropGeometry.minScale(imageSize: image, screenSize: screen)
        #expect(image.width * fill * minScale >= crop.width - 0.001)
        #expect(image.height * fill * minScale >= crop.height - 0.001)
    }

    @Test("偏移被夹紧在图片边界内，阻尼偏移可短暂越界")
    func offsetClamping()
    {
        let screen = CGSize(width: 393, height: 852)
        let image = CGSize(width: 4000, height: 3000)
        let limit = ImageCropGeometry.maxOffset(imageSize: image, screenSize: screen, currentScale: 1)
        let clamped = ImageCropGeometry.clampedOffset(
            CGSize(width: 99999, height: -99999),
            imageSize: image,
            screenSize: screen,
            currentScale: 1
        )
        #expect(clamped.width == limit.width)
        #expect(clamped.height == -limit.height)
        let resisted = ImageCropGeometry.resistedOffset(
            CGSize(width: limit.width + 40, height: 0),
            imageSize: image,
            screenSize: screen,
            currentScale: 1
        )
        #expect(resisted.width > limit.width)
        #expect(abs(resisted.width - (limit.width + 10)) < 0.001)
    }

    @Test("裁图像素矩形随 imageScale 缩放并保持在图片范围内")
    func cropPixelRect()
    {
        let screen = CGSize(width: 393, height: 852)
        let image = CGSize(width: 1000, height: 2000)
        let rect = ImageCropGeometry.cropRectInImagePixels(
            imageSize: image,
            screenSize: screen,
            scale: 1,
            offset: .zero
        )
        #expect(rect.minX >= 0 && rect.maxX <= image.width)
        #expect(rect.minY >= 0 && rect.maxY <= image.height)
        #expect(abs(rect.width / rect.height - ratio) < 0.01)

        let scaled = ImageCropGeometry.cropRectInImagePixels(
            imageSize: image,
            screenSize: screen,
            scale: 1,
            offset: .zero,
            imageScale: 2
        )
        #expect(abs(scaled.width - rect.width * 2) < 0.001)
        #expect(abs(scaled.height - rect.height * 2) < 0.001)
    }
}
