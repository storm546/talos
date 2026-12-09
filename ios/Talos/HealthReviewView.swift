import HealthKit
import SwiftUI
import TalosCore

@MainActor
struct HealthReviewView: View {
    private enum Action: Equatable { case requestAccess, refresh }
    private enum Handoff: String, Identifiable {
        case weight, workouts
        var id: String { rawValue }
    }

    private let useInCheckIn: ((HealthPreview, Date) -> Void)?

    init(useInCheckIn: ((HealthPreview, Date) -> Void)? = nil) {
        self.useInCheckIn = useInCheckIn
    }

    @Environment(ClubAccount.self) private var account
    @State private var linkingSteps = false
    @State private var stepSettingsFailed = false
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
                    .disabled(action != nil)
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
                    Toggle(isOn: Binding(get: { linkingSteps || account.session?.showsHealthSteps == true },
                                         set: changeSteps)) {
                        text("health.steps.showOnToday")
                    }
                    if stepSettingsFailed { text("health.steps.settingFailed") }
                } footer: {
                    text("health.steps.consent")
                }
                .task(id: linkingSteps) {
                    guard linkingSteps else { return }
                    let owner = account.sessionID
                    do {
                        try await reader.requestStepAccess()
                        try Task.checkCancellation()
                        guard linkingSteps, scenePhase != .background else { return }
                        try account.setHealthSteps(true, for: owner)
                    } catch {
                        guard !Task.isCancelled, linkingSteps, account.sessionID == owner else { return }
                        stepSettingsFailed = true
                    }
                    linkingSteps = false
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
                }
            }
        }
        .navigationTitle(Text("health.title", tableName: "Health"))
        .sheet(item: $handoff) { destination in
            NavigationStack {
                switch destination {
                case .weight:
                    if let reading = preview?.weight { HealthWeightView(reading: reading) }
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
        .onChange(of: scenePhase) { _, phase in
            if phase == .background { clear() }
        }
        .onDisappear {
            if handoff == nil { clear() }
        }
    }

    private func read(_ request: Action) async {
        do {
            try Task.checkCancellation()
            if request == .requestAccess {
                try await reader.requestReadAccess()
                try Task.checkCancellation()
                guard action == request else { return }
                requestedAccess = true
            }
            let timestamp = Date()
            let result = try await reader.read(now: timestamp)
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

    private func changeSteps(_ enabled: Bool) {
        stepSettingsFailed = false
        if enabled {
            linkingSteps = true
        } else {
            linkingSteps = false
            do { try account.setHealthSteps(false, for: account.sessionID) }
            catch { stepSettingsFailed = true }
        }
    }

    private func clear() {
        linkingSteps = false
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
