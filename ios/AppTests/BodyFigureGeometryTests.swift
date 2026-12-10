import XCTest
@testable import Talos

final class BodyFigureGeometryTests: XCTestCase {
    func testAllFourBundledBodiesParseWithValidBounds() throws {
        for female in [false, true] {
            for back in [false, true] {
                let name = "\(female ? "female" : "male")-\(back ? "back" : "front")"
                let body = try XCTUnwrap(BodyFigureGeometry.load(female: female, back: back), name)
                XCTAssertFalse(body.regions.isEmpty, name)
                XCTAssertNotNil(body.outline, name)
                for region in body.regions {
                    XCTAssertFalse(region.slug.isEmpty, name)
                    XCTAssertFalse(region.path.isEmpty, "\(name) \(region.slug)")
                }
                XCTAssertTrue(body.bounds.width > 100 && body.bounds.height > 100, name)
                XCTAssertTrue(body.bounds.minX.isFinite && body.bounds.maxY.isFinite, name)
            }
        }
    }

    func testPackedNumbersAndRepeatedGroups() throws {
        let path = try XCTUnwrap(BodyFigureGeometry.parse("M10-5L20.5.5 30-40H50V60Q1 2 3 4C1 2 3 4 5 6 7 8 9 10 11 12Z"))
        XCTAssertFalse(path.isEmpty)
        XCTAssertNil(BodyFigureGeometry.parse("M0 0l1 1"))
        XCTAssertNil(BodyFigureGeometry.parse("M0 0L1"))
        XCTAssertNil(BodyFigureGeometry.parse("M0 0C1 2 3 4 5 6 7 8 9 10Z"))
    }
}
