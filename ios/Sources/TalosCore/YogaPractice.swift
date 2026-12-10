/// The cues follow Android's YogaOption and the user advances at their own pace.
public struct YogaPractice: Equatable, Sendable {
    public struct Cue: Sendable {
        public let titleKey: String
        public let instructionKey: String
    }

    public enum Option: String, CaseIterable, Identifiable, Sendable {
        case seated, quiet, standing

        public var id: String { rawValue }
        public var titleKey: String { "yoga." + rawValue }
        public var setupKey: String { titleKey + ".setup" }
        public var showsAllCues: Bool { self == .standing }

        public var cues: [Cue] {
            let pause = Cue(titleKey: "yoga.rest", instructionKey: "yoga.rest.instruction")
            switch self {
            case .seated:
                return [
                    Cue(titleKey: "yoga.settle", instructionKey: "yoga.seated.settle"),
                    Cue(titleKey: "yoga.shoulders", instructionKey: "yoga.seated.shoulders"),
                    pause
                ]
            case .quiet:
                return [
                    Cue(titleKey: "yoga.settle", instructionKey: "yoga.quiet.settle"),
                    Cue(titleKey: "yoga.notice", instructionKey: "yoga.quiet.notice"),
                    pause
                ]
            case .standing:
                return [
                    Cue(titleKey: "yoga.settle", instructionKey: "yoga.standing.settle"),
                    Cue(titleKey: "yoga.knees", instructionKey: "yoga.standing.knees"),
                    Cue(titleKey: "yoga.rest", instructionKey: "yoga.standing.rest")
                ]
            }
        }
    }

    public let option: Option
    public private(set) var stepIndex: Int

    public init(option: Option) {
        self.option = option
        stepIndex = 0
    }

    /// The position belongs to the active scene, and finishing or leaving clears it.
    public init?(activity: String) {
        let parts = activity.split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count == 2, let option = Option(rawValue: String(parts[0])),
              let step = Int(parts[1]), option.cues.indices.contains(step),
              !option.showsAllCues || step == 0 else { return nil }
        self.option = option
        stepIndex = step
    }

    public var activity: String? { finished ? nil : "\(option.rawValue):\(stepIndex)" }
    public var finished: Bool { stepIndex == option.cues.count }

    public var currentCue: Cue? {
        guard !finished, !option.showsAllCues else { return nil }
        return option.cues[stepIndex]
    }

    public mutating func next() {
        guard !finished else { return }
        stepIndex = option.showsAllCues ? option.cues.count : stepIndex + 1
    }

    public mutating func previous() {
        guard !finished, !option.showsAllCues, stepIndex > 0 else { return }
        stepIndex -= 1
    }
}
