import Foundation

/// Today's call from the coach.
struct TodayAdvice: Hashable {
    var title: String
    var message: String
    var session: SessionType?
    var light: Bool = false
    var mode: SessionMode = .normal
    /// Shown as small chips under the message.
    var reasons: [String] = []
}

struct SessionReview: Hashable {
    var headline: String
    var lines: [String]
    var levelUps: [String]
    /// The new-best lines (also in `lines`), so a screen that shows bests per exercise can leave them out.
    var prs: [String] = []
}

struct WeeklyReview: Hashable {
    var lines: [String]
    var focus: String
}

enum Coach {
    // MARK: Helpers

    static func sessionsThisWeek(_ sessions: [WorkoutSession], now: Date) -> [WorkoutSession] {
        let start = Volume.weekStart(now)
        return sessions.filter { $0.start >= start && $0.start <= now }
    }

    static func daysUntilFight(_ profile: Profile, now: Date) -> Int? {
        guard let f = profile.fightDate else { return nil }
        let cal = Calendar.current
        let d = cal.dateComponents([.day], from: cal.startOfDay(for: now), to: cal.startOfDay(for: f)).day ?? 0
        return d >= 0 ? d : nil
    }

    /// Hours since the last hard session ended: hard kickboxing or sparring, or a hard gym session
    /// (`Load.isHard`). FIGHT counts the same sessions as hard.
    static func hoursSinceHard(sessions: [WorkoutSession], fights: [FightLoad], profile: Profile, now: Date) -> Double? {
        let hardFight = fights.filter { $0.isHard && $0.date <= now }.map { $0.date.addingTimeInterval($0.minutes * 60) }.max()
        let hardGym = sessions.filter { Load.isHard($0, profile: profile) && $0.end <= now }.map(\.end).max()
        guard let last = [hardFight, hardGym].compactMap({ $0 }).max() else { return nil }
        return now.timeIntervalSince(last) / 3600
    }

    // MARK: Today

