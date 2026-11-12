import XCTest
import CoreGraphics
import ImageIO
import Foundation
@testable import PaletteKit

final class ExtractionTests: XCTestCase {
    func testExtractsColorsFromImageData() async throws {
        let width = 120
        let height = 120
        let context = try XCTUnwrap(CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        context.setFillColor(CGColor(red: 0.1, green: 0.3, blue: 0.9, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width / 2, height: height))
        context.setFillColor(CGColor(red: 0.9, green: 0.4, blue: 0.1, alpha: 1))
        context.fill(CGRect(x: width / 2, y: 0, width: width / 2, height: height))
        let image = try XCTUnwrap(context.makeImage())
        let data = NSMutableData()
        let destination = try XCTUnwrap(CGImageDestinationCreateWithData(data, "public.png" as CFString, 1, nil))
        CGImageDestinationAddImage(destination, image, nil)
        XCTAssertTrue(CGImageDestinationFinalize(destination))

        let palette = try await PaletteExtractor().palette(
            from: .data(data as Data),
            options: ExtractionOptions(colorCount: 5, quality: .highest, colorSpace: .sRGB,
                                       ignoreWhite: false, quantizer: .cpu)
        )
        XCTAssertGreaterThanOrEqual(palette.count, 2)
        XCTAssertTrue(palette.contains { $0.rgb.b > $0.rgb.r })
        XCTAssertTrue(palette.contains { $0.rgb.r > $0.rgb.b })
    }
}
