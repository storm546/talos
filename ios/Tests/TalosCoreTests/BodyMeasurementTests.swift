import Foundation
import XCTest
@testable import TalosCore

final class BodyMeasurementTests: XCTestCase {
    func testTapeWriteOmitsHeightSexEstimateAndFabricatedDate() throws {
        let write = try XCTUnwrap(BodyMeasurement.Write(girths: [.waist: 83.5, .arm: 36.5]))
        let payload = try fields(write)
        XCTAssertEqual(Set(payload.keys), ["kind", "client_id", "waist_cm", "arm_cm"])
        XCTAssertEqual(payload["kind"] as? String, "body")
        XCTAssertEqual(payload["waist_cm"] as? Double, 83.5)
        XCTAssertEqual(payload["arm_cm"] as? Double, 36.5)
        XCTAssertNotNil((payload["client_id"] as? String).flatMap(UUID.init(uuidString:)))
        XCTAssertNil(BodyMeasurement.Write(girths: [:]))
        XCTAssertNil(BodyMeasurement.Write(girths: [.waist: 9.99]))
        XCTAssertNil(BodyMeasurement.Write(girths: [.waist: 250.01]))
        XCTAssertNil(BodyMeasurement.Write(girths: [.waist: .nan]))
    }

    func testOptionalEstimateRequiresAllFormulaInputs() throws {
        let female = BodyMeasurement.EstimateInput(heightCM: 165, sex: .female)
        XCTAssertNil(BodyMeasurement.Write(girths: [.waist: 72, .neck: 33], estimate: female))
        XCTAssertNil(BodyMeasurement.Write(girths: [.waist: 72, .neck: 33], estimate: .init(heightCM: 99, sex: .male)))
        let write = try XCTUnwrap(BodyMeasurement.Write(girths: [.waist: 72, .neck: 33, .hip: 98], estimate: female))
        let payload = try fields(write)
        XCTAssertEqual(payload["sex"] as? String, "female")
        XCTAssertEqual(payload["height_cm"] as? Double, 165)
        XCTAssertNil(payload["body_fat_pct"])
    }

    func testHistoryValidatesOwnerAndKindAndUsesLocalDateOfServerTimestamp() throws {
        let body = try row(athlete: 5, kind: "body")
        let records = try BodyMeasurement.checkedPage([body], athlete: 5)
        let record = try XCTUnwrap(records.first)
        let date = try XCTUnwrap(record.date)
        let local = try XCTUnwrap(TimeZone(identifier: "Europe/Sofia"))
        XCTAssertEqual(talosDay(date, timeZone: .gmt), "2026-03-28")
        XCTAssertEqual(talosDay(date, timeZone: local), "2026-03-29")
        XCTAssertEqual(record[.waist], 83)
        XCTAssertNil(record[.arm])
        let estimate = try XCTUnwrap(record.estimate)
        XCTAssertEqual(estimate.percent, 16.4)
        XCTAssertEqual(estimate.typicalError, 3.5)
        XCTAssertThrowsError(try BodyMeasurement.checkedPage([body], athlete: 6))
        XCTAssertThrowsError(try BodyMeasurement.checkedPage([body, body], athlete: 5))
        XCTAssertThrowsError(try BodyMeasurement.checkedPage([row(athlete: 5, kind: "sprint")], athlete: 5))
        XCTAssertNotNil(BodyMeasurement.date("2026-03-28T22:30:45Z"))
        XCTAssertNil(BodyMeasurement.date("2026-03-28"))
    }

    private func fields(_ write: BodyMeasurement.Write) throws -> [String: Any] {
        try XCTUnwrap(JSONSerialization.jsonObject(with: write.body) as? [String: Any])
    }

    private func row(athlete: Int, kind: String) throws -> BodyMeasurement.Record {
        let data = Data("""
        {"id":9,"athlete_id":\(athlete),"kind":"\(kind)","created_at":"2026-03-28T22:30:45.123456+00:00",
         "waist_cm":83,"neck_cm":36,"body_fat_pct":16.4,"body_fat_error_pct":3.5,"height_cm":178,"sex":"male"}
        """.utf8)
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return try decoder.decode(BodyMeasurement.Record.self, from: data)
    }
}
