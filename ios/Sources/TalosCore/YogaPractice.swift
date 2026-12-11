import Foundation

// Guided yoga, matching Android's YogaScreen. Every pose has a side-view figure in the same
// 0-100 box as the exercise guides (head, shoulder, elbow, hand, hip, knee, ankle, optionally a
// second knee and ankle drawn muted). Poses that need the floor, a head-down position, lying on
// the back or front have a chair alternative, so the same session works for someone who cannot
// get down to the floor, is pregnant or has high blood pressure.

public enum YogaProp: Sendable {
    case none, seat, support, wall, lying
}

public enum YogaPose: String, CaseIterable, Sendable {
    case seatedRest, seatedMountain, shoulderRolls, seatedSide, seatedCatCow, seatedTwist, seatedFold,
         ankleCircles, seatedOpener, seatedKneeHug, seatedMarch, mountain, upwardSalute, tree, warrior,
         heelRaises, halfFold, catCow, child, cobra, bridge, supineTwist, kneesChest, legsWall, relaxation,
         quietSettle, quietNotice, longExhale, quietRest

    public struct Spec: Sendable {
        public let titleKey: String
        public let howKey: String
        public let easierKey: String?
        public let figure: [Int]?
        public var prop: YogaProp = .none
        public var sides = false
        public var floor = false
        public var headDown = false
        public var onBack = false
        public var onFront = false
    }

