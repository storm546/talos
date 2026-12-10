import Foundation

public struct StrengthWorkoutDraft: Codable, Equatable, Identifiable, Sendable {
    public struct LiftSet: Codable, Equatable, Identifiable, Sendable {
        public let id: UUID
        public var reps = ""
        public var load = ""
        public var effort = ""
        public var completed = false
        public var previousReps: Int?
        public var previousLoadKg: Double?

        public init(id: UUID = UUID()) { self.id = id }

        fileprivate struct Values {
            let reps: Int
            let load: Double?
            let effort: Double?
        }

        fileprivate var values: Values? {
            guard let workValues, let effort = Self.number(effort, in: 0...10) else { return nil }
            return Values(reps: workValues.reps, load: workValues.load, effort: effort)
        }

        fileprivate var workValues: (reps: Int, load: Double?)? {
            guard let reps = Int(reps.trimmingCharacters(in: .whitespacesAndNewlines)), (1...200).contains(reps),
                  let load = Self.number(load, in: 0...1000) else { return nil }
            return (reps, load)
        }

        public var canComplete: Bool { values != nil }

        private static func number(_ text: String, in range: ClosedRange<Double>) -> Double?? {
            let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
            if value.isEmpty { return .some(nil) }
            guard let number = Double(value.replacingOccurrences(of: ",", with: ".")), range.contains(number) else {
                return nil
            }
            return .some(number)
        }
    }

    public struct Exercise: Codable, Equatable, Identifiable, Sendable {
        public let id: UUID
        public let exercise: TrainingExerciseName
        public var restSeconds: Int
        public var superset: Int?
        public var sets: [LiftSet]

        public init(exercise: TrainingExerciseName) {
            self.id = UUID()
            self.exercise = exercise
            restSeconds = exercise.defaultRestSeconds
            sets = (0..<3).map { _ in LiftSet() }
        }

        mutating func applyPrescription(sets count: Int, reps: Int, loadKg: Double?,
                                        previous: [EffectiveDayPlan.PreviousSet], usePreviousLoad: Bool) {
            sets = (0..<count).map { index in
                let last = index < previous.count ? previous[index] : nil
                let load = loadKg ?? (usePreviousLoad ? (last ?? previous.last)?.loadKg : nil)
                var set = LiftSet()
                set.reps = String(reps)
                set.load = load.map { String($0) } ?? ""
                set.previousReps = last?.reps
                set.previousLoadKg = last?.loadKg
                return set
            }
        }
    }

    public let id: UUID
    public let startedAt: Date
    public let day: String
    public let planId: Int?
    public let templateId: Int?
    public var title: String
    public var notes = ""
    public var beforeFeeling: WorkoutReflection.Before?
    public var exercises: [Exercise] = []

    public init(title: String, planId: Int? = nil, templateId: Int? = nil,
                now: Date = Date(), timeZone: TimeZone = .current) {
        id = UUID()
        startedAt = Date(timeIntervalSince1970: floor(now.timeIntervalSince1970))
        day = talosDay(startedAt, timeZone: timeZone)
        self.planId = planId
        self.templateId = templateId
        self.title = title
    }

    public var completedSets: Int { exercises.flatMap(\.sets).filter(\.completed).count }

    public func restsAfter(exerciseID: UUID, setID: UUID) -> Bool {
        guard let index = exercises.firstIndex(where: { $0.id == exerciseID }),
              let setIndex = exercises[index].sets.firstIndex(where: { $0.id == setID }) else { return false }
        guard let group = exercises[index].superset else { return true }
        let start = exercises[..<index].lastIndex { $0.superset != group }.map { $0 + 1 } ?? 0
        let end = exercises[index...].firstIndex { $0.superset != group } ?? exercises.endIndex
        return exercises[start..<end].allSatisfy {
            !$0.sets.indices.contains(setIndex) || $0.sets[setIndex].completed
        }
    }

    public func isLinkedToNext(exerciseID: UUID) -> Bool {
        guard let index = exercises.firstIndex(where: { $0.id == exerciseID }), index + 1 < exercises.count,
              let group = exercises[index].superset else { return false }
        return exercises[index + 1].superset == group
    }

    /// Moves an exercise by `offset` positions. Returns false when it cannot move.
    @discardableResult
    public mutating func moveExercise(_ id: UUID, by offset: Int) -> Bool {
        guard let index = exercises.firstIndex(where: { $0.id == id }),
              exercises.indices.contains(index + offset), offset != 0 else { return false }
        exercises.insert(exercises.remove(at: index), at: index + offset)
        normalizeSupersets()
        return true
    }

