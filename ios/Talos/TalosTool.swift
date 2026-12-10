import Foundation

enum TalosTab: Hashable {
    case today, technique, food, training, profile
}

enum TalosTool: String, CaseIterable, Hashable {
    enum Access: Equatable { case open, signIn, athleteRequired }

    case today, technique, jump, form, readiness, timer, calculators, yoga, checkin, workout, nutrition, cardio, body, records, load, feedback
    case formHistory = "form_history"
    case jumpHistory = "jump_history"
    case scanFood = "scan_food"
    case mealText = "ai_entry"
    case weight, leaderboard, sessions, rom, balance, speed, photo, recipes, cook, plans, assistant, diagnostics

    var tab: TalosTab {
        switch self {
        case .today, .readiness, .checkin, .feedback: .today
        case .technique, .jump, .form, .formHistory, .jumpHistory, .cardio, .rom, .balance, .speed: .technique
        case .timer, .calculators, .yoga, .workout, .records, .load, .plans: .training
        case .nutrition, .scanFood, .photo, .mealText, .recipes, .cook: .food
        case .body, .weight, .leaderboard, .sessions, .assistant, .diagnostics: .profile
        }
    }

    func route(signedIn: Bool) -> (tab: TalosTab, path: [TalosTool]) {
        if !signedIn && tab == .technique {
            return (.training, self == .technique ? [.technique] : [.technique, self])
        }
        switch self {
        case .today, .nutrition, .technique: return (tab, [])
        default: return (tab, [self])
        }
    }

    func access(role: String?) -> Access {
        switch self {
        case .leaderboard, .sessions, .assistant:
            return role == nil ? .signIn : .open
        case .feedback, .readiness, .checkin, .formHistory, .jumpHistory, .workout, .scanFood, .body, .records, .load, .weight, .photo, .mealText, .recipes, .cook, .plans:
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