    public var spec: Spec {
        switch self {
        case .seatedRest:
            Spec(titleKey: "yoga.p.seated.rest", howKey: "yoga.p.seated.rest.how", easierKey: nil,
                 figure: [40, 24, 40, 38, 44, 54, 54, 68, 40, 70, 62, 70, 62, 98], prop: .seat)
        case .seatedMountain:
            Spec(titleKey: "yoga.p.seated.mountain", howKey: "yoga.p.seated.mountain.how", easierKey: nil,
                 figure: [40, 22, 40, 36, 41, 53, 50, 64, 40, 70, 62, 70, 62, 98], prop: .seat)
        case .shoulderRolls:
            Spec(titleKey: "yoga.shoulders", howKey: "yoga.seated.shoulders", easierKey: nil,
                 figure: [40, 20, 40, 33, 41, 50, 50, 62, 40, 70, 62, 70, 62, 98], prop: .seat)
        case .seatedSide:
            Spec(titleKey: "yoga.p.seated.side", howKey: "yoga.p.seated.side.how", easierKey: "yoga.p.seated.side.easy",
                 figure: [42, 24, 40, 38, 44, 22, 52, 10, 40, 70, 62, 70, 62, 98], prop: .seat, sides: true)
        case .seatedCatCow:
            Spec(titleKey: "yoga.p.seated.cat.cow", howKey: "yoga.p.seated.cat.cow.how", easierKey: nil,
                 figure: [50, 34, 46, 44, 54, 58, 60, 68, 40, 70, 62, 70, 62, 98], prop: .seat)
        case .seatedTwist:
            Spec(titleKey: "yoga.p.seated.twist", howKey: "yoga.p.seated.twist.how", easierKey: "yoga.p.seated.twist.easy",
                 figure: [38, 24, 40, 38, 32, 52, 30, 66, 40, 70, 62, 70, 62, 98], prop: .seat, sides: true)
        case .seatedFold:
            Spec(titleKey: "yoga.p.seated.fold", howKey: "yoga.p.seated.fold.how", easierKey: "yoga.p.seated.fold.easy",
                 figure: [66, 62, 58, 52, 62, 68, 64, 86, 40, 70, 62, 70, 62, 98], prop: .seat, headDown: true)
        case .ankleCircles:
            Spec(titleKey: "yoga.p.ankles", howKey: "yoga.p.ankles.how", easierKey: nil,
                 figure: [40, 24, 40, 38, 40, 55, 36, 70, 40, 70, 62, 70, 82, 80, 62, 70, 62, 98], prop: .seat, sides: true)
        case .seatedOpener:
            Spec(titleKey: "yoga.p.seated.opener", howKey: "yoga.p.seated.opener.how", easierKey: "yoga.p.seated.opener.easy",
                 figure: [42, 22, 42, 36, 36, 50, 32, 64, 40, 70, 62, 70, 62, 98], prop: .seat)
        case .seatedKneeHug:
            Spec(titleKey: "yoga.p.knee.hug", howKey: "yoga.p.knee.hug.how", easierKey: "yoga.p.knee.hug.easy",
                 figure: [40, 24, 40, 38, 52, 50, 58, 48, 40, 70, 58, 52, 60, 74, 62, 70, 62, 98], prop: .seat, sides: true)
        case .seatedMarch:
            Spec(titleKey: "yoga.p.march", howKey: "yoga.p.march.how", easierKey: nil,
                 figure: [40, 24, 40, 38, 42, 54, 48, 66, 40, 70, 60, 60, 62, 86, 62, 70, 62, 98], prop: .seat)
        case .mountain:
            Spec(titleKey: "yoga.p.mountain", howKey: "yoga.p.mountain.how", easierKey: nil,
                 figure: [50, 12, 50, 26, 50, 42, 51, 58, 50, 56, 50, 77, 50, 98])
        case .upwardSalute:
            Spec(titleKey: "yoga.p.salute", howKey: "yoga.p.salute.how", easierKey: "yoga.p.salute.easy",
                 figure: [50, 20, 50, 32, 52, 18, 54, 4, 50, 60, 50, 79, 50, 98])
        case .tree:
            Spec(titleKey: "yoga.p.tree", howKey: "yoga.p.tree.how", easierKey: "yoga.p.tree.easy",
                 figure: [52, 12, 52, 26, 42, 38, 30, 46, 52, 56, 52, 77, 52, 98, 66, 70, 54, 76], prop: .support, sides: true)
        case .warrior:
            Spec(titleKey: "yoga.p.warrior", howKey: "yoga.p.warrior.how", easierKey: "yoga.p.warrior.easy",
                 figure: [50, 14, 50, 28, 36, 28, 22, 28, 50, 58, 68, 72, 72, 98, 36, 78, 24, 98], sides: true)
        case .heelRaises:
            Spec(titleKey: "yoga.p.heels", howKey: "yoga.p.heels.how", easierKey: "yoga.p.heels.easy",
                 figure: [54, 8, 54, 22, 42, 34, 30, 46, 54, 52, 54, 73, 54, 94], prop: .support)
        case .halfFold:
            Spec(titleKey: "yoga.p.half.fold", howKey: "yoga.p.half.fold.how", easierKey: "yoga.p.half.fold.easy",
                 figure: [24, 46, 34, 52, 30, 48, 27, 46, 60, 56, 60, 77, 60, 98], prop: .support, headDown: true)
        case .catCow:
            Spec(titleKey: "yoga.p.cat.cow", howKey: "yoga.p.cat.cow.how", easierKey: "yoga.p.cat.cow.easy",
                 figure: [20, 58, 30, 66, 30, 82, 30, 98, 64, 66, 64, 98, 86, 98], floor: true)
        case .child:
            Spec(titleKey: "yoga.p.child", howKey: "yoga.p.child.how", easierKey: "yoga.p.child.easy",
                 figure: [36, 86, 46, 90, 30, 97, 14, 98, 72, 84, 56, 98, 82, 98], prop: .lying, floor: true, headDown: true)
        case .cobra:
            Spec(titleKey: "yoga.p.cobra", howKey: "yoga.p.cobra.how", easierKey: "yoga.p.cobra.easy",
                 figure: [20, 66, 28, 78, 30, 90, 32, 98, 56, 96, 74, 98, 92, 98], prop: .lying, floor: true, onFront: true)
        case .bridge:
            Spec(titleKey: "yoga.p.bridge", howKey: "yoga.p.bridge.how", easierKey: "yoga.p.bridge.easy",
                 figure: [14, 86, 28, 90, 38, 96, 48, 97, 53, 70, 73, 69, 82, 98], prop: .lying, floor: true, onBack: true)
        case .supineTwist:
            Spec(titleKey: "yoga.p.supine.twist", howKey: "yoga.p.supine.twist.how", easierKey: "yoga.p.supine.twist.easy",
                 figure: [12, 90, 24, 94, 34, 96, 44, 96, 54, 96, 68, 84, 82, 92], prop: .lying, sides: true, floor: true, onBack: true)
        case .kneesChest:
            Spec(titleKey: "yoga.p.knees.chest", howKey: "yoga.p.knees.chest.how", easierKey: "yoga.p.knees.chest.easy",
                 figure: [14, 90, 26, 94, 40, 86, 52, 80, 54, 96, 54, 76, 70, 74], prop: .lying, floor: true, onBack: true)
        case .legsWall:
            Spec(titleKey: "yoga.p.legs.wall", howKey: "yoga.p.legs.wall.how", easierKey: "yoga.p.legs.wall.easy",
                 figure: [18, 92, 30, 96, 42, 98, 50, 98, 64, 96, 70, 74, 72, 52], prop: .wall, floor: true, onBack: true)
        case .relaxation:
            Spec(titleKey: "yoga.p.relax", howKey: "yoga.p.relax.how", easierKey: "yoga.p.relax.easy",
                 figure: [12, 92, 24, 96, 36, 98, 48, 98, 56, 97, 74, 97, 92, 97], prop: .lying, floor: true, onBack: true)
        case .quietSettle:
            Spec(titleKey: "yoga.settle", howKey: "yoga.quiet.settle", easierKey: nil, figure: nil)
        case .quietNotice:
            Spec(titleKey: "yoga.notice", howKey: "yoga.quiet.notice", easierKey: nil, figure: nil)
        case .longExhale:
            Spec(titleKey: "yoga.p.exhale", howKey: "yoga.p.exhale.how", easierKey: nil, figure: nil)
        case .quietRest:
            Spec(titleKey: "yoga.rest", howKey: "yoga.rest.instruction", easierKey: nil, figure: nil)
        }
    }

