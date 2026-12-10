import ImageIO
@testable import Talos
import UIKit
import UniformTypeIdentifiers
import XCTest

final class LocalPhotoTests: XCTestCase {
    @MainActor
    func testProgressPhotoRemovesLocationAndDownsamplesPixels() throws {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let photo = UIGraphicsImageRenderer(size: CGSize(width: 2_000, height: 100), format: format).image { context in
            UIColor.blue.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 2_000, height: 100))
        }
        let bytes = NSMutableData()
        let destination = try XCTUnwrap(CGImageDestinationCreateWithData(bytes as CFMutableData,
            UTType.jpeg.identifier as CFString, 1, nil))
        let gps: [String: Any] = [
            kCGImagePropertyGPSLatitude as String: 1.0,
            kCGImagePropertyGPSLatitudeRef as String: "N",
            kCGImagePropertyGPSLongitude as String: 1.0,
            kCGImagePropertyGPSLongitudeRef as String: "E"
        ]
        let image = try XCTUnwrap(photo.cgImage)
        CGImageDestinationAddImage(destination, image, [kCGImagePropertyGPSDictionary as String: gps] as CFDictionary)
        XCTAssertTrue(CGImageDestinationFinalize(destination))
        let tagged = try XCTUnwrap(CGImageSourceCreateWithData(bytes as CFData, nil))
        let original = try XCTUnwrap(CGImageSourceCopyPropertiesAtIndex(tagged, 0, nil) as? [String: Any])
        XCTAssertNotNil(original[kCGImagePropertyGPSDictionary as String])

        let cleaned = try LocalPhoto.jpegForProgressPhoto(bytes as Data)
        let stored = try XCTUnwrap(CGImageSourceCreateWithData(cleaned as CFData, nil))
        let properties = try XCTUnwrap(CGImageSourceCopyPropertiesAtIndex(stored, 0, nil) as? [String: Any])
        XCTAssertNil(properties[kCGImagePropertyGPSDictionary as String])
        XCTAssertEqual(properties[kCGImagePropertyPixelWidth as String] as? Int, 1_600)
    }
}
