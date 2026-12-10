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
