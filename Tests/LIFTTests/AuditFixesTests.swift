import XCTest

/// The fixes from the LIFT/FIGHT code review: one readiness model, one "hard session" rule,
/// shared weigh-ins and the optional arms day.
final class AuditFixesTests: XCTestCase {
    private let day: TimeInterval = 86_400

    private func check(daysAgo: Double, hrv: Double, now: Date) -> MorningCheck {
        var c = MorningCheck()
        c.date = now.addingTimeInterval(-daysAgo * day)
        c.hrv = hrv
        c.hrvMethod = "rmssd"
        return c
    }

    // Same cases as FIGHT's testHRVReadinessUsesWeeklyTrendAndIgnoresSmallWobbles.
    func testHRVUsesTheSameWeeklyRuleAsFight() {
        let now = Date()
        let normal = (8..<50).map { check(daysAgo: Double($0), hrv: $0 % 2 == 0 ? 60 : 80, now: now) }
        let wobble = (1..<7).map { check(daysAgo: Double($0), hrv: 70, now: now) } + normal
        XCTAssertEqual(Readiness.hrvSignal(today: check(daysAgo: 0, hrv: 68, now: now), history: wobble) ?? 99, 0,
                       accuracy: 0.001, "inside the normal range = no signal")
        let tired = (1..<7).map { check(daysAgo: Double($0), hrv: 45, now: now) } + normal
        XCTAssertLessThan(Readiness.hrvSignal(today: check(daysAgo: 0, hrv: 40, now: now), history: tired) ?? 0, -1)
    }

    func testReadinessWeightsMatchFight() {
        // FIGHT: form 30, HRV 25, resting HR 15, sleep + soreness 15, hours since hard 15.
        // Perfect form and recovery, worst sleep and soreness: 15 of 60 points lost.
        let r = Readiness.compute(form: 10, check: MorningCheck(sleepHours: 4, soreness: 5), history: [], hoursSinceHard: 48)
        XCTAssertEqual(r.score, 75)
        // Only sleep known: it carries the whole 15 %.
        let sleepOnly = Readiness.compute(form: nil, check: MorningCheck(sleepHours: 8), history: [], hoursSinceHard: nil)
        XCTAssertEqual(sleepOnly.score, 100)
    }

    // MARK: Hard sessions and FIGHT's loads

    func testHardGymSessionRule() {
        let p = Profile()
        let start = Date().addingTimeInterval(-3 * 3600)
        var s = WorkoutSession(start: start, end: start.addingTimeInterval(3600), sessionType: .upperA, sets: [])
        s.rpe = 8
        XCTAssertTrue(Load.isHard(s, profile: p))
        s.rpe = 6
        XCTAssertFalse(Load.isHard(s, profile: p))
        XCTAssertEqual(FamilyLink.entry(profile: p, sessions: [s], check: nil, readiness: nil).sessions.first?.hard, false)
    }

    func testFightsOwnLoadAndHardFlagAreUsedAsSent() {
        let p = Profile()
        let f = FightLoad(date: Date(), minutes: 60, averageHR: 150, rpe: 5, fromHealth: true, isSparring: false,
                          load: 123, hard: true)
        XCTAssertEqual(Load.fightLoad(f, profile: p), 123)
        XCTAssertTrue(f.isHard, "FIGHT's call wins over the effort rating")
        let health = FightLoad(date: Date(), minutes: 60, averageHR: nil, rpe: 7, fromHealth: true, isSparring: false)
        XCTAssertTrue(health.isHard)
    }

    // MARK: Body weight

    func testOnlyOwnWeighInsAreShared() {
        let now = Date()
        let typed = WeighIn(date: now.addingTimeInterval(-2 * day), kg: 80, source: .manual)
        let fromHealth = WeighIn(date: now.addingTimeInterval(-day), kg: 79, source: .health)
        let fromFight = WeighIn(date: now, kg: 78, source: .fight)
        let own = BodyWeight.latestOwn([typed, fromHealth, fromFight])
        XCTAssertEqual(own?.kg, 80)
        XCTAssertEqual(own?.date, typed.date)
    }

    // MARK: Arms day

    func testArmsDayIsAnOptionalExtra() {
        XCTAssertTrue(SessionType.menu(gymDays: 3).contains(.arms))
        XCTAssertFalse(SessionType.rotation(gymDays: 4).contains(.arms))
        XCTAssertTrue(SessionType.arms.isExtra)
        XCTAssertFalse(Templates.build(.arms, profile: Profile()).isEmpty)

        var p = Profile()
        p.gymDays = 3
        let now = Date()
        let arms = WorkoutSession(start: now.addingTimeInterval(-3600), end: now.addingTimeInterval(-600),
                                  sessionType: .arms, sets: [])
        let review = Coach.weekly(profile: p, sessions: [arms], loadDays: [], now: now)
        XCTAssertTrue(review.lines.contains { $0.hasPrefix("0 of 3") }, "extras don't count toward the plan")
    }
}
