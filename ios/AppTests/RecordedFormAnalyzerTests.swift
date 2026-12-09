import CoreMedia
import Foundation
@testable import Talos
import XCTest

final class RecordedFormAnalyzerTests: XCTestCase {
    func testSharedCatalogueAndSquatMetrics() throws {
        let catalogue = RecordedFormAnalyzer.catalogue
        let squat = try XCTUnwrap(catalogue.first { $0.id == "squat" })
        XCTAssertFalse(squat.experimental)
        XCTAssertTrue(catalogue.contains { $0.isHold })
        XCTAssertTrue(catalogue.contains { $0.experimental })
        XCTAssertTrue(catalogue.contains { $0.id == "single_leg_squat" && $0.sided })

        let clip = RecordedPoseClip(duration: 4, aspect: 1, frames: (0...200).map(squatFrame))
        let analysis = try RecordedFormAnalyzer.measure(clip, exercise: squat, side: nil)
        XCTAssertEqual(analysis.result.view, "front")
        XCTAssertEqual(analysis.result.summary.repetitionCount, 1)
        XCTAssertEqual(analysis.result.repetitions.map(\.status), ["complete"])
        XCTAssertEqual(analysis.reviewedRepetitions(for: squat), 1)
        let depth = try XCTUnwrap(analysis.result.repetitions.first?.depth)
        XCTAssertEqual(depth, 100, accuracy: 0.2)

        let upload = try analysis.uploadBody()
        XCTAssertEqual(try analysis.uploadBody(), upload, "A retry must keep its receipt ID")
        let fields = try XCTUnwrap(JSONSerialization.jsonObject(with: upload) as? [String: Any])
        XCTAssertEqual(Set(fields.keys), ["exercise", "side", "view", "fps", "quality", "summary", "warnings",
                                          "repetitions", "source", "client_id"])
        XCTAssertEqual(fields["source"] as? String, "video")
        XCTAssertEqual(fields["client_id"] as? String, analysis.clientID.uuidString.lowercased())
    }

    func testLiveSetShowsCountAndFinishesWithMetricsOnly() throws {
        let exercise = try XCTUnwrap(RecordedFormAnalyzer.catalogue.first { $0.id == "squat" })
        let tracker = LiveFormTracker(exercise: exercise, side: nil)
        let standing = squatFrame(0)
        let notVisible = Array(repeating: RecordedPoseClip.Point(x: 0, y: 0, z: 0, visibility: 0), count: 33)
        let absent = try tracker.receive(time: 0, image: notVisible, world: notVisible, aspect: 1)
        guard case .frame(let framing) = absent else { return XCTFail("An empty pose must request framing") }
        XCTAssertEqual(framing.guide, .framing)
        XCTAssertFalse(tracker.canStart)

        var countdown = false
        for index in 1...160 {
            let update = try tracker.receive(time: Int64(index * 25), image: standing.image, world: standing.world, aspect: 1)
            if case .frame(let snapshot) = update, snapshot.guide == .countdown(3) { countdown = true }
            if tracker.running { break }
        }
        XCTAssertTrue(countdown)
        XCTAssertTrue(tracker.running, "Holding the ready position must start the set")

        var counted = false
        for index in 0...200 {
            let frame = squatFrame(index)
            let update = try tracker.receive(time: 4_100 + frame.milliseconds, image: frame.image, world: frame.world, aspect: 1)
            if case .frame(let snapshot) = update, snapshot.complete == 1 { counted = true }
        }
        XCTAssertTrue(counted, "A complete visible repetition must count before the set ends")

        let analysis = try tracker.finish()
        XCTAssertFalse(tracker.running)
        XCTAssertEqual(analysis.source, .live)
        XCTAssertEqual(analysis.result.summary.repetitionCount, 1)
        XCTAssertEqual(analysis.reviewedRepetitions(for: exercise), 1)
        let fields = try XCTUnwrap(JSONSerialization.jsonObject(with: analysis.uploadBody()) as? [String: Any])
        XCTAssertEqual(Set(fields.keys), ["exercise", "side", "view", "fps", "quality", "summary", "warnings",
                                          "repetitions", "source", "mode", "client_id"])
        XCTAssertEqual(fields["source"] as? String, "live")
        XCTAssertEqual(fields["mode"] as? String, "reps")
    }

    func testWorkoutReviewRejectsSideMismatchAndBrokenRepCounts() throws {
        let squat = try XCTUnwrap(RecordedFormAnalyzer.workoutExercise(named: "BACK SQUAT"))
        XCTAssertNil(RecordedFormAnalyzer.workoutExercise(named: "Plank"))
        XCTAssertNil(RecordedFormAnalyzer.workoutExercise(named: "Reverse lunge"))
        let one = try RecordedFormAnalyzer.measure(
            RecordedPoseClip(duration: 4, aspect: 1, frames: (0...200).map(squatFrame)), exercise: squat, side: nil
        )
        var fields = try XCTUnwrap(JSONSerialization.jsonObject(with: one.uploadBody()) as? [String: Any])
        fields["side"] = "L"
        let sided = try RecordedFormAnalysis(metricsJSON: JSONSerialization.data(withJSONObject: fields))
        XCTAssertNil(sided.reviewedRepetitions(for: squat))
        fields["side"] = NSNull()
        var rows = try XCTUnwrap(fields["repetitions"] as? [[String: Any]])
        rows[0]["index"] = 2
        fields["repetitions"] = rows
        let outOfOrder = try RecordedFormAnalysis(metricsJSON: JSONSerialization.data(withJSONObject: fields))
        XCTAssertNil(outOfOrder.reviewedRepetitions(for: squat))
        rows[0]["index"] = 1
        rows[0]["status"] = "partial"
        fields["repetitions"] = rows
        let falseCount = try RecordedFormAnalysis(metricsJSON: JSONSerialization.data(withJSONObject: fields))
        XCTAssertNil(falseCount.reviewedRepetitions(for: squat))
    }

    private func squatFrame(_ index: Int) -> RecordedPoseClip.PoseFrame {
        typealias Point = RecordedPoseClip.Point
        let seconds = Double(index) / 50
        let phase = seconds - 0.5
        let depth = max(0, min(phase, 1, 2.4 - phase))
        let angle = Double.pi * 50 * depth / 180
        let height = 0.25 * cos(angle)
        let bend = 0.25 * sin(angle)
        var image = Array(repeating: Point(x: 0.5, y: 0.2, z: 0, visibility: 1), count: 33)
        var world = image
        for (hip, x) in [(23, Float(0.65)), (24, Float(0.35))] {
            image[hip] = Point(x: x, y: Float(0.9 - 2 * height), z: 0, visibility: 1)
            image[hip + 2] = Point(x: x, y: Float(0.9 - height), z: 0, visibility: 1)
            image[hip + 4] = Point(x: x, y: 0.9, z: 0, visibility: 1)
            world[hip] = Point(x: x, y: 0, z: 0, visibility: 1)
            world[hip + 2] = Point(x: x, y: Float(height), z: Float(-bend), visibility: 1)
            world[hip + 4] = Point(x: x, y: Float(2 * height), z: 0, visibility: 1)
        }
        image[11] = Point(x: 0.7, y: 0.15, z: 0, visibility: 1)
        image[12] = Point(x: 0.3, y: 0.15, z: 0, visibility: 1)
        let milliseconds = Int64(index * 20)
        return RecordedPoseClip.PoseFrame(time: CMTime(value: milliseconds, timescale: 1000), milliseconds: milliseconds,
                                          image: image, world: world)
    }
}
