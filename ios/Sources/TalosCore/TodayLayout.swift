import Foundation

/// Today cards in the order the Android app lists them by default.
public enum TodayCard: String, CaseIterable, Identifiable, Codable, Sendable {
    case readiness, plan
    case checkIn = "checkin"
    case sleep, nutrition, training, weight, steps, body, form, week, records
    case nextSession = "next_session"
    case messages

    public var id: String { rawValue }
}

/// Card order and hidden set. `ordered` always holds every card exactly once.
public struct TodayLayout: Codable, Equatable, Sendable {
    public private(set) var ordered: [TodayCard]
    public private(set) var hidden: Set<TodayCard>

    public init() {
        ordered = TodayCard.allCases
        hidden = []
    }

    public var visible: [TodayCard] { ordered.filter { !hidden.contains($0) } }

    /// The calendar dates behind an optional Week-card shortcut in the layout editor.
    public func weekPlacementEvidence(ratedDays: Set<String>, through now: Date, timeZone: TimeZone = .current) -> [Date] {
        guard ratedDays.count >= 3, !hidden.contains(.week), visible.first != .week else { return [] }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let days = (-6...0).compactMap { calendar.date(byAdding: .day, value: $0, to: now) }
            .filter { ratedDays.contains(talosDay($0, timeZone: timeZone)) }
        return days.count >= 3 ? days : []
    }

    public mutating func setHidden(_ hidden: Bool, card: TodayCard) {
        if hidden { self.hidden.insert(card) } else { self.hidden.remove(card) }
    }

    /// Moves cards within the visible list (same semantics as SwiftUI `onMove`); hidden cards keep their slots.
    public mutating func move(_ source: IndexSet, to destination: Int) {
        var shown = visible
        let sources = source.filter { shown.indices.contains($0) }
        guard !sources.isEmpty else { return }
        let target = min(max(destination, 0), shown.count)
        let moving = sources.map { shown[$0] }
        let before = sources.filter { $0 < target }.count
        for index in sources.reversed() { shown.remove(at: index) }
        shown.insert(contentsOf: moving, at: target - before)
        var next = shown.makeIterator()
        ordered = ordered.map { hidden.contains($0) ? $0 : next.next()! }
    }

    private enum CodingKeys: String, CodingKey { case ordered, hidden }

    /// Unknown, repeated or wrongly typed entries are dropped; cards missing from old data are appended in default order.
    public init(from decoder: Decoder) throws {
        self.init()
        guard let container = try? decoder.container(keyedBy: CodingKeys.self) else { return }
        let saved = Self.cards(container, .ordered)
        if !saved.isEmpty {
            var seen = Set<TodayCard>()
            ordered = (saved + TodayCard.allCases).filter { seen.insert($0).inserted }
        }
        hidden = Set(Self.cards(container, .hidden))
    }

    private static func cards(_ container: KeyedDecodingContainer<CodingKeys>, _ key: CodingKeys) -> [TodayCard] {
        guard let raw = try? container.decode([LossyCard].self, forKey: key) else { return [] }
        return raw.compactMap(\.card)
    }

    private struct LossyCard: Decodable {
        let card: TodayCard?
        init(from decoder: Decoder) {
            card = (try? decoder.singleValueContainer().decode(String.self)).flatMap(TodayCard.init(rawValue:))
        }
    }
}