    /// The chair version used when the floor, lying down or a head-down position is not right today.
    public var inChair: YogaPose {
        switch self {
        case .mountain: .seatedMountain
        case .upwardSalute, .warrior: .seatedSide
        case .tree, .heelRaises: .seatedMarch
        case .halfFold, .child: .seatedFold
        case .catCow: .seatedCatCow
        case .cobra: .seatedOpener
        case .bridge: .seatedMarch
        case .supineTwist: .seatedTwist
        case .kneesChest: .seatedKneeHug
        case .seatedFold, .legsWall, .relaxation: .seatedRest
        default: self
        }
    }
}

public struct YogaStep: Equatable, Sendable {
    public let pose: YogaPose
    public let seconds: Int
}

public enum YogaOption: String, CaseIterable, Identifiable, Sendable {
    case seated, standing, morning, back, evening, quiet

    public var id: String { rawValue }
    public var titleKey: String { "yoga." + rawValue }
    public var setupKey: String { titleKey + ".setup" }

    public var plan: [(pose: YogaPose, seconds: Int)] {
        switch self {
        case .seated:
            [(.seatedMountain, 60), (.shoulderRolls, 45), (.seatedSide, 60), (.seatedCatCow, 60),
             (.seatedTwist, 60), (.ankleCircles, 45), (.seatedFold, 45), (.seatedRest, 90)]
        case .standing:
            [(.mountain, 45), (.upwardSalute, 45), (.heelRaises, 45), (.tree, 60),
             (.warrior, 60), (.halfFold, 45), (.seatedRest, 60)]
        case .morning:
            [(.catCow, 60), (.child, 60), (.cobra, 45), (.child, 45), (.mountain, 30),
             (.upwardSalute, 45), (.warrior, 60), (.halfFold, 45), (.mountain, 60)]
        case .back:
            [(.catCow, 60), (.child, 60), (.cobra, 45), (.bridge, 60), (.kneesChest, 60),
             (.supineTwist, 90), (.relaxation, 180)]
        case .evening:
            [(.child, 90), (.kneesChest, 60), (.supineTwist, 90), (.legsWall, 180), (.relaxation, 240)]
        case .quiet:
            [(.quietSettle, 45), (.quietNotice, 90), (.longExhale, 90), (.quietRest, 60)]
        }
    }
}

/// Hold length, nudged by how the last session felt.
public enum YogaPace: String, Codable, CaseIterable, Sendable {
    case short, usual, long

    public var factor: Double {
        switch self {
        case .short: 0.6
        case .usual: 1.0
        case .long: 1.5
        }
    }

    public var labelKey: String { "yoga.pace." + rawValue }
    public var longer: YogaPace { self == .short ? .usual : .long }
    public var shorter: YogaPace { self == .long ? .usual : .short }
}

public struct YogaSettings: Codable, Equatable, Sendable {
    public var chairOnly = false
    public var pace = YogaPace.usual
    public var voice = true
    public var chime = true

    public init(chairOnly: Bool = false, pace: YogaPace = .usual, voice: Bool = true, chime: Bool = true) {
        self.chairOnly = chairOnly
        self.pace = pace
        self.voice = voice
        self.chime = chime
    }
}

public enum YogaPlan {
    /// Condition keys from setup that change the poses (Android's condition keys).
    public static let adaptingConditions: Set<String> = ["pregnancy", "hypertension", "joint_pain"]

    /// Swaps poses that do not suit today's answers for their chair version; a repeated pose in a row is dropped.
    public static func steps(for option: YogaOption, settings: YogaSettings, conditions: Set<String>) -> [YogaStep] {
        func suits(_ pose: YogaPose) -> Bool {
            let spec = pose.spec
            if settings.chairOnly && (spec.floor || spec.prop == .support || (spec.figure != nil && spec.prop == .none)) { return false }
            if conditions.contains("pregnancy") && (spec.onBack || spec.onFront) { return false }
            if conditions.contains("hypertension") && spec.headDown { return false }
            if conditions.contains("joint_pain") && spec.floor { return false }
            return true
        }
        var steps: [YogaStep] = []
        for (planned, seconds) in option.plan {
            var pose = planned
            while !suits(pose) && pose.inChair != pose { pose = pose.inChair }
            if steps.last?.pose == pose { continue }
            steps.append(YogaStep(pose: pose, seconds: max(20, Int(Double(seconds) * settings.pace.factor) / 5 * 5)))
        }
        return steps
    }

