import CoreMotion
import Foundation
import TalosCore

extension PhoneWalkRecorder {
    static let shared = PhoneWalkRecorder(counter: MotionStepCounter()) { owner in
        try StrengthWorkoutStore.protectedFile(in: "PhoneWalk", owner: owner.map { "account\n" + $0 } ?? "guest")
    }
}

@MainActor
private final class MotionStepCounter: PhoneStepCounter {
    private lazy var pedometer = CMPedometer()

    var access: PhoneStepAccess {
        guard CMPedometer.isStepCountingAvailable() else { return .unavailable }
        switch CMPedometer.authorizationStatus() {
        case .authorized: return .available
        case .notDetermined: return .request
        case .restricted, .denied: return .denied
        @unknown default: return .unavailable
        }
    }

    func watch(from: Date, receive: @escaping @MainActor (PhoneWalk.Reading) -> Void) {
        pedometer.startUpdates(from: from, withHandler: handler(receive))
    }

    func stop() { pedometer.stopUpdates() }

    func history(_ interval: DateInterval, receive: @escaping @MainActor (PhoneWalk.Reading) -> Void) {
        pedometer.queryPedometerData(from: interval.start, to: interval.end, withHandler: handler(receive))
    }

    private func handler(_ receive: @escaping @MainActor (PhoneWalk.Reading) -> Void) -> CMPedometerHandler {
        { data, error in
            let steps = error == nil ? data?.numberOfSteps.intValue : nil
            Task { @MainActor in receive(self.access.blocked ?? PhoneWalk.Reading(steps: steps)) }
        }
    }
}
