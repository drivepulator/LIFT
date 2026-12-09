import Foundation

enum SessionType: String, Codable, CaseIterable, Identifiable {
    case upperA, upperB, lower, lowerB, fullA, fullB, arms, zone2

    var id: String { rawValue }

    var name: String {
        switch self {
        case .upperA: return "Upper A"
        case .upperB: return "Upper B"
        case .lower: return "Posterior chain + plyos"
        case .lowerB: return "Single-leg + jumps"
        case .fullA: return "Full body A"
        case .fullB: return "Full body B"
        case .arms: return "Arms, shoulders & neck"
        case .zone2: return "Zone 2 cardio"
        }
    }

    var focus: String {
        switch self {
        case .upperA: return "Chest and back, bench focus"
        case .upperB: return "Shoulders and back, press and pull-up focus"
        case .lower: return "Jumps, hinges, glutes and hamstrings"
        case .lowerB: return "Short and light: split squats, jumps, hamstrings"
        case .fullA: return "Bench, row, hinge"
        case .fullB: return "Press, pull-up, single-leg, jumps"
        case .arms: return "Pump work, no legs"
        case .zone2: return "Easy aerobic base"
        }
    }

    var symbol: String {
        switch self {
        case .upperA, .upperB: return "figure.strengthtraining.traditional"
        case .lower, .lowerB: return "figure.strengthtraining.functional"
        case .fullA, .fullB: return "dumbbell.fill"
        case .arms: return "figure.arms.open"
        case .zone2: return "figure.indoor.cycle"
        }
    }

    /// Hard on the legs: kept away from sparring.
    var hasLegs: Bool { [.lower, .lowerB, .fullA, .fullB].contains(self) }

    /// Optional sessions on top of the plan: they never count toward the week's gym days.
    var isExtra: Bool { self == .arms || self == .zone2 }

    /// Everything you can start: the plan's rotation, then the extras.
    static func menu(gymDays: Int) -> [SessionType] { rotation(gymDays: gymDays) + [.arms, .zone2] }

    static func rotation(gymDays: Int) -> [SessionType] {
        switch gymDays {
        case ...2: return [.fullA, .fullB]
        case 3: return [.upperA, .lower, .upperB]
        // Four days: legs twice. The second leg day is short and light so kicks and sparring don't pay for it.
        default: return [.upperA, .lower, .upperB, .lowerB]
        }
    }
}

struct DayPlan: Identifiable, Hashable {
    let weekday: Int
    let fight: FightSession?
    let gym: SessionType?
    let gymTime: TimeOfDay?
    /// Legs had to go close to sparring: lighter version.
    let lightLegs: Bool
    let zone2: Bool
    let note: String

    var id: Int { weekday }
    var isRest: Bool { fight == nil && gym == nil && !zone2 }
}

enum Weekday {
    static let short = ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"]
    static let long = ["Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday"]

    static func short(_ d: Int) -> String { short[(d - 1 + 7) % 7] }
    static func long(_ d: Int) -> String { long[(d - 1 + 7) % 7] }

    /// 1 = Monday … 7 = Sunday.
    static func of(_ date: Date, calendar: Calendar = .current) -> Int {
        let w = calendar.component(.weekday, from: date) // 1 = Sunday
        return w == 1 ? 7 : w - 1
    }

    static func wrap(_ d: Int) -> Int { ((d - 1) % 7 + 7) % 7 + 1 }

    /// The day this phone's week starts on (1 = Monday … 7 = Sunday). Follows the region and the
    /// calendar settings, so US phones start on Sunday and most of Europe on Monday.
    static func first(calendar: Calendar = .current) -> Int {
        calendar.firstWeekday == 1 ? 7 : calendar.firstWeekday - 1
    }

    /// The seven days (1 = Monday … 7 = Sunday) in the order this phone shows a week.
    static func ordered(calendar: Calendar = .current) -> [Int] {
        let f = first(calendar: calendar)
        return (0..<7).map { wrap(f + $0) }
    }

