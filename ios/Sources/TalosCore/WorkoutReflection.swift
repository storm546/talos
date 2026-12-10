import Foundation
#if canImport(CryptoKit)
import CryptoKit
#endif

public struct WorkoutReflection: Codable, Equatable, Identifiable, Sendable {
    public enum Before: String, Codable, CaseIterable, Sendable {
        case lowEnergy, steady, energized
    }

    public enum After: String, Codable, CaseIterable, Sendable {
        case easy, manageable, tooHard
    }

    struct Exercise: Encodable {
        struct Set: Encodable {
            let number: Int
            let reps: Int
            let load: Double?
        }

        let id: Int
        let sets: [Set]
    }

    public struct Workout: Codable, Equatable, Identifiable, Sendable {
        public let id: UUID
        public let startedAt: Date
        public let day: String
        public let title: String
        public let before: Before?
        fileprivate let fingerprint: Data
        /// Ordered exercise IDs; absent on entries saved before this was recorded.
        public let exerciseIDs: [Int]?

        init?(id: UUID, startedAt: Date, day: String, title: String, before: Before?, exercises: [Exercise]) {
            guard !exercises.isEmpty else { return nil }
            let encoder = JSONEncoder()
            encoder.outputFormatting = .sortedKeys
            guard let work = try? encoder.encode(exercises) else { return nil }
            #if canImport(CryptoKit)
            fingerprint = Data(SHA256.hash(data: work))
            #else
            fingerprint = work
            #endif
            self.id = id
            self.startedAt = startedAt
            self.day = day
            self.title = title
            self.before = before
            exerciseIDs = exercises.map(\.id)
        }
    }

    public let workout: Workout
    public let after: After
    public var id: UUID { workout.id }

    public static func previous(for workout: Workout, in history: [WorkoutReflection]) -> WorkoutReflection? {
        history.filter {
            $0.workout.startedAt < workout.startedAt && $0.workout.fingerprint == workout.fingerprint
        }.max { $0.workout.startedAt < $1.workout.startedAt }
    }
}
