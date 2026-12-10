import SwiftUI
import TalosCore
import WidgetKit

struct TodayEntry: TimelineEntry {
    let date: Date
    let snapshot: TodayWidgetSnapshot?
}

struct TodayProvider: TimelineProvider {
    private static func load() -> TodayWidgetSnapshot? {
        guard let dir = FileManager.default.containerURL(
            forSecurityApplicationGroupIdentifier: TodayWidgetSnapshot.appGroupIdentifier
        ), let data = try? Data(contentsOf: dir.appendingPathComponent(TodayWidgetSnapshot.fileName)),
            let snap = try? JSONDecoder().decode(TodayWidgetSnapshot.self, from: data),
            snap.isCurrent() else { return nil }
        return snap
    }

    func placeholder(in context: Context) -> TodayEntry {
        TodayEntry(date: Date(), snapshot: nil)
    }

    func getSnapshot(in context: Context, completion: @escaping (TodayEntry) -> Void) {
        completion(TodayEntry(date: Date(), snapshot: context.isPreview ? nil : Self.load()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<TodayEntry>) -> Void) {
        let now = Date()
        let midnight = Calendar.current.startOfDay(for: now).addingTimeInterval(86_400)
        let next = min(now.addingTimeInterval(1_800), midnight)
        // The empty entry at midnight keeps yesterday's projection off screen if the reload is deferred.
        let entries = [TodayEntry(date: now, snapshot: Self.load()), TodayEntry(date: midnight, snapshot: nil)]
        completion(Timeline(entries: entries, policy: .after(next)))
    }
}

private func tr(_ key: String, _ language: String?) -> String {
    let code = language == "bg" ? "bg" : "en"
    if let path = Bundle.main.path(forResource: code, ofType: "lproj"), let bundle = Bundle(path: path) {
        return bundle.localizedString(forKey: key, value: key, table: nil)
    }
    return NSLocalizedString(key, comment: "")
}

struct TodayWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: TodayEntry

    private func readinessText(_ code: String?, _ lang: String?) -> String {
        guard let code, ["good", "take_care", "still_learning", "normal"].contains(code) else {
            return tr("widget.readiness.none", lang)
        }
        return tr("widget.readiness.\(code)", lang)
    }

    private func kcalText(_ eaten: Double, _ target: Double?, _ lang: String?) -> String {
        let style = FloatingPointFormatStyle<Double>.number.precision(.fractionLength(0))
            .locale(Locale(identifier: lang == "bg" ? "bg" : "en"))
        let value = eaten.formatted(style) + (target.map { " / " + $0.formatted(style) } ?? "")
        return "\(value) kcal"
    }

    var body: some View {
        if let s = entry.snapshot {
            let lang = s.language
            VStack(alignment: .leading, spacing: 4) {
                Text(tr("widget.title", lang)).font(.caption.bold()).foregroundStyle(.secondary)
                if s.readinessVisible != false {
                    Text(readinessText(s.readiness, lang)).font(.headline).lineLimit(1).privacySensitive()
                }
                if let title = s.findingTitle, !title.isEmpty {
                    Text(title).font(.caption).lineLimit(family == .systemSmall ? 2 : 1).privacySensitive()
                }
                if s.checkedIn != nil || s.checkInURL != nil {
                    Text(s.checkedIn == true ? tr("widget.checkin.done", lang) : tr("widget.checkin.todo", lang))
                        .font(.caption2).privacySensitive()
                }
                if let eaten = s.eatenKcal {
                    Text(kcalText(eaten, s.targetKcal, lang)).font(.caption2).privacySensitive()
                }
                if family == .systemMedium, s.checkedIn != true, let url = s.checkInURL {
                    Spacer(minLength: 0)
                    Link(tr("widget.checkin.open", lang), destination: url).font(.caption.bold())
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .widgetURL(URL(string: "talos://tool/today"))
            .containerBackground(.fill.tertiary, for: .widget)
        } else {
            Color.clear.containerBackground(.fill.tertiary, for: .widget)
        }
    }
}

struct TalosTodayWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: TodayWidgetSnapshot.widgetKind, provider: TodayProvider()) { entry in
            TodayWidgetView(entry: entry)
        }
        .configurationDisplayName("Talos")
        .description(tr("widget.description", nil))
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

@main
struct TodayWidgetBundle: WidgetBundle {
    var body: some Widget { TalosTodayWidget() }
}
