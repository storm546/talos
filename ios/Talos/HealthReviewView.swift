import HealthKit
import SwiftUI
import TalosCore

@MainActor
struct HealthReviewView: View {
    @Environment(ClubAccount.self) private var account
    private let useInCheckIn: ((HealthPreview, Date) -> Void)?

    init(useInCheckIn: ((HealthPreview, Date) -> Void)? = nil) {
        self.useInCheckIn = useInCheckIn
    }

    var body: some View {
        HealthReviewContent(sessionID: account.sessionID, owner: account.session?.owner, useInCheckIn: useInCheckIn)
            .id(account.sessionID)
    }
}

@MainActor
private struct HealthReviewContent: View {
    private enum Action: Equatable { case requestAccess, refresh, changePublisher }
    private struct ReadRequest: Equatable {
        let action: Action
        let id = UUID()
    }
    private enum TodayReading: Equatable { case steps, workouts }
    private enum Handoff: String, Identifiable {
        case weight, workouts, huawei
        var id: String { rawValue }
    }

    let sessionID: UUID
    let useInCheckIn: ((HealthPreview, Date) -> Void)?
    @Environment(ClubAccount.self) private var account
    @State private var linking: TodayReading?
    @State private var settingFailed: TodayReading?
    @Environment(\.dismiss) private var dismiss

    @Environment(\.scenePhase) private var scenePhase
    @State private var reader = HealthKitReader()
    @State private var action: ReadRequest?
    @AppStorage private var savedPublisher: Data?
    @State private var requestedAccess = false
    @State private var publishers: [HealthSource] = []
    @State private var selectedPublisher: HealthSource?
    @State private var publisherListFailed = false
    @State private var preview: HealthPreview?
    @State private var previewDate: Date?
    @State private var failed = false
    @State private var handoff: Handoff?

    init(sessionID: UUID, owner: String?, useInCheckIn: ((HealthPreview, Date) -> Void)?) {
        self.sessionID = sessionID
        self.useInCheckIn = useInCheckIn
        _savedPublisher = AppStorage(HealthPublisherPreference.key(owner: owner))
    }

    var body: some View {
        List {
            Section {
                if reader.isAvailable {
                    Button {
                        beginRead(requestedAccess ? .refresh : .requestAccess)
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

            if requestedAccess {
                Section {
                    Picker(selection: Binding(get: { selectedPublisher?.identifier }, set: changePublisher)) {
                        text("health.publisher.all").tag(nil as String?)
                        ForEach(publishers, id: \.identifier) { source in
                            let nameIsShared = publishers.contains { $0.name == source.name && $0.identifier != source.identifier }
                            Text(verbatim: nameIsShared ? "\(source.name) (\(source.identifier))" : source.name)
                                .tag(Optional(source.identifier))
                        }
                        if let selectedPublisher, !publishers.contains(where: { $0.identifier == selectedPublisher.identifier }) {
                            text("health.publisher.saved \(selectedPublisher.name)").tag(Optional(selectedPublisher.identifier))
                        }
                    } label: { text("health.publisher.label") }
                    .pickerStyle(.menu)
                    .disabled(action != nil || linking != nil)
                    .accessibilityIdentifier("apple-health-publisher")
                    if publisherListFailed { text("health.publisher.listFailed") }
                } footer: {
                    text("health.publisher.help")
                }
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
                            guard sessionID == account.sessionID, self.previewDate == previewDate,
                                  scenePhase == .active else { return }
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
                    Button { handoff = .huawei } label: { text("huawei.title") }
                }
            }
        }
        .navigationTitle(Text("health.title", tableName: "Health"))
        .sheet(item: $handoff) { destination in
            NavigationStack {
                switch destination {
                case .weight:
                    if sessionID == account.sessionID, let reading = preview?.weight {
                        HealthWeightView(reading: reading)
                    }
                case .huawei:
                    HuaweiWorkoutImportView()
                case .workouts:
                    if sessionID == account.sessionID {
                        HealthWorkoutImportView(workouts: preview?.workouts ?? [])
                    }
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
        .onChange(of: savedPublisher) { _, value in
            let source = HealthPublisherPreference.selection(from: value)
            guard requestedAccess, selectedPublisher?.identifier != source?.identifier else { return }
            selectedPublisher = source
            beginRead(.changePublisher)
        }
        .onDisappear {
            if handoff == nil { clear() }
        }
    }

    private func beginRead(_ request: Action) {
        guard sessionID == account.sessionID else { return }
        preview = nil
        previewDate = nil
        failed = false
        handoff = nil
        action = ReadRequest(action: request)
    }

    private func changePublisher(_ id: String?) {
        guard sessionID == account.sessionID, requestedAccess, action == nil,
              id != selectedPublisher?.identifier else { return }
        let source = publishers.first { $0.identifier == id }
        guard id == nil || source != nil else { return }
        HealthPublisherPreference.save(source, owner: account.session?.owner)
        selectedPublisher = source
        beginRead(.changePublisher)
    }

    private func isCurrent(_ request: ReadRequest) -> Bool {
        !Task.isCancelled && action == request && sessionID == account.sessionID && scenePhase != .background
    }

    private func read(_ request: ReadRequest) async {
        let scope: HealthKitReader.ReviewScope = useInCheckIn == nil ? .profile : .checkIn
        do {
            guard isCurrent(request) else { return }
            if request.action == .requestAccess {
                try await reader.requestReadAccess(for: scope)
                guard isCurrent(request) else { return }
                selectedPublisher = HealthPublisherPreference.selection(owner: account.session?.owner)
                requestedAccess = true
            }
            if request.action != .changePublisher {
                do {
                    let available = try await reader.publishers(for: scope)
                    guard isCurrent(request) else { return }
                    publishers = available
                    publisherListFailed = false
                } catch {
                    guard isCurrent(request) else { return }
                    publisherListFailed = true
                }
            }
            let timestamp = Date()
            let publisherID = selectedPublisher?.identifier
            let result = try await reader.read(scope, now: timestamp, publisherID: publisherID)
            guard isCurrent(request),
                  publisherID == HealthPublisherPreference.selection(owner: account.session?.owner)?.identifier else { return }
            preview = result
            previewDate = timestamp
        } catch {
            guard isCurrent(request) else { return }
            failed = true
        }
        action = nil
    }

    private func changeTodayReading(_ reading: TodayReading, enabled: Bool) {
        guard sessionID == account.sessionID else { return }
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
        guard sessionID == account.sessionID else { return }
        let owner = sessionID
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
        publishers = []
        selectedPublisher = nil
        publisherListFailed = false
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
                        if let selectedPublisher {
                            Text(verbatim: selectedPublisher.name).font(.subheadline).foregroundStyle(.secondary)
                        } else {
                            text("health.title").font(.subheadline).foregroundStyle(.secondary)
                        }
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
