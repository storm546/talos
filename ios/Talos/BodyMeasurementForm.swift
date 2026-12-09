import SwiftUI
import TalosCore

@MainActor
struct BodyMeasurementForm: View {
    let session: ClubSession
    let owner: UUID
    let onSaved: () -> Void

    @Environment(ClubAccount.self) private var account
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @State private var entered: [BodyMeasurement.Girth: String] = [:]
    @State private var includeEstimate = false
    @State private var sex: BodyMeasurement.Sex?
    @State private var height = ""
    @State private var pending: BodyMeasurement.Write?
    @State private var sending: Task<Void, Never>?
    @State private var issue: LocalizedStringKey?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    ForEach(BodyMeasurement.Girth.allCases) { girth in
                        TextField(text: Binding(get: { entered[girth, default: ""] }, set: { entered[girth] = $0 })) {
                            bodyMeasurementText("bodyMeasurement.fieldCm \(bodyMeasurementText(girthLabel(girth)))")
                        }
                        .keyboardType(.decimalPad)
                        .accessibilityIdentifier("body-measurement-\(girth.rawValue)")
                    }
                } header: {
                    bodyMeasurementText("bodyMeasurement.tape")
                } footer: {
                    bodyMeasurementText("bodyMeasurement.instructions")
                }
                .disabled(pending != nil)
                Section {
                    Toggle(isOn: $includeEstimate) { bodyMeasurementText("bodyMeasurement.includeEstimate") }
                    if includeEstimate {
                        TextField(text: $height) { bodyMeasurementText("bodyMeasurement.height") }
                            .keyboardType(.decimalPad)
                        Picker(selection: $sex) {
                            bodyMeasurementText("bodyMeasurement.chooseSex").tag(nil as BodyMeasurement.Sex?)
                            bodyMeasurementText("bodyMeasurement.male").tag(Optional(BodyMeasurement.Sex.male))
                            bodyMeasurementText("bodyMeasurement.female").tag(Optional(BodyMeasurement.Sex.female))
                        } label: {
                            bodyMeasurementText("bodyMeasurement.sex")
                        }
                    }
                } footer: {
                    if includeEstimate { bodyMeasurementText("bodyMeasurement.estimateInputs") }
                }
                .disabled(pending != nil)
                Section {
                    Button(action: save) {
                        bodyMeasurementText(pending == nil ? "bodyMeasurement.save" : "bodyMeasurement.retrySave")
                    }
                    .accessibilityIdentifier("body-measurement-save")
                    .disabled(sending != nil)
                    if sending != nil { ProgressView { bodyMeasurementText("bodyMeasurement.saving") } }
                    if let issue { bodyMeasurementText(issue).foregroundStyle(.secondary) }
                } footer: {
                    bodyMeasurementText("bodyMeasurement.share")
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(bodyMeasurementText("bodyMeasurement.add"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("common.cancel") { dismiss() }.disabled(sending != nil)
                }
            }
        }
        .privacySensitive()
        .interactiveDismissDisabled(sending != nil)
        .onChange(of: account.sessionID) { _, _ in
            sending?.cancel()
            dismiss()
        }
        .onDisappear { sending?.cancel() }
    }

    private func prepare() -> BodyMeasurement.Write? {
        var girths: [BodyMeasurement.Girth: Double] = [:]
        for (girth, text) in entered where !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            guard let value = nutritionDecimal(text), (10...250).contains(value) else {
                issue = "bodyMeasurement.invalidGirth"
                return nil
            }
            girths[girth] = value
        }
        guard !girths.isEmpty else {
            issue = "bodyMeasurement.noGirth"
            return nil
        }
        if includeEstimate {
            guard let height = nutritionDecimal(height), let sex,
                  let write = BodyMeasurement.Write(girths: girths, estimate: .init(heightCM: height, sex: sex)) else {
                issue = "bodyMeasurement.invalidEstimate"
                return nil
            }
            return write
        }
        return BodyMeasurement.Write(girths: girths)
    }

    private func save() {
        guard sending == nil, owner == account.sessionID, scenePhase == .active,
              let write = pending ?? prepare() else { return }
        pending = write
        issue = nil
        sending = Task {
            defer { sending = nil }
            do {
                try Task.checkCancellation()
                try await ClubAPI(server: session.server).saveBodyMeasurement(write, session: session)
                TodayOfflineCache.snapshot.invalidate(for: session)
                guard !Task.isCancelled, account.sessionID == owner else { return }
                onSaved()
                dismiss()
            } catch {
                guard !Task.isCancelled, account.sessionID == owner else { return }
                switch error as? ClubError {
                case .http(401): try? account.expire(owner)
                case .http(403):
                    pending = nil
                    issue = "bodyMeasurement.forbidden"
                case .http(422):
                    pending = nil
                    issue = "bodyMeasurement.rejected"
                case .erasedClientID:
                    pending = nil
                    issue = "bodyMeasurement.erased"
                default:
                    issue = "bodyMeasurement.unconfirmed"
                }
            }
        }
    }
}
