import Foundation

/// A summary for a coach: who, what was planned, what got done, how strong, how recovered,
/// and what needs a look. Built here; the app lays it out as a PDF.
struct CoachReport {
    struct Fact: Hashable { let label: String; let value: String }
    struct Lift: Hashable {
        let name: String
        let best: String
        let e1RM: Double
        let change: Double?
        let level: String?
    }
    struct VolumeLine: Hashable { let muscle: String; let sets: Double; let target: ClosedRange<Double> }
    struct SessionLine: Hashable {
        let date: Date
        let name: String
        let minutes: Int
        let sets: Int
        let rpe: Double?
        let averageHR: Int?
    }
    struct CheckLine: Hashable {
        let date: Date
        let sleep: Double?
        let soreness: Int?
        let restingHR: Int?
        let hrv: Double?
    }

    let athlete: String
    let from: Date
    let to: Date
    let facts: [Fact]
    let flags: [String]
    let lifts: [Lift]
    let volume: [VolumeLine]
    let week: [String]
    let sessions: [SessionLine]
    let checks: [CheckLine]

    // swiftlint:disable:next function_parameter_count
    static func build(profile: Profile, sessions all: [WorkoutSession], checks allChecks: [MorningCheck],
                      weighIns: [WeighIn], fights: [FightLoad], plan: [DayPlan],
                      averageReadiness: Int?, recentReadiness: [Int], days: Int = 28, now: Date = Date()) -> CoachReport {
        let from = now.addingTimeInterval(-Double(days) * 86_400)
        let units = profile.units
        let inPeriod = all.filter { $0.start >= from && $0.start <= now }
        let gym = inPeriod.filter { $0.sessionType != .zone2 }
        let bw = profile.bodyWeight

        // Facts
        var facts: [Fact] = []
        let weeks = Double(days) / 7
        facts.append(Fact(label: "Gym sessions", value: "\(gym.count) of ~\(Int((Double(profile.gymDays) * weeks).rounded())) planned"))
        let kb = fights.filter { $0.date >= from && $0.date <= now }
        facts.append(Fact(label: "Kickboxing", value: "\(kb.count) sessions (\(kb.filter(\.isSparring).count) sparring)"))
        var weight = units.text(BodyWeight.current(weighIns, now: now) ?? bw)
        if let r = BodyWeight.weeklyRate(weighIns, now: now) { weight += String(format: " (%+.1f %%/week)", r * 100) }
        facts.append(Fact(label: "Body weight", value: weight))
        facts.append(Fact(label: "Profile", value: "\(profile.age) y · \(profile.sex.name.lowercased()) · \(profile.experience.name.lowercased())"))
        if let r = averageReadiness { facts.append(Fact(label: "Readiness (7-day avg)", value: "\(r)/100")) }
        let loadDays = Load.days(sessions: all, fights: fights, profile: profile, now: now)
        if let last = loadDays.last {
            facts.append(Fact(label: "Fitness / fatigue / form", value: String(format: "%.0f / %.0f / %+.0f", last.fitness, last.fatigue, last.form)))
        }
        let acwr = Load.acuteChronic(loadDays)
        if let acwr { facts.append(Fact(label: "Acute : chronic load", value: String(format: "%.2f", acwr))) }
        if let f = profile.fightDate, f > now {
            facts.append(Fact(label: "Next fight", value: "\(f.formatted(date: .abbreviated, time: .omitted)) (\(Int(f.timeIntervalSince(now) / 86_400)) days)"))
        }
        let cut = WeightCut.status(profile: profile, weighIns: weighIns, now: now)
        if let cut {
            facts.append(Fact(label: "Weight cut", value: "\(units.text(cut.current)) → \(units.text(cut.target)), \(cut.headline.lowercased())"))
        }

        // Lifts: everything with a weight logged in the period, most-trained first.
        var counts: [String: Int] = [:]
        for s in gym { for set in s.workSets { counts[set.exerciseID, default: 0] += 1 } }
        let ids = counts.keys.filter { ExerciseLibrary.get($0).map { $0.unit == .reps && ($0.usesWeight || $0.isBodyweight) } ?? false }
            .sorted { (counts[$0] ?? 0, $1) > (counts[$1] ?? 0, $0) }
            .prefix(10)
        let lifts: [Lift] = ids.compactMap { id in
            guard let ex = ExerciseLibrary.get(id) else { return nil }
            let pts = Strength.history(all, exerciseID: id, bodyWeight: bw).filter { $0.date <= now }
            let period = pts.filter { $0.date >= from }
            guard let best = period.map(\.e1RM).max() else { return nil }
            let before = pts.last { $0.date < from }?.e1RM ?? period.first?.e1RM
            let change = before.flatMap { b -> Double? in
                let last = period.last?.e1RM ?? best
                return b > 0 && (pts.count > 1) ? (last - b) / b : nil
            }
            let top = gym.flatMap(\.workSets).filter { $0.exerciseID == id }
                .max { ($0.weight, $0.reps) < ($1.weight, $1.reps) }
            let bestSet = top.map { ex.usesWeight ? "\(units.text($0.weight)) × \($0.reps)" : "\($0.reps) reps" } ?? "–"
            let level = Strength.rating(exercise: ex, e1RM: best, profile: profile)?.level.name
            return Lift(name: ex.name, best: bestSet, e1RM: best, change: change, level: level)
        }

        // Hard sets per muscle, average per week over the period.
        let vol = Volume.hardSets(all, from: from, to: now)
        let volume = Muscle.allCases.compactMap { m -> VolumeLine? in
            let perWeek = (vol[m] ?? 0) / weeks
            guard perWeek > 0 || Muscle.ranked.contains(m) else { return nil }
            return VolumeLine(muscle: m.name, sets: (perWeek * 10).rounded() / 10, target: m.weeklySetTarget)
        }

        // Flags
        var flags: [String] = []
        let planned = Double(profile.gymDays) * weeks
        if planned > 0, Double(gym.count) < planned * 0.7 {
            flags.append("Missed sessions: \(gym.count) of ~\(Int(planned.rounded())) planned.")
        }
        for id in ids where Progression.isPlateaued(all, exerciseID: id, bodyWeight: bw, now: now) {
            if let ex = ExerciseLibrary.get(id) { flags.append("\(ex.name) has stalled for 3+ weeks.") }
        }
        for v in volume where Muscle.ranked.contains(where: { $0.name == v.muscle }) && v.sets < v.target.lowerBound * 0.7 {
            flags.append("\(v.muscle): \(Coach.fmt(v.sets)) hard sets a week, under the \(Int(v.target.lowerBound))–\(Int(v.target.upperBound)) range.")
        }
        if let acwr, acwr > 1.5 { flags.append(String(format: "Load spike: acute:chronic %.2f (above 1.5).", acwr)) }
        if let d = Coach.deloadSuggestion(profile: profile, sessions: all, recentReadiness: recentReadiness, now: now) {
            flags.append("Lighter week suggested: " + d)
        }
        if let cut, cut.tooFast { flags.append("Losing more than 1 % body weight a week.") }
        if let cut, cut.neededRate > 0.015 { flags.append(String(format: "Cut needs %.1f %% a week to make weight.", cut.neededRate * 100)) }
        let lowSleep = allChecks.filter { $0.date >= now.addingTimeInterval(-14 * 86_400) }.compactMap(\.sleepHours)
        if lowSleep.count >= 4, lowSleep.reduce(0, +) / Double(lowSleep.count) < 7 {
            flags.append(String(format: "Sleep averaging %.1f h over the last 2 weeks.", lowSleep.reduce(0, +) / Double(lowSleep.count)))
        }

        // The week as planned.
        let week = Weekday.ordered().compactMap { d -> String? in
            guard let day = plan.first(where: { $0.weekday == d }) else { return nil }
            var parts: [String] = []
            if let g = day.gym { parts.append(g.name + (day.lightLegs ? " (light)" : "")) }
            if day.zone2 { parts.append("Zone 2") }
            if let f = day.fight { parts.append("Kickboxing \(f.intensity.name.lowercased()), \(f.time.name.lowercased())") }
            return "\(Weekday.short(d)): " + (parts.isEmpty ? "Rest" : parts.joined(separator: " · "))
        }

        let sessionLines = inPeriod.sorted { $0.start > $1.start }.map {
            SessionLine(date: $0.start, name: $0.sessionType.name, minutes: Int($0.minutes.rounded()),
                        sets: $0.workSets.count, rpe: $0.rpe, averageHR: $0.averageHR)
        }
        let checkLines = allChecks.filter { $0.date >= now.addingTimeInterval(-14 * 86_400) && $0.date <= now }
            .sorted { $0.date > $1.date }
            .map { CheckLine(date: $0.date, sleep: $0.sleepHours, soreness: $0.soreness, restingHR: $0.restingHR, hrv: $0.hrv) }

        return CoachReport(athlete: profile.name.isEmpty ? "Athlete" : profile.name, from: from, to: now,
                           facts: facts, flags: flags, lifts: lifts, volume: volume, week: week,
                           sessions: sessionLines, checks: checkLines)
    }
}