    /// Where a day falls in this phone's week: 0 for the first day … 6 for the last.
    static func position(_ d: Int, calendar: Calendar = .current) -> Int {
        ((d - first(calendar: calendar)) % 7 + 7) % 7
    }
}

enum WeekPlanner {
    /// Builds the weekly template around the kickboxing schedule.
    ///
    /// Rules (see docs/PLAN.md §6): no leg work within 48 h before or on a sparring day,
    /// gym on fight days where possible so rest days stay rest days, the two upper
    /// sessions at least 48 h apart, at least one full rest day, zone 2 on easy days.
    static func plan(_ profile: Profile) -> [DayPlan] {
        let sessions = SessionType.rotation(gymDays: profile.gymDays)
        let fights = profile.fightsByDay

        var best: [Int] = []
        var bestScore = Double.infinity
        var assignment: [Int] = []
        var used = Set<Int>()

        func search() {
            if assignment.count == sessions.count {
                let s = score(sessions, assignment, fights)
                if s < bestScore { bestScore = s; best = assignment }
                return
            }
            for d in 1...7 where !used.contains(d) {
                assignment.append(d); used.insert(d)
                search()
                assignment.removeLast(); used.remove(d)
            }
        }
        search()

        var gymByDay: [Int: SessionType] = [:]
        for (i, d) in best.enumerated() { gymByDay[d] = sessions[i] }

        let zone2Days = pickZone2Days(count: profile.fightSessions.count >= 3 ? 1 : 2, gymByDay: gymByDay, fights: fights)

        return (1...7).map { d in
            let fight = fights[d]
            let gym = gymByDay[d]
            let light = gym.map { $0.hasLegs && legPenalty(day: d, fights) >= 1000 } ?? false
            let time: TimeOfDay? = gym == nil ? nil : fight.map { f -> TimeOfDay in f.time == .morning ? TimeOfDay.evening : TimeOfDay.morning }
            return DayPlan(weekday: d, fight: fight, gym: gym, gymTime: time, lightLegs: light,
                           zone2: zone2Days.contains(d), note: note(day: d, gym: gym, fight: fight, fights: fights, light: light))
        }
    }

    // MARK: Scoring

    static func hoursUntilSparring(after day: Int, _ fights: [Int: FightSession]) -> Int? {
        for k in 0...6 {
            if let f = fights[Weekday.wrap(day + k)], f.intensity == .sparring { return k * 24 }
        }
        return nil
    }

    /// Penalty for leg work on a day: 1000+ means it breaks the 48 h rule.
    static func legPenalty(day: Int, _ fights: [Int: FightSession]) -> Double {
        var p = 0.0
        if fights[day]?.intensity == .sparring { p += 1000 }
        for k in 1...2 where fights[Weekday.wrap(day + k)]?.intensity == .sparring { p += 1000 }
        if fights[Weekday.wrap(day + 1)]?.intensity == .hard { p += 40 }
        if fights[Weekday.wrap(day - 1)]?.intensity == .sparring { p += 15 }
        return p
    }

    private static func circularGap(_ a: Int, _ b: Int) -> Int {
        let d = abs(a - b)
        return min(d, 7 - d)
    }

    static func score(_ sessions: [SessionType], _ days: [Int], _ fights: [Int: FightSession]) -> Double {
        var s = 0.0
        for (type, d) in zip(sessions, days) {
            if type.hasLegs { s += legPenalty(day: d, fights) }
            switch fights[d]?.intensity {
            case .sparring?: s += 60
            case .hard?: s -= 8
            case .technique?: s -= 12
            case nil: break
            }
        }

        // Same muscles at least 48 h apart, and spread out.
        let pairs: [(SessionType, SessionType)] = [(.upperA, .upperB), (.fullA, .fullB), (.lower, .lowerB), (.upperB, .arms), (.upperA, .arms)]
        for (a, b) in pairs {
            guard let ia = sessions.firstIndex(of: a), let ib = sessions.firstIndex(of: b) else { continue }
            let gap = circularGap(days[ia], days[ib])
            if gap < 2 { s += 200 }
            s -= Double(gap) * 2
        }

        let busy = Set(days).union(fights.keys)
        let restDays = (1...7).filter { !busy.contains($0) }.count
        if restDays == 0 { s += 50 }

        // Long runs of training days without a break.
        var longest = 0, run = 0
        for d in 1...14 {
            if busy.contains(Weekday.wrap(d)) { run += 1; longest = max(longest, run) } else { run = 0 }
        }
        if longest >= 4 { s += Double(longest - 3) * 30 }
        return s
    }

