import Foundation

/// Training load on the same scale as FIGHT (docs/PLAN.md §4), so gym and fight work add up.
enum Load {
    /// Banister TRIMP from heart-rate samples.
    static func trimp(_ samples: [HRSample], restingHR: Int, maxHR: Int, sex: Sex) -> Double {
        guard samples.count >= 2, maxHR > restingHR else { return 0 }
        let k = sex == .male ? 1.92 : 1.67
        let a = sex == .male ? 0.64 : 0.86
        var total = 0.0
        for (p, q) in zip(samples, samples.dropFirst()) {
            let dt = (q.t - p.t) / 60
            guard dt > 0, dt < 5, p.bpm > 0 else { continue }
            let r = min(1, max(0, Double(p.bpm - restingHR) / Double(maxHR - restingHR)))
            total += dt * r * a * exp(k * r)
        }
        return total
    }

    /// TRIMP from an average heart rate (sessions read from Apple Health).
    static func trimp(averageHR: Int, minutes: Double, restingHR: Int, maxHR: Int, sex: Sex) -> Double {
        guard maxHR > restingHR else { return 0 }
        let k = sex == .male ? 1.92 : 1.67
        let a = sex == .male ? 0.64 : 0.86
        let r = min(1, max(0, Double(averageHR - restingHR) / Double(maxHR - restingHR)))
        return minutes * r * a * exp(k * r)
    }

    /// Session RPE × minutes in TRIMP-equivalent units (FIGHT's conversion).
    static func srpe(_ rpe: Double, minutes: Double) -> Double { rpe * minutes * 0.25 }

    /// Lifting under-reads on heart rate, so blend with session RPE when we have it.
    static func gymLoad(_ s: WorkoutSession, profile: Profile) -> Double {
        let hrLoad = trimp(s.hr, restingHR: profile.restingHR, maxHR: profile.maxHR, sex: profile.sex)
        let rpe = s.rpe ?? defaultRPE(s)
        let rpeLoad = srpe(rpe, minutes: s.minutes)
        return hrLoad > 0 ? (hrLoad + rpeLoad) / 2 : rpeLoad
    }

    static func defaultRPE(_ s: WorkoutSession) -> Double {
        let hard = s.workSets.filter { ($0.rir ?? 2) <= 1 }.count
        return min(9, 6 + Double(hard) / 6)
    }

    static func fightLoad(_ f: FightLoad, profile: Profile) -> Double {
        let rpeLoad = srpe(f.rpe, minutes: f.minutes)
        if let hr = f.averageHR {
            let hrLoad = trimp(averageHR: hr, minutes: f.minutes, restingHR: profile.restingHR, maxHR: profile.maxHR, sex: profile.sex)
            return (hrLoad + rpeLoad) / 2
        }
        return rpeLoad
    }

    struct Day: Identifiable, Hashable {
        let date: Date
        let gym: Double
        let fight: Double
        let fitness: Double
        let fatigue: Double
        var form: Double { fitness - fatigue }
        var total: Double { gym + fight }
        var id: Date { date }
    }

    /// Daily load with Banister fitness (42 d) and fatigue (7 d), oldest first.
    static func days(sessions: [WorkoutSession], fights: [FightLoad], profile: Profile,
                     now: Date = Date(), count: Int = 84, calendar: Calendar = .current) -> [Day] {
        let today = calendar.startOfDay(for: now)
        var gym: [Date: Double] = [:], fight: [Date: Double] = [:]
        for s in sessions { gym[calendar.startOfDay(for: s.start), default: 0] += gymLoad(s, profile: profile) }
        for f in fights { fight[calendar.startOfDay(for: f.date), default: 0] += fightLoad(f, profile: profile) }

        var ctl = 0.0, atl = 0.0
        var out: [Day] = []
        for i in stride(from: count - 1, through: 0, by: -1) {
            guard let d = calendar.date(byAdding: .day, value: -i, to: today) else { continue }
            let g = gym[d] ?? 0, f = fight[d] ?? 0
            ctl += (g + f - ctl) / 42
            atl += (g + f - atl) / 7
            out.append(Day(date: d, gym: g, fight: f, fitness: ctl, fatigue: atl))
        }
        return out
    }

    /// Acute:chronic ratio (shown once fitness is meaningful).
    static func acuteChronic(_ days: [Day]) -> Double? {
        guard let last = days.last, last.fitness >= 5 else { return nil }
        return last.fatigue / last.fitness
    }

    /// Foster monotony over the last 7 days.
    static func monotony(_ days: [Day]) -> Double? {
        let w = days.suffix(7).map(\.total)
        guard w.count == 7 else { return nil }
        let mean = w.reduce(0, +) / 7
        let sd = sqrt(w.map { ($0 - mean) * ($0 - mean) }.reduce(0, +) / 7)
        return sd > 0 ? mean / sd : nil
    }

