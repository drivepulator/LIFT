import Foundation

enum StrengthLevel: Int, CaseIterable, Comparable, Codable {
    case beginner, novice, intermediate, advanced, elite

    static func < (a: Self, b: Self) -> Bool { a.rawValue < b.rawValue }

    var name: String {
        switch self {
        case .beginner: return "Beginner"
        case .novice: return "Novice"
        case .intermediate: return "Intermediate"
        case .advanced: return "Advanced"
        case .elite: return "Elite"
        }
    }

    var next: StrengthLevel? { StrengthLevel(rawValue: rawValue + 1) }
}

enum Strength {
    // MARK: e1RM

    /// Epley estimated one-rep max. Reps in reserve count as reps you could have done.
    /// Returns nil above 12 effective reps, where the estimate stops being reliable.
    static func e1RM(load: Double, reps: Int, rir: Int? = nil) -> Double? {
        guard load > 0, reps > 0 else { return nil }
        let effective = reps + (rir ?? 0)
        guard effective <= 12 else { return nil }
        if effective == 1 { return load }
        return load * (1 + Double(effective) / 30)
    }

    /// Total load of a set: bodyweight lifts include the lifter.
    static func load(of set: LoggedSet, exercise: Exercise, bodyWeight: Double) -> Double {
        exercise.isBodyweight ? bodyWeight + set.weight : set.weight
    }

    /// Weight needed for `reps` reps at a given e1RM (inverse Epley).
    static func weight(forReps reps: Int, e1RM: Double) -> Double {
        reps <= 1 ? e1RM : e1RM / (1 + Double(reps) / 30)
    }

    // MARK: Standards

    /// Reference body weights the standard ratios are written for.
    static func referenceWeight(_ sex: Sex) -> Double { sex == .male ? 80 : 65 }

    /// Strength scales with body weight to roughly the 2/3 power, so heavier lifters
    /// need a slightly lower ratio and lighter lifters a slightly higher one.
    static func thresholds(for exercise: Exercise, sex: Sex, bodyWeight: Double) -> [Double]? {
        guard let ratios = exercise.standard, bodyWeight > 0 else { return nil }
        let sexFactor: Double = sex == .male ? 1 : (exercise.isLowerBody ? 0.75 : 0.65)
        let ref = referenceWeight(sex)
        let allometric = pow(ref / bodyWeight, 1.0 / 3.0)
        return ratios.map { $0 * sexFactor * allometric * bodyWeight }
    }

    /// 0–100 score: 20 per level. 0 at half the novice mark, 100 at 15 % past elite.
    static func score(e1RM: Double, thresholds t: [Double]) -> Double {
        guard t.count == 4 else { return 0 }
        let points: [(Double, Double)] = [
            (t[0] * 0.5, 0), (t[0], 20), (t[1], 40), (t[2], 60), (t[3], 80), (t[3] * 1.15, 100)
        ]
        if e1RM <= points[0].0 { return 0 }
        for i in 1..<points.count where e1RM <= points[i].0 {
            let (x0, y0) = points[i - 1], (x1, y1) = points[i]
            return y0 + (e1RM - x0) / (x1 - x0) * (y1 - y0)
        }
        return 100
    }

    static func level(score: Double) -> StrengthLevel {
        switch score {
        case ..<20: return .beginner
        case ..<40: return .novice
        case ..<60: return .intermediate
        case ..<80: return .advanced
        default: return .elite
        }
    }

    struct LiftRating: Identifiable {
        let exercise: Exercise
        let e1RM: Double
        let thresholds: [Double]
        let score: Double
        var id: String { exercise.id }
        var level: StrengthLevel { Strength.level(score: score) }
        /// e1RM needed to reach the next level (nil at elite).
        var nextTarget: Double? {
            guard let next = level.next else { return nil }
            return thresholds[next.rawValue - 1]
        }
        /// 0…1 progress through the current level.
        var progressInLevel: Double {
            let base = Double(level.rawValue) * 20
            return min(1, max(0, (score - base) / 20))
        }
    }

    static func rating(exercise: Exercise, e1RM: Double, profile: Profile) -> LiftRating? {
        guard let t = thresholds(for: exercise, sex: profile.sex, bodyWeight: profile.bodyWeight) else { return nil }
        return LiftRating(exercise: exercise, e1RM: e1RM, thresholds: t, score: score(e1RM: e1RM, thresholds: t))
    }

    // MARK: History

    /// Best e1RM of one session for one exercise.
    static func sessionBest(_ session: WorkoutSession, exerciseID: String, bodyWeight: Double) -> Double? {
        guard let ex = ExerciseLibrary.get(exerciseID) else { return nil }
        return session.workSets
            .filter { $0.exerciseID == exerciseID }
            .compactMap { e1RM(load: load(of: $0, exercise: ex, bodyWeight: bodyWeight), reps: $0.reps, rir: $0.rir) }
            .max()
    }

    /// e1RM points over time for a chart.
    struct Point: Identifiable, Hashable {
        let date: Date
        let e1RM: Double
        var id: Date { date }
    }

    static func history(_ sessions: [WorkoutSession], exerciseID: String, bodyWeight: Double) -> [Point] {
        sessions.sorted { $0.start < $1.start }.compactMap { s in
            sessionBest(s, exerciseID: exerciseID, bodyWeight: bodyWeight).map { Point(date: s.start, e1RM: $0) }
        }
    }

    /// Best e1RM in the last `days` days (strength fades slowly, so 90 days by default).
    static func currentBest(_ sessions: [WorkoutSession], exerciseID: String, bodyWeight: Double,
                            now: Date = Date(), days: Int = 90) -> Double? {
        let cutoff = now.addingTimeInterval(-Double(days) * 86_400)
        return sessions.filter { $0.start >= cutoff }
            .compactMap { sessionBest($0, exerciseID: exerciseID, bodyWeight: bodyWeight) }
            .max()
    }

