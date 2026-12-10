import Foundation

/// One exercise in a live session.
struct WorkoutItem: Codable, Identifiable, Hashable {
    var planned: PlannedExercise
    var warmups: [SetTarget]
    var target: SetTarget
    var done: [LoggedSet] = []
    var effortAsked = false
    /// Weight for the next set after an easy or tough one (autoregulation). nil = as last set.
    var nextWeight: Double?
    var id: String { planned.exerciseID }

    var exercise: Exercise { ExerciseLibrary.get(planned.exerciseID) ?? ExerciseLibrary.all[0] }
    var warmupsDone: Int { done.filter(\.isWarmup).count }
    var workDone: Int { done.filter { !$0.isWarmup }.count }
    var isComplete: Bool { workDone >= planned.sets }
    var inWarmup: Bool { warmupsDone < warmups.count }
}

/// Where a live session is. Sets can only be logged while lifting, from the app or the Lock Screen.
enum WorkoutStage: String, Codable {
    /// The general warm-up list.
    case warmup
    /// "Chalk up. Brace." The few seconds before the first set.
    case countdown
    case lifting

    var canLog: Bool { self == .lifting }
}

/// The rules of a live session that don't need the screen: skipping warm-ups and fixing logged sets.
enum WorkoutRules {
    /// "Skip" on the warm-up page skips everything: the warm-up sets of exercises not started yet go too.
    /// "I'm warm" keeps them: they ramp up to the first heavy lift.
    static func skipWarmupSets(_ items: inout [WorkoutItem]) {
        for i in items.indices where items[i].inWarmup {
            items[i].warmups = Array(items[i].warmups.prefix(items[i].warmupsDone))
        }
    }

    /// Drops the warm-up sets this exercise hasn't done yet.
    static func skipWarmupSets(_ item: inout WorkoutItem) {
        item.warmups = Array(item.warmups.prefix(item.warmupsDone))
    }

    /// Fixes the weight or reps of a logged set.
    static func edit(_ item: inout WorkoutItem, setID: UUID, weight: Double, reps: Int) {
        guard let i = item.done.firstIndex(where: { $0.id == setID }) else { return }
        item.done[i].weight = max(0, weight)
        item.done[i].reps = max(0, reps)
    }

    /// Removes a logged set. A deleted warm-up set is planned again, so the ramp still adds up.
    static func delete(_ item: inout WorkoutItem, setID: UUID) {
        item.done.removeAll { $0.id == setID }
        if item.workDone < item.planned.sets { item.effortAsked = false }
    }

    /// What's left to do of an exercise, set by set: (label, weight, reps, isWarmup).
    static func remaining(_ item: WorkoutItem) -> [(label: String, weight: Double, reps: Int, isWarmup: Bool)] {
        var out: [(String, Double, Int, Bool)] = []
        for (n, w) in item.warmups.enumerated() where n >= item.warmupsDone {
            out.append(("Warm-up \(n + 1)", w.weight, w.reps, true))
        }
        let weight = item.nextWeight ?? item.target.weight
        for n in item.workDone..<max(item.workDone, item.planned.sets) {
            out.append(("Set \(n + 1)", weight, item.target.reps, false))
        }
        return out
    }
}
