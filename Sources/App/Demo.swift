import SwiftUI

/// Screenshot mode. Launch with `-screen <name>[:<anchor>]` in a DEBUG build to open
/// a screen filled with six weeks of sample training. Does nothing in release builds.
enum Demo {
    static let raw: String? = {
        #if DEBUG
        let args = ProcessInfo.processInfo.arguments
        guard let i = args.firstIndex(of: "-screen"), i + 1 < args.count else { return nil }
        return args[i + 1]
        #else
        return nil
        #endif
    }()

    static var isActive: Bool { raw != nil }
    /// "progress:volume" → "progress"
    static var screen: String? { raw.map { String($0.split(separator: ":").first ?? "") } }
    /// "progress:volume" → "volume"
    static var anchor: String? {
        guard let r = raw, let i = r.firstIndex(of: ":") else { return nil }
        return String(r[r.index(after: i)...])
    }

    static func at(_ s: String) -> Bool { screen == s }

    static var onboardingStep: Int? {
        guard let s = screen, s.hasPrefix("onboarding") else { return nil }
        return Int(anchor ?? "0")
    }

    // MARK: Sample athlete

    static func profile(createdAt: Date) -> Profile {
        var p = Profile()
        p.sex = .male
        p.bodyWeight = 90
        p.age = 27
        p.experience = .beginner
        p.fightSessions = [
            FightSession(weekday: 1, time: .evening, intensity: .hard),
            FightSession(weekday: 3, time: .evening, intensity: .technique),
            FightSession(weekday: 5, time: .evening, intensity: .sparring)
        ]
        p.gymDays = 3
        p.setup = .fullGym
        p.restingHR = 56
        p.maxHR = Profile.estimatedMaxHR(age: 27)
        p.seedWeights = ["bench": 50, "row": 45, "rdl": 70, "ohp": 32.5]
        // `-lb` shows the same athlete in pounds.
        if ProcessInfo.processInfo.arguments.contains("-lb") { p.units = .lb }
        p.createdAt = createdAt
        return p
    }

    /// Fills the store with six weeks of training that follows the app's own plan and progression.
    @MainActor static func seed(_ store: Store) {
        guard !store.isSetUp, let screen, !screen.hasPrefix("onboarding") else { return }
        let cal = Calendar.current
        let weekStart = Volume.weekStart(Date())
        let start = cal.date(byAdding: .weekOfYear, value: -6, to: weekStart) ?? weekStart
        let p = profile(createdAt: start)
        store.saveProfile(p)

        var rng = SeededRandom(seed: 42)
        var sessions: [WorkoutSession] = []
        for week in 0..<6 {
            for day in store.plan where day.gym != nil {
                guard let type = day.gym,
                      let date = cal.date(byAdding: .day, value: week * 7 + Weekday.position(day.weekday), to: start),
                      let begin = cal.date(bySettingHour: day.gymTime == .evening ? 18 : 7, minute: 30, second: 0, of: date)
                else { continue }
                let s = session(type, begin: begin, profile: p, history: sessions, light: day.lightLegs, rng: &rng)
                sessions.append(s)
                store.add(s)
            }
        }

        for i in stride(from: 14, through: 0, by: -1) {
            guard let d = cal.date(byAdding: .day, value: -i, to: Date()) else { continue }
            var c = MorningCheck()
            c.date = cal.date(bySettingHour: 7, minute: 0, second: 0, of: d) ?? d
            c.sleepHours = i == 0 ? 7.5 : [6.5, 7, 7.5, 8, 7][i % 5]
            c.soreness = i == 0 ? 2 : [2, 3, 2, 1, 2][i % 5]
            c.restingHR = i == 0 ? 54 : 55 + i % 4
            c.hrv = i == 0 ? 74 : 62 + Double((i * 7) % 11)
            store.saveCheck(c)
        }
    }

    private static func session(_ type: SessionType, begin: Date, profile: Profile, history: [WorkoutSession],
                                light: Bool, rng: inout SeededRandom) -> WorkoutSession {
        var t = begin
        var sets: [LoggedSet] = []
        var hr: [HRSample] = []
        func beat(_ bpm: Int) { hr.append(HRSample(t: t.timeIntervalSince(begin), bpm: bpm)) }

        for item in Templates.build(type, profile: profile, light: light) {
            guard let ex = item.exercise else { continue }
            let target = Progression.target(for: ex, sessions: history, profile: profile)
            for n in 0..<item.sets {
                // A good day: usually beat the target by a rep or two, never past the top of the range.
                let bonus = ex.unit == .reps ? rng.int(0...2) : 0
                let reps = min(ex.repRange.upperBound, target.reps + bonus)
                let peak = ex.kind == .plyo ? 150 : (ex.kind == .compound ? 142 : 128) + rng.int(0...10)
                for _ in 0..<8 { t += 5; beat(min(peak, 100 + Int(t.timeIntervalSince(begin)) % 40 + n * 6)) }
                beat(peak)
                var set = LoggedSet(exerciseID: ex.id, weight: target.weight, reps: reps, completedAt: t)
                set.endHR = peak
                set.recoveryHR = peak - 24 - rng.int(0...8)
                if n == item.sets - 1 && ex.unit == .reps {
                    let rir = reps >= ex.repRange.upperBound ? 2 : 1
                    for j in sets.indices where sets[j].exerciseID == ex.id { sets[j].rir = rir }
                    set.rir = rir
                }
                sets.append(set)
                let rest = max(45, ex.restSeconds)
                var r = 0
                while r < rest { t += 5; r += 5; beat(max(96, peak - r / 3)) }
            }
        }
        return WorkoutSession(start: begin, end: t, sessionType: type, sets: sets, hr: hr, rpe: Double(rng.int(6...8)))
    }

    /// Drives a live workout to the state a screenshot needs.
    @MainActor static func prepare(_ w: LiveWorkout) {
        func finishCurrentExercise() {
            let i = w.index
            while w.items.indices.contains(i) && !w.items[i].isComplete { w.doneSet() }
        }
        switch anchor {
        case "warmup": return
        case "ready": w.finishWarmup(skipAll: false); return
        default: break
        }
        w.finishWarmup(skipAll: false)
        w.beginLifting()
        switch anchor {
        case "rest":
            while w.current?.inWarmup == true { w.doneSet() }
            w.doneSet()
        case "effort":
            finishCurrentExercise()
        case "list":
            finishCurrentExercise()
            if let i = w.effortPrompt { w.setEffort(2, for: i) }
            w.doneSet()
            w.skipRest()
        case "finish":
            while !w.allDone {
                w.doneSet()
                if let i = w.effortPrompt { w.setEffort(2, for: i) }
            }
        default:
            while w.current?.inWarmup == true { w.doneSet() }
            w.doneSet()
            w.skipRest()
        }
    }
}

/// Deterministic random numbers so every screenshot run looks the same.
struct SeededRandom {
    private var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        return state >> 33
    }
    mutating func int(_ r: ClosedRange<Int>) -> Int {
        r.lowerBound + Int(next() % UInt64(r.count))
    }
}

extension View {
    /// In screenshot mode, scrolls to the section whose `.id` matches the anchor.
    func demoScroll() -> some View {
        ScrollViewReader { proxy in
            self.task {
                guard let a = Demo.anchor else { return }
                try? await Task.sleep(for: .milliseconds(500))
                proxy.scrollTo(a, anchor: .top)
            }
        }
    }
}