    /// Kickboxing sessions to count: Apple Health workouts where we have them,
    /// otherwise the user's schedule (assumed done) for days without Health data.
    static func fightLoads(health: [FightLoad], profile: Profile, now: Date = Date(), days: Int = 84,
                           calendar: Calendar = .current) -> [FightLoad] {
        let healthDays = Set(health.map { calendar.startOfDay(for: $0.date) })
        var out = health
        let today = calendar.startOfDay(for: now)
        for i in 0..<days {
            guard let d = calendar.date(byAdding: .day, value: -i, to: today), d >= calendar.startOfDay(for: profile.createdAt) else { continue }
            guard !healthDays.contains(d), let f = profile.fightSession(on: Weekday.of(d, calendar: calendar)) else { continue }
            let when = calendar.date(bySettingHour: f.time.hour, minute: 0, second: 0, of: d) ?? d
            guard when <= now else { continue }
            out.append(FightLoad(date: when, minutes: Double(f.minutes), averageHR: nil, rpe: f.intensity.typicalRPE,
                                 fromHealth: false, isSparring: f.intensity == .sparring))
        }
        return out.sorted { $0.date < $1.date }
    }
}

// MARK: - Readiness

struct Readiness: Hashable {
    let score: Int
    let parts: [Part]

    struct Part: Hashable, Identifiable {
        let name: String
        let value: String
        /// 0…1, higher is better.
        let rating: Double
        var id: String { name }
    }

    enum Verdict: String {
        case primed, good, easy, recover

        var title: String {
            switch self {
            case .primed: return "Primed"
            case .good: return "Good to train"
            case .easy: return "Go easy"
            case .recover: return "Recover"
            }
        }
    }

    var verdict: Verdict {
        switch score {
        case 75...: return .primed
        case 55..<75: return .good
        case 35..<55: return .easy
        default: return .recover
        }
    }

    /// Same structure as FIGHT's readiness, with weights renormalised over what we have.
    /// - form: −30 → +10 (30 %)
    /// - HRV vs the last 14 checks: z −2 → +0.5 (20 %)
    /// - resting HR vs baseline: +8 → −2 bpm (10 %)
    /// - sleep: 5 → 8 h (15 %)
    /// - soreness: 5 → 1 (15 %)
    /// - hours since the last hard session: 12 → 48 (10 %)
    static func compute(form: Double?, check: MorningCheck?, history: [MorningCheck], hoursSinceHard: Double?) -> Readiness {
        var parts: [(Part, Double)] = []
        func lin(_ x: Double, _ worst: Double, _ best: Double) -> Double {
            min(1, max(0, (x - worst) / (best - worst)))
        }
        if let form {
            parts.append((Part(name: "Training form", value: String(format: "%+.0f", form), rating: lin(form, -30, 10)), 0.30))
        }
        let past = history.filter { $0.id != check?.id }.sorted { $0.date < $1.date }
        if let hrv = check?.hrv, let c = check {
            // HRV: the 7-day rolling average of ln(HRV) against your own 60-day normal, as used with
            // athletes (Plews 2012, 2013). One morning alone is too noisy to act on.
            let same = past.filter { $0.hrvMethod == c.hrvMethod && $0.hrv != nil && $0.date > c.date.addingTimeInterval(-60 * 86_400) }
            let baseline = same.compactMap(\.hrv).map { Foundation.log($0) }
            let week = same.filter { $0.date > c.date.addingTimeInterval(-6.5 * 86_400) }.compactMap(\.hrv).map { Foundation.log($0) }
                + [Foundation.log(hrv)]
            if baseline.count >= 5 {
                let mean = baseline.reduce(0, +) / Double(baseline.count)
                let sd = max(0.05, sqrt(baseline.map { ($0 - mean) * ($0 - mean) }.reduce(0, +) / Double(baseline.count)))
                let rolling = week.reduce(0, +) / Double(week.count)
                let z = (rolling - mean) / sd
                parts.append((Part(name: "HRV", value: "\(Int(hrv)) ms", rating: lin(z, -1.5, 0.5)), 0.20))
            }
        }
        if let rhr = check?.restingHR {
            let vals = past.suffix(30).compactMap(\.restingHR)
            if vals.count >= 3 {
                let base = Double(vals.reduce(0, +)) / Double(vals.count)
                let diff = Double(rhr) - base
                parts.append((Part(name: "Resting HR", value: "\(rhr) bpm", rating: lin(-diff, -8, 2)), 0.10))
            }
        }
        if let sleep = check?.sleepHours {
            parts.append((Part(name: "Sleep", value: String(format: "%.1f h", sleep), rating: lin(sleep, 5, 8)), 0.15))
        }
        if let sore = check?.soreness {
            parts.append((Part(name: "Soreness", value: "\(sore)/5", rating: lin(Double(-sore), -5, -1)), 0.15))
        }
        if let h = hoursSinceHard {
            parts.append((Part(name: "Since last hard session", value: "\(Int(h)) h", rating: lin(h, 12, 48)), 0.10))
        }
        let totalWeight = parts.map(\.1).reduce(0, +)
        guard totalWeight > 0 else { return Readiness(score: 65, parts: []) }
        let score = parts.map { $0.0.rating * $0.1 }.reduce(0, +) / totalWeight * 100
        return Readiness(score: Int(score.rounded()), parts: parts.map(\.0))
    }
}
