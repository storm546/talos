import SwiftUI
import TalosCore

/// Form for an athlete's own catalogue exercise. Nothing is sent until Save; a failed save keeps the form for retry.
@MainActor
struct PrivateExerciseEditor: View {
    /// Creates the exercise and refreshes the catalogue; throws when it could not be saved.
    let save: (PrivateExercise) async throws -> Void
    let dismiss: () -> Void

    @State private var exercise = PrivateExercise()
    @State private var cuesBg = ""
    @State private var cuesEn = ""
    @State private var saving = false
    @State private var issue: LocalizedStringKey?

    var body: some View {
        Form {
            Section {
                TextField(text: $exercise.name) { exerciseText("privateExercise.name") }
                    .accessibilityIdentifier("private-exercise-name")
                TextField(text: $exercise.nameEn) { exerciseText("privateExercise.nameEn") }
                    .accessibilityIdentifier("private-exercise-name-en")
            }
            Section {
                Picker(selection: $exercise.kind) {
                    ForEach(PrivateExercise.Kind.allCases, id: \.self) { kind in
                        exerciseText(LocalizedStringKey("privateExercise.kind.\(kind.rawValue)")).tag(kind)
                    }
                } label: { exerciseText("privateExercise.kind") }
                Picker(selection: $exercise.measure) {
                    ForEach(PrivateExercise.Measure.allCases, id: \.self) { measure in
                        exerciseText(LocalizedStringKey("privateExercise.measure.\(measure.rawValue)")).tag(measure)
                    }
                } label: { exerciseText("privateExercise.measure") }
                Picker(selection: $exercise.equipment) {
                    exerciseText("privateExercise.unspecified").tag(PrivateExercise.Equipment?.none)
                    ForEach(PrivateExercise.Equipment.allCases, id: \.self) { equipment in
                        exerciseText(LocalizedStringKey("privateExercise.equipment.\(equipment.rawValue)"))
                            .tag(Optional(equipment))
                    }
                } label: { exerciseText("privateExercise.equipment") }
            }
            Section { muscleToggles($exercise.musclesPrimary, other: $exercise.musclesSecondary) }
                header: { exerciseText("privateExercise.primary") }
            Section { muscleToggles($exercise.musclesSecondary, other: $exercise.musclesPrimary) }
                header: { exerciseText("privateExercise.secondary") }
            Section {
                TextField(text: $cuesBg, axis: .vertical) { exerciseText("privateExercise.cuesBg") }
                    .accessibilityIdentifier("private-exercise-cues-bg")
                TextField(text: $cuesEn, axis: .vertical) { exerciseText("privateExercise.cuesEn") }
                    .accessibilityIdentifier("private-exercise-cues-en")
            } footer: { exerciseText("privateExercise.cuesNote") }
            if let issue {
                Section {
                    Text(issue, tableName: "PrivateExercise").foregroundStyle(.red)
                        .accessibilityIdentifier("private-exercise-issue")
                }
            }
        }
        .navigationTitle(exerciseText("privateExercise.title"))
        .navigationBarTitleDisplayMode(.inline)
        .interactiveDismissDisabled(saving)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button { dismiss() } label: { exerciseText("privateExercise.cancel") }.disabled(saving)
            }
            ToolbarItem(placement: .confirmationAction) {
                Button { Task { await submit() } } label: {
                    exerciseText(saving ? "privateExercise.saving" : "privateExercise.save")
                }
                .disabled(saving)
                .accessibilityIdentifier("private-exercise-save")
            }
        }
    }

    private func muscleToggles(_ chosen: Binding<[PrivateExercise.Muscle]>,
                               other: Binding<[PrivateExercise.Muscle]>) -> some View {
        ForEach(PrivateExercise.Muscle.allCases, id: \.self) { muscle in
            Toggle(isOn: Binding(
                get: { chosen.wrappedValue.contains(muscle) },
                set: { on in
                    chosen.wrappedValue.removeAll { $0 == muscle }
                    if on {
                        chosen.wrappedValue.append(muscle)
                        other.wrappedValue.removeAll { $0 == muscle }
                    }
                })) { exerciseText(LocalizedStringKey("privateExercise.muscle.\(muscle.rawValue)")) }
        }
    }

    private func lines(_ text: String) -> [String] {
        text.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
    }

    private func submit() async {
        guard !saving else { return }
        var draft = exercise
        draft.cuesBg = lines(cuesBg)
        draft.cuesEn = lines(cuesEn)
        do { try draft.validate() } catch {
            switch error as? PrivateExercise.ValidationError {
            case .name: issue = "privateExercise.errName"
            case .nameEn: issue = "privateExercise.errNameEn"
            case .muscles: issue = "privateExercise.errMuscles"
            default: issue = "privateExercise.errCues"
            }
            return
        }
        saving = true
        issue = nil
        defer { saving = false }
        do {
            try await save(draft)
            dismiss()
        } catch ClubError.http(401) {
            issue = "privateExercise.errSession"
        } catch ClubError.http(409) {
            issue = "privateExercise.errDuplicate"
        } catch {
            issue = "privateExercise.errFailed"
        }
    }

    private func exerciseText(_ key: LocalizedStringKey) -> Text {
        Text(key, tableName: "PrivateExercise")
    }
}
