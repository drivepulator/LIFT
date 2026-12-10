import Foundation
import ActivityKit
import AppIntents

/// Lock Screen / Dynamic Island state while lifting.
struct LiftActivityAttributes: ActivityAttributes {
    public struct ContentState: Codable, Hashable {
        var exercise: String
        /// "Set 2 of 3" or "Warm-up".
        var setLabel: String
        /// "60 kg × 8"
        var target: String
        var isResting: Bool
        var restEnd: Date
        var bpm: Int
        var finished: Bool = false
        /// "warmup", "countdown" or "lifting" (WorkoutStage). Sets can only be logged while lifting.
        var stage: String = "lifting"
        /// The workout clock starts at the first set, not when the workout is opened.
        var clockStart: Date? = nil
        var countdownEnd: Date? = nil
        /// A lighter warm-up set before the working sets.
        var isWarmupSet: Bool = false
    }

    var sessionName: String
    var start: Date
}

/// Lock Screen buttons. The intent runs in the app's process, which sets `handler` at launch.
enum LiftActivityActions {
    @MainActor static var handler: ((String) -> Void)?
}

struct LiftSetIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Log Set"
    static let isDiscoverable = false

    @Parameter(title: "Action") var action: String

    init() { action = "" }
    init(action: String) { self.action = action }

    @MainActor
    func perform() async throws -> some IntentResult {
        LiftActivityActions.handler?(action)
        return .result()
    }
}