    static func today(profile: Profile, plan: [DayPlan], sessions: [WorkoutSession], fights: [FightLoad],
                      readiness: Readiness, check: MorningCheck?, cut: CutStatus? = nil, now: Date = Date()) -> TodayAdvice {
        let cal = Calendar.current
        let wd = Weekday.of(now)
        guard plan.count == 7 else { return TodayAdvice(title: "Set up your week", message: "Finish setup to get a plan.") }
        let day = plan[wd - 1]
        let fightsByDay = profile.fightsByDay

        // Last 3 days before a fight: no lifting. Strength holds for weeks, and 3–4 days off
        // before competing lets fatigue clear (Pritchard 2015).
        if let d = daysUntilFight(profile, now: now), d <= 3 {
            return TodayAdvice(title: d == 0 ? "Fight day" : "Fight week",
                               message: d == 0 ? "Go win. LIFT will be here after." : "No lifting from here. Your strength is banked; stay sharp and rested.",
                               reasons: ["\(d) day\(d == 1 ? "" : "s") to the fight"])
        }

        let week = sessionsThisWeek(sessions, now: now)
        let doneTypes = Set(week.map(\.sessionType))
        if let todays = week.first(where: { cal.isDate($0.start, inSameDayAs: now) && !$0.sessionType.isExtra }) {
            return TodayAdvice(title: "Done for today",
                               message: "\(todays.sessionType.name) is in the book. Eat, sleep, and let it grow.",
                               reasons: ["\(week.filter { !$0.sessionType.isExtra }.count) of \(profile.gymDays) sessions this week"])
        }

        func legsAllowedToday() -> Bool { WeekPlanner.legPenalty(day: wd, fightsByDay) < 1000 }

        // Today's planned session, or catch up on one missed earlier this week.
        var candidate: SessionType? = nil
        var light = day.lightLegs
        var reasons: [String] = []
        if let g = day.gym, !doneTypes.contains(g) {
            candidate = g
        } else {
            let missed = plan.filter { Weekday.position($0.weekday) < Weekday.position(wd) }.compactMap(\.gym).filter { !doneTypes.contains($0) }
            if let m = missed.first(where: { !$0.hasLegs || legsAllowedToday() }) {
                candidate = m
                light = false
                reasons.append("Catch-up from earlier this week")
            }
        }

        // Sore legs or recent sparring: swap legs for an upper session if one is left.
        let hoursHard = hoursSinceHard(sessions: sessions, fights: fights, profile: profile, now: now)
        if let c = candidate, c.hasLegs, check?.legsSore == true || (hoursHard ?? 99) < 18 {
            let uppers = SessionType.rotation(gymDays: profile.gymDays).filter { !$0.hasLegs && !doneTypes.contains($0) }
            if let swap = uppers.first {
                candidate = swap
                reasons.append(check?.legsSore == true ? "Legs sore: swapped to upper" : "Hard session yesterday: legs moved")
            } else {
                light = true
                reasons.append("Legs kept light")
            }
        }

        var mode: SessionMode = .normal
        if let until = profile.deloadUntil, until > now { mode = .deload; reasons.append("Deload week") }
        else if let d = daysUntilFight(profile, now: now), d <= 14 {
            // Two-week taper: half the sets, same weights. Legs stay light in the final week.
            mode = .taper
            reasons.append("\(d) days to the fight")
            if d <= 7, candidate?.hasLegs == true { light = true }
        }
        // Making weight: keep the weights, don't chase reps; ease off if it's coming off too fast.
        let cutting = cut.map { !$0.onWeight } ?? false
        if let cut, cutting {
            reasons.append("Cut: " + cut.headline)
            if cut.tooFast, mode == .normal { mode = .easy }
        }

        if let c = candidate {
            switch readiness.verdict {
            case .recover:
                return TodayAdvice(title: "Recover today",
                                   message: "Your body's asking for a break. Rest, or 20 minutes of easy bike. \(c.name) moves to tomorrow.",
                                   session: .zone2, mode: .easy, reasons: reasons + ["Readiness \(readiness.score)"])
            case .easy:
                if mode == .normal { mode = .easy }
                return TodayAdvice(title: "Go easy: \(c.name)",
                                   message: "Same weights, one set less, stop 3 reps short of failure.",
                                   session: c, light: light, mode: mode, reasons: reasons + ["Readiness \(readiness.score)"])
            case .primed:
                if mode == .normal && !cutting { mode = .push }
                return TodayAdvice(title: c.name,
                                   message: mode == .push ? "You're primed. Chase the top of every rep range today." : c.focus,
                                   session: c, light: light, mode: mode, reasons: reasons + ["Readiness \(readiness.score)"])
            case .good:
                let fightNote = day.fight.map { " Kickboxing \($0.time == .morning ? "this morning" : "tonight"): keep 6 h between." } ?? ""
                return TodayAdvice(title: c.name, message: c.focus + "." + fightNote,
                                   session: c, light: light, mode: mode, reasons: reasons + [day.note])
            }
        }

        if day.zone2 {
            return TodayAdvice(title: "Zone 2 cardio", message: "20–40 minutes easy on the bike or rower. Builds your gas tank without eating into recovery.",
                               session: .zone2, mode: .normal, reasons: [day.note])
        }
        if let f = day.fight {
            return TodayAdvice(title: f.intensity == .sparring ? "Sparring day" : "Kickboxing day",
                               message: "Nothing in the gym today. Fuel up and bring it \(f.time == .morning ? "this morning" : "tonight").",
                               reasons: [f.intensity.name])
        }
        return TodayAdvice(title: "Rest day", message: "Rest is where the muscle gets built. Walk, stretch, sleep.", reasons: [])
    }

    // MARK: Deload

