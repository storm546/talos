import Foundation

/// A camera result can replace only the rep field that started its capture.
public struct StrengthWorkoutRepTarget: Sendable {
    let owner: String
    private let draftID: UUID
    private let exerciseID: UUID
    private let setID: UUID
    private let originalReps: String

    public init?(session: ClubSession, draft: StrengthWorkoutDraft, exerciseID: UUID, setID: UUID) {
        guard session.user.role == "athlete", session.user.id > 0,
              let set = draft.exercises.first(where: { $0.id == exerciseID })?.sets.first(where: { $0.id == setID }),
              !set.completed else { return nil }
        owner = session.owner
        draftID = draft.id
        self.exerciseID = exerciseID
        self.setID = setID
        originalReps = set.reps
    }

    func applying(_ count: Int, to draft: StrengthWorkoutDraft) -> StrengthWorkoutDraft? {
        guard (1...100).contains(count), draft.id == draftID,
              let exercise = draft.exercises.firstIndex(where: { $0.id == exerciseID }),
              let set = draft.exercises[exercise].sets.firstIndex(where: { $0.id == setID && !$0.completed && $0.reps == originalReps })
        else { return nil }
        var updated = draft
        updated.exercises[exercise].sets[set].reps = String(count)
        return updated
    }
}