    /// Links the exercise with the next one, or splits the group between them when already linked.
    @discardableResult
    public mutating func toggleSupersetWithNext(_ id: UUID) -> Bool {
        guard let index = exercises.firstIndex(where: { $0.id == id }), index + 1 < exercises.count else { return false }
        let linked = isLinkedToNext(exerciseID: id)
        let next = exercises[index + 1].superset
        let fresh = (exercises.compactMap(\.superset).max() ?? 0) + 1
        let group = linked ? fresh : (exercises[index].superset ?? fresh)
        var end = index + 1
        if linked || next != nil {
            while end < exercises.count, exercises[end].superset == next { end += 1 }
        } else {
            end = index + 2
        }
        if !linked { exercises[index].superset = group }
        for position in (index + 1)..<end { exercises[position].superset = group }
        normalizeSupersets()
        return true
    }

    /// Removes an exercise and repairs any group it leaves behind.
    public mutating func removeExercise(_ id: UUID) {
        exercises.removeAll { $0.id == id }
        normalizeSupersets()
    }

    /// Each contiguous run of a group id is its own group; single-member runs are not supersets.
    mutating func normalizeSupersets() {
        var seen = Set<Int>()
        var next = (exercises.compactMap(\.superset).max() ?? 0) + 1
        var index = 0
        while index < exercises.count {
            guard let group = exercises[index].superset else { index += 1; continue }
            var end = index + 1
            while end < exercises.count, exercises[end].superset == group { end += 1 }
            if end - index == 1 {
                exercises[index].superset = nil
            } else if !seen.insert(group).inserted {
                for position in index..<end { exercises[position].superset = next }
                seen.insert(next)
                next += 1
            }
            index = end
        }
    }

    fileprivate func templatePrescription(title: String) -> WorkoutTemplate.Prescription? {
        let items: [WorkoutTemplate.Item] = exercises.compactMap { exercise in
            let values = exercise.sets.filter(\.completed).compactMap(\.workValues)
            guard let last = values.last else { return nil }
            return WorkoutTemplate.Item(exerciseId: exercise.exercise.id, sets: values.count, reps: last.reps,
                                        loadKg: values.compactMap(\.load).max(), restS: exercise.restSeconds,
                                        superset: exercise.superset)
        }
        let prescription = WorkoutTemplate.Prescription(title: title, items: items)
        return prescription.isValid ? prescription : nil
    }

    public var volumeKg: Double {
        exercises.flatMap(\.sets).filter(\.completed).compactMap(\.values).reduce(0) {
            $0 + (($1.load ?? 0) * Double($1.reps))
        }
    }

    public func reflectionWorkout(completedOnly: Bool) -> WorkoutReflection.Workout? {
        var blocks: [WorkoutReflection.Exercise] = []
        for exercise in exercises {
            var sets: [WorkoutReflection.Exercise.Set] = []
            for (index, set) in exercise.sets.enumerated() where !completedOnly || set.completed {
                guard (0..<50).contains(index), exercise.exercise.id > 0, let values = set.workValues else { return nil }
                sets.append(WorkoutReflection.Exercise.Set(number: index + 1, reps: values.reps, load: values.load))
            }
            if !sets.isEmpty { blocks.append(WorkoutReflection.Exercise(id: exercise.exercise.id, sets: sets)) }
        }
        return WorkoutReflection.Workout(id: id, startedAt: startedAt, day: day,
                                         title: title.trimmingCharacters(in: .whitespacesAndNewlines),
                                         before: beforeFeeling, exercises: blocks)
    }
}

public struct StrengthWorkoutSubmission: Codable, Equatable, Identifiable, Sendable {
    public enum PrepareError: Error, Equatable {
        case invalidTitle, invalidNotes, noCompletedSets, invalidSet, dayExpired, durationTooLong
    }

    public struct SetRequest: Codable, Equatable, Identifiable, Sendable {
        public let id: UUID
        let exerciseID: Int
        let planId: Int?
        let day: String
        let ordinal: Int
        let reps: Int
        let loadKg: Double?
        let rpe: Double?
        let body: Data
    }

    public let id: UUID
    public let title: String
    public let day: String
    public let duration: TimeInterval?
    public let volumeKg: Double
    public let sets: [SetRequest]
    public let reflectionWorkout: WorkoutReflection.Workout?
    public let templatePrescription: WorkoutTemplate.Prescription?
    public private(set) var receiptID: Int?
    public private(set) var syncedSets = 0

