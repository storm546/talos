import SwiftUI
import TalosCore
import UIKit

@MainActor
struct ReadinessJumpView: View {
    private struct Request: Equatable {
        let sessionID: UUID
        let day: String
        let revision: Int
    }

    private struct DiscardChoice {
        let submission: ReadinessJumpSubmission
        let sessionID: UUID
    }

    var didChange: () -> Void = {}

    @Environment(ClubAccount.self) private var account
    @Environment(\.locale) private var locale
    @Environment(\.scenePhase) private var scenePhase
    @State private var date = Date()
    @State private var result: ReadinessJumpDay?
    @State private var pending: [ReadinessJumpSubmission] = []
    @State private var loaded: Request?
    @State private var unavailable: Request?
    @State private var capturing = false
    @State private var notice: LocalizedStringKey?
    @State private var sending: Task<Void, Never>?
    @State private var revision = 0
    @State private var discardChoice: DiscardChoice?
    @State private var confirmsDiscard = false

    private var request: Request { Request(sessionID: account.sessionID, day: talosDay(date), revision: revision) }
    private var queue: ReadinessJumpQueue { .shared }

    var body: some View {
        let current = request
        List {
            if account.session?.user.role == "athlete" {
                Section {
                    readinessJumpText("readinessJump.intro")
                    Button { capturing = true } label: {
                        Label { readinessJumpText("readinessJump.record") } icon: { Image(systemName: "video") }
                    }
                    .disabled(!RecordedJumpAnalyzer.isAvailable || sending != nil)
                    .accessibilityIdentifier("readiness-jump-record")
                    if !RecordedJumpAnalyzer.isAvailable { readinessJumpText("readinessJump.cameraUnavailable") }
                    if let notice { readinessJumpText(notice) }
                    if sending != nil { ProgressView { readinessJumpText("readinessJump.saving") } }
                }
                if loaded?.sessionID == current.sessionID {
                    if let result, result.day == current.day { summary(result.jump) }
                    pendingRows(sessionID: current.sessionID)
                }
                if unavailable == current {
                    readinessJumpText("readinessJump.offline").foregroundStyle(.secondary)
                    Button { refresh() } label: { readinessJumpText("readinessJump.retry") }
                } else if loaded != current {
                    ProgressView { readinessJumpText("readinessJump.loading") }
                }
            } else {
                readinessJumpText("readinessJump.athleteRequired")
            }
        }
        .navigationTitle(readinessJumpText("readinessJump.title"))
        .privacySensitive()
        .task(id: current) { await load(current) }
        .refreshable { date = Date(); await load(request) }
        .onChange(of: account.sessionID) { _, _ in
            sending?.cancel()
            capturing = false
            pending = []
            result = nil
            notice = nil
            discardChoice = nil
            confirmsDiscard = false
        }
        .onChange(of: scenePhase) { _, phase in if phase == .active { refresh() } }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) { _ in
            refresh()
        }
        .sheet(isPresented: $capturing) {
            NavigationStack {
                RecordedJumpView(saveReadiness: { analysis, observation in
                    try confirm(analysis, observation: observation, sessionID: current.sessionID)
                })
            }
        }
        .alert(readinessJumpText("readinessJump.discardTitle"), isPresented: $confirmsDiscard,
               presenting: discardChoice) { choice in
            Button(role: .destructive) { discard(choice) } label: {
                readinessJumpText("readinessJump.discard")
            }
            Button(role: .cancel) {} label: { readinessJumpText("readinessJump.cancel") }
        } message: { _ in
            readinessJumpText("readinessJump.discardNote")
        }
    }

    private func summary(_ jump: ReadinessJumpDay.Factor) -> some View {
        Section {
            if let best = jump.value {
                LabeledContent {
                    height(best)
                } label: { readinessJumpText("readinessJump.best") }
            } else {
                readinessJumpText("readinessJump.noBest")
            }
            LabeledContent {
                Text(jump.trials, format: .number)
            } label: { readinessJumpText("readinessJump.valid") }
            LabeledContent {
                Text(jump.excluded, format: .number)
            } label: { readinessJumpText("readinessJump.excluded") }
            if jump.baseline.ready, let usual = jump.baseline.mean {
                LabeledContent {
                    height(usual)
                } label: { readinessJumpText("readinessJump.usual") }
                if let threshold = jump.threshold {
                    LabeledContent {
                        height(threshold)
                    } label: { readinessJumpText("readinessJump.threshold") }
                }
                if jump.value != nil { readinessJumpText(comparison(jump.state)) }
            } else {
                readinessJumpText("readinessJump.learning \(jump.baseline.n) \(jump.baseline.needed)")
                    .foregroundStyle(.secondary)
            }
        } header: {
            readinessJumpText("readinessJump.today")
        }
    }

    @ViewBuilder
    private func pendingRows(sessionID: UUID) -> some View {
        if !pending.isEmpty {
            Section {
                ForEach(pending) { entry in
                    VStack(alignment: .leading, spacing: 6) {
                        LabeledContent {
                            height(entry.heightCm)
                        } label: { readinessJumpText(disposition(entry.disposition)) }
                        if let day = entry.day {
                            Text(verbatim: localDay(day)).foregroundStyle(.secondary)
                        }
                        Button { send(entry, sessionID: sessionID) } label: { readinessJumpText("readinessJump.retrySave") }
                        Button {
                            discardChoice = DiscardChoice(submission: entry, sessionID: sessionID)
                            confirmsDiscard = true
                        } label: { readinessJumpText("readinessJump.discard") }
                        .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.borderless)
                    .disabled(sending != nil)
                }
            } header: {
                readinessJumpText("readinessJump.pending")
            }
        }
    }

    private func height(_ value: Double) -> Text {
        let formatted = value.formatted(.number.precision(.fractionLength(0...2)).locale(locale))
        return readinessJumpText("readinessJump.cm \(formatted)").monospacedDigit()
    }

    private func localDay(_ day: String) -> String {
        let iso = Date.ISO8601FormatStyle(timeZone: .gmt).year().month().day().dateSeparator(.dash)
        let format = Date.FormatStyle(date: .abbreviated, time: .omitted, locale: locale,
                                      calendar: Calendar(identifier: .gregorian), timeZone: .gmt)
        return (try? iso.parse(day))?.formatted(format) ?? day
    }

    private func refresh() {
        date = Date()
        revision += 1
    }

    private func load(_ selected: Request) async {
        guard request == selected, let session = account.session, session.user.role == "athlete" else { return }
        if loaded?.sessionID != selected.sessionID { result = nil; pending = [] }
        do {
            pending = try queue.entries(for: session)
        } catch {
            notice = "readinessJump.localSaveFailed"
        }
        loaded = selected
        unavailable = nil
        do {
            let day = try await ClubAPI(server: session.server).readinessJump(day: selected.day, session: session)
            guard request == selected, !Task.isCancelled else { return }
            result = day
        } catch {
            guard request == selected, !Task.isCancelled else { return }
            if error as? ClubError == .http(401) { try? account.expire(selected.sessionID) }
            unavailable = selected
        }
    }

    private func confirm(_ analysis: RecordedJumpAnalysis, observation: ReadinessJumpObservation?, sessionID: UUID) throws {
        guard account.sessionID == sessionID, let session = account.session, sending == nil else {
            throw ClubError.invalidResponse
        }
        let entry = try ReadinessJumpSubmission(metricsJSON: analysis.metricsJSON, observation: observation)
        try queue.enqueue(entry, for: session)
        pending.append(entry)
        send(entry, sessionID: sessionID)
    }

    private func send(_ entry: ReadinessJumpSubmission, sessionID: UUID) {
        guard account.sessionID == sessionID, let session = account.session, sending == nil else { return }
        notice = nil
        sending = Task {
            defer { sending = nil }
            do {
                guard account.sessionID == sessionID, !Task.isCancelled else { return }
                let outcome = try await queue.send(entry, for: session)
                guard account.sessionID == sessionID else { return }
                pending.removeAll { $0.id == entry.id }
                switch outcome {
                case .saved: notice = "readinessJump.saved"
                case .erased: notice = "readinessJump.erased"
                }
                refresh()
                didChange()
            } catch {
                guard account.sessionID == sessionID, !Task.isCancelled else { return }
                switch error as? ClubError {
                case .http(401): try? account.expire(sessionID)
                case .http(403): notice = "readinessJump.denied"
                case .http(422): notice = "readinessJump.rejected"
                default: notice = "readinessJump.unconfirmed"
                }
            }
        }
    }

    private func discard(_ choice: DiscardChoice) {
        guard choice.sessionID == account.sessionID, let session = account.session, sending == nil else { return }
        do {
            try queue.discard(choice.submission, for: session)
            pending.removeAll { $0.id == choice.submission.id }
            refresh()
        } catch {
            notice = "readinessJump.localSaveFailed"
        }
    }

    private func disposition(_ value: ReadinessJumpSubmission.Disposition) -> LocalizedStringKey {
        switch value {
        case .valid: "readinessJump.pendingValid"
        case .uncertain: "readinessJump.pendingExcluded"
        case .unknownDate: "readinessJump.pendingUnknown"
        }
    }

    private func comparison(_ value: String) -> LocalizedStringKey {
        switch value {
        case "better": "readinessJump.better"
        case "worse": "readinessJump.worse"
        case "usual": "readinessJump.withinUsual"
        default: "readinessJump.noComparison"
        }
    }
}

func readinessJumpText(_ key: LocalizedStringKey) -> Text {
    Text(key, tableName: "ReadinessJump")
}
