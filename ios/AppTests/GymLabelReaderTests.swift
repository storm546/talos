import UIKit
import XCTest
@testable import Talos

final class GymLabelReaderTests: XCTestCase {
    @MainActor
    func testReadsEquipmentLabelsWithoutAccountOrNetwork() async throws {
        for (label, expected) in [("TREADMILL", ["treadmill"]), ("RECEPTION", [])] {
            let size = CGSize(width: 940, height: 240)
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1
            let image = UIGraphicsImageRenderer(size: size, format: format).jpegData(withCompressionQuality: 1) { context in
                UIColor.white.setFill()
                context.fill(CGRect(origin: .zero, size: size))
                (label as NSString).draw(at: CGPoint(x: 60, y: 70), withAttributes: [
                    .foregroundColor: UIColor.black, .font: UIFont.systemFont(ofSize: 64, weight: .medium),
                ])
            }
            let labels = try await GymLabelReader.read(image)
            XCTAssertEqual(Set(labels), Set(expected))
        }
    }
}