    /// Suggest a lighter week only when lifts slip and recovery is down (no morning checks: slipping lifts alone).
    static func deloadSuggestion(profile: Profile, sessions: [WorkoutSession], recentReadiness: [Int], now: Date = Date()) -> String? {
        // Reactive, not by the calendar: a planned deload every few weeks doesn't add strength
        // (Coleman 2024), so LIFT only suggests one when lifts slip and recovery is down.
        if let until = profile.deloadUntil, until > now.addingTimeInterval(-28 * 86_400) { return nil }
        let since = profile.deloadUntil ?? profile.createdAt
        let weeks = Set(sessions.filter { $0.start > since }.map { Volume.weekStart($0.start) }).count
        guard weeks >= 4 else { return nil }
        let main = ["bench", "row", "ohp", "rdl", "hip_thrust", "pull_up"]
        let slipping = main.filter { id in
            let pts = Strength.history(sessions, exerciseID: id, bodyWeight: profile.bodyWeight)
            guard pts.count >= 3 else { return false }
            let last = pts[pts.count - 1].e1RM
            let prevBest = pts.dropLast().suffix(4).map(\.e1RM).max() ?? last
            return last < prevBest * 0.97
        }
        let avg = recentReadiness.count < 3 ? nil : recentReadiness.reduce(0, +) / recentReadiness.count
        if slipping.count >= 2 && (avg.map { $0 < 55 } ?? true) {
            return "Two or more lifts are going backwards and recovery is down. A lighter week clears the fatigue."
        }
        if let avg, avg < 40 {
            return "Readiness has been low all week. A lighter week now beats grinding through it."
        }
        return nil
    }

    // MARK: Session review

    static func review(_ session: WorkoutSession, previous: [WorkoutSession], profile: Profile,
                       fights: [FightLoad], now: Date = Date()) -> SessionReview {
        var lines: [String] = []
        var levelUps: [String] = []
        var prs: [String] = []
        let bw = profile.bodyWeight

        for id in session.exerciseIDs {
            guard let ex = ExerciseLibrary.get(id), ex.unit == .reps,
                  let now1 = Strength.sessionBest(session, exerciseID: id, bodyWeight: bw) else { continue }
            let before = previous.compactMap { Strength.sessionBest($0, exerciseID: id, bodyWeight: bw) }.max()
            if let before, now1 > before * 1.005 {
                let pct = Int(((now1 / before) - 1) * 100)
                prs.append("\(ex.name) \(profile.units.number(before)) → \(profile.units.text(now1)) e1RM (+\(max(1, pct)) %)")
                if let a = Strength.rating(exercise: ex, e1RM: before, profile: profile),
                   let b = Strength.rating(exercise: ex, e1RM: now1, profile: profile), b.level > a.level {
                    levelUps.append("\(ex.name): \(b.level.name)")
                }
            }
        }
        lines += prs

        let week = Volume.hardSets(previous + [session], from: Volume.weekStart(now), to: Volume.weekStart(now).addingTimeInterval(7 * 86_400))
        let trained = Set(session.workSets.compactMap { ExerciseLibrary.get($0.exerciseID)?.primary }.flatMap { $0 })
        for m in Muscle.allCases where trained.contains(m) && m != .core && m != .neck {
            let n = week[m] ?? 0
            let t = m.weeklySetTarget
            let status = n < t.lowerBound ? "target \(Int(t.lowerBound))–\(Int(t.upperBound))" : (n > t.upperBound ? "above target, enough" : "on target")
            lines.append("\(m.name): \(fmt(n)) hard sets this week (\(status))")
        }

        // Recovery between sets vs your recent sessions.
        if let drop = hrDrop(session) {
            let past = previous.sorted { $0.start > $1.start }.prefix(5).compactMap(hrDrop)
            if past.count >= 3 {
                let avg = past.reduce(0, +) / Double(past.count)
                if drop < avg * 0.85 {
                    lines.append("Heart rate came down \(Int((1 - drop / avg) * 100)) % slower between sets than usual: you're carrying fatigue.")
                } else if drop > avg * 1.1 {
                    lines.append("Heart rate recovered faster between sets than usual. Fitness is coming up.")
                }
            }
        }

        let fightsByDay = profile.fightsByDay
        if let h = WeekPlanner.hoursUntilSparring(after: Weekday.of(now), fightsByDay), h > 0, h <= 48 {
            lines.append("Sparring in about \(h) h. Eat well and get to bed early.")
        }

        let headline: String
        if !levelUps.isEmpty { headline = "Level up!" }
        else if prs.count >= 2 { headline = "New bests on \(prs.count) lifts." }
        else if prs.count == 1 { headline = "New best. Good session." }
        else { headline = "Session logged. Every rep counts." }
        return SessionReview(headline: headline, lines: lines, levelUps: levelUps, prs: prs)
    }

