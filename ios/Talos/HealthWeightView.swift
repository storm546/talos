import SwiftUI
import TalosCore

@MainActor
struct HealthWeightView: View {
    private let reading: HealthReading<Double>?
    private let recordedWeights: [String: Double]
    private let onSaved: () -> Void

    @Environment(ClubAccount.self) private var account
    @Environment(\.locale) private var locale
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @FocusState private var editingWeight: Bool
    @State private var date: Date
    @State private var enteredKg: String?
    @State private var sessionID: UUID?
    @State private var saving: Task<Void, Never>?
    @State private var showingReceipt = false
    @State private var issue: LocalizedStringKey?

    init(reading: HealthReading<Double>? = nil, date: Date = .now, recordedWeights: [String: Double] = [:],
         onSaved: @escaping () -> Void = {}) {
        self.reading = reading
        self.recordedWeights = recordedWeights
        self.onSaved = onSaved
        _date = State(initialValue: reading?.date ?? date)
    }

    private var day: String { talosDay(date) }
    private var readingMatchesDate: Bool { reading.map { talosDay($0.date) == day } ?? false }

    private func formattedWeight(_ kg: Double) -> String {
        String(kg).replacingOccurrences(of: ".", with: locale.decimalSeparator ?? ".")
    }

    private var weightText: String {
        if let enteredKg { return enteredKg }
        if let reading { return readingMatchesDate ? formattedWeight(reading.value) : "" }
        return recordedWeights[day].map(formattedWeight) ?? ""
    }

    private var weight: Binding<String> {
        Binding(get: { weightText }, set: { enteredKg = $0; issue = nil })
    }

    var body: some View {
        // ZStack, not Group: an empty Group has no view to attach the title, toolbar, and task to,
        // so the pushed destination stayed blank when the session guard was false on first render.
        ZStack {
            if scenePhase == .active, sessionID == account.sessionID, let session = account.session,
               session.user.role == "athlete" {
                form(session)
            }
        }
        .navigationTitle(reading == nil ? athleteWeightText("athleteWeight.edit") : label("weighIn.title"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("common.cancel") { dismiss() }.disabled(saving != nil)
            }
            ToolbarItem(placement: .keyboard) {
                Button { editingWeight = false } label: { label("weighIn.done") }
            }
        }
        .task {
            sessionID = account.sessionID
        }
        .onChange(of: account.sessionID) { _, _ in
            saving?.cancel()
            dismiss()
        }
        .onDisappear { saving?.cancel() }
        .interactiveDismissDisabled(saving != nil)
        .alert(label("weighIn.saved"), isPresented: $showingReceipt) {
            Button { dismiss() } label: { label("weighIn.done") }
        }
    }

    private func form(_ session: ClubSession) -> some View {
        Form {
            if let reading {
                Section {
                    LabeledContent {
                        Text(verbatim: reading.source.name)
                    } label: { label("weighIn.source") }
                    LabeledContent {
                        Text(reading.date, format: .dateTime.day().month(.abbreviated).hour().minute().locale(locale))
                    } label: { label("weighIn.observedAt") }
                    LabeledContent {
                        label("weighIn.readingKg \(formattedWeight(reading.value))").monospacedDigit()
                    } label: { label("weighIn.observedWeight") }
                } header: {
                    label("weighIn.appleHealth")
                }
            }
            Section {
                DatePicker(selection: $date, in: AthleteWeightHistory.editableDates(), displayedComponents: .date) {
                    label("weighIn.date")
                }
                .onChange(of: day) { _, _ in
                    issue = nil
                    enteredKg = nil
                }
                TextField(text: weight) {
                    label("weighIn.weight")
                }
                .keyboardType(.decimalPad)
                .monospacedDigit()
                .focused($editingWeight)
                .accessibilityIdentifier("athlete-weight-kg")
            } footer: {
                if reading != nil && !readingMatchesDate && enteredKg == nil {
                    label("weighIn.manualOtherDate")
                }
            }
            .disabled(saving != nil || showingReceipt)

            Section {
                Button {
                    submit(session)
                } label: {
                    label("weighIn.save")
                }
                .disabled(saving != nil || showingReceipt || weightText.isEmpty)
                .accessibilityIdentifier("athlete-weight-save")
                if saving != nil { ProgressView() }
                if let issue {
                    label(issue).foregroundStyle(.secondary)
                }
            } footer: {
                label("weighIn.saveDetail")
            }
        }
        .privacySensitive()
    }

    private func label(_ key: LocalizedStringKey) -> Text { Text(key, tableName: "WeighIn") }

    private func submit(_ session: ClubSession) {
        guard saving == nil, !showingReceipt, let sessionID, sessionID == account.sessionID,
              session == account.session, scenePhase == .active else { return }
        guard let kg = HealthWeightWrite.parseKilograms(weightText, locale: locale) else {
            issue = "weighIn.invalidWeight"
            return
        }
        guard let write = HealthWeightWrite(date: date, kg: kg) else {
            issue = "weighIn.invalidDate"
            return
        }
        issue = nil
        editingWeight = false
        saving = Task {
            defer { saving = nil }
            do {
                try Task.checkCancellation()
                try await ClubAPI(server: session.server).saveHealthWeight(write, session: session)
                TodayOfflineCache.snapshot.invalidate(for: session)
                guard !Task.isCancelled, account.sessionID == sessionID else { return }
                showingReceipt = true
                onSaved()
            } catch {
                guard !Task.isCancelled, account.sessionID == sessionID else { return }
                switch error as? ClubError {
                case .http(401):
                    try? account.expire(sessionID)
                case .http(403):
                    issue = "weighIn.forbidden"
                case .http(422):
                    issue = "weighIn.invalidDate"
                default:
                    issue = "weighIn.unconfirmed"
                }
            }
        }
    }
}
