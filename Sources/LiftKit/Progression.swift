import Foundation

/// What to lift on the next set of an exercise.
struct SetTarget: Hashable, Codable {
    var weight: Double
    var reps: Int
}

enum Progression {
    static func round(_ w: Double, step: Double) -> Double {
        guard step > 0 else { return max(0, w) }
        return max(0, (w / step).rounded() * step)
    }

    /// Working sets of an exercise in past sessions, most recent session first.
    static func pastSessions(_ sessions: [WorkoutSession], exerciseID: String) -> [[LoggedSet]] {
        sessions.sorted { $0.start > $1.start }
            .map { $0.workSets.filter { $0.exerciseID == exerciseID } }
            .filter { !$0.isEmpty }
    }

    /// Double progression.
    ///
    /// - Every set hit the top of the rep range (and the last wasn't a grind) → add the increment, reset to the bottom.
    /// - The first set missed the bottom of the range two sessions running → drop ~10 %.
    /// - Otherwise keep the weight and aim for one more rep than last time's weakest set.
    static func target(for exercise: Exercise, sessions: [WorkoutSession], profile: Profile,
                       mode: SessionMode = .normal) -> SetTarget {
        let range = exercise.repRange
        let history = pastSessions(sessions, exerciseID: exercise.id)

        guard exercise.unit == .reps, let last = history.first else {
            return SetTarget(weight: startingWeight(exercise, profile: profile, sessions: sessions), reps: range.lowerBound)
        }

        let weight = last.map(\.weight).max() ?? 0
        let topSets = last.filter { $0.weight == weight }
        let minReps = topSets.map(\.reps).min() ?? range.lowerBound
        let lastWasGrind = topSets.last?.rir == 0 && minReps < range.upperBound

        var target: SetTarget
        if minReps >= range.upperBound && !lastWasGrind {
            let inc = exercise.increment > 0 ? exercise.increment : 0
            if inc == 0 {
                // No weight to add (bands, push-ups): keep adding reps.
                target = SetTarget(weight: weight, reps: minReps + 1)
            } else {
                target = SetTarget(weight: profile.units.roundKg(weight + profile.units.incrementKg(for: exercise), for: exercise),
                                   reps: range.lowerBound)
            }
        } else if history.count >= 2,
                  let a = history[0].first?.reps, let b = history[1].first?.reps,
                  a < range.lowerBound, b < range.lowerBound, weight > 0 {
            target = SetTarget(weight: profile.units.roundKg(weight * 0.9, for: exercise), reps: range.lowerBound)
        } else {
            target = SetTarget(weight: weight, reps: min(range.upperBound, max(range.lowerBound, minReps + 1)))
        }

        switch mode {
        case .easy, .deload, .taper:
            // Same weight, stop well short: one rep fewer than last time.
            target.reps = max(range.lowerBound, min(target.reps, minReps) - (mode == .easy ? 0 : 1))
            if target.weight > weight { target.weight = weight }
        case .push, .normal:
            break
        }
        return target
    }

    /// First-ever weight: from onboarding answers if given, else the exercise default.
    static func startingWeight(_ exercise: Exercise, profile: Profile, sessions: [WorkoutSession] = []) -> Double {
        guard exercise.usesWeight else { return 0 }
        if let e1 = Strength.seededE1RM(profile, exercise: exercise) ?? relatedE1RM(exercise, sessions: sessions, profile: profile) {
            // Start at ~75 % of what they could do for the bottom of the range, to learn the groove.
            let load = Strength.weight(forReps: exercise.repRange.lowerBound, e1RM: e1) * 0.85
            let added = exercise.isBodyweight ? load - profile.bodyWeight : load
            return profile.units.roundKg(added, for: exercise)
        }
        return profile.units.roundKg(exercise.startWeight, for: exercise)
    }

    /// A first guess for a lift you've never logged, from related ones you have: same main muscle,
    /// scaled by the two lifts' strength standards (dumbbell bench ≈ 70 % of barbell bench).
    static func relatedE1RM(_ exercise: Exercise, sessions: [WorkoutSession], profile: Profile) -> Double? {
        guard let mine = exercise.standard?[1] else { return nil }
        let guesses: [Double] = ExerciseLibrary.rankedLifts.compactMap { other in
            guard other.id != exercise.id, other.primary.contains(where: exercise.primary.contains),
                  let theirs = other.standard?[1],
                  let best = Strength.currentBest(sessions, exerciseID: other.id, bodyWeight: profile.bodyWeight)
            else { return nil }
            return best * mine / theirs
        }
        return guesses.isEmpty ? nil : guesses.reduce(0, +) / Double(guesses.count)
    }

