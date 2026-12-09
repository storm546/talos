import SwiftUI
import TalosCore

@MainActor
enum TrainingLoadSessionStore {
    static let queue = TrainingLoadSessionQueue(
        onServerChange: { TodayOfflineCache.snapshot.invalidate(for: $0) }
    ) { session in
        try StrengthWorkoutStore.protectedFile(in: "TrainingLoadSessions", for: session)
    }
}

@MainActor
struct TrainingLoadSessionEditor: View {
    let day: String
    let onSave: (TrainingLoadSessionWrite) throws -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale
    @State private var kind = TrainingLoadSessionWrite.Kind.practice
    @State private var minutes = ""
    @State private var effort = ""
    @State private var error: LocalizedStringKey?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text(verbatim: athleteHistoryDate(day, locale: locale))
                    Picker(selection: $kind) {
                        ForEach(TrainingLoadSessionWrite.Kind.allCases) { choice in
                            trainingLoadText(trainingSessionKind(choice.rawValue)).tag(choice)
                        }
                    } label: { trainingLoadText("load.sessionKind") }
                    TextField(text: $minutes) { trainingLoadText("load.sessionMinutes") }
                        .keyboardType(.numberPad)
                        .accessibilityIdentifier("training-session-minutes")
                    TextField(text: $effort) { trainingLoadText("load.sessionEffort") }
                        .keyboardType(.numberPad)
                        .accessibilityIdentifier("training-session-effort")
                    if let error { trainingLoadText(error).foregroundStyle(.secondary) }
                } footer: { trainingLoadText("load.manualBounds") }
            }
            .navigationTitle(trainingLoadText("load.addSession"))
            .navigationBarTitleDisplayMode(.inline)
            .privacySensitive()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button { dismiss() } label: { trainingLoadText("load.cancel") }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(action: save) { trainingLoadText("load.saveSession") }
                        .accessibilityIdentifier("training-session-save")
                }
            }
        }
    }

    private func save() {
        guard let minutes = Int(minutes.trimmingCharacters(in: .whitespacesAndNewlines)),
              let effort = Int(effort.trimmingCharacters(in: .whitespacesAndNewlines)) else {
            error = "load.manualBounds"
            return
        }
        do {
            let entry = try TrainingLoadSessionWrite(day: day, kind: kind, minutes: minutes, rpe: effort)
            try onSave(entry)
            dismiss()
        } catch TrainingLoadSessionWrite.ValidationError.dateOutOfRange {
            error = "load.dateOutsideWindow"
        } catch TrainingLoadSessionWrite.ValidationError.invalidFields {
            error = "load.manualBounds"
        } catch TrainingLoadSessionWrite.ValidationError.restNeedsConfirmation {
            error = "load.useRest"
        } catch is CancellationError {
            dismiss()
        } catch {
            self.error = "load.sessionStorageFailed"
        }
    }
}

func trainingSessionKind(_ kind: String) -> LocalizedStringKey {
    switch kind {
    case "practice": "load.practice"
    case "gym": "load.gym"
    case "match": "load.match"
    case "conditioning": "load.conditioning"
    default: "load.other"
    }
}
