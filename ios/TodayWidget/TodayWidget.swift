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
        completion(Timeline(entries: [TodayEntry(date: now, snapshot: Self.load())], policy: .after(next)))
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

    var body: some View {
        let s = entry.snapshot
        let lang = s?.language
        VStack(alignment: .leading, spacing: 4) {
            Text(tr("widget.title", lang)).font(.caption.bold()).foregroundStyle(.secondary)
            if let s {
                Text(s.readiness ?? tr("widget.readiness.none", lang))
                    .font(.headline).lineLimit(1).privacySensitive()
                if let title = s.findingTitle, !title.isEmpty {
                    Text(title).font(.caption).lineLimit(family == .systemSmall ? 2 : 1).privacySensitive()
                }
                Text(s.checkedIn == true ? tr("widget.checkin.done", lang) : tr("widget.checkin.todo", lang))
                    .font(.caption2)
                if let eaten = s.eatenKcal {
                    let target = s.targetKcal.map { " / \(Int($0))" } ?? ""
                    Text("\(Int(eaten))\(target) kcal").font(.caption2).privacySensitive()
                }
            } else {
                Text(tr("widget.empty", lang)).font(.caption).foregroundStyle(.secondary)
            }
            if family == .systemMedium {
                Spacer(minLength: 0)
                if let url = URL(string: "talos://tool/checkin") {
                    Link(tr("widget.checkin.open", lang), destination: url).font(.caption.bold())
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .widgetURL(URL(string: "talos://tool/today"))
        .containerBackground(.fill.tertiary, for: .widget)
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
