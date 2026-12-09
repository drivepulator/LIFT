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

    /// A hard gym session for readiness: effort 8+. Gym load is mostly effort × minutes, so a
    /// load cut-off would call every long, easy session hard. FIGHT gets this flag as is.
    static func isHard(_ s: WorkoutSession, profile: Profile) -> Bool {
        (s.rpe ?? defaultRPE(s)) >= 8
    }

    static func defaultRPE(_ s: WorkoutSession) -> Double {
        let hard = s.workSets.filter { ($0.rir ?? 2) <= 1 }.count
        return min(9, 6 + Double(hard) / 6)
    }

    static func fightLoad(_ f: FightLoad, profile: Profile) -> Double {
        if let load = f.load { return load }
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

    /// The same model as FIGHT's readiness (FIGHT CoachEngine.readinessScore), so one morning gets
    /// one score in both apps. Weights are renormalised over what we have:
    /// - form: −30 → +10 (30 %)
    /// - HRV trend, z −2 → +0.5 (25 %), see `hrvSignal`
    /// - resting HR vs the last 30 days: +8 → −2 bpm (15 %)
    /// - sleep and soreness: sleep points (4.5 → 8 h = 1 → 5) + (6 − soreness), 2 → 10 (15 %)
    /// - hours since the last hard session: 12 → 48 (15 %)
    /// FIGHT also has an AirPods jump test (10 %); LIFT doesn't, so it simply drops out.
    static func compute(form: Double?, check: MorningCheck?, history: [MorningCheck], hoursSinceHard: Double?) -> Readiness {
        var parts: [(Part, Double)] = []
        func lin(_ x: Double, _ worst: Double, _ best: Double) -> Double {
            min(1, max(0, (x - worst) / (best - worst)))
        }
        if let form {
            parts.append((Part(name: "Training form", value: String(format: "%+.0f", form), rating: lin(form, -30, 10)), 0.30))
        }
        let past = history.filter { $0.id != check?.id && $0.date <= (check?.date ?? .distantFuture) }
        if let c = check, let hrv = c.hrv, let z = hrvSignal(today: c, history: past) {
            parts.append((Part(name: "HRV", value: "\(Int(hrv)) ms", rating: lin(z, -2, 0.5)), 0.25))
        }
        if let c = check, let rhr = c.restingHR {
            let vals = past.filter { c.date.timeIntervalSince($0.date) < 30 * 86_400 }.compactMap(\.restingHR)
            if vals.count >= 3 {
                let base = Double(vals.reduce(0, +)) / Double(vals.count)
                let diff = Double(rhr) - base
                parts.append((Part(name: "Resting HR", value: "\(rhr) bpm", rating: lin(-diff, -8, 2)), 0.15))
            }
        }
        // Sleep and soreness share FIGHT's 15 %: half each, or all of it when only one is known.
        let sleep = check?.sleepHours, sore = check?.soreness
        let selfWeight = sleep != nil && sore != nil ? 0.075 : 0.15
        if let sleep {
            let points = min(5, max(1, (sleep - 4.5) / 3.5 * 4 + 1))
            parts.append((Part(name: "Sleep", value: String(format: "%.1f h", sleep), rating: (points - 1) / 4), selfWeight))
        }
        if let sore {
            parts.append((Part(name: "Soreness", value: "\(sore)/5", rating: lin(Double(-sore), -5, -1)), selfWeight))
        }
        if let h = hoursSinceHard {
            parts.append((Part(name: "Since last hard session", value: "\(Int(h)) h", rating: lin(h, 12, 48)), 0.15))
        }
        let totalWeight = parts.map(\.1).reduce(0, +)
        guard totalWeight > 0 else { return Readiness(score: 65, parts: []) }
        let score = parts.map { $0.0.rating * $0.1 }.reduce(0, +) / totalWeight * 100
        return Readiness(score: Int(score.rounded()), parts: parts.map(\.0))
    }

    /// HRV trend in units of your normal spread, the same rule as FIGHT's `hrvSignal`: the 7-day
    /// average of ln HRV against your normal over the 7–60 days before (Plews 2012, 2013; Buchheit 2014).
    /// Changes under half an SD count as normal. While the history is short, today is compared with
    /// the last 14 checks. Only checks measured the same way (strap RMSSD or Watch SDNN) are compared.
    static func hrvSignal(today c: MorningCheck, history: [MorningCheck]) -> Double? {
        guard let hrv = c.hrv, hrv > 0 else { return nil }
        let ln = Foundation.log(hrv)
        let same = history.filter { $0.hrvMethod == c.hrvMethod && ($0.hrv ?? 0) > 0 }.sorted { $0.date > $1.date }
        func age(_ m: MorningCheck) -> Double { c.date.timeIntervalSince(m.date) / 86_400 }
        func lnHRV(_ m: MorningCheck) -> Double { Foundation.log(m.hrv ?? 1) }
        func mean(_ xs: [Double]) -> Double { xs.reduce(0, +) / Double(xs.count) }
        func sd(_ xs: [Double]) -> Double {
            let m = mean(xs)
            return sqrt(xs.reduce(0) { $0 + ($1 - m) * ($1 - m) } / Double(xs.count - 1))
        }
        let week = [ln] + same.filter { age($0) < 7 }.map(lnHRV)
        let normal = same.filter { age($0) >= 7 && age($0) < 60 }.map(lnHRV)
        if normal.count >= 7, week.count >= 3 {
            let m = mean(normal), s = sd(normal)
            guard s > 0 else { return nil }
            let d = mean(week) - m
            return abs(d) < 0.5 * s ? 0 : d / s
        }
        let base = Array(same.prefix(14)).map(lnHRV)
        guard base.count >= 3 else { return nil }
        let s = sd(base)
        guard s > 0 else { return nil }
        return (ln - mean(base)) / s
    }
}
