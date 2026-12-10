import SwiftUI
import TalosCore

@MainActor
struct TrainingWorkoutsView: View {
    private struct Request: Equatable {
        let sessionID: UUID
        let offset: Int
        let revision: Int
    }

    private let limit = 20
    @Environment(ClubAccount.self) private var account
    @State private var offset = 0
    @State private var revision = 0
    @State private var loaded: Request?
    @State private var failed: Request?
    @State private var workouts: [TrainingWorkout] = []
    @State private var hasOlder = false

    private var request: Request { Request(sessionID: account.sessionID, offset: offset, revision: revision) }
    private var athlete: Bool { account.session?.user.role == "athlete" }

    var body: some View {
        let current = request
        List {
            if athlete {
                Section {
                    NavigationLink {
                        StrengthWorkoutView()
                    } label: {
                        Label {
                            Text("strength.title", tableName: "StrengthWorkout")
                        } icon: { Image(systemName: "dumbbell") }
                    }
                    .accessibilityIdentifier("strength-tracking-link")
                    NavigationLink {
                        WorkoutReflectionHistoryView()
                    } label: {
                        Label {
                            workoutReflectionText("reflection.history")
                        } icon: { Image(systemName: "text.bubble") }
                    }
                    .accessibilityIdentifier("training-reflection-history")
                }
                if loaded?.sessionID == current.sessionID {
                    if workouts.isEmpty { trainingWorkoutText("trainingWorkouts.empty") }
                    ForEach(workouts) { workout in
                        NavigationLink {
                            TrainingWorkoutDetailView(workout: workout, sessionID: current.sessionID)
                        } label: {
                            TrainingWorkoutSummary(workout: workout)
                        }
                    }
                }
                if failed == current {
                    trainingWorkoutText("trainingWorkouts.failed").foregroundStyle(.secondary)
                    Button { revision += 1 } label: { trainingWorkoutText("trainingWorkouts.retry") }
                } else if loaded != current {
                    ProgressView { trainingWorkoutText("trainingWorkouts.loading") }
                } else if hasOlder {
                    Button { offset += limit } label: { trainingWorkoutText("trainingWorkouts.older") }
                }
            } else {
                trainingWorkoutText("trainingWorkouts.athleteRequired").foregroundStyle(.secondary)
            }
        }
        .privacySensitive()
        .navigationTitle(trainingWorkoutText("trainingWorkouts.title"))
        .toolbar {
            if athlete {
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        offset = 0
                        revision += 1
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .accessibilityLabel(trainingWorkoutText("trainingWorkouts.refresh"))
                }
            }
        }
        .onChange(of: account.sessionID) { _, _ in
            offset = 0
            workouts = []
            loaded = nil
            failed = nil
            hasOlder = false
        }
        .onChange(of: StrengthWorkoutStore.journal.serverRevision(for: account.session)) { _, _ in
            offset = 0
            revision += 1
        }
        .task(id: current) { await load(current) }
    }

    private func load(_ selected: Request) async {
        guard request == selected, let session = account.session, athlete else { return }
        do {
            let page = try await ClubAPI(server: session.server).trainingWorkouts(
                session: session, offset: selected.offset, limit: limit
            )
            guard !Task.isCancelled, request == selected else { return }
            if selected.offset == 0 { workouts.removeAll() }
            var known = Set(workouts.map(\.id))
            workouts.append(contentsOf: page.filter { known.insert($0.id).inserted })
            hasOlder = page.count == limit
            loaded = selected
            failed = nil
        } catch {
            guard !Task.isCancelled, request == selected else { return }
            if error as? ClubError == .http(401) { try? account.expire(selected.sessionID) }
            failed = selected
        }
    }
}

@MainActor
private struct TrainingWorkoutDetailView: View {
    let workout: TrainingWorkout
    let sessionID: UUID

    @Environment(ClubAccount.self) private var account
    @Environment(\.locale) private var locale
    @State private var detail: TrainingWorkoutDetail?
    @State private var names: [Int: TrainingExerciseName] = [:]
    @State private var revision = 0
    @State private var failure: LocalizedStringKey?

    private var belongsToSession: Bool {
        account.sessionID == sessionID && account.session?.user.id == workout.athleteId
    }