    private static func zone2Cost(day d: Int, gymByDay: [Int: SessionType], fights: [Int: FightSession], restDays: [Int]) -> Double {
        var c: Double = 0
        if let f = fights[d] {
            switch f.intensity {
            case .sparring: c = 100
            case .hard: c = 30
            case .technique: c = 12
            }
        } else if gymByDay[d] == nil {
            c = 5
        }
        if gymByDay[d]?.hasLegs == true { c += 3 }
        if restDays.count == 1 && restDays[0] == d { c += 100 }
        return c
    }

    private static func pickZone2Days(count: Int, gymByDay: [Int: SessionType], fights: [Int: FightSession]) -> Set<Int> {
        let busy: Set<Int> = Set(gymByDay.keys).union(fights.keys)
        let restDays: [Int] = (1...7).filter { !busy.contains($0) }
        var costs: [(day: Int, cost: Double)] = []
        for d in 1...7 {
            costs.append((day: d, cost: zone2Cost(day: d, gymByDay: gymByDay, fights: fights, restDays: restDays)))
        }
        costs.sort { a, b in a.cost == b.cost ? a.day < b.day : a.cost < b.cost }
        var picked: [Int] = []
        for item in costs where item.cost < 100 && picked.count < count {
            let farEnough = picked.allSatisfy { circularGap($0, item.day) >= 2 }
            if farEnough { picked.append(item.day) }
        }
        return Set(picked)
    }

    private static func note(day: Int, gym: SessionType?, fight: FightSession?, fights: [Int: FightSession], light: Bool) -> String {
        if fight?.intensity == .sparring && gym == nil { return "Sparring day. Nothing else." }
        if let gym, gym.hasLegs {
            if light { return "Sparring is close, so legs stay light today." }
            if let h = hoursUntilSparring(after: day, fights), h > 0 { return "Legs \(h) h before sparring." }
            return "Leg day."
        }
        if let gym, let fight {
            return "\(gym.name) \(fight.time == .morning ? "in the evening" : "in the morning"), 6+ h from kickboxing."
        }
        if gym != nil { return "Lifting day." }
        if fight != nil { return "Kickboxing." }
        return "Rest."
    }
}

// MARK: - Session templates

struct PlannedExercise: Identifiable, Hashable, Codable {
    var exerciseID: String
    var sets: Int
    /// Other exercises that fit the same slot (for swapping).
    var alternatives: [String]
    /// Same number on two exercises: done as a superset, alternating sets and sharing the rest.
    var superset: Int? = nil
    var id: String { exerciseID }

    var exercise: Exercise? { ExerciseLibrary.get(exerciseID) }
}

/// How the coach wants today's session run.
enum SessionMode: String, Codable {
    case normal, push, easy, deload, taper

    var label: String {
        switch self {
        case .normal: return "As planned"
        case .push: return "Push it"
        case .easy: return "Go easy"
        case .deload: return "Deload week"
        case .taper: return "Fight taper"
        }
    }

    /// Target reps in reserve for working sets.
    var targetRIR: Int {
        switch self {
        case .push: return 1
        case .normal: return 2
        case .easy, .deload, .taper: return 3
        }
    }
}

enum Templates {
    private struct Slot {
        let options: [String]
        let sets: Int
    }

