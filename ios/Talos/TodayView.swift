import SwiftUI
import TalosCore
import UIKit

struct TodayView: View {
    private struct CheckInDay: Hashable { let day: String }

    @Environment(ClubAccount.self) private var account
    @Environment(\.locale) private var locale
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.scenePhase) private var scenePhase
    @State private var date = Date()
    @State private var summary: TodaySummary?
    @State private var error = false
    @State private var loading = false
    @State private var revision = 0

    @State private var stepsRefresh = 0

    private var day: String { talosDay(date) }
    private var language: String { locale.language.languageCode?.identifier == "bg" ? "bg" : "en" }
    private var request: String { "\(day):\(language):\(revision)" }

    var body: some View {
        Group {
            if let session = account.session, session.user.role == "athlete" {
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        Text(date.formatted(.dateTime.weekday(.wide).day().month().locale(locale)))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        if let readiness = summary?.readiness {
                            readinessPanel(readiness)
                        }
                        if error {
                            Label("today.error", systemImage: "exclamationmark.circle")
                            Button("common.retry") { revision += 1 }
                        }
                        if loading && summary == nil { ProgressView() }
                        NavigationLink(value: CheckInDay(day: day)) {
                            Label(summary?.checkin?.done == true ? "today.editCheckIn" : "today.checkIn",
                                  systemImage: "list.bullet.clipboard")
                                .padding(.vertical, 6)
                        }
                        .buttonStyle(SignalButtonStyle())

                        NavigationLink {
                            ReadinessJumpView { revision += 1 }
                        } label: {
                            Label {
                                readinessJumpText("readinessJump.title")
                            } icon: {
                                Image(systemName: "figure.jumprope")
                            }
                        }
                        .accessibilityIdentifier("today-readiness-jump")

                        if session.showsHealthSteps == true, scenePhase == .active {
                            TodaySteps(refresh: stepsRefresh).id(day)
                        }

                        if let summary {
                            measurements(summary)
                            ForEach(Array(summary.findings.enumerated()), id: \.offset) { _, finding in
                                DisclosureGroup {
                                    Text(finding.text)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .padding(.top, 6)
                                } label: {
                                    Text(finding.title)
                                }
                            }
                        }
                    }
                    .frame(maxWidth: 640)
                    .padding(20)
                    .frame(maxWidth: .infinity)
                }
                .refreshable { date = Date(); stepsRefresh += 1; await load(request) }
                .onChange(of: PendingFoodLogs.queue.serverRevision(for: session)) { _, _ in
                    summary = nil
                    revision += 1
                }
                .task(id: request) { await load(request) }
                .onChange(of: scenePhase) { _, phase in
                    if phase == .active { date = Date(); revision += 1 }
                }
                .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) { _ in
                    date = Date()
                }
            } else {
                List {
                    Section {
                        NavigationLink {
                            ToolkitView()
                        } label: {
                            Label("training.toolkit", systemImage: "function")
                        }
                        if let session = account.session, let web = URL(string: "/", relativeTo: session.server) {
                            Link(destination: web) {
                                Label("today.dashboard", systemImage: "safari")
                            }
                        } else {
                            NavigationLink {
                                SignInView()
                            } label: {
                                Label("profile.signIn", systemImage: "person.crop.circle")
                            }
                        }
                    }
                }
            }
        }
        .background(colorScheme == .dark ? Color(red: 0.071, green: 0.075, blue: 0.082) :
                        Color(red: 0.906, green: 0.898, blue: 0.878))
        .navigationTitle("tab.today")
        .navigationDestination(for: CheckInDay.self) { selected in
            CheckInView(day: selected.day) { revision += 1 }
        }
    }

    private func readinessPanel(_ readiness: TodaySummary.Readiness) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("today.readiness").font(.subheadline)
            Text(readinessTitle(readiness.status))
                .font(.system(.title, design: .monospaced, weight: .bold))
                .accessibilityAddTraits(.isHeader)
            ForEach(readiness.factors) { factor in
                VStack(alignment: .leading, spacing: 3) {
                    LabeledContent {
                        if let value = factor.displayedValue {
                            let amount = value.formatted(.number.precision(.fractionLength(0...1)).locale(locale))
                            Text([amount, unit(factor.unit)].filter { !$0.isEmpty }.joined(separator: " "))
                                .font(.body.monospacedDigit())
                                .foregroundStyle(Color(red: 1, green: 0.83, blue: 0))
                        }
                    } label: { Text(factorTitle(factor.key)) }
                    if let adjustment = factor.adjustment, !adjustment.isEmpty {
                        Text(verbatim: adjustment)
                    } else if let status = factorStatus(factor) {
                        status.font(.footnote)
                    }
                    if let hours = factor.sleep?.hours {
                        Text("today.sleepHours \(hours.formatted(.number.precision(.fractionLength(0...1)).locale(locale)))")
                            .font(.footnote)
                    }
                }
                .accessibilityElement(children: .combine)
            }
        }
        .foregroundStyle(Color(red: 0.925, green: 0.918, blue: 0.894))
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(red: 0.043, green: 0.047, blue: 0.051), in: RoundedRectangle(cornerRadius: 16))
    }

    private func measurements(_ current: TodaySummary) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            if let nutrition = current.nutrition, let kcal = nutrition.eaten.kcal, nutrition.logs > 0 {
                LabeledContent {
                    Text(kcal, format: .number.precision(.fractionLength(0)))
                } label: { Text("today.energy") }
            }
            if let load = current.training?.loggedLoad {
                LabeledContent {
                    Text(load, format: .number)
                } label: { Text("today.load") }
            }
            if let weight = current.weight {
                LabeledContent {
                    Text(weight.kg, format: .number.precision(.fractionLength(1)))
                } label: { Text("today.weight") }
            }
        }
        .monospacedDigit()
    }

    private func readinessTitle(_ status: String) -> LocalizedStringKey {
        switch status {
        case "good": "readiness.good"
        case "normal": "readiness.normal"
        case "take_care": "readiness.takeCare"
        case "still_learning": "readiness.learning"
        default: "readiness.noData"
        }
    }

    private func factorStatus(_ factor: TodaySummary.Readiness.Factor) -> Text? {
        switch factor.state {
        case "better": return Text("today.factor.better")
        case "worse": return Text("today.factor.worse")
        case "usual": return Text("today.factor.usual")
        case "missing": return Text("today.factor.missing")
        case "learning":
            if let count = factor.baseline?.n, let needed = factor.baseline?.needed {
                return Text("today.factor.learning \(count) \(needed)")
            }
            return Text("readiness.learning")
        default: return nil
        }
    }

    private func factorTitle(_ key: String) -> LocalizedStringKey {
        switch key {
        case "adjustment": "today.adjustment"
        case "wellbeing": "today.wellbeing"
        case "resting_hr": "today.restingHeartRate"
        case "hrv": "today.hrv"
        case "jump": "today.jump"
        case "sleep": "checkIn.sleep"
        default: LocalizedStringKey(key)
        }
    }

    private func unit(_ value: String?) -> String {
        switch value {
        case "bpm": language == "bg" ? "уд./мин" : "bpm"
        case "ms", "ln_ms": language == "bg" ? "мс" : "ms"
        case "points", "score": language == "bg" ? "т." : "pts"
        case "cm": language == "bg" ? "см" : "cm"
        default: ""
        }
    }

    private func load(_ expected: String) async {
        guard let session = account.session, !Task.isCancelled else { return }
        let sessionID = account.sessionID
        let query = [URLQueryItem(name: "day", value: day), URLQueryItem(name: "language", value: language)]
        let previousDay = summary?.day
        if let previousDay, previousDay != day { summary = nil }
        error = false
        loading = true
        defer { if request == expected { loading = false } }
        do {
            let result: TodaySummary = try await ClubAPI(server: session.server).request(
                "/api/me/today", token: session.token, query: query
            )
            guard !Task.isCancelled, account.sessionID == sessionID, request == expected else { return }
            summary = result
        } catch {
            guard !Task.isCancelled, account.sessionID == sessionID, request == expected else { return }
            if (error as? ClubError) == .http(401) { try? account.expire(sessionID) }
            self.error = true
        }
    }
}

private struct TodaySteps: View {
    let refresh: Int
    @State private var reader = HealthKitReader()
    @State private var count: Int?
    @State private var loading = true
    @State private var failed = false

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            LabeledContent {
                if loading { ProgressView() }
                else if let count { Text(count, format: .number).monospacedDigit() }
            } label: { Text("health.steps", tableName: "Health") }
            if !loading && count == nil {
                Text(failed ? "health.failed" : "health.steps.noReading", tableName: "Health")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
        .privacySensitive()
        .task(id: refresh) {
            loading = true
            count = nil
            failed = false
            do {
                let value = try await reader.stepsToday()
                try Task.checkCancellation()
                count = value
            } catch {
                guard !Task.isCancelled else { return }
                failed = true
            }
            loading = false
        }
    }
}

struct SignalButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(Color(red: 0.067, green: 0.067, blue: 0.067))
            .padding(.horizontal, 14)
            .frame(minHeight: 44)
            .background(Color(red: 1, green: 0.83, blue: 0), in: RoundedRectangle(cornerRadius: 8))
            .opacity(configuration.isPressed ? 0.8 : 1)
    }
}
