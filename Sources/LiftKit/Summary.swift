import Foundation

/// Everything the after-workout summary shows, worked out from the session and history.
struct SessionSummary {
    struct Line: Identifiable {
        var id: String { exerciseID }
        let exerciseID: String
        let name: String
        let usesWeight: Bool
        /// Working sets, in order.
        let sets: [LoggedSet]
        let warmupSets: Int
        /// Best estimated one-rep max today and before (reps exercises only).
        let best: Double?
        let previousBest: Double?
        /// The working sets last time this exercise was done.
        let lastTime: [LoggedSet]
        /// What the coach will put up next time.
        let next: SetTarget?

        var isPR: Bool {
            guard let b = best, let p = previousBest else { return false }
            return b > p * 1.005
        }

        /// Change in best e1RM vs the best before, as a fraction (0.05 = +5 %).
        var change: Double? {
            guard let b = best, let p = previousBest, p > 0 else { return nil }
            return b / p - 1
        }

        /// "Next time: 62.5 kg × 6" style hint, relative to today's top set.
        func nextHint(units: WeightUnit) -> String? {
            guard let n = next, let top = sets.max(by: { $0.weight < $1.weight }) else { return nil }
            guard usesWeight else { return "Next time: aim for \(n.reps) reps" }
            if n.weight > top.weight + 0.01 { return "Next time: up to \(units.text(n.weight)) × \(n.reps)" }
            if n.weight < top.weight - 0.01 { return "Next time: \(units.text(n.weight)) × \(n.reps), a step back to build up again" }
            return "Next time: \(units.text(n.weight)) × \(n.reps), one more rep"
        }
    }

    let lines: [Line]
    let minutes: Int
    let workSets: Int
    let tonnage: Double
    /// Tonnage change vs the last session of the same type (fraction), if there was one.
    let tonnageChange: Double?
    let averageHR: Int?
    let maxHR: Int?
    var prCount: Int { lines.filter(\.isPR).count }

    static func build(session: WorkoutSession, previous: [WorkoutSession], profile: Profile) -> SessionSummary {
        let before = previous.filter { $0.id != session.id && $0.start < session.start }
        let bw = profile.bodyWeight
        let lines: [Line] = session.exerciseIDs.compactMap { id in
            guard let ex = ExerciseLibrary.get(id) else { return nil }
            let sets = session.workSets.filter { $0.exerciseID == id }
            guard !sets.isEmpty else { return nil }
            let reps = ex.unit == .reps
            return Line(
                exerciseID: id, name: ex.name, usesWeight: ex.usesWeight, sets: sets,
                warmupSets: session.sets.filter { $0.exerciseID == id && $0.isWarmup }.count,
                best: reps ? Strength.sessionBest(session, exerciseID: id, bodyWeight: bw) : nil,
                previousBest: reps ? before.compactMap { Strength.sessionBest($0, exerciseID: id, bodyWeight: bw) }.max() : nil,
                lastTime: Progression.pastSessions(before, exerciseID: id).first ?? [],
                next: reps ? Progression.target(for: ex, sessions: before + [session], profile: profile) : nil)
        }
        let tonnage = Volume.tonnage(session, bodyWeight: bw)
        let lastSame = before.filter { $0.sessionType == session.sessionType }.max { $0.start < $1.start }
        let lastTonnage = lastSame.map { Volume.tonnage($0, bodyWeight: bw) }
        return SessionSummary(
            lines: lines, minutes: Int(session.minutes.rounded()), workSets: session.workSets.count, tonnage: tonnage,
            tonnageChange: lastTonnage.flatMap { $0 > 0 ? tonnage / $0 - 1 : nil },
            averageHR: session.averageHR, maxHR: session.maxHR)
    }
}