    private static func slots(_ type: SessionType, light: Bool, squat: Bool) -> [Slot] {
        let bench = ["bench", "db_bench", "push_up"]
        let row = ["row", "db_row", "band_row"]
        let vertPull = ["pull_up", "lat_pulldown", "band_row"]
        let incline = ["db_incline", "incline_bench", "db_bench", "push_up"]
        let press = ["ohp", "db_ohp", "pike_push_up"]
        let hinge = ["rdl", "db_rdl", "sl_hip_thrust"]
        let thrust = ["hip_thrust", "sl_hip_thrust", "back_extension"]
        let single = ["split_squat", "goblet_squat"]
        let hams = ["nordic", "leg_curl"]
        let core = ["pallof", "hanging_leg_raise", "plank"]
        let raise = ["lateral_raise", "band_pull_apart"]
        let curl = ["curl", "band_curl"]
        let triceps = ["dips", "pushdown", "skull_crusher", "push_up"]
        let rear = ["face_pull", "band_pull_apart"]

        switch type {
        case .upperA:
            return [Slot(options: bench, sets: 3), Slot(options: row, sets: 3), Slot(options: incline, sets: 2),
                    Slot(options: vertPull, sets: 3), Slot(options: raise, sets: 2), Slot(options: curl, sets: 2),
                    Slot(options: ["pushdown", "skull_crusher", "dips"], sets: 2)]
        case .upperB:
            return [Slot(options: press, sets: 3), Slot(options: vertPull, sets: 3), Slot(options: ["incline_bench"] + incline, sets: 3),
                    Slot(options: ["cable_row", "db_row", "row", "band_row"], sets: 3), Slot(options: triceps, sets: 2),
                    Slot(options: rear, sets: 2), Slot(options: ["neck_flexion"], sets: 2), Slot(options: ["neck_extension"], sets: 2)]
        case .lower:
            if light {
                return [Slot(options: hinge, sets: 2), Slot(options: thrust, sets: 2), Slot(options: core, sets: 2)]
            }
            var s = [Slot(options: ["box_jump", "squat_jump"], sets: -1), Slot(options: ["broad_jump"], sets: -1),
                     Slot(options: ["lateral_bound"], sets: -1)]
            // Opt-in: two light sets of front squat, so quads get a level without beating up the legs.
            if squat { s.append(Slot(options: ["front_squat", "squat", "goblet_squat"], sets: 2)) }
            s += [Slot(options: hinge, sets: 3), Slot(options: thrust, sets: 3), Slot(options: single, sets: squat ? 1 : 2),
                  Slot(options: hams, sets: 2), Slot(options: core, sets: 2)]
            return s
        case .lowerB:
            if light { return [Slot(options: single, sets: 2), Slot(options: hams, sets: 2), Slot(options: core, sets: 2)] }
            var s = [Slot(options: ["squat_jump", "box_jump"], sets: -2), Slot(options: ["lateral_bound", "broad_jump"], sets: -2)]
            if squat { s.append(Slot(options: ["front_squat", "goblet_squat", "squat"], sets: 2)) }
            s += [Slot(options: single, sets: 2), Slot(options: ["leg_curl", "nordic"], sets: 2),
                  Slot(options: ["sl_hip_thrust", "hip_thrust", "back_extension"], sets: 2), Slot(options: core, sets: 2)]
            return s
        case .fullA:
            return [Slot(options: bench, sets: 3), Slot(options: row, sets: 3), Slot(options: hinge, sets: light ? 2 : 3),
                    Slot(options: thrust, sets: 2), Slot(options: raise, sets: 2), Slot(options: core, sets: 2)]
        case .fullB:
            var s: [Slot] = light ? [] : [Slot(options: ["box_jump", "squat_jump"], sets: -2), Slot(options: ["broad_jump"], sets: -2)]
            s += [Slot(options: press, sets: 3), Slot(options: vertPull, sets: 3)]
            if !light && squat { s.append(Slot(options: ["front_squat", "squat", "goblet_squat"], sets: 2)) }
            if !light { s += [Slot(options: single, sets: 2), Slot(options: hams, sets: 2)] }
            s += [Slot(options: curl, sets: 2), Slot(options: ["neck_flexion"], sets: 2)]
            return s
        case .arms:
            return [Slot(options: curl, sets: 3), Slot(options: triceps, sets: 3), Slot(options: raise, sets: 3),
                    Slot(options: rear, sets: 2), Slot(options: ["neck_flexion"], sets: 2), Slot(options: ["neck_extension"], sets: 2),
                    Slot(options: ["hanging_leg_raise", "plank"], sets: 2)]
        case .zone2:
            return [Slot(options: ["zone2_bike", "zone2_walk"], sets: 1)]
        }
    }

