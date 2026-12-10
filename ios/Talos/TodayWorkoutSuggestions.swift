import SwiftUI
import TalosCore

@MainActor
struct TodayWorkoutSuggestions: View {
    private struct Request: Equatable {
        let sessionID: UUID
        let day: String
        let timeZone: TimeZone
        let refresh: Int
        let revision: Int
    }

    private struct Selection: Identifiable {
        let workout: HealthWorkout
        let request: Request

        var id: UUID { workout.id }
    }

    let day: String
    let refresh: Int
    let publisherID: String?

    @Environment(ClubAccount.self) private var account
    @Environment(\.scenePhase) private var scenePhase
    @State private var reader = HealthKitReader()
    @State private var revision = 0
    @State private var loaded: Request?
    @State private var review: HealthWorkoutImport.Review?
    @State private var readFailed = false
    @State private var dismissFailed = false
    @State private var selection: Selection?

    private var request: Request {
        Request(sessionID: account.sessionID, day: day, timeZone: .current, refresh: refresh, revision: revision)
    }

    var body: some View {
        let current = request
        Group {
            if loaded == current, owns(current) {
                if let review, !review.offers.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("health.workouts.todayTitle", tableName: "Health")
                            .font(.headline)
                            .accessibilityAddTraits(.isHeader)
                        ForEach(review.offers.prefix(3)) { workout in
                            card(for: workout, request: current)
                        }
                        if !review.checkedServer {
                            workoutImportText("workoutImport.unchecked")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                        if dismissFailed { workoutImportText("workoutImport.dismissFailed").font(.footnote) }
                    }
                } else if readFailed {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("health.workouts.todayFailed", tableName: "Health").font(.footnote)
                        Button("common.retry") { revision += 1 }
                    }
                }
            }
        }
        .privacySensitive()
        .task(id: current) { await load(current) }
        .onDisappear {
            loaded = nil
            review = nil
            selection = nil
        }
        .sheet(item: $selection, onDismiss: { revision += 1 }) { selected in
            if owns(selected.request) {
                NavigationStack {
                    HealthWorkoutImportView(workouts: [selected.workout], initiallySelectedID: selected.workout.id)
                        .toolbar {
                            ToolbarItem(placement: .cancellationAction) {
                                Button { selection = nil } label: { workoutImportText("workoutImport.done") }
                            }
                        }
                }
                .privacySensitive()
            }
        }
    }

    private func card(for workout: HealthWorkout, request: Request) -> some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 6) {
                HealthWorkoutImportSummary(workout: workout)
                Button {
                    guard self.request == request, owns(request) else { return }
                    selection = Selection(workout: workout, request: request)
                } label: {
                    workoutImportText("workoutImport.review").frame(minHeight: 44)
                }
                .buttonStyle(.bordered)
                .accessibilityHint(workoutImportText("workoutImport.reviewHint"))
                Button {
                    decline(workout, request: request)
                } label: {
                    workoutImportText("workoutImport.dismiss").frame(minHeight: 44)
                }
                .buttonStyle(.borderless)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .contain)
    }

    private func owns(_ request: Request) -> Bool {
        scenePhase == .active && account.sessionID == request.sessionID &&
            account.session?.user.role == "athlete" && account.session?.showsHealthWorkoutSuggestions == true &&
            HealthPublisherPreference.selection(owner: account.session?.owner)?.identifier == publisherID &&
            request.timeZone == TimeZone.current &&
            request.day == talosDay(timeZone: request.timeZone)
    }

    private func load(_ expected: Request) async {
        guard reader.isAvailable, owns(expected), request == expected, let session = account.session else { return }
        loaded = nil
        readFailed = false
        dismissFailed = false
        let now = Date()
        var calendar = Calendar.current
        calendar.timeZone = expected.timeZone
        do {
            let workouts = try await reader.recentWorkouts(now: now, calendar: calendar, publisherID: publisherID)
            guard !Task.isCancelled, owns(expected), request == expected else { return }
            let result = try await HealthWorkoutImportStore.shared.review(workouts, for: session, now: now, calendar: calendar)
            guard !Task.isCancelled, owns(expected), request == expected else { return }
            review = result
        } catch {
            guard !Task.isCancelled, owns(expected), request == expected else { return }
            if error as? ClubError == .http(401) { try? account.expire(expected.sessionID) }
            review = nil
            readFailed = true
        }
        loaded = expected
    }

    private func decline(_ workout: HealthWorkout, request: Request) {
        guard self.request == request, owns(request), let session = account.session else { return }
        do {
            try HealthWorkoutImportStore.shared.dismiss(workout, for: session)
            revision += 1
        } catch {
            dismissFailed = true
        }
    }
}
