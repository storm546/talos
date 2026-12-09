import SwiftUI
import TalosCore

/// Records, body estimate, technique and consistency rows for the Today summary.
struct TodayMetricsView: View {
    let summary: TodaySummary
    let requestSignIn: () -> Void
    @Environment(\.locale) private var locale

    private var language: String { locale.language.languageCode?.identifier == "bg" ? "bg" : "en" }

    private func number(_ value: Double, _ digits: ClosedRange<Int> = 0...1) -> String {
        value.formatted(.number.precision(.fractionLength(digits)).locale(locale))
    }

    private func percent(_ value: Double?) -> Double? {
        guard let value, value.isFinite else { return nil }
        return min(max(value, 0), 100)
    }

    /// Which of the metric rows to draw; Today places each row by the saved card layout.
    let card: TodayCard

    @ViewBuilder var body: some View {
        Group {
            switch card {
            case .records:
                NavigationLink { AthleteRecordsView() } label: { records }
                    .accessibilityIdentifier("today-records")
            case .body:
                if let body = summary.body, let pct = percent(body.pct) {
                    NavigationLink { BodyMeasurementView() } label: { bodyRow(pct, error: percent(body.errorPct)) }
                        .accessibilityIdentifier("today-body")
                }
            case .form:
                if let form = summary.form {
                    NavigationLink { TechniqueHistoryView(kind: .form, requestSignIn: requestSignIn) } label: { formRow(form) }
                        .accessibilityIdentifier("today-technique")
                }
            case .week:
                if let consistency = summary.week?.consistency {
                    NavigationLink { WeekOverviewView() } label: { consistencyRow(consistency) }
                        .accessibilityIdentifier("today-consistency")
                }
            default:
                EmptyView()
            }
        }
        .monospacedDigit()
    }

    @ViewBuilder private var records: some View {
        let recent = (summary.records ?? []).prefix(3)
        VStack(alignment: .leading, spacing: 4) {
            Text("todayMetrics.records", tableName: "TodayMetrics")
            if recent.isEmpty {
                Text("todayMetrics.noRecords", tableName: "TodayMetrics").font(.footnote).foregroundStyle(.secondary)
            }
            ForEach(Array(recent.enumerated()), id: \.offset) { _, record in
                LabeledContent {
                    if record.value.isFinite {
                        Text([number(max(record.value, 0), 0...2), record.unit].filter { !$0.isEmpty }.joined(separator: " "))
                    }
                } label: {
                    let name = language == "bg" ? record.nameBg : record.nameEn
                    if let name = name ?? record.exercise, !name.isEmpty { Text(verbatim: name) }
                    else { Text("todayMetrics.record", tableName: "TodayMetrics") }
                }
                .font(.subheadline)
            }
        }
    }

    private func bodyRow(_ pct: Double, error: Double?) -> some View {
        LabeledContent {
            Text(error.map { "\(number(pct)) ± \(number($0))%" } ?? "\(number(pct))%")
        } label: { Text("todayMetrics.body", tableName: "TodayMetrics") }
    }

    private func formRow(_ form: TodaySummary.Form) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            LabeledContent {
                if let reps = form.reps { Text("todayMetrics.reps \(min(max(reps, 0), 1000))", tableName: "TodayMetrics") }
                else if let hold = form.holdMs {
                    Text("todayMetrics.holdSeconds \(number(Double(min(max(hold, 0), 3_600_000)) / 1000))", tableName: "TodayMetrics")
                } else { Text("todayMetrics.noReading", tableName: "TodayMetrics").foregroundStyle(.secondary) }
            } label: { Text("todayMetrics.technique", tableName: "TodayMetrics") }
            if form.notes > 0 {
                Text("todayMetrics.notes \(min(form.notes, 99))", tableName: "TodayMetrics")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
    }

    private func consistencyRow(_ consistency: WeekOverview.Consistency) -> some View {
        let habits = [consistency.checkin, consistency.training].compactMap { $0 }
        return LabeledContent {
            if habits.isEmpty {
                Text("todayMetrics.noConsistency", tableName: "TodayMetrics").foregroundStyle(.secondary)
            } else {
                Text(habits.map { "\(min(max($0.percent, 0), 100))%" }.joined(separator: " · "))
            }
        } label: { Text("todayMetrics.consistency", tableName: "TodayMetrics") }
    }
}