    /// e1RM implied by a weight the user said they can lift for 5 reps (onboarding).
    static func seededE1RM(_ profile: Profile, exercise: Exercise) -> Double? {
        guard let w = profile.seedWeights[exercise.id], w > 0 else { return nil }
        let load = exercise.isBodyweight ? profile.bodyWeight + w : w
        return e1RM(load: load, reps: 5)
    }

    /// Ratings for every ranked lift the user has data for.
    static func ratings(_ sessions: [WorkoutSession], profile: Profile, now: Date = Date()) -> [LiftRating] {
        ExerciseLibrary.rankedLifts.compactMap { ex in
            let best = currentBest(sessions, exerciseID: ex.id, bodyWeight: profile.bodyWeight, now: now)
                ?? seededE1RM(profile, exercise: ex)
            return best.flatMap { rating(exercise: ex, e1RM: $0, profile: profile) }
        }
    }

    struct BodyPartRating: Identifiable {
        let muscle: Muscle
        let score: Double?
        let bestLift: LiftRating?
        var id: String { muscle.rawValue }
        var level: StrengthLevel? { score.map { Strength.level(score: $0) } }
    }

    /// A body part's score is its best lift among those where it's a prime mover.
    /// Arms borrow from pressing and pulling at a discount (no ranked arm isolation lifts).
    static func bodyParts(_ ratings: [LiftRating]) -> [BodyPartRating] {
        Muscle.ranked.map { m in
            let direct = ratings.filter { $0.exercise.primary.contains(m) }.max { $0.score < $1.score }
            if let direct { return BodyPartRating(muscle: m, score: direct.score, bestLift: direct) }
            if m == .arms {
                let assist = ratings.filter { $0.exercise.secondary.contains(.arms) }.max { $0.score < $1.score }
                return BodyPartRating(muscle: m, score: assist.map { $0.score * 0.9 }, bestLift: assist)
            }
            return BodyPartRating(muscle: m, score: nil, bestLift: nil)
        }
    }

    /// e1RM gain per week from the last 6 weeks (least squares), or nil with too little data.
    static func weeklyRate(_ points: [Point], now: Date = Date()) -> Double? {
        let pts = points.filter { $0.date >= now.addingTimeInterval(-42 * 86_400) }
        guard pts.count >= 3, let t0 = pts.first?.date else { return nil }
        let xs = pts.map { $0.date.timeIntervalSince(t0) / (7 * 86_400) }
        let ys = pts.map(\.e1RM)
        let mx = xs.reduce(0, +) / Double(xs.count), my = ys.reduce(0, +) / Double(ys.count)
        let sxx = xs.map { ($0 - mx) * ($0 - mx) }.reduce(0, +)
        guard sxx > 0.5 else { return nil }
        return zip(xs, ys).map { ($0 - mx) * ($1 - my) }.reduce(0, +) / sxx
    }

    /// Typical e1RM gain per week by level when there's no history yet.
    static func typicalRate(_ exercise: Exercise, level: StrengthLevel) -> Double {
        let lower = exercise.isLowerBody
        switch level {
        case .beginner: return lower ? 2.5 : 1.25
        case .novice: return lower ? 1.5 : 0.75
        case .intermediate: return lower ? 0.6 : 0.3
        case .advanced, .elite: return lower ? 0.25 : 0.12
        }
    }

    /// Weeks to the next level at your own rate (or a typical one).
    static func weeksToNext(_ rating: LiftRating, history: [Point], now: Date = Date()) -> Int? {
        guard let target = rating.nextTarget else { return nil }
        let own = weeklyRate(history, now: now)
        let rate = (own ?? 0) > 0.05 ? own! : typicalRate(rating.exercise, level: rating.level)
        return max(1, Int(((target - rating.e1RM) / rate).rounded(.up)))
    }

    // MARK: Balance

    struct BalanceNote: Identifiable {
        let title: String
        let detail: String
        let isGood: Bool
        var id: String { title }
    }

    static func balance(_ ratings: [LiftRating]) -> [BalanceNote] {
        var notes: [BalanceNote] = []
        func r(_ id: String) -> LiftRating? { ratings.first { $0.exercise.id == id } }

        if let bench = r("bench"), let row = r("row") {
            let ratio = row.e1RM / bench.e1RM
            notes.append(BalanceNote(
                title: "Push vs pull",
                detail: ratio >= 0.7
                    ? "Row is \(Int(ratio * 100)) % of bench. Balanced shoulders for punching."
                    : "Row is only \(Int(ratio * 100)) % of bench (aim for 70 %+). Add back work to protect your shoulders.",
                isGood: ratio >= 0.7))
        }

        let parts = bodyParts(ratings)
        func s(_ m: Muscle) -> Double? { parts.first { $0.muscle == m }?.score }
        if let post = s(.posteriorChain), let quads = s(.quads) {
            let good = post >= quads - 10
            notes.append(BalanceNote(
                title: "Back vs front of the legs",
                detail: good
                    ? "Posterior chain keeps up with your quads. Good for kicks and sprinting."
                    : "Hamstrings and glutes lag your quads. Strong hamstrings protect against strains on kicks.",
                isGood: good))
        }
        let pushScore = [s(.chest), s(.shoulders)].compactMap { $0 }.max()
        if let push = pushScore, let back = s(.back), r("row") == nil || r("bench") == nil {
            let good = back >= push - 10
            notes.append(BalanceNote(
                title: "Push vs pull",
                detail: good ? "Back strength keeps up with pressing." : "Pressing is ahead of pulling. Prioritise rows and pull-ups.",
                isGood: good))
        }
        return notes
    }
}
