import XCTest
@testable import TalosCore

final class PhoneDiagnosticRunTests: XCTestCase {
    func testJumpCountsOnlyAtTheChosenRateAndSquatNeedsTheManualCount() {
        let trials = PhoneDiagnosticTrial.all
        XCTAssertEqual(trials.count, 23)
        XCTAssertEqual(trials[5].direction, "side")
        XCTAssertEqual(trials[10].plannedRate, 60)
        let fallback = PhoneDiagnosticRun(trial: trials[10], kind: .jump, outcome: .noFlight,
                                          targetRate: 30, observedRate: 29.97, elapsedMilliseconds: 7,
                                          thermal: "nominal", platform: "iPhone", model: "heavy")
        XCTAssertTrue(fallback.completesTrial)
        let wrongRate = PhoneDiagnosticRun(trial: trials[10], kind: .jump, outcome: .measured,
                                           targetRate: 60, observedRate: 30, elapsedMilliseconds: 7,
                                           thermal: "nominal", platform: "iPhone", model: "heavy")
        XCTAssertFalse(wrongRate.completesTrial)
        var set = PhoneDiagnosticRun(trial: trials[20], kind: .liveSquat, outcome: .measured, elapsedMilliseconds: 7,
                                     thermal: "nominal", platform: "iPhone", model: "lite", appReps: 4)
        XCTAssertFalse(set.completesTrial)
        set.humanReps = 5
        XCTAssertTrue(set.completesTrial)
    }

    func testExportUsesOnlyAggregatesAndEscapesSpreadsheetFormulas() {
        let pose = PhoneDiagnosticRun.Latency((1...20).map(Double.init))
        XCTAssertEqual(pose?.mean, 10.5)
        XCTAssertEqual(pose?.p95, 19.0)
        let row = PhoneDiagnosticRun(trial: PhoneDiagnosticTrial.all[0], kind: .jump, outcome: .measured,
                                     targetRate: 30, observedRate: 30, elapsedMilliseconds: 88, pose: pose,
                                     thermal: "nominal", platform: "=Some \"model\"", model: "heavy")
        let csv = PhoneDiagnosticRun.csv([row])
        XCTAssertTrue(csv.contains("\"'=Some \"\"model\"\"\""))
        XCTAssertTrue(csv.contains("20,10.500,19.000"))
        XCTAssertFalse(csv.contains("landmarks"))
        XCTAssertFalse(csv.contains("account"))
    }
}
