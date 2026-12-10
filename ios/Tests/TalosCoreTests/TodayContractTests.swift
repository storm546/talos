import Foundation
import XCTest
@testable import TalosCore

final class TodayContractTests: XCTestCase {
    func testTodayPrimaryActionFollowsDraftRestPlansAndCheckInPriority() throws {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        func summary(_ fields: String) throws -> TodaySummary {
            try decoder.decode(TodaySummary.self, from: Data("""
            {"day":"2026-12-09","findings":[] ,\(fields)}
            """.utf8))
        }
        let rest = try summary(#""adjustment":{"mode":"rest"}"#)
        XCTAssertEqual(rest.primaryAction(hasDraft: true), .resumeWorkout)
        XCTAssertEqual(rest.primaryAction(hasDraft: false), .viewRest)
        let lighter = try summary(#""plan":{"items":[{"plan_id":5}],"adjusted":"lighter","logged":false}"#)
        XCTAssertEqual(lighter.primaryAction(hasDraft: false), .startLighter)
        let more = try summary(#""plan":{"items":[{"plan_id":5}],"more":1}"#)
        XCTAssertEqual(more.primaryAction(hasDraft: false), .choosePlan)
        let multiple = try summary(#""plan":{"items":[{"plan_id":5},{"plan_id":6}]}"#)
        XCTAssertEqual(multiple.primaryAction(hasDraft: false), .choosePlan)
        let scheduled = try summary(#""plan":{"items":[{"plan_id":5},{"plan_id":5}]}"#)
        XCTAssertEqual(scheduled.primaryAction(hasDraft: false), .startPlan)
        let logged = try summary(#""plan":{"items":[{"plan_id":5}],"logged":true},"checkin":{"done":true,"out_of":25}"#)
        XCTAssertEqual(logged.primaryAction(hasDraft: false), .openWorkouts)
        let empty = try summary(#""plan":null"#)
        XCTAssertEqual(empty.primaryAction(hasDraft: false), .checkIn)
    }

    func testBriefingValidatesTheDayAndPreservesCurrentAndStaleResults() throws {
        let decoder = JSONDecoder()
        let ready = try decoder.decode(TodayBriefing.self, from: Data("""
        {"day":"2026-12-09","text":"  Review the planned work.  ","stale":true}
        """.utf8))
        XCTAssertEqual(try ready.validated(day: "2026-12-09").advice, "Review the planned work.")
        XCTAssertTrue(ready.stale)
        XCTAssertThrowsError(try ready.validated(day: "2026-12-10"))
        let absent = try decoder.decode(TodayBriefing.self, from: Data("""
        {"day":"2026-12-09","text":null,"stale":false}
        """.utf8))
        XCTAssertNil(try absent.validated(day: "2026-12-09").advice)
        let invalid = try decoder.decode(TodayBriefing.self, from: Data("""
        {"day":"2026-12-09","text":" ","stale":true}
        """.utf8))
        XCTAssertThrowsError(try invalid.validated(day: "2026-12-09"))
    }

    func testStepPreferenceRequiresOptInAndSurvivesSessionRestore() throws {
        let saved = Data(#"{"server":"https://club.example","token":"session","user":{"id":4,"name":"Athlete","role":"athlete","clubId":1}}"#.utf8)
        var session = try JSONDecoder().decode(ClubSession.self, from: saved)
        XCTAssertNil(session.showsHealthSteps)
        session.showsHealthSteps = true
        let restored = try JSONDecoder().decode(ClubSession.self, from: JSONEncoder().encode(session))
        XCTAssertEqual(restored.showsHealthSteps, true)
        XCTAssertEqual(restored.owner, session.owner)
    }

    func testTodayReadsAnAdjustmentBesideNumericFactorsAndAnUnloggedDay() throws {
        let response = Data("""
        {
          "day": "2026-12-09",
          "readiness": {
            "status": "still_learning",
            "factors": [
              {"key":"adjustment","value":"Travel","unit":null,"state":"flagged"},
              {"key":"hrv","value":3.6888794541139363,"unit":"ln_ms","state":"usual"},
              {"key":"resting_hr","value":56.3,"unit":"bpm","baseline":{"mean":55.0},"state":"usual"}
            ]
          },
          "checkin": {"done":false,"wellbeing":null,"out_of":25},
          "nutrition": {"eaten":{"kcal":0,"protein_g":0},"target":null,"logs":0},
          "training": {"logged_load":null,"daily":[0,0,0,0,42,0,0]},
          "unread": 2,
          "next_session": {"id":38,"title":"Jump session","starts_at":"2026-12-10T09:00:00+02:00","place":"Main gym","test":"cmj"},
          "weight": null,
          "findings": [{"card":"readiness","tone":"neutral","title":"Still learning","text":"Needs more days"}]
        }
        """.utf8)
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let today = try decoder.decode(TodaySummary.self, from: response)
        XCTAssertNil(today.readiness?.factors.first?.value)
        XCTAssertEqual(today.readiness?.factors.first?.adjustment, "Travel")
        let hrv = try XCTUnwrap(today.readiness?.factors[1].displayedValue)
        XCTAssertEqual(hrv, 40, accuracy: 0.0001)
        XCTAssertEqual(today.readiness?.factors.last?.value, 56.3)
        XCTAssertEqual(today.readiness?.factors.last?.baseline?.mean, 55)
        XCTAssertNil(today.training?.loggedLoad)
        XCTAssertEqual(today.unread, 2)
        XCTAssertEqual(today.nextSession?.title, "Jump session")
        XCTAssertEqual(today.nextSession?.start, ISO8601DateFormatter().date(from: "2026-12-10T07:00:00Z"))
        XCTAssertEqual(today.findings.first?.text, "Needs more days")
    }

    func testTodayTrainingLoadDistinguishesZeroFromMissingAcrossServerVersions() throws {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase

        func loggedLoad(_ fields: String) throws -> Int? {
            let json = Data(#"{"daily":[0,0,0,0,42,0,0],\#(fields)}"#.utf8)
            return try decoder.decode(TodaySummary.Training.self, from: json).loggedLoad
        }

        let session = #"[{"id":7,"kind":"gym","minutes":20,"rpe":0,"load":0,"source":"manual"}]"#
        XCTAssertEqual(try loggedLoad(#""logged_load":0"#), 0)
        XCTAssertEqual(try loggedLoad(#""logged_load":80,"total_load":100,"sessions":[]"#), 80)
        XCTAssertNil(try loggedLoad(#""logged_load":null,"total_load":100,"sessions":\#(session)"#))
        XCTAssertEqual(try loggedLoad(#""total_load":0,"sessions":\#(session)"#), 0)
        XCTAssertEqual(try loggedLoad(#""total_load":100,"sessions":\#(session)"#), 100)
        XCTAssertNil(try loggedLoad(#""total_load":0,"sessions":[]"#))
        XCTAssertNil(try loggedLoad(#""total_load":0"#))
    }

    func testCheckInUsesServerFieldsWithoutHealthKitSDNN() throws {
        var fields = CheckInFields()
        XCTAssertFalse(fields.isValid)
        fields.sleep = 3
        fields.fatigue = 2
        fields.soreness = 4
        fields.stress = 3
        XCTAssertFalse(fields.isValid)
        fields.mood = 5
        fields.trainingMinutes = 20
        XCTAssertFalse(fields.isValid)
        fields.rpe = 0
        fields.restingHr = 50
        fields.bedtime = "23:00"
        XCTAssertFalse(fields.isValid)
        fields.wakeTime = "07:00"
        fields.hrvRmssd = 32.5
        XCTAssertTrue(fields.isValid)
        let payload = try XCTUnwrap(try JSONSerialization.jsonObject(with: fields.payload()) as? [String: Any])
        XCTAssertEqual(payload["resting_hr"] as? Int, 50)
        XCTAssertEqual(payload["rpe"] as? Int, 0)
        XCTAssertEqual(payload["training_minutes"] as? Int, 20)
        XCTAssertEqual(payload["hrv_rmssd"] as? Double, 32.5)
        XCTAssertEqual(payload["wake_time"] as? String, "07:00")
        XCTAssertNil(payload["hrv_sdnn"])
        fields.wakeTime = "24:00"
        XCTAssertFalse(fields.isValid)
    }

    func testClubURLAcceptsHTTPSAndRejectsCredentialBearingURLs() throws {
        XCTAssertEqual(try ClubAPI.serverURL(" https://TALOS.stormlabs.cloud/club/ ").absoluteString,
                       "https://talos.stormlabs.cloud/club")
        for value in ["http://talos.stormlabs.cloud", "https://user:pass@example.com/", "https://example.com?next=1"] {
            XCTAssertThrowsError(try ClubAPI.serverURL(value))
        }
    }

    func testTodayDecodesRecordsBodyFormAndWeekAndLegacyPayloadsStayNil() throws {
        let session = try JSONDecoder().decode(ClubSession.self, from: Data(
            #"{"server":"https://club.example","token":"t","user":{"id":4,"name":"A","role":"athlete","clubId":1}}"#.utf8))
        let scope = try XCTUnwrap(TodaySnapshot.Scope(session: session, day: "2026-12-09", language: "en"))
        let legacy = try TodaySnapshot(scope: scope, response: Data(#"{"day":"2026-12-09","findings":[]}"#.utf8)).summary()
        XCTAssertNil(legacy.records)
        XCTAssertNil(legacy.body)
        XCTAssertNil(legacy.form)
        XCTAssertNil(legacy.week)

        let response = Data(#"""
        {"day":"2026-12-09","findings":[],"secret":"x",
         "records":[{"measure":"cmj","value":42.5,"unit":"cm","date":"2026-12-08","reps":null,"exercise":null,
                     "name_bg":"Скок","name_en":"Jump","previous":{"value":40,"source_id":3,"reps":null}},
                    {"measure":"e1rm","value":100,"unit":"kg","date":"2026-12-08","reps":3,"exercise":"squat",
                     "name_bg":null,"name_en":null,"previous":null}],
         "body":{"day":"2026-12-01","pct":14.2,"error_pct":null,"series":[15,14.2],"first_day":"2026-11-01","first_pct":15},
         "form":{"exercise":null,"day":"2026-12-08","reps":8,"partial":null,"hold_ms":null,"notes":2},
         "week":{"week":"2026-W50","consistency":{"checkin":{"percent":80,"done":4,"days":5},"training":null,
                 "streak":{"weeks":3,"done":2,"target":3}}}}
        """#.utf8)
        let today = try TodaySnapshot(scope: scope, response: response).summary()
        XCTAssertEqual(today.records?.count, 2)
        XCTAssertEqual(today.records?.first?.previous?.value, 40)
        XCTAssertNil(today.records?.last?.previous)
        XCTAssertEqual(today.records?.last?.reps, 3)
        XCTAssertEqual(today.body?.pct, 14.2)
        XCTAssertNil(today.body?.errorPct)
        XCTAssertEqual(today.form?.reps, 8)
        XCTAssertEqual(today.form?.notes, 2)
        XCTAssertNil(today.form?.holdMs)
        XCTAssertEqual(today.week?.week, "2026-W50")
        XCTAssertEqual(today.week?.consistency.checkin?.percent, 80)
        XCTAssertNil(today.week?.consistency.training)
        XCTAssertEqual(today.week?.consistency.streak?.weeks, 3)
    }
}