    let body: Data
    let notes: String
    let templateId: Int?
    let startedAt: String
    let endedAt: String?

    public init(draft: StrengthWorkoutDraft, now: Date = Date(), acceptWithoutDuration: Bool = false) throws {
        let title = draft.title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (1...100).contains(title.unicodeScalars.count) else { throw PrepareError.invalidTitle }
        guard draft.notes.unicodeScalars.count <= 1_000 else { throw PrepareError.invalidNotes }
        guard draft.completedSets > 0 else { throw PrepareError.noCompletedSets }

        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = .gmt
        let today = utc.startOfDay(for: now)
        let first = utc.date(byAdding: .day, value: -30, to: today) ?? today
        let last = utc.date(byAdding: .day, value: 1, to: today) ?? today
        let range = talosDay(first, timeZone: .gmt)...talosDay(last, timeZone: .gmt)
        guard range.contains(draft.day), range.contains(talosDay(draft.startedAt, timeZone: .gmt)) else {
            throw PrepareError.dayExpired
        }

        let end = max(draft.startedAt, Date(timeIntervalSince1970: floor(now.timeIntervalSince1970)))
        let elapsed = end.timeIntervalSince(draft.startedAt)
        guard elapsed <= 86_400 || acceptWithoutDuration else { throw PrepareError.durationTooLong }

        struct WorkoutBody: Encodable {
            let startedAt: String
            let endedAt: String?
            let title: String
            let templateId: Int?
            let notes: String
            let clientId: String
        }
        struct SetBody: Encodable {
            let day: String
            let exerciseId: Int
            let planId: Int?
            let setNo: Int
            let reps: Int
            let loadKg: Double?
            let rpe: Double?
            let workoutClientId: String
            let clientId: String
        }
        let encoder = JSONEncoder()
        encoder.keyEncodingStrategy = .convertToSnakeCase
        let formatter = ISO8601DateFormatter()
        let key = draft.id.uuidString.lowercased()
        let startText = formatter.string(from: draft.startedAt)
        let endText = elapsed <= 86_400 ? formatter.string(from: end) : nil
        var rows: [SetRequest] = []
        var setIDs = Set<UUID>()
        for item in draft.exercises {
            for (index, set) in item.sets.enumerated() where set.completed {
                guard let values = set.values, (0..<50).contains(index), item.exercise.id > 0,
                      setIDs.insert(set.id).inserted else { throw PrepareError.invalidSet }
                let row = SetBody(day: draft.day, exerciseId: item.exercise.id, planId: draft.planId, setNo: index + 1,
                                  reps: values.reps, loadKg: values.load, rpe: values.effort,
                                  workoutClientId: key, clientId: set.id.uuidString.lowercased())
                rows.append(SetRequest(id: set.id, exerciseID: item.exercise.id, planId: draft.planId, day: draft.day, ordinal: index + 1,
                                       reps: values.reps, loadKg: values.load, rpe: values.effort,
                                       body: try encoder.encode(row)))
            }
        }

        self.id = draft.id
        self.title = title
        day = draft.day
        duration = endText == nil ? nil : elapsed
        volumeKg = draft.volumeKg
        sets = rows
        reflectionWorkout = draft.reflectionWorkout(completedOnly: true)
        templatePrescription = draft.templatePrescription(title: title)
        notes = draft.notes
        templateId = draft.templateId
        startedAt = startText
        endedAt = endText
        body = try encoder.encode(WorkoutBody(startedAt: startText, endedAt: endText, title: title, templateId: templateId,
                                              notes: draft.notes, clientId: key))
    }

    mutating func recordWorkout(_ id: Int) { receiptID = id }

    mutating func recordSet() { syncedSets += 1 }

    func matches(_ workout: TrainingWorkout, athleteID: Int) -> Bool {
        guard workout.id > 0, workout.athleteId == athleteID, workout.clientId == id.uuidString.lowercased(),
              workout.title == title, workout.notes == notes,
              workout.templateId == templateId || workout.templateId == nil else { return false }
        let formatter = ISO8601DateFormatter()
        guard let actualStart = formatter.date(from: workout.startedAt), actualStart == formatter.date(from: startedAt)
        else { return false }
        if let endedAt {
            guard let actualEnd = workout.endedAt.flatMap(formatter.date(from:)) else { return false }
            return actualEnd == formatter.date(from: endedAt)
        }
        return workout.endedAt == nil
    }
}
