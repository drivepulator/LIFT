import XCTest

final class FeatureTests: XCTestCase {
    private let day: TimeInterval = 86_400

    // MARK: Between sets

    func testEasySetGoesUpToughSetGoesDown() {
        let bench = ExerciseLibrary.get("bench")!
        let target = SetTarget(weight: 60, reps: 6)
        let easy = LoggedSet(exerciseID: "bench", weight: 60, reps: 10)
        XCTAssertEqual(Progression.nextWeight(after: easy, target: target, exercise: bench, units: .kg), 62.5)
        let tough = LoggedSet(exerciseID: "bench", weight: 60, reps: 4)
        let down = Progression.nextWeight(after: tough, target: target, exercise: bench, units: .kg)
        XCTAssertNotNil(down)
        XCTAssertLessThan(down ?? 60, 60)
        let onTarget = LoggedSet(exerciseID: "bench", weight: 60, reps: 7)
        XCTAssertNil(Progression.nextWeight(after: onTarget, target: target, exercise: bench, units: .kg))
    }

    // MARK: Supersets and time

    func testSupersetsPairDifferentMuscles() {
        let plan = Templates.build(.upperA, profile: Profile())
        let paired = SessionFit.superset(plan)
        XCTAssertEqual(Set(paired.map(\.exerciseID)), Set(plan.map(\.exerciseID)))
        for g in Set(paired.compactMap(\.superset)) {
            let pair = paired.filter { $0.superset == g }.compactMap(\.exercise)
            XCTAssertEqual(pair.count, 2)
            XCTAssertTrue(SessionFit.canPair(pair[0], pair[1]))
        }
        XCTAssertLessThan(SessionFit.minutes(paired), SessionFit.minutes(plan))
    }

    func testTimeLimitKeepsTheBigLifts() {
        let plan = Templates.build(.upperB, profile: Profile())
        XCTAssertEqual(SessionFit.fit(plan, limit: nil), plan)
        let fitted = SessionFit.fit(plan, limit: 40)
        XCTAssertLessThanOrEqual(SessionFit.minutes(fitted), SessionFit.minutes(plan))
        for p in plan where p.exercise?.kind == .compound {
            XCTAssertEqual(fitted.first { $0.exerciseID == p.exerciseID }?.sets, p.sets, "\(p.exerciseID) keeps its sets")
        }
    }

    func testJumpsAreNeverSuperset() {
        let plan = SessionFit.superset(Templates.build(.lower, profile: Profile()))
        XCTAssertTrue(plan.filter { $0.exercise?.kind == .plyo }.allSatisfy { $0.superset == nil })
    }

    // MARK: Body weight and cutting

    private func w(_ kg: Double, daysAgo: Double, _ s: WeighIn.Source = .manual) -> WeighIn {
        WeighIn(date: Date().addingTimeInterval(-daysAgo * day), kg: kg, source: s)
    }

    func testWeighInsMergeAndTrend() {
        var all = BodyWeight.merge([], (0..<21).map { w(80 - Double($0) * -0.1, daysAgo: Double($0)) })
        XCTAssertEqual(all.count, 21)
        all = BodyWeight.merge(all, [w(79.9, daysAgo: 0)])
        XCTAssertEqual(all.count, 21, "one manual reading per day")
        let rate = BodyWeight.weeklyRate(all)
        XCTAssertNotNil(rate)
        XCTAssertLessThan(rate ?? 0, 0, "losing weight")
        XCTAssertFalse(BodyWeight.due(all))
        XCTAssertTrue(BodyWeight.due([w(80, daysAgo: 9)]))
    }

    func testCutFlagsLosingTooFast() {
        var p = Profile()
        p.bodyWeight = 80
        p.fightDate = Date().addingTimeInterval(30 * day)
        p.weighInTarget = 76
        // 0.15 kg a day off 80 kg: about 1.3 % a week.
        let fast = (0..<15).map { w(78 + Double(14 - $0) * 0.15, daysAgo: Double(14 - $0)) }
        let status = WeightCut.status(profile: p, weighIns: fast)
        XCTAssertNotNil(status)
        XCTAssertTrue(status?.tooFast == true)
        let a = Coach.today(profile: p, plan: WeekPlanner.plan(p), sessions: [], fights: [],
                            readiness: Readiness(score: 90, parts: []), check: nil, cut: status)
        XCTAssertNotEqual(a.mode, .push, "no pushing while cutting")
        p.weighInTarget = nil
        XCTAssertNil(WeightCut.status(profile: p, weighIns: fast))
    }

    // MARK: Backup

    func testBackupRoundTrips() throws {
        var p = Profile(); p.name = "Test"
        let s = WorkoutSession(start: Date(), end: Date().addingTimeInterval(3600), sessionType: .upperA,
                               sets: [LoggedSet(exerciseID: "bench", weight: 60, reps: 8)])
        let b = Backup(exported: Date(), profile: p, sessions: [s], checks: [MorningCheck()], weighIns: [w(80, daysAgo: 1)])
        let back = try Backup.decode(b.encoded())
        XCTAssertEqual(back.profile?.name, "Test")
        XCTAssertEqual(back.sessions.first?.sets.first?.weight, 60)
        XCTAssertEqual(back.weighIns.count, 1)
        XCTAssertThrowsError(try Backup.decode(Data("{\"hello\":1}".utf8)))
    }

    // MARK: Coach report

    func testCoachReportHasTheEssentials() {
        var p = Profile(); p.name = "Shon"; p.bodyWeight = 80
        p.fightDate = Date().addingTimeInterval(40 * day)
        let sessions = (0..<8).map { i -> WorkoutSession in
            let start = Date().addingTimeInterval(-Double(i) * 3 * day)
            return WorkoutSession(start: start, end: start.addingTimeInterval(3600), sessionType: .upperA,
                                  sets: [LoggedSet(exerciseID: "bench", weight: 60 + Double(8 - i), reps: 8),
                                         LoggedSet(exerciseID: "row", weight: 60, reps: 8)])
        }
        let r = CoachReport.build(profile: p, sessions: sessions, checks: [], weighIns: [], fights: [],
                                  plan: WeekPlanner.plan(p), averageReadiness: 70, recentReadiness: [])
        XCTAssertEqual(r.athlete, "Shon")
        XCTAssertEqual(r.week.count, 7)
        XCTAssertTrue(r.lifts.contains { $0.name == "Bench press" })
        XCTAssertGreaterThan(r.lifts.first { $0.name == "Bench press" }?.change ?? 0, 0, "bench went up")
        XCTAssertTrue(r.facts.contains { $0.label == "Next fight" })
        XCTAssertFalse(r.sessions.isEmpty)
    }

    // MARK: Warm-up

    func testWarmupByDay() {
        XCTAssertTrue(Warmup.routine(for: .zone2).isEmpty)
        XCTAssertTrue(Warmup.routine(for: .lower).contains { $0.localizedCaseInsensitiveContains("jump") })
        XCTAssertFalse(Warmup.routine(for: .lower, light: true).contains { $0.localizedCaseInsensitiveContains("build-up") })
        XCTAssertFalse(Warmup.routine(for: .upperA).isEmpty)
    }
}
