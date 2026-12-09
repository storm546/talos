import SwiftUI
import TalosCore

struct TodayBriefingView: View {
    let session: ClubSession
    let scope: TodaySnapshot.Scope

    private enum State {
        case loading
        case ready(String, freshness: LocalizedStringKey?)
        case unavailable
        case failed
    }

    @Environment(ClubAccount.self) private var account
    @State private var state = State.loading
    @State private var expanded = false
    @State private var retry = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            briefingText("briefing.title").font(.headline).accessibilityAddTraits(.isHeader)
            switch state {
            case .loading:
                ProgressView { briefingText("briefing.loading") }
            case .ready(let text, let freshness):
                if let freshness { briefingText(freshness).font(.footnote).foregroundStyle(.secondary) }
                Text(verbatim: text).lineLimit(expanded ? nil : 2)
                    .accessibilityIdentifier("today-briefing-text")
                if expanded {
                    briefingText("briefing.attribution").font(.footnote).foregroundStyle(.secondary)
                }
                Button {
                    expanded.toggle()
                } label: {
                    briefingText(expanded ? "briefing.less" : "briefing.more").frame(minHeight: 44)
                }
                .accessibilityIdentifier("today-briefing-expand")
                if freshness != nil { retryButton }
            case .unavailable:
                briefingText("briefing.unavailable").foregroundStyle(.secondary)
            case .failed:
                briefingText("briefing.failed").foregroundStyle(.secondary)
                retryButton
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(.background, in: RoundedRectangle(cornerRadius: 16))
        .privacySensitive()
        .task(id: retry) { await load() }
    }

    private var retryButton: some View {
        Button { retry += 1 } label: { briefingText("briefing.retry").frame(minHeight: 44) }
    }

    private func load() async {
        guard account.session == session else { return }
        let cache = TodayOfflineCache.snapshot
        let version = cache.version
        let sessionID = account.sessionID
        let attempt = retry
        state = .loading
        do {
            let briefing = try await ClubAPI(server: session.server).todayBriefing(scope, session: session)
            guard !Task.isCancelled, account.sessionID == sessionID, cache.version == version, retry == attempt else { return }
            try? cache.saveBriefing(briefing, for: scope, version: version)
            if let text = briefing.advice {
                state = .ready(text, freshness: briefing.stale ? "briefing.stale" : nil)
            } else {
                state = .unavailable
            }
        } catch {
            guard !Task.isCancelled, account.sessionID == sessionID, cache.version == version, retry == attempt else { return }
            switch error {
            case ClubError.http(401):
                try? account.expire(sessionID)
            case ClubError.http(403), ClubError.http(404), ClubError.http(405):
                cache.clearBriefing(for: scope)
                state = .unavailable
            case let connectionError as URLError where [.notConnectedToInternet, .networkConnectionLost, .timedOut,
                .cannotFindHost, .cannotConnectToHost, .dnsLookupFailed, .dataNotAllowed].contains(connectionError.code):
                state = cache.loadBriefing(scope)?.advice.map { .ready($0, freshness: "briefing.offline") } ?? .failed
            default:
                state = .failed
            }
        }
    }

    private func briefingText(_ key: LocalizedStringKey) -> Text {
        Text(key, tableName: "TodayBriefing")
    }
}
