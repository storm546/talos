import SwiftUI
import TalosCore

@MainActor
struct ClubTestSessionsView: View {
    private struct Request: Equatable {
        let owner: UUID
        let revision: Int
    }

    @Environment(ClubAccount.self) private var account
    @Environment(\.locale) private var locale
    @Environment(\.scenePhase) private var scenePhase
    @State private var revision = 0
    @State private var result: (Request, [ClubTestSession])?
    @State private var failed: Request?

    private var request: Request { Request(owner: account.sessionID, revision: revision) }

    var body: some View {
        let selected = request
        List {
            if let (scope, sessions) = result, scope == selected {
                if sessions.isEmpty { clubTestText("clubTest.empty") }
                ForEach(sessions) { session in
                    if session.cancelled || account.session?.user.role != "athlete" {
                        row(session)
                    } else {
                        NavigationLink { RecordedJumpView(clubSession: session) } label: { row(session) }
                            .accessibilityIdentifier("club-test-session")
                    }
                }
            } else if failed == selected {
                clubTestText("clubTest.failed")
                Button { revision += 1 } label: { Text("common.retry") }
            } else {
                ProgressView { clubTestText("clubTest.loading") }
            }
        }
        .navigationTitle(clubTestText("clubTest.title"))
        .navigationBarTitleDisplayMode(.inline)
        .privacySensitive()
        .task(id: selected) { await load(selected) }
        .refreshable { revision += 1 }
        .onChange(of: scenePhase) { _, phase in if phase == .active { revision += 1 } }
    }

    private func row(_ session: ClubTestSession) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(verbatim: session.title).font(.headline)
            Text(session.startsAt, format: .dateTime.day().month().hour().minute().locale(locale))
            Text(session.test == "cmj" ? "technique.cmj" : "technique.dropJump", tableName: "Technique")
            if !session.place.isEmpty { Text(verbatim: session.place) }
            if session.cancelled {
                clubTestText("clubTest.cancelled")
            } else if account.session?.user.role == "athlete" {
                clubTestText("clubTest.progress \(session.jumpCount) \(session.trials)")
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func load(_ selected: Request) async {
        guard selected == request, let session = account.session else { return }
        do {
            let rows = try await ClubAPI(server: session.server).clubTestSessions(session: session)
            guard !Task.isCancelled, selected == request else { return }
            result = (selected, rows)
        } catch {
            guard !Task.isCancelled, selected == request else { return }
            if error as? ClubError == .http(401) { try? account.expire(selected.owner) }
            else { failed = selected }
        }
    }
}

func clubTestText(_ key: LocalizedStringKey) -> Text { Text(key, tableName: "ClubTestSessions") }
