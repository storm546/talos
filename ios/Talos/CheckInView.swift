import SwiftUI
import TalosCore

struct CheckInView: View {
    let day: String
    let additionalTrainingMinutes: Int?
    let didSave: () -> Void

    init(day: String, additionalTrainingMinutes: Int? = nil, didSave: @escaping () -> Void) {
        self.day = day
        self.additionalTrainingMinutes = additionalTrainingMinutes
        self.didSave = didSave
    }

    @Environment(ClubAccount.self) private var account
    @Environment(\.dismiss) private var dismiss
    @State private var fields = CheckInFields()
    @State private var loaded = false
    @State private var saving = false
    @State private var error: LocalizedStringKey?
    @State private var saveTask: Task<Void, Never>?
    @State private var showHealth = false
    @State private var healthPulse: HealthReading<Int>?
    @State private var healthSleep: HealthSleep?
    @State private var estimatedPulse = false

    var body: some View {
        Form {
            if loaded {
                Section("checkIn.ratings") {
                    rating("checkIn.sleep", selection: $fields.sleep)
                    rating("checkIn.fatigue", selection: $fields.fatigue)
                    rating("checkIn.soreness", selection: $fields.soreness)
                    rating("checkIn.stress", selection: $fields.stress)
                    rating("checkIn.mood", selection: $fields.mood)
                }
                Section("checkIn.training") {
                    TextField("checkIn.minutes", value: $fields.trainingMinutes, format: .number)
                        .keyboardType(.numberPad)
                    if additionalTrainingMinutes != nil, let minutes = fields.trainingMinutes, minutes > 600 {
                        Text("timers.checkInLimit", tableName: "Timers").foregroundStyle(.secondary)
                    }
                    Picker("checkIn.effort", selection: $fields.rpe) {
                        Text("checkIn.none").tag(nil as Int?)
                        ForEach(0...10, id: \.self) { score in
                            Text(LocalizedStringKey("checkIn.effort.\(score)")).tag(Optional(score))
                        }
                    }
                }
                .disabled(saving)
                Section("checkIn.optional") {
                    TextField("checkIn.restingHeartRate", value: $fields.restingHr, format: .number)
                        .keyboardType(.numberPad)
                    if let healthPulse {
                        if estimatedPulse {
                            Text("checkIn.healthEstimate").font(.footnote).foregroundStyle(.secondary)
                        }
                        healthSource(healthPulse.source, date: healthPulse.date)
                    }
                    TextField("checkIn.hrv", value: $fields.hrvRmssd, format: .number)
                        .keyboardType(.decimalPad)
                    TextField("checkIn.bedtime", text: clock($fields.bedtime))
                        .keyboardType(.numbersAndPunctuation)
                    TextField("checkIn.wake", text: clock($fields.wakeTime))
                        .keyboardType(.numbersAndPunctuation)
                    if let healthSleep {
                        healthSource(healthSleep.source, date: healthSleep.period.end)
                    }
#if !TALOS_PERSONAL_TEAM_BETA
                    if day == talosDay() {
                        Button("checkIn.healthReview") { showHealth = true }
                    }
#endif
                }
                .disabled(saving)
                Button("common.save") { saveTask = Task { await save() } }
                    .disabled(saving)
            } else if error == nil {
                ProgressView()
            } else {
                Button("common.retry") { Task { await load() } }
            }
            if let error { Text(error).foregroundStyle(.red) }
        }
        .navigationTitle("today.checkIn")
        .sheet(isPresented: $showHealth) {
            NavigationStack {
                HealthReviewView(useInCheckIn: applyHealth)
                    .id(account.sessionID)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("common.cancel") { showHealth = false }
                        }
                    }
            }
        }
        .onChange(of: fields.restingHr) { _, value in
            if value != healthPulse?.value { healthPulse = nil }
        }
        .onChange(of: fields.bedtime) { _, value in
            if let healthSleep, value != localTime(healthSleep.period.start) { self.healthSleep = nil }
        }
        .onChange(of: fields.wakeTime) { _, value in
            if let healthSleep, value != localTime(healthSleep.period.end) { self.healthSleep = nil }
        }
        .task { await load() }
        .onDisappear { saveTask?.cancel() }
    }

    private func rating(_ label: String, selection: Binding<Int?>) -> some View {
        Picker(LocalizedStringKey(label), selection: selection) {
            Text("checkIn.choose").tag(nil as Int?)
            ForEach(1...5, id: \.self) { score in
                Text(LocalizedStringKey("\(label).\(score)")).tag(Optional(score))
            }
        }
        .disabled(saving)
    }

    private func clock(_ binding: Binding<String?>) -> Binding<String> {
        Binding(get: { binding.wrappedValue ?? "" }, set: {
            binding.wrappedValue = $0.isEmpty ? nil : $0
        })
    }

    private func healthSource(_ source: HealthSource, date: Date) -> some View {
        VStack(alignment: .leading) {
            Text(verbatim: source.name)
            Text(date, format: .dateTime.day().month(.abbreviated).hour().minute())
        }
        .font(.footnote)
        .foregroundStyle(.secondary)
        .accessibilityElement(children: .combine)
    }

    private func applyHealth(_ draft: HealthPreview, _ at: Date) {
        guard account.session != nil, day == talosDay(at), day == talosDay(), loaded, !saving else {
            error = "checkIn.healthDayChanged"
            return
        }
        if let pulse = draft.restingHeartRate {
            fields.restingHr = pulse.value
            healthPulse = pulse
            estimatedPulse = draft.estimatedRestingRate
        }
        if let sleep = draft.sleep {
            fields.bedtime = localTime(sleep.period.start)
            fields.wakeTime = localTime(sleep.period.end)
            healthSleep = sleep
        }
    }

    private func localTime(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = .current
        formatter.dateFormat = "HH:mm"
        return formatter.string(from: date)
    }

    private func load() async {
        guard let session = account.session else { return }
        let id = account.sessionID
        error = nil
        do {
            let response: [CheckInFields] = try await ClubAPI(server: session.server).request(
                "/api/checkins", token: session.token,
                query: [URLQueryItem(name: "from", value: day), URLQueryItem(name: "to", value: day)]
            )
            guard !Task.isCancelled, account.sessionID == id else { return }
            fields = response.first ?? CheckInFields()
            let recordedMinutes = fields.trainingMinutes ?? 0
            if let additionalTrainingMinutes, (0...600).contains(recordedMinutes) {
                fields.trainingMinutes = recordedMinutes + additionalTrainingMinutes
            }
            loaded = true
        } catch {
            guard !Task.isCancelled, account.sessionID == id else { return }
            self.error = errorMessage(error, sessionID: id)
        }
    }

    private func save() async {
        struct Receipt: Decodable { let day: String; let athleteId: Int }
        guard !saving, let session = account.session else { return }
        let savedAt = Date()
        let id = account.sessionID
        guard fields.isValid else { error = "checkIn.invalid"; return }
        saving = true
        error = nil
        defer { saving = false }
        do {
            let receipt: Receipt = try await ClubAPI(server: session.server).request(
                "/api/me/checkins/\(day)", method: "PUT", token: session.token, body: try fields.payload()
            )
            guard receipt.day == day, receipt.athleteId == session.user.id else { throw ClubError.invalidResponse }
            TodayOfflineCache.snapshot.invalidate(for: session)
            guard !Task.isCancelled, account.sessionID == id else { return }
            ReminderLearning.record(owner: session.owner, day: day, now: savedAt)
            didSave()
            dismiss()
        } catch {
            guard !Task.isCancelled, account.sessionID == id else { return }
            self.error = errorMessage(error, sessionID: id)
        }
    }

    private func errorMessage(_ error: Error, sessionID: UUID) -> LocalizedStringKey {
        switch error as? ClubError {
        case .http(401):
            try? account.expire(sessionID)
            return "signIn.expired"
        case .http(403):
            return "checkIn.forbidden"
        case .http(422):
            return "checkIn.invalid"
        default:
            return "checkIn.failed"
        }
    }
}
