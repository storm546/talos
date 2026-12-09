import Foundation

public enum OutdoorCardioActivity: String, Codable, CaseIterable, Sendable {
    case run, walk, cycle

    fileprivate var maxSpeed: Double { self == .cycle ? 25 : 12 }
}

public struct OutdoorCardioTrack: Sendable {
    public struct Fix: Sendable {
        public let elapsed: TimeInterval
        public let latitude: Double
        public let longitude: Double
        public let accuracy: Double

        public init(elapsed: TimeInterval, latitude: Double, longitude: Double, accuracy: Double) {
            self.elapsed = elapsed
            self.latitude = latitude
            self.longitude = longitude
            self.accuracy = accuracy
        }

        public var isAccurate: Bool {
            elapsed.isFinite && elapsed >= 0 && (0...25).contains(accuracy) &&
                (-90...90).contains(latitude) && (-180...180).contains(longitude)
        }
    }

    public struct Metrics: Codable, Equatable, Sendable {
        public let activity: OutdoorCardioActivity
        public let distance: Double
        public let duration: Int
        public let pace: Double?
        public let splits: [Double]

        public var averageSpeedKilometersPerHour: Double { distance / Double(duration) * 3.6 }
    }

    public let activity: OutdoorCardioActivity
    public private(set) var route: [[Fix]] = []
    private var distance: Double = 0
    private var splitTimes: [Double] = []

    public init(activity: OutdoorCardioActivity) { self.activity = activity }

    // A long outage has no measured path. Re-anchor the next segment without adding the gap to distance.
    public mutating func add(_ fix: Fix) {
        guard fix.isAccurate else { return }
        guard let last = route.last?.last else {
            route.append([fix])
            return
        }
        let seconds = fix.elapsed - last.elapsed
        guard seconds > 0 else { return }
        if seconds > 30 {
            route.append([fix])
            return
        }
        let step = Self.distance(from: last, to: fix)
        guard step >= 5, step / seconds <= activity.maxSpeed else { return }
        let before = distance
        distance += step
        var target = Double(splitTimes.count + 1) * 1_000
        while target <= distance {
            splitTimes.append(last.elapsed + (target - before) / step * seconds)
            target += 1_000
        }
        route[route.count - 1].append(fix)
    }

    public func metrics(at elapsed: TimeInterval) -> Metrics {
        let duration = elapsed.isFinite ? Int(min(max(elapsed, 1), Double(Int32.max))) : 1
        let pace = distance < 10 ? nil : Double(duration) / (distance / 1_000)
        return Metrics(activity: activity, distance: distance, duration: duration, pace: pace,
                       splits: zip(splitTimes, [0] + splitTimes).map { $0 - $1 })
    }

    private static func distance(from a: Fix, to b: Fix) -> Double {
        let latitude = (b.latitude - a.latitude) * .pi / 180
        let longitude = (b.longitude - a.longitude) * .pi / 180
        let u = sin(latitude / 2)
        let v = sin(longitude / 2)
        let h = u * u + cos(a.latitude * .pi / 180) * cos(b.latitude * .pi / 180) * v * v
        return 2 * 6_371_000 * asin(sqrt(min(max(h, 0), 1)))
    }
}

public struct OutdoorCardioResult: Codable, Equatable, Identifiable, Sendable {
    public let id: UUID
    public let metrics: OutdoorCardioTrack.Metrics

    public init(id: UUID = UUID(), metrics: OutdoorCardioTrack.Metrics) {
        self.id = id
        self.metrics = metrics
    }

    public func uploadBody() throws -> Data {
        guard (0...500_000).contains(metrics.distance), (1...86_400).contains(metrics.duration),
              metrics.splits.count <= 500, metrics.splits.allSatisfy({ $0 > 0 && $0 <= 86_400 }),
              metrics.pace?.isFinite != false else { throw ClubError.invalidResponse }
        struct Body: Encodable {
            let kind = "cardio"
            let clientID: String
            let activity: OutdoorCardioActivity
            let distance: Double
            let duration: Int
            let pace: Double?
            let splits: [Double]

            enum CodingKeys: String, CodingKey {
                case kind, activity, clientID = "client_id", distance = "distance_m", duration = "duration_s"
                case pace = "avg_pace_s_per_km", splits = "splits_s"
            }

            func encode(to encoder: Encoder) throws {
                var values = encoder.container(keyedBy: CodingKeys.self)
                try values.encode(kind, forKey: .kind)
                try values.encode(clientID, forKey: .clientID)
                try values.encode(activity, forKey: .activity)
                try values.encode(distance, forKey: .distance)
                try values.encode(duration, forKey: .duration)
                try values.encode(pace, forKey: .pace)
                try values.encode(splits, forKey: .splits)
            }
        }

        // The API accepts a missing estimate as null. Keep measured time and distance even at implausible pace.
        let pace = metrics.pace.flatMap { value in
            value > 0 && (metrics.activity == .cycle || (60...3_600).contains(value)) ? value : nil
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return try encoder.encode(Body(clientID: id.uuidString.lowercased(), activity: metrics.activity,
                                       distance: metrics.distance, duration: metrics.duration, pace: pace,
                                       splits: metrics.splits))
    }
}

public extension ClubAPI {
    func saveOutdoorCardio(_ result: OutdoorCardioResult, session: ClubSession) async throws {
        guard session.server == server, session.user.role == "athlete", session.user.id > 0 else {
            throw ClubError.invalidResponse
        }
        struct Receipt: Decodable { let id: Int; let createdAt: String }
        let receipt: Receipt = try await request("/api/measurements", method: "POST", token: session.token,
                                                 body: result.uploadBody())
        guard receipt.id > 0, !receipt.createdAt.isEmpty else { throw ClubError.invalidResponse }
    }
}