    /// The exercises for a session, matched to the user's equipment and adjusted for the coach's mode.
    /// Plyo slots use negative set counts: −1 = a full share of the session's foot contacts, −2 = half.
    static func build(_ type: SessionType, profile: Profile, light: Bool = false, mode: SessionMode = .normal) -> [PlannedExercise] {
        let gear = profile.gear
        var used = Set<String>()
        var out: [PlannedExercise] = []
        let all = slots(type, light: light, squat: profile.includeSquat)
        let plyoSlots = all.filter { $0.sets < 0 }.count

        for slot in all {
            let available = slot.options.filter { ExerciseLibrary.get($0)?.isAvailable(with: gear) == true }
            guard var pick = available.first(where: { !used.contains($0) }) else { continue }
            // Your swap for this slot sticks until you swap back.
            if let mine = profile.swaps[pick], available.contains(mine), !used.contains(mine) { pick = mine }
            guard let ex = ExerciseLibrary.get(pick) else { continue }
            if ex.kind == .plyo && (mode == .easy || mode == .deload) { continue }
            used.insert(pick)

            var sets = slot.sets
            if sets < 0 {
                // A taper keeps a little explosive work (half the contacts) so power doesn't fade.
                let share = Double(profile.experience.plyoContacts) / Double(max(plyoSlots, 1)) / (sets == -2 ? 2 : 1)
                    * (mode == .taper ? 0.5 : 1)
                sets = max(1, Int((share / Double(ex.repRange.lowerBound)).rounded()))
            } else {
                switch mode {
                case .normal, .push: break
                case .easy: sets = max(1, sets - 1)
                case .deload: sets = max(1, Int((Double(sets) * 0.6).rounded()))
                // Taper: about half the volume, same weights (Bosquet 2007: −41–60 % volume, keep intensity).
                case .taper: sets = max(1, Int((Double(sets) * 0.5).rounded()))
                }
            }
            out.append(PlannedExercise(exerciseID: pick, sets: sets, alternatives: available.filter { $0 != pick }))
        }
        return out
    }
}

extension Templates {
    /// Ranked body parts the week's plan trains with a lift that has strength standards.
    static func rankedMuscles(plan: [DayPlan], profile: Profile) -> Set<Muscle> {
        var out: Set<Muscle> = []
        for day in plan {
            guard let type = day.gym else { continue }
            for item in build(type, profile: profile, light: day.lightLegs) {
                guard let ex = item.exercise, ex.standard != nil else { continue }
                out.formUnion(ex.primary)
                if ex.secondary.contains(.arms) { out.insert(.arms) }
            }
        }
        return out
    }
}

extension Volume {
    /// Hard sets still to come this week: plan days after today, plus today if it hasn't been trained.
    static func plannedRemaining(plan: [DayPlan], profile: Profile, sessions: [WorkoutSession],
                                 now: Date = Date(), calendar: Calendar = .current) -> [Muscle: Double] {
        let today = Weekday.of(now, calendar: calendar)
        let trainedToday = sessions.contains { calendar.isDate($0.start, inSameDayAs: now) }
        var out: [Muscle: Double] = [:]
        for day in plan {
            let pos = Weekday.position(day.weekday, calendar: calendar)
            let todayPos = Weekday.position(today, calendar: calendar)
            guard let type = day.gym, pos > todayPos || (pos == todayPos && !trainedToday) else { continue }
            for item in Templates.build(type, profile: profile, light: day.lightLegs) where item.sets > 0 {
                guard let ex = item.exercise, ex.kind != .plyo, ex.kind != .cardio else { continue }
                for m in ex.primary { out[m, default: 0] += Double(item.sets) }
                for m in ex.secondary { out[m, default: 0] += Double(item.sets) * 0.5 }
            }
        }
        return out
    }
}
