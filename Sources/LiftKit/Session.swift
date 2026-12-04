import Foundation

/// Fitting a session into the time you have: supersets first, then fewer accessories.
enum SessionFit {
    /// Seconds a working set takes, start to rack.
    static let setSeconds = 40.0

    /// Rough length of a session in minutes, counting supersets as sharing their rest.
    static func minutes(_ plan: [PlannedExercise]) -> Double {
        var total = 0.0
        var counted = Set<Int>()
        for (i, p) in plan.enumerated() where !counted.contains(i) {
            guard let ex = p.exercise else { continue }
            if ex.unit == .minutes { total += Double(p.sets * ex.repRange.lowerBound) * 60; continue }
            if let g = p.superset, let j = plan.indices.first(where: { $0 != i && plan[$0].superset == g }),
               let partner = plan[j].exercise {
                counted.insert(j)
                let rounds = max(p.sets, plan[j].sets)
                total += Double(p.sets + plan[j].sets) * setSeconds + Double(rounds) * Double(max(ex.restSeconds, partner.restSeconds))
            } else {
                total += Double(p.sets) * (setSeconds + Double(ex.restSeconds))
            }
        }
        // Warm-up sets for the first big lift and moving between stations.
        return total / 60 + 6
    }

    /// Two lifts can share rest when they work different muscles (Robbins 2010: paired opposite
    /// lifts keep reps and save about half the time). Jumps and cardio are never paired.
    static func canPair(_ a: Exercise, _ b: Exercise) -> Bool {
        let ok: (Exercise) -> Bool = { $0.kind != .plyo && $0.kind != .cardio && $0.unit == .reps }
        return ok(a) && ok(b) && !a.primary.contains(where: b.primary.contains)
            && !(a.isLowerBody && b.isLowerBody)
    }

    /// Pairs lifts into supersets in order, each partner placed straight after its first half.
    static func superset(_ plan: [PlannedExercise]) -> [PlannedExercise] {
        var rest = plan.map { p -> PlannedExercise in var q = p; q.superset = nil; return q }
        var out: [PlannedExercise] = []
        var group = 0
        while !rest.isEmpty {
            var a = rest.removeFirst()
            if let ea = a.exercise, let j = rest.firstIndex(where: { $0.exercise.map { canPair(ea, $0) } ?? false }) {
                var b = rest.remove(at: j)
                group += 1
                a.superset = group; b.superset = group
                out += [a, b]
            } else {
                out.append(a)
            }
        }
        return out
    }

    /// Fits a plan into `limit` minutes: superset it, then drop sets from the last accessories,
    /// then drop those accessories. Big lifts and jumps keep their sets.
    static func fit(_ plan: [PlannedExercise], limit: Int?) -> [PlannedExercise] {
        guard let limit, limit > 0, minutes(plan) > Double(limit) else { return plan }
        var p = superset(plan)
        func trimmable(_ x: PlannedExercise) -> Bool {
            guard let e = x.exercise else { return false }
            return e.kind == .accessory || e.kind == .core
        }
        while minutes(p) > Double(limit) {
            if let i = p.indices.last(where: { trimmable(p[$0]) && p[$0].sets > 2 }) {
                p[i].sets -= 1
            } else if let i = p.indices.last(where: { trimmable(p[$0]) }) {
                let g = p[i].superset
                p.remove(at: i)
                if let g, let j = p.firstIndex(where: { $0.superset == g }) { p[j].superset = nil }
            } else {
                break
            }
        }
        return p
    }
}

/// The general warm-up before the first lift: raise, activate, mobilise, then build up
/// (the RAMP model). Structured warm-ups cut injuries by roughly a third (Lauersen 2014).
enum Warmup {
    static func routine(for type: SessionType, light: Bool = false) -> [String] {
        switch type {
        case .zone2:
            return []
        case .lower, .lowerB, .fullB, .fullA:
            var r = ["2 min easy bike or skipping", "Leg swings, 10 each way per leg", "Glute bridges × 10",
                     "Walking lunges with a reach, 6 per leg", "Pogo hops, 2 × 10"]
            if !light { r.append("3 build-up jumps, easy to fast") }
            return r
        case .upperA, .upperB, .arms:
            return ["2 min easy bike, rower or shadowboxing", "Arm circles, 10 each way", "Band pull-aparts × 15",
                    "Push-ups × 8, slow", "Scap pull-ups or band rows × 8"]
        }
    }
}