    var body: some View {
        List {
            if belongsToSession {
                Section {
                    TrainingWorkoutSummary(workout: detail?.workout ?? workout)
                }
                if let detail {
                    if !detail.workout.notes.isEmpty {
                        Section {
                            Text(verbatim: detail.workout.notes)
                        } header: {
                            trainingWorkoutText("trainingWorkouts.notes")
                        }
                    }
                    if detail.setLogs.isEmpty {
                        trainingWorkoutText("trainingWorkouts.emptySets")
                            .foregroundStyle(.secondary)
                    }
                    ForEach(detail.groups) { group in
                        Section {
                            ForEach(group.sets, content: setRow)
                        } header: {
                            let name = names[group.id]?.title(language: locale.language.languageCode?.identifier ?? "en")
                            Text(verbatim: name ?? group.name)
                        }
                    }
                } else if let failure {
                    trainingWorkoutText(failure).foregroundStyle(.secondary)
                    Button { revision += 1 } label: { trainingWorkoutText("trainingWorkouts.retry") }
                } else {
                    ProgressView { trainingWorkoutText("trainingWorkouts.loading") }
                }
            }
        }
        .privacySensitive()
        .navigationTitle(trainingWorkoutText("trainingWorkouts.detail"))
        .navigationBarTitleDisplayMode(.inline)
        .task(id: revision) { await load(revision) }
    }

    private func setRow(_ item: TrainingWorkoutDetail.LoggedSet) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            trainingWorkoutText("trainingWorkouts.set \(item.setNo)").font(.headline)
            reading("trainingWorkouts.reps", Text(item.reps, format: .number.locale(locale)))
            if let kg = item.loadKg {
                reading("trainingWorkouts.load", trainingWorkoutWeight(kg, locale: locale))
            }
            if let rpe = item.rpe {
                reading("trainingWorkouts.rpe", Text(rpe, format: .number.precision(.fractionLength(0...2)).locale(locale)))
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func reading(_ key: LocalizedStringKey, _ value: Text) -> some View {
        LabeledContent {
            value.monospacedDigit()
        } label: {
            trainingWorkoutText(key)
        }
    }

    private func load(_ selected: Int) async {
        guard belongsToSession, revision == selected, let session = account.session else { return }
        failure = nil
        let api = ClubAPI(server: session.server)
        do {
            let result = try await api.trainingWorkout(id: workout.id, session: session)
            guard !Task.isCancelled, belongsToSession, revision == selected else { return }
            detail = result
            if !result.setLogs.isEmpty, let names = try? await api.trainingExerciseNames(session: session) {
                guard !Task.isCancelled, belongsToSession, revision == selected else { return }
                self.names = Dictionary(names.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            }
        } catch {
            guard !Task.isCancelled, belongsToSession, revision == selected else { return }
            switch error as? ClubError {
            case .http(401):
                try? account.expire(sessionID)
                failure = "trainingWorkouts.failed"
            case .http(404):
                failure = "trainingWorkouts.removed"
            default:
                failure = "trainingWorkouts.failed"
            }
        }
    }
}

private struct TrainingWorkoutSummary: View {
    let workout: TrainingWorkout
    @Environment(\.locale) private var locale

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(verbatim: workout.title).font(.headline)
            Text(verbatim: startLabel).font(.subheadline).foregroundStyle(.secondary)
            LabeledContent {
                Text(workout.sets, format: .number.locale(locale)).monospacedDigit()
            } label: { trainingWorkoutText("trainingWorkouts.sets") }
            LabeledContent {
                Text(workout.exercises, format: .number.locale(locale)).monospacedDigit()
            } label: { trainingWorkoutText("trainingWorkouts.exercises") }
            LabeledContent {
                trainingWorkoutWeight(workout.volumeKg, locale: locale).monospacedDigit()
            } label: { trainingWorkoutText("trainingWorkouts.volume") }
            if let duration = workout.durationS {
                LabeledContent {
                    Text(verbatim: Duration.seconds(duration)
                        .formatted(.units(allowed: [.hours, .minutes, .seconds], width: .abbreviated,
                                          maximumUnitCount: 2).locale(locale)))
                        .monospacedDigit()
                } label: { trainingWorkoutText("trainingWorkouts.duration") }
            } else {
                trainingWorkoutText("trainingWorkouts.noDuration").foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var startLabel: String {
        let stamp = workout.startedAt
        let parsed = (try? Date.ISO8601FormatStyle(includingFractionalSeconds: true).parse(stamp))
            ?? (try? Date.ISO8601FormatStyle().parse(stamp))
        return parsed?.formatted(.dateTime.year().month(.abbreviated).day().hour().minute().locale(locale)) ?? stamp
    }
}

private func trainingWorkoutText(_ key: LocalizedStringKey) -> Text {
    Text(key, tableName: "TrainingWorkouts")
}

private func trainingWorkoutWeight(_ amount: Double, locale: Locale) -> Text {
    let formatted = amount.formatted(.number.precision(.fractionLength(0...2)).locale(locale))
    return trainingWorkoutText("trainingWorkouts.weight \(formatted)")
}