    /// Warm-up ramp for the first heavy lift: bar/empty, ~50 %, ~70 %, ~85 %.
    static func warmups(for exercise: Exercise, working: Double, units: WeightUnit = .kg) -> [SetTarget] {
        guard exercise.kind == .compound, exercise.usesWeight, !exercise.isBodyweight, working >= 40 else { return [] }
        let floor = exercise.equipment.contains(.barbell) ? units.barKg : 0
        var out: [SetTarget] = []
        if floor > 0 { out.append(SetTarget(weight: floor, reps: 10)) }
        for (pct, reps) in [(0.5, 8), (0.7, 5), (0.85, 2)] {
            let w = units.roundKg(working * pct, for: exercise)
            if w > (out.last?.weight ?? 0) && w < working { out.append(SetTarget(weight: w, reps: reps)) }
        }
        return out
    }

    /// Plates per side for a barbell load (20 kg bar).
    static func plates(for total: Double, bar: Double = 20) -> [Double] {
        var side = (total - bar) / 2
        guard side > 0 else { return [] }
        var out: [Double] = []
        for p in [25, 20, 15, 10, 5, 2.5, 1.25] {
            while side >= p - 0.001 { out.append(p); side -= p }
        }
        return out
    }

    // MARK: Plateaus

    /// e1RM hasn't beaten the previous three weeks' best in the last three weeks (with enough sessions).
    static func isPlateaued(_ sessions: [WorkoutSession], exerciseID: String, bodyWeight: Double, now: Date = Date()) -> Bool {
        let pts = Strength.history(sessions, exerciseID: exerciseID, bodyWeight: bodyWeight)
        let recentCut = now.addingTimeInterval(-21 * 86_400)
        let priorCut = now.addingTimeInterval(-42 * 86_400)
        let recent = pts.filter { $0.date >= recentCut }
        let prior = pts.filter { $0.date >= priorCut && $0.date < recentCut }
        guard recent.count >= 3, prior.count >= 2,
              let r = recent.map(\.e1RM).max(), let p = prior.map(\.e1RM).max() else { return false }
        return r <= p * 1.005
    }
}

// MARK: - Volume

enum Volume {
    /// Hard sets per muscle: working sets not stopped far from failure.
    /// Prime movers count 1, helpers 0.5. Plyo and cardio don't count.
    static func hardSets(_ sessions: [WorkoutSession], from: Date, to: Date) -> [Muscle: Double] {
        var out: [Muscle: Double] = [:]
        for s in sessions where s.start >= from && s.start < to {
            for set in s.workSets {
                guard let ex = ExerciseLibrary.get(set.exerciseID), ex.kind != .plyo, ex.kind != .cardio else { continue }
                if let rir = set.rir, rir > 4 { continue }
                for m in ex.primary { out[m, default: 0] += 1 }
                for m in ex.secondary { out[m, default: 0] += 0.5 }
            }
        }
        return out
    }

    static func weekStart(_ date: Date, calendar: Calendar = .current) -> Date {
        // The phone's own first weekday (Sunday in the US, Monday in most of Europe).
        calendar.dateInterval(of: .weekOfYear, for: date)?.start ?? calendar.startOfDay(for: date)
    }

    static func thisWeek(_ sessions: [WorkoutSession], now: Date = Date()) -> [Muscle: Double] {
        let start = weekStart(now)
        return hardSets(sessions, from: start, to: start.addingTimeInterval(7 * 86_400))
    }

    static func tonnage(_ session: WorkoutSession, bodyWeight: Double) -> Double {
        session.workSets.reduce(0) { acc, set in
            guard let ex = ExerciseLibrary.get(set.exerciseID), ex.unit == .reps else { return acc }
            return acc + Strength.load(of: set, exercise: ex, bodyWeight: bodyWeight) * Double(set.reps)
        }
    }
}

// MARK: - Between sets

extension Progression {
    /// Adjusts the next set's weight from the one just done, by reps against the target
    /// (autoregulation; Helms 2018, Graham & Cleather 2021). 3+ reps over: one step up.
    /// 2+ reps short: about 7 % down. Otherwise nil, keep the weight.
    static func nextWeight(after set: LoggedSet, target: SetTarget, exercise: Exercise, units: WeightUnit) -> Double? {
        guard exercise.unit == .reps, exercise.usesWeight, !set.isWarmup, set.weight > 0 || exercise.isBodyweight else { return nil }
        let diff = set.reps - target.reps
        if diff >= 3, set.reps >= exercise.repRange.upperBound {
            let inc = units.incrementKg(for: exercise)
            guard inc > 0 else { return nil }
            return units.roundKg(set.weight + inc, for: exercise)
        }
        if diff <= -2, set.weight > 0 {
            let down = units.roundKg(set.weight * 0.93, for: exercise)
            return down < set.weight ? down : max(0, set.weight - units.stepKg(for: exercise))
        }
        return nil
    }
}
