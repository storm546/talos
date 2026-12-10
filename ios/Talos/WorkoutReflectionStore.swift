import Foundation
import TalosCore

@MainActor
enum WorkoutReflectionStore {
    static let journal = WorkoutReflectionJournal { session in
        #if DEBUG && targetEnvironment(simulator)
        let process = ProcessInfo.processInfo
        if process.arguments.contains("--test-private-workout-journal") {
            guard session.server.scheme == "https", session.server.host() == "127.0.0.1",
                  session.server.port != nil, session.user.role == "athlete",
                  process.environment["TALOS_UI_JOURNAL_OWNER"] == session.owner,
                  let scenario = process.environment["TALOS_UI_JOURNAL_ID"].flatMap(UUID.init(uuidString:)) else {
                throw WorkoutReflectionJournal.JournalError.wrongAccount
            }
            let path = FileManager.default.temporaryDirectory.appendingPathComponent("talos-ui-\(scenario.uuidString).json")
            if !FileManager.default.fileExists(atPath: path.path),
               let seed = process.environment["TALOS_UI_JOURNAL_SEED"] {
                try Data(seed.utf8).write(to: path, options: [.atomic, .completeFileProtection])
            }
            return path
        }
        #endif
        return try StrengthWorkoutStore.protectedFile(in: "WorkoutReflections", for: session)
    }
}