    public static func adapted(_ option: YogaOption, _ steps: [YogaStep]) -> Bool {
        steps.map(\.pose) != option.plan.map(\.pose)
    }
}

/// A finished session, kept on the phone.
public struct YogaEntry: Codable, Equatable, Sendable {
    public let at: Date
    public let option: String
    public let seconds: Int

    public init(at: Date, option: String, seconds: Int) {
        self.at = at
        self.option = option
        self.seconds = seconds
    }
}

public struct YogaWeek: Equatable, Sendable {
    public let sessions: Int
    public let minutes: Int
    public let streak: Int

    /// Sessions and minutes since Monday, and consecutive days with practice ending today or yesterday.
    public init(history: [YogaEntry], today: Date, calendar: Calendar = .current) {
        let day = calendar.startOfDay(for: today)
        let fromMonday = (calendar.component(.weekday, from: day) + 5) % 7
        let monday = calendar.date(byAdding: .day, value: -fromMonday, to: day) ?? day
        let week = history.filter { calendar.startOfDay(for: $0.at) >= monday }
        let days = Set(history.map { calendar.startOfDay(for: $0.at) })
        var streak = 0
        var cursor = days.contains(day) ? day : (calendar.date(byAdding: .day, value: -1, to: day) ?? day)
        while days.contains(cursor) {
            streak += 1
            cursor = calendar.date(byAdding: .day, value: -1, to: cursor) ?? cursor
        }
        sessions = week.count
        minutes = (week.reduce(0) { $0 + $1.seconds } + 30) / 60
        self.streak = streak
    }
}

/// A running session: the current pose, its countdown and the time actually practised.
public struct YogaPractice: Equatable, Sendable {
    public enum Event: Equatable, Sendable {
        case none, switchSides, stepDone
    }

    public let option: YogaOption
    public let steps: [YogaStep]
    public private(set) var stepIndex: Int
    public private(set) var left: TimeInterval
    public private(set) var paused = true
    public private(set) var started: Date?
    public private(set) var active: TimeInterval = 0
    public private(set) var switched = false

    public init(option: YogaOption, steps: [YogaStep], stepIndex: Int = 0) {
        self.option = option
        self.steps = steps
        self.stepIndex = min(max(stepIndex, 0), steps.count)
        left = TimeInterval(steps.indices.contains(stepIndex) ? steps[stepIndex].seconds : 0)
    }

    /// The position belongs to the active scene, and finishing or leaving clears it.
    public init?(activity: String, settings: YogaSettings, conditions: Set<String>) {
        let parts = activity.split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count == 2, let option = YogaOption(rawValue: String(parts[0])), let step = Int(parts[1]) else { return nil }
        let steps = YogaPlan.steps(for: option, settings: settings, conditions: conditions)
        guard steps.indices.contains(step) else { return nil }
        self.init(option: option, steps: steps, stepIndex: step)
    }

    public var activity: String? { finished ? nil : "\(option.rawValue):\(stepIndex)" }
    public var finished: Bool { stepIndex == steps.count }
    public var currentStep: YogaStep? { finished ? nil : steps[stepIndex] }
    /// Tapping through without practising is not a session.
    public var counted: Bool { started != nil && active >= 30 }

    public mutating func toggle(now: Date = Date()) {
        guard !finished else { return }
        paused.toggle()
        if !paused && started == nil { started = now }
    }

    public mutating func tick(_ elapsed: TimeInterval) -> Event {
        guard !paused, elapsed > 0, let step = currentStep else { return .none }
        left -= elapsed
        active += elapsed
        if left <= 0 {
            go(to: stepIndex + 1)
            return .stepDone
        }
        if step.pose.spec.sides && !switched && left <= TimeInterval(step.seconds) / 2 {
            switched = true
            return .switchSides
        }
        return .none
    }

    public mutating func next() { go(to: stepIndex + 1) }

    public mutating func previous() {
        guard stepIndex > 0 else { return }
        go(to: stepIndex - 1)
    }

    private mutating func go(to index: Int) {
        stepIndex = min(max(index, 0), steps.count)
        left = TimeInterval(finished ? 0 : steps[stepIndex].seconds)
        switched = false
    }
}
