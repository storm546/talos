import HealthKit
import SwiftUI
import TalosCore

@MainActor
struct HealthReviewView: View {
    private enum Action: Equatable { case requestAccess, refresh }
    private enum TodayReading: Equatable { case steps, workouts }
    private enum Handoff: String, Identifiable {
        case weight, workouts, huawei
        var id: String { rawValue }
    }

    private let useInCheckIn: ((HealthPreview, Date) -> Void)?

    init(useInCheckIn: ((HealthPreview, Date) -> Void)? = nil) {
        self.useInCheckIn = useInCheckIn
    }

    @Environment(ClubAccount.self) private var account
    @State private var linking: TodayReading?
    @State private var settingFailed: TodayReading?
    @Environment(\.dismiss) private var dismiss

    @Environment(\.scenePhase) private var scenePhase
    @State private var reader = HealthKitReader()
    @State private var action: Action?
    @State private var requestedAccess = false
    @State private var preview: HealthPreview?
    @State private var previewDate: Date?
    @State private var failed = false
    @State private var handoff: Handoff?

    var body: some View {
        List {
            Section {
                if reader.isAvailable {
                    Button {
                        preview = nil
                        previewDate = nil
                        failed = false
                        action = requestedAccess ? .refresh : .requestAccess
                    } label: {
                        text(requestedAccess ? "health.refresh" : "health.request")
                    }
                    .disabled(action != nil || linking != nil)
                    .accessibilityIdentifier("apple-health-review")

                    if action != nil {
                        ProgressView { text("health.reading") }
                    } else if failed {
                        text("health.failed")
                    } else if preview?.isEmpty == true {
                        text("health.empty")
                    }
                } else {
                    text("health.unavailable")
                }
            } footer: {
                text("health.privacy")
            }

            if useInCheckIn == nil, reader.isAvailable, account.session?.user.role == "athlete" {
                Section {
                    Toggle(isOn: Binding(get: { linking == .steps || account.session?.showsHealthSteps == true },
                                         set: { changeTodayReading(.steps, enabled: $0) })) {
                        text("health.steps.showOnToday")
                    }
                    .disabled(action != nil || linking == .workouts)
                    if settingFailed == .steps { text("health.steps.settingFailed") }
                } footer: {
                    text("health.steps.consent")
                }
                Section {
                    Toggle(isOn: Binding(get: {
                        linking == .workouts || account.session?.showsHealthWorkoutSuggestions == true
                    }, set: { changeTodayReading(.workouts, enabled: $0) })) {
                        text("health.workouts.showOnToday")
                    }
                    .disabled(action != nil || linking == .steps)
                    .accessibilityIdentifier("apple-health-workouts-today-toggle")
                    if settingFailed == .workouts { text("health.workouts.settingFailed") }
                } footer: {
                    text("health.workouts.consent")
                }
            }

            if scenePhase == .active, let preview, !preview.isEmpty {
                readings(preview)
                    .privacySensitive()
                if let useInCheckIn, let previewDate, preview.restingHeartRate != nil || preview.sleep != nil {
                    Section {
                        Button {
                            useInCheckIn(preview, previewDate)
                            dismiss()
                        } label: {
                            text("health.checkIn.apply")
                        }
                    } footer: {
                        text("health.checkIn.note")
                    }
                }
            }
            if useInCheckIn == nil, scenePhase == .active {
                Section {
                    if preview?.weight != nil {
                        Button { handoff = .weight } label: { text("health.weight.review") }
                    }
                    Button { handoff = .workouts } label: { text("health.workouts.review") }
                    if account.session?.user.role == "athlete" {
                        Button { handoff = .huawei } label: { text("huawei.title") }
                    }
                }
            }
        }
        .navigationTitle(Text("health.title", tableName: "Health"))
        .sheet(item: $handoff) { destination in
            NavigationStack {
                switch destination {
                case .weight:
                    if let reading = preview?.weight { HealthWeightView(reading: reading) }
                case .huawei:
                    HuaweiWorkoutImportView()
                case .workouts:
                    HealthWorkoutImportView(workouts: preview?.workouts ?? [])
                }
            }
            .privacySensitive()
        }
        .task(id: action) {
            guard let action else { return }
            await read(action)
        }
        .task(id: linking) {
            guard let linking else { return }
            await enableTodayReading(linking)
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background { clear() }
        }
        .onDisappear {
            if handoff == nil { clear() }
        }
    }

    private func read(_ request: Action) async {
        let scope: HealthKitReader.ReviewScope = useInCheckIn == nil ? .profile : .checkIn
        do {
            try Task.checkCancellation()
            if request == .requestAccess {
                try await reader.requestReadAccess(for: scope)
                try Task.checkCancellation()
                guard action == request else { return }
                requestedAccess = true
            }
            let timestamp = Date()
            let result = try await reader.read(scope, now: timestamp)
            try Task.checkCancellation()
            guard action == request else { return }
            preview = result
            previewDate = timestamp
        } catch {
            guard !Task.isCancelled, action == request else { return }
            failed = true
        }
        action = nil
    }

