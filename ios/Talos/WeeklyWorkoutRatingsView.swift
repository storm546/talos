import SwiftUI
import TalosCore

@MainActor
struct WeeklyWorkoutRatingsView<Header: View>: View {
    private struct Request: Equatable {
        let range: WeekRange
        let sessionID: UUID
        let revision: Int
        let enabled: Bool
    }

    let range: WeekRange
    let session: ClubSession
    let sessionID: UUID
    let header: Header
    @Environment(ClubAccount.self) private var account
    @AppStorage private var learningEnabled: Bool
    @State private var displayed: (request: Request, ratings: WeeklyWorkoutRatings)?

    init(range: WeekRange, session: ClubSession, sessionID: UUID, @ViewBuilder header: () -> Header) {
        self.header = header()
        self.range = range
        self.session = session
        self.sessionID = sessionID
        _learningEnabled = AppStorage(wrappedValue: false, AdaptiveLearning.preferenceKey(owner: session.owner))
    }

    var body: some View {
        let journal = WorkoutReflectionStore.journal
        let request = Request(range: range, sessionID: sessionID, revision: journal.revision(for: session),
                              enabled: learningEnabled && account.sessionID == sessionID && account.session?.owner == session.owner)
        VStack(alignment: .leading, spacing: 4) {
            header
            if request.enabled, let displayed, displayed.request == request {
                let ratings = displayed.ratings
                Text("week.ratings \(ratings.total) \(ratings.easy) \(ratings.manageable) \(ratings.tooHard)", tableName: "WeekOverview")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("week-private-workout-ratings")
            }
        }
        .privacySensitive()
        .task(id: request) {
            guard request.enabled, let entries = try? journal.entries(for: session),
                  let ratings = WeeklyWorkoutRatings(in: range, from: entries) else {
                displayed = nil
                return
            }
            displayed = (request, ratings)
        }
    }
}
