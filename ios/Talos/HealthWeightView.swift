import SwiftUI
import TalosCore

@MainActor
struct HealthWeightView: View {
    private let reading: HealthReading<Double>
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

    init(reading: HealthReading<Double>, onSaved: @escaping () -> Void = {}) {
        self.reading = reading
        self.onSaved = onSaved
        _date = State(initialValue: reading.date)
    }

    private var readingMatchesDate: Bool { talosDay(date) == talosDay(reading.date) }

    private var observedKg: String {
        reading.value.formatted(.number.grouping(.never).precision(.fractionLength(0...1)).locale(locale))
    }

    private var weightText: String { enteredKg ?? (readingMatchesDate ? observedKg : "") }

    private var weight: Binding<String> {
        Binding(get: { weightText }, set: { enteredKg = $0; issue = nil })
    }

    var body: some View {
        Group {
            if scenePhase == .active, sessionID == account.sessionID, let session = account.session,
               session.user.role == "athlete" {
                form(session)
            }
        }
        .navigationTitle(label("weighIn.title"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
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
            Section {
                LabeledContent {
                    Text(verbatim: reading.source.name)
                } label: { label("weighIn.source") }
                LabeledContent {
                    Text(reading.date, format: .dateTime.day().month(.abbreviated).hour().minute().locale(locale))
                } label: { label("weighIn.observedAt") }
                LabeledContent {
                    label("weighIn.readingKg \(observedKg)").monospacedDigit()
                } label: { label("weighIn.observedWeight") }
            } header: {
                label("weighIn.appleHealth")
            }
            Section {
                DatePicker(selection: $date, in: ...Date.now, displayedComponents: .date) {
                    label("weighIn.date")
                }
                .onChange(of: date) { _, _ in issue = nil }
                TextField(text: weight) {
                    label("weighIn.weight")
                }
                .keyboardType(.decimalPad)
                .monospacedDigit()
                .focused($editingWeight)
            } footer: {
                if !readingMatchesDate && enteredKg == nil {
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