    /// Average heart-rate drop in the first minute of rest.
    static func hrDrop(_ s: WorkoutSession) -> Double? {
        let drops = s.sets.compactMap { set -> Double? in
            guard let a = set.endHR, let b = set.recoveryHR, a > b else { return nil }
            return Double(a - b)
        }
        return drops.count >= 3 ? drops.reduce(0, +) / Double(drops.count) : nil
    }

    // MARK: Weekly review

    static func weekly(profile: Profile, sessions: [WorkoutSession], loadDays: [Load.Day], now: Date = Date()) -> WeeklyReview {
        var lines: [String] = []
        let week = sessionsThisWeek(sessions, now: now).filter { !$0.sessionType.isExtra }
        lines.append("\(week.count) of \(profile.gymDays) gym sessions this week.")

        let weekAgo = now.addingTimeInterval(-7 * 86_400)
        let older = sessions.filter { $0.start < weekAgo }
        var gains: [String] = []
        for ex in ExerciseLibrary.rankedLifts {
            guard let nowBest = Strength.currentBest(sessions, exerciseID: ex.id, bodyWeight: profile.bodyWeight, now: now, days: 7),
                  let before = Strength.currentBest(older, exerciseID: ex.id, bodyWeight: profile.bodyWeight, now: weekAgo) else { continue }
            if nowBest > before * 1.005 { gains.append("\(ex.name) +\(profile.units.text(nowBest - before))") }
        }
        if !gains.isEmpty { lines.append("Stronger: " + gains.joined(separator: ", ") + ".") }

        let vol = Volume.thisWeek(sessions, now: now)
        let rotation = SessionType.rotation(gymDays: profile.gymDays)
        let planned = Set(rotation.flatMap { Templates.build($0, profile: profile) }.compactMap(\.exercise).flatMap(\.primary))
        let lagging = Muscle.allCases.filter { planned.contains($0) && (vol[$0] ?? 0) < $0.weeklySetTarget.lowerBound }

        var focus = "Keep stacking sessions. Consistency beats everything."
        let acwr = Load.acuteChronic(loadDays)
        let mono = Load.monotony(loadDays)
        let ratings = Strength.ratings(sessions, profile: profile, now: now)
        let parts = Strength.bodyParts(ratings).filter { $0.score != nil }
        let plateaued = ExerciseLibrary.rankedLifts.first {
            Progression.isPlateaued(sessions, exerciseID: $0.id, bodyWeight: profile.bodyWeight, now: now)
        }

        if let acwr, acwr > 1.5 {
            lines.append("Load jumped: this week is \(Int(acwr * 100)) % of your usual.")
            focus = "Lighten the next 3 days. Big jumps in load are when injuries happen."
        } else if let mono, mono > 2 {
            lines.append("Every day has been about as hard as the last.")
            focus = "Make easy days easier and hard days harder."
        } else if let p = plateaued {
            focus = "\(p.name) has stalled for 3 weeks. Switch to 8–12 reps for a month, or swap in a variation."
        } else if let top = parts.max(by: { ($0.score ?? 0) < ($1.score ?? 0) }),
                  let low = parts.min(by: { ($0.score ?? 0) < ($1.score ?? 0) }),
                  (top.score ?? 0) - (low.score ?? 0) >= 20 {
            focus = "\(low.muscle.name) is a level behind \(top.muscle.name.lowercased()). Do its exercises first while you're fresh."
        } else if let m = lagging.first {
            focus = "\(m.name) got \(fmt(vol[m] ?? 0)) hard sets (aim for \(Int(m.weeklySetTarget.lowerBound))+). Finish every planned set."
        }
        if !lagging.isEmpty && week.count >= profile.gymDays {
            lines.append("Short on volume: " + lagging.map(\.name).joined(separator: ", ") + ".")
        }
        return WeeklyReview(lines: lines, focus: focus)
    }

    static func fmt(_ x: Double) -> String {
        x.rounded() == x ? String(Int(x)) : String(format: "%.1f", x)
    }
}
