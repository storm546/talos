import Foundation
import XCTest
@testable import TalosCore

final class AthleteRecordsTests: XCTestCase {
    func testRealResponseFieldsKeepSeparateMetricsAndPreviousValues() throws {
        let payload = #"""
        {"athlete_id":1,"excluded_jumps":2,"records":[
            {"source":"set_log","source_id":9,"measure":"estimated_1rm","unit":"kg","value":82,"date":"2026-12-01","new":true,
             "exercise_id":4,"exercise":"Клек","reps":5,"previous":{"value":78,"date":"2026-11-28","source_id":8,"reps":5}},
            {"source":"set_log","source_id":9,"measure":"heaviest_set","unit":"kg","value":70,"date":"2026-12-01","new":true,
             "exercise_id":4,"exercise":"Клек","reps":5,"previous":{"value":67.5,"date":"2026-11-28","source_id":8,"reps":4}},
            {"source":"set_log","source_id":17,"measure":"most_reps","unit":"reps","value":6,"date":"2026-12-01","new":false,
             "exercise_id":5,"exercise":"Набиране","reps":6,"previous":null},
            {"source":"jump","source_id":9,"measure":"jump_height","unit":"cm","value":42,"date":"2026-12-02T00:01:00+00:00",
             "view":"side","fps_class":120,"margin":5.1,"new":false,"previous":null},
            {"source":"measurement","source_id":9,"measure":"sprint_time","unit":"ms","value":3480,"date":"2026-12-02T00:01:00+00:00",
             "distance_m":20,"start":"crossing","new":false,"previous":null}
        ]}
        """#
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let result = try decoder.decode(AthleteRecords.self, from: Data(payload.utf8))
        XCTAssertEqual(result.athleteId, 1)
        XCTAssertEqual(result.excludedJumps, 2)
        XCTAssertEqual(result.strength.map(\.id), [4, 5])
        XCTAssertEqual(result.strength[0].records.map(\.measure), ["heaviest_set", "estimated_1rm"])
        XCTAssertEqual(result.strength[0].records[0].previous?.reps, 4)
        XCTAssertEqual(Set(result.records.map(\.id)).count, result.records.count)
        XCTAssertEqual(result.records[3].fpsClass, 120)
        XCTAssertEqual(result.records[4].distanceM, 20)
    }
}
