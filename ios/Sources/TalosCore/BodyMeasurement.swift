import Foundation

public enum BodyMeasurement {
    public enum Girth: String, CaseIterable, Identifiable, Sendable {
        case waist = "waist_cm", neck = "neck_cm", hip = "hip_cm"
        case chest = "chest_cm", arm = "arm_cm", thigh = "thigh_cm"

        public var id: String { rawValue }
    }

    public enum Sex: String, CaseIterable, Identifiable, Sendable {
        case male, female

        public var id: String { rawValue }
    }

    public struct EstimateInput: Sendable {
        public let heightCM: Double
        public let sex: Sex

        public init(heightCM: Double, sex: Sex) {
            self.heightCM = heightCM
            self.sex = sex
        }
    }

    public struct Estimate: Sendable {
        public let percent: Double
        public let typicalError: Double
    }

    public struct Record: Decodable, Identifiable, Sendable {
        public let id: Int
        public let athleteId: Int
        private let kind: String
        private let createdAt: String
        private let waistCm: Double?
        private let neckCm: Double?
        private let hipCm: Double?
        private let chestCm: Double?
        private let armCm: Double?
        private let thighCm: Double?
        private let bodyFatPct: Double?
        private let bodyFatErrorPct: Double?

        public var date: Date? { BodyMeasurement.date(createdAt) }

        public var estimate: Estimate? {
            guard let bodyFatPct, (2...60).contains(bodyFatPct), let bodyFatErrorPct,
                  bodyFatErrorPct > 0, bodyFatErrorPct <= 100 else { return nil }
            return Estimate(percent: bodyFatPct, typicalError: bodyFatErrorPct)
        }

        public subscript(_ girth: Girth) -> Double? {
            let value = switch girth {
            case .waist: waistCm
            case .neck: neckCm
            case .hip: hipCm
            case .chest: chestCm
            case .arm: armCm
            case .thigh: thighCm
            }
            return value.flatMap { (10...250).contains($0) ? $0 : nil }
        }

        fileprivate func belongs(to athlete: Int) -> Bool {
            athleteId == athlete && id > 0 && kind == "body" && date != nil &&
                Girth.allCases.contains(where: { self[$0] != nil })
        }
    }

    public struct Write: Sendable {
        let body: Data

        public init?(girths: [Girth: Double], estimate: EstimateInput? = nil) {
            guard !girths.isEmpty, girths.values.allSatisfy({ (10...250).contains($0) }) else { return nil }
            var fields: [String: Any] = ["kind": "body", "client_id": UUID().uuidString.lowercased()]
            for (girth, centimeters) in girths { fields[girth.rawValue] = centimeters }
            if let estimate {
                guard (100...250).contains(estimate.heightCM), girths[.waist] != nil, girths[.neck] != nil,
                      estimate.sex != .female || girths[.hip] != nil else { return nil }
                fields["height_cm"] = estimate.heightCM
                fields["sex"] = estimate.sex.rawValue
            }
            guard let body = try? JSONSerialization.data(withJSONObject: fields, options: .sortedKeys) else { return nil }
            self.body = body
        }
    }

    public static let pageSize = 60

    static func date(_ iso: String) -> Date? {
        (try? Date.ISO8601FormatStyle(includingFractionalSeconds: true).parse(iso)) ??
            (try? Date.ISO8601FormatStyle().parse(iso))
    }

    static func checkedPage(_ rows: [Record], athlete: Int) throws -> [Record] {
        guard rows.count <= pageSize, Set(rows.map(\.id)).count == rows.count,
              rows.allSatisfy({ $0.belongs(to: athlete) }) else { throw ClubError.invalidResponse }
        return rows
    }
}

public extension ClubAPI {
    func bodyMeasurements(session: ClubSession, offset: Int = 0) async throws -> [BodyMeasurement.Record] {
        guard server == session.server, session.user.role == "athlete", session.user.id > 0, offset >= 0 else {
            throw ClubError.invalidResponse
        }
        let records: [BodyMeasurement.Record] = try await request("/api/measurements", token: session.token, query: [
            URLQueryItem(name: "athlete_id", value: String(session.user.id)),
            URLQueryItem(name: "kind", value: "body"),
            URLQueryItem(name: "limit", value: String(BodyMeasurement.pageSize)),
            URLQueryItem(name: "offset", value: String(offset)),
        ])
        return try BodyMeasurement.checkedPage(records, athlete: session.user.id)
    }

    func saveBodyMeasurement(_ write: BodyMeasurement.Write, session: ClubSession) async throws {
        struct Receipt: Decodable {
            let id: Int
            let createdAt: String
        }

        guard server == session.server, session.user.role == "athlete", session.user.id > 0 else {
            throw ClubError.invalidResponse
        }
        let receipt: Receipt = try await request("/api/measurements", method: "POST", token: session.token, body: write.body)
        guard receipt.id > 0, BodyMeasurement.date(receipt.createdAt) != nil else { throw ClubError.invalidResponse }
    }
}
