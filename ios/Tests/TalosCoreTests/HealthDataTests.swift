import Foundation
import XCTest
@testable import TalosCore

final class HealthDataTests: XCTestCase {
    private let watch = HealthSource(identifier: "fitness#watch", name: "Apple Watch")
    private let phone = HealthSource(identifier: "other", name: "Other health app")
    func testPublisherListUsesBundleIdentityAndKeepsAppsWithIdenticalNames() {
        let a = HealthSource(identifier: "app.a", name: "Tracker")
        let b = HealthSource(identifier: "app.b", name: "Tracker")
        let c = HealthSource(identifier: "app.c", name: "Band")
        let available = HealthPublisherPreference.publishers([b, a, c, b, a])
        XCTAssertEqual(available.map(\.identifier), [c.identifier, a.identifier, b.identifier])
    }

    func testSavedPublisherSurvivesMissingSourceUntilThatProfileResetsIt() throws {
        let suite = "HealthPublisherPreferenceTests." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let selected = HealthSource(identifier: "com.example.tracker", name: "Tracker")
        let owner = "https://club.example#27"
        let otherOwner = "https://other.example#27"
        XCTAssertNil(HealthPublisherPreference.selection(owner: owner, defaults: defaults))
        HealthPublisherPreference.save(selected, owner: owner, defaults: defaults)
        HealthPublisherPreference.save(phone, owner: otherOwner, defaults: defaults)
        HealthPublisherPreference.save(phone, owner: nil, defaults: defaults)
        XCTAssertNil(HealthPublisherPreference.selection(owner: "guest", defaults: defaults))

        let saved = try XCTUnwrap(HealthPublisherPreference.selection(owner: owner, defaults: defaults))
        XCTAssertEqual(saved.identifier, selected.identifier)
        XCTAssertEqual(saved.name, selected.name)
        XCTAssertFalse(HealthPublisherPreference.publishers([phone]).contains(saved))
        XCTAssertTrue(HealthPublisherPreference.publishers([
            HealthSource(identifier: saved.identifier, name: "Renamed publisher")
        ]).contains(saved))
        HealthPublisherPreference.save(nil, owner: owner, defaults: defaults)
        XCTAssertNil(HealthPublisherPreference.selection(owner: owner, defaults: defaults))
        XCTAssertEqual(HealthPublisherPreference.selection(owner: otherOwner, defaults: defaults), phone)
        XCTAssertEqual(HealthPublisherPreference.selection(owner: nil, defaults: defaults), phone)
    }

    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Sofia")!
        return calendar
    }

    func testReadingsUseLocalDayAndKeepSDNNSeparate() throws {
        // On this date in Sofia, 21:00 UTC is 00:00 on the next local day.
        let now = date("2026-07-12T08:00:00Z")
        let preview = HealthPreview(
            now: now, calendar: calendar,
            restingHeartRate: [sample(65, at: "2026-07-11T07:59:59Z"), sample(59.5, at: "2026-07-12T06:00:00Z")],
            hrvSDNN: [sample(42.4, at: "2026-07-12T01:00:00Z"), sample(0, at: "2026-07-12T07:00:00Z")],
            weight: [sample(72, at: "2026-07-11T20:59:59Z"), sample(73.123, at: "2026-07-11T21:00:00Z")],
            steps: 0
        )
        XCTAssertEqual(preview.restingHeartRate?.value, 60)
        XCTAssertEqual(preview.hrvSDNN?.value, 42.4)
        XCTAssertEqual(preview.weight?.value, 73.1)
        XCTAssertEqual(preview.steps, 0)
        XCTAssertFalse(preview.estimatedRestingRate)
        XCTAssertFalse(preview.isEmpty)

        let checkin = try XCTUnwrap(JSONSerialization.jsonObject(with: CheckInFields().payload()) as? [String: Any])
        XCTAssertNil(checkin["hrv_sdnn"])
        XCTAssertNil(checkin["hrv_rmssd"])
    }

    func testMainSleepMergesStagesFromOneSourceAndUsesThatSourceForPulse() throws {
        let now = date("2026-07-12T08:00:00Z")
        let preview = HealthPreview(
            now: now, calendar: calendar,
            pulse: [
                sample(62, at: "2026-07-11T20:00:00Z"), sample(64, at: "2026-07-11T20:02:00Z"),
                sample(66, at: "2026-07-11T20:04:59Z"), sample(180, at: "2026-07-11T20:05:00Z"),
                sample(10, at: "2026-07-11T22:00:00Z"), sample(20, at: "2026-07-11T22:00:00Z"),
                sample(40, at: "2026-07-11T23:00:00Z", source: phone),
                sample(41, at: "2026-07-11T23:01:00Z", source: phone),
                sample(42, at: "2026-07-11T23:02:00Z", source: phone)
            ],
            asleep: [
                sleep(from: "2026-07-12T07:00:00Z", to: "2026-07-12T07:20:00Z"),
                sleep(from: "2026-07-11T20:00:00Z", to: "2026-07-11T22:00:00Z"),
                sleep(from: "2026-07-11T22:30:00Z", to: "2026-07-12T04:30:00Z"),
                sleep(from: "2026-07-12T03:30:00Z", to: "2026-07-12T06:30:00Z", source: phone)
            ]
        )
        let night = try XCTUnwrap(preview.sleep)
        XCTAssertEqual(night.period.start, date("2026-07-11T20:00:00Z"))
        XCTAssertEqual(night.period.end, date("2026-07-12T04:30:00Z"))
        XCTAssertEqual(night.source, watch)
        XCTAssertEqual(preview.restingHeartRate?.value, 64)
        XCTAssertEqual(preview.restingHeartRate?.source, watch)
        XCTAssertEqual(preview.restingHeartRate?.date, night.period.end)
        XCTAssertTrue(preview.estimatedRestingRate)
    }

    func testUnavailableAndOutOfBoundsValuesStayMissing() {
        let now = date("2026-07-12T08:00:00Z")
        let preview = HealthPreview(now: now, calendar: calendar,
                                    restingHeartRate: [sample(151, at: "2026-07-12T06:00:00Z")],
                                    hrvSDNN: [sample(0, at: "2026-07-12T06:00:00Z")],
                                    weight: [sample(72, at: "2026-07-11T20:59:59Z"),
                                             sample(401, at: "2026-07-12T06:00:00Z")],
                                    steps: -1)
        XCTAssertTrue(preview.isEmpty)
        XCTAssertFalse(preview.estimatedRestingRate)
    }

    func testWorkoutsCheckActualEndAndKeepActiveDuration() {
        let now = date("2026-07-12T08:00:00Z")
        let paused = workout(from: "2026-07-12T07:00:00Z", to: "2026-07-12T08:30:00Z", duration: 1800)
        let valid = workout(from: "2026-07-12T06:00:00Z", to: "2026-07-12T07:45:00Z", duration: 1800)
        let earlier = workout(from: "2026-07-11T16:00:00Z", to: "2026-07-11T16:30:00Z", duration: 1750)
        let old = workout(from: "2026-07-10T18:00:00Z", to: "2026-07-10T18:10:00Z", duration: 600)
        let short = workout(from: "2026-07-12T05:00:00Z", to: "2026-07-12T05:00:59Z", duration: 59)
        let preview = HealthPreview(now: now, calendar: calendar, workouts: [old, earlier, paused, valid, short])
        XCTAssertEqual(preview.workouts.map(\.id), [valid.id, earlier.id])
        XCTAssertEqual(preview.workouts.first?.duration, 1800)
        XCTAssertFalse(preview.hasReadings)
        XCTAssertFalse(preview.isEmpty)
    }

    private func sample(_ value: Double, at time: String, source: HealthSource? = nil) -> HealthReading<Double> {
        HealthReading(value: value, date: date(time), source: source ?? watch)
    }

    private func sleep(from start: String, to end: String, source: HealthSource? = nil) -> HealthSleep {
        HealthSleep(period: DateInterval(start: date(start), end: date(end)), source: source ?? watch)
    }

    private func workout(from start: String, to end: String, duration: TimeInterval) -> HealthWorkout {
        HealthWorkout(id: UUID(), start: date(start), duration: duration, source: watch, activity: 1, end: date(end))
    }

    private func date(_ string: String) -> Date {
        ISO8601DateFormatter().date(from: string)!
    }
}
