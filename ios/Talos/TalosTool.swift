import Foundation

enum TalosTab: Hashable {
    case today, technique, food, training, profile
}

enum TalosTool: String, Hashable {
    enum Access: Equatable { case open, signIn, athleteRequired }

    case today, jump, form, readiness, timer, calculators, yoga, checkin, workout, nutrition, cardio, body
    case formHistory = "form_history"
    case jumpHistory = "jump_history"
    case scanFood = "scan_food"

    var tab: TalosTab {
        switch self {
        case .today, .readiness, .checkin: .today
        case .jump, .form, .formHistory, .jumpHistory, .cardio: .technique
        case .timer, .calculators, .yoga, .workout: .training
        case .nutrition, .scanFood: .food
        case .body: .profile
        }
    }

    func access(role: String?) -> Access {
        switch self {
        case .readiness, .checkin, .formHistory, .jumpHistory, .workout, .scanFood, .body:
            if role == "athlete" { return .open }
            return role == nil ? .signIn : .athleteRequired
        default:
            return .open
        }
    }

    static func link(_ url: URL) -> TalosTool? {
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              components.scheme?.lowercased() == "talos", components.host?.lowercased() == "tool",
              components.user == nil, components.password == nil, components.port == nil else { return nil }
        let segment = components.percentEncodedPath.split(separator: "/").first ?? ""
        let key = String(segment).removingPercentEncoding ?? ""
        return Self(rawValue: key) ?? .today
    }

    static func shortcut(_ type: String) -> TalosTool? {
        switch type {
        case "cloud.stormlabs.talos.tool.checkin": .checkin
        case "cloud.stormlabs.talos.tool.workout": .workout
        case "cloud.stormlabs.talos.tool.scan_food": .scanFood
        case "cloud.stormlabs.talos.tool.timer": .timer
        default: nil
        }
    }
}