    private func changeTodayReading(_ reading: TodayReading, enabled: Bool) {
        settingFailed = nil
        if enabled {
            linking = reading
        } else {
            linking = nil
            do { try setTodayReading(reading, enabled: false, owner: account.sessionID) }
            catch { settingFailed = reading }
        }
    }

    private func enableTodayReading(_ reading: TodayReading) async {
        let owner = account.sessionID
        do {
            switch reading {
            case .steps: try await reader.requestStepAccess()
            case .workouts: try await reader.requestWorkoutAccess()
            }
            try Task.checkCancellation()
            guard linking == reading, scenePhase != .background, account.sessionID == owner else { return }
            try setTodayReading(reading, enabled: true, owner: owner)
        } catch {
            guard !Task.isCancelled, linking == reading, account.sessionID == owner else { return }
            settingFailed = reading
        }
        linking = nil
    }

    private func setTodayReading(_ reading: TodayReading, enabled: Bool, owner: UUID) throws {
        switch reading {
        case .steps: try account.setHealthSteps(enabled, for: owner)
        case .workouts: try account.setHealthWorkoutSuggestions(enabled, for: owner)
        }
    }

    private func clear() {
        linking = nil
        settingFailed = nil
        handoff = nil
        action = nil
        requestedAccess = false
        preview = nil
        previewDate = nil
        failed = false
    }

    @ViewBuilder
    private func readings(_ preview: HealthPreview) -> some View {
        if preview.hasReadings {
            Section {
                if let resting = preview.restingHeartRate {
                    metric(preview.estimatedRestingRate ? "health.resting.estimate" : "health.resting",
                           value: Text(resting.value, format: .number), unit: "health.bpm",
                           source: resting.source, date: resting.date)
                }
                if let hrv = preview.hrvSDNN {
                    VStack(alignment: .leading, spacing: 4) {
                        metric("health.sdnn", value: Text(hrv.value, format: .number.precision(.fractionLength(0...1))),
                               unit: "health.ms", source: hrv.source, date: hrv.date)
                        text("health.sdnn.note")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    .accessibilityElement(children: .combine)
                }
                if let sleep = preview.sleep {
                    VStack(alignment: .leading, spacing: 4) {
                        text("health.sleep").font(.headline)
                        LabeledContent {
                            Text(sleep.period.start, format: .dateTime.day().month(.abbreviated).hour().minute())
                        } label: {
                            text("health.sleep.start")
                        }
                        LabeledContent {
                            Text(sleep.period.end, format: .dateTime.day().month(.abbreviated).hour().minute())
                        } label: {
                            text("health.sleep.end")
                        }
                        Text(verbatim: sleep.source.name)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .accessibilityElement(children: .combine)
                }
                if let weight = preview.weight {
                    metric("health.weight", value: Text(weight.value, format: .number.precision(.fractionLength(0...1))),
                           unit: "health.kg", source: weight.source, date: weight.date)
                }
                if let steps = preview.steps {
                    VStack(alignment: .leading, spacing: 4) {
                        text("health.steps").font(.headline)
                        Text(steps, format: .number).monospacedDigit()
                        text("health.title").font(.subheadline).foregroundStyle(.secondary)
                    }
                    .accessibilityElement(children: .combine)
                }
            } header: {
                text("health.readings")
            }
        }

        if !preview.workouts.isEmpty {
            Section {
                ForEach(preview.workouts) { workout in
                    metric(workoutLabel(workout.activity), value: Text(Int(workout.duration / 60), format: .number),
                           unit: "health.minutes", source: workout.source, date: workout.start)
                }
            } header: {
                text("health.workouts")
            }
        }
    }

    private func metric(_ key: LocalizedStringKey, value: Text, unit: LocalizedStringKey,
                        source: HealthSource, date: Date) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            text(key).font(.headline)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                value.monospacedDigit()
                text(unit)
            }
            VStack(alignment: .leading) {
                Text(verbatim: source.name)
                Text(date, format: .dateTime.day().month(.abbreviated).hour().minute())
            }
            .font(.subheadline)
            .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }

    private func workoutLabel(_ rawValue: UInt) -> LocalizedStringKey {
        switch HKWorkoutActivityType(rawValue: rawValue) {
        case .running: "health.workout.run"
        case .walking, .hiking: "health.workout.walk"
        case .cycling: "health.workout.cycle"
        case .traditionalStrengthTraining, .functionalStrengthTraining: "health.workout.strength"
        case .swimming: "health.workout.swim"
        case .yoga: "health.workout.yoga"
        default: "health.workout.other"
        }
    }

    private func text(_ key: LocalizedStringKey) -> Text {
        Text(key, tableName: "Health")
    }
}
