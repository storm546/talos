import Foundation
import XCTest
@testable import TalosCore

final class GymEquipmentTests: XCTestCase {
    private func defaults() -> UserDefaults {
        let name = "gym-equipment-\(UUID().uuidString)"
        let store = UserDefaults(suiteName: name)!
        addTeardownBlock { store.removePersistentDomain(forName: name) }
        return store
    }

    func testParsingKeepsKnownLabelsOnceInCanonicalOrder() throws {
        let data = Data(#"{"equipment":["bench","treadmill","spaceship","bench","dumbbell"]}"#.utf8)
        let labels = try JSONDecoder().decode(GymEquipment.Labels.self, from: data)
        XCTAssertEqual(labels.equipment, ["dumbbell", "bench", "treadmill"])
    }

    func testParsingEmptyAndMalformed() throws {
        let empty = try JSONDecoder().decode(GymEquipment.Labels.self, from: Data(#"{"equipment":[]}"#.utf8))
        XCTAssertTrue(empty.equipment.isEmpty)
        XCTAssertThrowsError(try JSONDecoder().decode(GymEquipment.Labels.self, from: Data(#"{"items":[]}"#.utf8)))
    }

    func testMergeCombinesDraftAndPhotosAndIgnoresUnknown() {
        let merged = GymEquipment.merge(draft: ["barbell", "nonsense"], labels: [["bench"], ["bench", "rack"], []])
        XCTAssertEqual(merged, ["barbell", "bench", "rack"])
    }

    @MainActor
    func testRetryAndLocalRecoveryOnlyReadPendingPhotos() async throws {
        let photos = [Data([1]), Data([2]), Data([3])]
        var cloud: [Data] = []
        let first = try await GymEquipment.readPhotos(photos) { jpeg in
            cloud.append(jpeg)
            if jpeg == photos[1] { throw ClubError.http(503) }
            return jpeg == photos[0] ? ["bench", "rack"] : []
        }
        XCTAssertEqual(cloud, photos)
        XCTAssertEqual(first.remaining, [photos[1]])
        var draft = first.applying(to: ["band"], deselected: [])
        XCTAssertEqual(draft, ["bench", "rack", "band"])
        draft.remove("bench")

        let retry = try await GymEquipment.readPhotos(first.remaining) { jpeg in
            cloud.append(jpeg)
            throw ClubError.http(503)
        }
        XCTAssertEqual(cloud, photos + [photos[1]])
        XCTAssertEqual(retry.remaining, [photos[1]])
        var local: [Data] = []
        let recovered = try await GymEquipment.readPhotos(retry.remaining) { jpeg in
            local.append(jpeg)
            return GymEquipment.detect(inText: ["FLAT BENCH", "TREADMILL"])
        }
        XCTAssertEqual(local, [photos[1]])
        XCTAssertEqual(cloud.count, 4)
        XCTAssertTrue(recovered.remaining.isEmpty)
        XCTAssertEqual(recovered.applying(to: draft, deselected: ["bench"]), ["rack", "band", "treadmill"])
    }

    @MainActor
    func testExpiredSessionStopsReadingFurtherPhotos() async {
        var attempts = 0
        do {
            _ = try await GymEquipment.readPhotos([Data([1]), Data([2])]) { _ in
                attempts += 1
                throw ClubError.http(401)
            }
            XCTFail("Expected an expired session")
        } catch {
            XCTAssertEqual(error as? ClubError, .http(401))
        }
        XCTAssertEqual(attempts, 1)
    }

    func testSavesAreSeparatePerOwnerAndGuest() {
        let store = defaults()
        XCTAssertNil(GymEquipment.saved(owner: nil, defaults: store))
        GymEquipment.save(["dumbbell"], owner: "https://a#1", defaults: store)
        GymEquipment.save(["cable", "bogus"], owner: "https://a#2", defaults: store)
        GymEquipment.save([], owner: nil, defaults: store)
        XCTAssertEqual(GymEquipment.saved(owner: "https://a#1", defaults: store), ["dumbbell"])
        XCTAssertEqual(GymEquipment.saved(owner: "https://a#2", defaults: store), ["cable"])
        XCTAssertEqual(GymEquipment.saved(owner: nil, defaults: store), [])
        XCTAssertNil(GymEquipment.saved(owner: "https://a#3", defaults: store))
    }

    @MainActor
    func testKitSaveAndLaterPresetChoicesAreScopedToOneProfile() {
        let store = defaults()
        let club = "https://a#1"
        let filters = ExerciseEquipmentFilters(defaults: store)
        filters.select(.home, owner: club)
        filters.save(["dumbbell"], owner: nil)
        XCTAssertEqual(filters.selection(owner: nil).preset, .mine)
        XCTAssertEqual(filters.selection(owner: nil).kit, ["dumbbell"])
        XCTAssertEqual(filters.selection(owner: club).preset, .home)
        XCTAssertEqual(filters.selection(owner: "https://a#2").preset, .any)

        filters.save([], owner: nil)
        XCTAssertEqual(filters.selection(owner: nil).kit, [])
        filters.select(.any, owner: nil)
        let reopened = ExerciseEquipmentFilters(defaults: store)
        XCTAssertEqual(reopened.selection(owner: nil).preset, .any)
        XCTAssertNil(reopened.selection(owner: nil).kit)
        XCTAssertEqual(reopened.selection(owner: club).preset, .home)
        reopened.select(.mine, owner: nil)
        XCTAssertEqual(reopened.selection(owner: nil).kit, [])
    }

    @MainActor
    func testUpgradeKeepsPreviousPresetAndFindsExistingKits() {
        let store = defaults()
        let key = "exerciseGuide.equipmentPreset"
        let club = "https://a#1"
        GymEquipment.save(["barbell"], owner: nil, defaults: store)
        let filters = ExerciseEquipmentFilters(defaults: store)
        XCTAssertEqual(filters.selection(owner: nil).preset, .mine)
        XCTAssertEqual(filters.selection(owner: nil).kit, ["barbell"])
        XCTAssertEqual(filters.selection(owner: club).preset, .any)

        store.set("bodyweight", forKey: key)
        XCTAssertEqual(filters.selection(owner: nil).preset, .bodyweight)
        XCTAssertEqual(filters.selection(owner: club).preset, .bodyweight)
        filters.save(["rack"], owner: nil)
        XCTAssertEqual(filters.selection(owner: nil).kit, ["rack"])
        XCTAssertEqual(filters.selection(owner: club).preset, .bodyweight)
        store.set("mine", forKey: key)
        XCTAssertEqual(filters.selection(owner: club).preset, .any)
    }

    func testDetectsEnglishAndBulgarianLabels() {
        XCTAssertEqual(GymEquipment.detect(inText: ["TREADMILL", "Dumbbells 2-30 kg"]), ["dumbbell", "treadmill"])
        XCTAssertEqual(GymEquipment.detect(inText: ["EXERCISE", "BIKE"]), ["exercise_bike"])
        XCTAssertEqual(GymEquipment.detect(inText: ["ПЪТЕКА ЗА БЯГАНЕ", "ДЪМБЕЛИ"]), ["dumbbell", "treadmill"])
        XCTAssertEqual(GymEquipment.detect(inText: ["Бягаща  пътека!"]), ["treadmill"])
    }

    func testRowingMachineIsRowerNotGenericMachine() {
        XCTAssertEqual(GymEquipment.detect(inText: ["Rowing Machine"]), ["rower"])
        XCTAssertEqual(GymEquipment.detect(inText: ["Smith Machine"]), ["smith"])
    }

    func testAmbiguousAndPartialWordsDoNotMatch() {
        XCTAssertEqual(GymEquipment.detect(inText: ["MACHINE", "BAR", "WEIGHTS", "ПЪТЕКА", "BENCHMARK", "TREADMILLS2", "BIKE", "ROW"]), [])
        XCTAssertEqual(GymEquipment.detect(inText: ["Barbells"]), ["barbell"])
        XCTAssertEqual(GymEquipment.detect(inText: ["Xdumbbell", "dumbbellx"]), [])
    }

    func testEmptyTextFindsNothing() {
        XCTAssertEqual(GymEquipment.detect(inText: []), [])
        XCTAssertEqual(GymEquipment.detect(inText: ["", "  "]), [])
    }
}
