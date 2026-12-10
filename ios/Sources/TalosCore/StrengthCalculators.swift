import Foundation

/// Kilogram-based calculations matching Android's GymMath.
public enum StrengthCalculators {
    public struct PlateLoad: Equatable, Sendable {
        public let total: Double
        public let plates: [Double]
        public let exact: Bool
        public let above: Double?
    }

    public struct WarmupSet: Equatable, Sendable {
        public let load: Double
        public let reps: Int

        public init(load: Double, reps: Int) {
            self.load = load
            self.reps = reps
        }
    }

    public static let plateSizes = [25.0, 20, 15, 10, 5, 2.5, 1.25, 0.5]
    public static let barSizes = [20.0, 15, 10]

    /// Use the same input range as Android's calculators.
    public static func enteredLoad(_ text: String) -> Double? {
        guard let value = Double(text.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: ",", with: ".")), (0...1000).contains(value) else { return nil }
        return value
    }

    /// Find the fewest plates per side. For an unreachable target, return the nearest load below
    /// and the nearest load above it. Use the empty bar when the target is lighter than the bar.
    public static func plateLoad(target: Double, bar: Double, available: [Double]) -> PlateLoad? {
        guard (0...1000).contains(target), (0...1000).contains(bar) else { return nil }
        if target < bar { return PlateLoad(total: bar, plates: [], exact: false, above: bar) }

        let step = 0.05
        let sizes = Set(available.filter { $0 >= step / 2 && $0 <= 1000 }
            .map { Int(($0 / step).rounded()) }).sorted(by: >)
        let wanted = Int(floor((target - bar) / 2 / step + 1e-6))
        let limit = wanted + (sizes.first ?? 0)
        var best = Array(repeating: -1, count: limit + 1)
        best[0] = 0
        for weight in best.indices.dropFirst() {
            for size in sizes where size <= weight && best[weight - size] >= 0 {
                let count = best[weight - size] + 1
                if best[weight] < 0 || count < best[weight] { best[weight] = count }
            }
        }

        var below = wanted
        while best[below] < 0 { below -= 1 }
        let total = round2(bar + Double(below) * step * 2)
        let exact = abs(total - target) < 1e-6
        let above = exact ? total : (below + 1..<(limit + 1))
            .first { best[$0] >= 0 }.map { round2(bar + Double($0) * step * 2) }

        var plates: [Double] = []
        var remaining = below
        while remaining > 0,
              let plate = sizes.first(where: { $0 <= remaining && best[remaining - $0] == best[remaining] - 1 }) {
            plates.append(Double(plate) * step)
            remaining -= plate
        }
        return PlateLoad(total: total, plates: plates, exact: exact, above: above)
    }

    public static func epley(load: Double, reps: Int) -> Double {
        reps == 1 ? load : load * (1 + Double(reps) / 30)
    }

    public static func brzycki(load: Double, reps: Int) -> Double? {
        guard reps < 37 else { return nil }
        return load * 36 / Double(37 - reps)
    }

    public static func percentages(oneRepMax: Double) -> [(percent: Int, load: Double)] {
        stride(from: 100, through: 50, by: -5).map { percent in
            (percent, roundDown(oneRepMax * Double(percent) / 100, increment: 2.5))
        }
    }

    public static func percentageTableReference(oneRepMax: Double) -> Double {
        roundDown(oneRepMax, increment: 0.5)
    }

    public static func warmup(working: Double, bar: Double) -> [WarmupSet] {
        guard working > bar else { return [] }
        var sets = [WarmupSet(load: bar, reps: 10)]
        for (share, reps) in [(0.4, 5), (0.6, 3), (0.8, 2)] {
            let load = round2((working * share / 2.5).rounded() * 2.5)
            if let last = sets.last, load > last.load, load < working {
                sets.append(WarmupSet(load: load, reps: reps))
            }
        }
        return sets
    }

    private static func round2(_ value: Double) -> Double {
        (value * 100).rounded() / 100
    }

    private static func roundDown(_ value: Double, increment: Double) -> Double {
        round2(floor(value / increment + 1e-9) * increment)
    }
}
