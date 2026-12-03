import XCTest

final class StrengthTests: XCTestCase {
    func testEpley() {
        XCTAssertEqual(Strength.e1RM(load: 100, reps: 1)!, 100, accuracy: 0.01)
        XCTAssertEqual(Strength.e1RM(load: 100, reps: 5)!, 116.67, accuracy: 0.01)
        // Reps in reserve count as reps you could have done.
        XCTAssertEqual(Strength.e1RM(load: 100, reps: 5, rir: 2)!, Strength.e1RM(load: 100, reps: 7)!, accuracy: 0.01)
        XCTAssertNil(Strength.e1RM(load: 50, reps: 15))
        XCTAssertNil(Strength.e1RM(load: 0, reps: 5))
    }

    /// The example from the plan: 50 kg bench at 90 kg body weight is a beginner.
    func testBeginnerBench() {
        var p = Profile()
        p.bodyWeight = 90
        let bench = ExerciseLibrary.get("bench")!
        let r = Strength.rating(exercise: bench, e1RM: 50, profile: p)!
        XCTAssertEqual(r.level, .beginner)
        XCTAssertEqual(r.nextTarget!, 0.75 * 90 * pow(80.0 / 90.0, 1.0 / 3.0), accuracy: 0.01)
        XCTAssertGreaterThan(r.nextTarget!, 60)
        XCTAssertLessThan(r.nextTarget!, 68)
    }

    func testLevelsAtReferenceWeight() {
        var p = Profile()
        p.bodyWeight = 80
        let bench = ExerciseLibrary.get("bench")!
        XCTAssertEqual(Strength.rating(exercise: bench, e1RM: 80, profile: p)!.level, .intermediate)
        XCTAssertEqual(Strength.rating(exercise: bench, e1RM: 120, profile: p)!.level, .advanced)
        XCTAssertEqual(Strength.rating(exercise: bench, e1RM: 170, profile: p)!.level, .elite)
        XCTAssertEqual(Strength.score(e1RM: 1000, thresholds: [1, 2, 3, 4]), 100)
        XCTAssertEqual(Strength.score(e1RM: 0.1, thresholds: [1, 2, 3, 4]), 0)
    }

    func testWomenHaveLowerThresholds() {
        var m = Profile(); m.bodyWeight = 70
        var f = Profile(); f.bodyWeight = 70; f.sex = .female
        let bench = ExerciseLibrary.get("bench")!
        let tm = Strength.thresholds(for: bench, sex: .male, bodyWeight: 70)!
        let tf = Strength.thresholds(for: bench, sex: .female, bodyWeight: 70)!
        XCTAssertLessThan(tf[0], tm[0])
        XCTAssertNotNil(Strength.rating(exercise: bench, e1RM: 40, profile: f))
        XCTAssertNotNil(Strength.rating(exercise: bench, e1RM: 40, profile: m))
    }

    func testBodyweightLiftsIncludeBodyWeight() {
        var p = Profile(); p.bodyWeight = 80
        let session = WorkoutSession(start: Date(), end: Date(), sessionType: .upperB,
                                     sets: [LoggedSet(exerciseID: "pull_up", weight: 10, reps: 5)])
        let best = Strength.sessionBest(session, exerciseID: "pull_up", bodyWeight: 80)!
        XCTAssertEqual(best, 90 * (1 + 5.0 / 30), accuracy: 0.01)
    }

    func testBodyPartsAndBalance() {
        var p = Profile(); p.bodyWeight = 80
        let bench = Strength.rating(exercise: ExerciseLibrary.get("bench")!, e1RM: 100, profile: p)!
        let row = Strength.rating(exercise: ExerciseLibrary.get("row")!, e1RM: 50, profile: p)!
        let parts = Strength.bodyParts([bench, row])
        XCTAssertNotNil(parts.first { $0.muscle == .chest }?.score)
        XCTAssertNil(parts.first { $0.muscle == .quads }?.score)
        let notes = Strength.balance([bench, row])
        XCTAssertEqual(notes.first?.isGood, false, "Row at 50 % of bench should be flagged")
    }

    func testWeeksToNextLevel() {
        var p = Profile(); p.bodyWeight = 90
        let r = Strength.rating(exercise: ExerciseLibrary.get("bench")!, e1RM: 50, profile: p)!
        let weeks = Strength.weeksToNext(r, history: [])!
        XCTAssertGreaterThan(weeks, 5)
        XCTAssertLessThan(weeks, 20)
    }
}

final class ProgressionTests: XCTestCase {
    private func session(_ id: String, _ sets: [(Double, Int)], daysAgo: Double, rir: Int? = nil) -> WorkoutSession {
        let d = Date().addingTimeInterval(-daysAgo * 86_400)
        return WorkoutSession(start: d, end: d.addingTimeInterval(3600), sessionType: .upperA,
                              sets: sets.map { LoggedSet(exerciseID: id, weight: $0.0, reps: $0.1, rir: rir, completedAt: d) })
    }

    func testAddsWeightAtTopOfRange() {
        let bench = ExerciseLibrary.get("bench")!
        let s = [session("bench", [(60, 10), (60, 10), (60, 10)], daysAgo: 3)]
        let t = Progression.target(for: bench, sessions: s, profile: Profile())
        XCTAssertEqual(t.weight, 62.5)
        XCTAssertEqual(t.reps, bench.repRange.lowerBound)
    }

    func testAddsRepsInsideRange() {
        let bench = ExerciseLibrary.get("bench")!
        let s = [session("bench", [(60, 8), (60, 7), (60, 7)], daysAgo: 3)]
        let t = Progression.target(for: bench, sessions: s, profile: Profile())
        XCTAssertEqual(t.weight, 60)
        XCTAssertEqual(t.reps, 8)
    }

    func testDropsAfterTwoMisses() {
        let bench = ExerciseLibrary.get("bench")!
        let s = [session("bench", [(80, 4)], daysAgo: 3), session("bench", [(80, 5)], daysAgo: 6)]
        let t = Progression.target(for: bench, sessions: s, profile: Profile())
        XCTAssertEqual(t.weight, 72.5)
    }

    func testEasyModeNeverAddsWeight() {
        let bench = ExerciseLibrary.get("bench")!
        let s = [session("bench", [(60, 10), (60, 10), (60, 10)], daysAgo: 3)]
        let t = Progression.target(for: bench, sessions: s, profile: Profile(), mode: .easy)
        XCTAssertEqual(t.weight, 60)
    }

    func testSeededStartingWeight() {
        var p = Profile()
        p.seedWeights["bench"] = 60
        let w = Progression.startingWeight(ExerciseLibrary.get("bench")!, profile: p)
        XCTAssertGreaterThan(w, 40)
        XCTAssertLessThan(w, 60)
        XCTAssertEqual(w.truncatingRemainder(dividingBy: 2.5), 0)
    }

    func testWarmupsAndPlates() {
        let w = Progression.warmups(for: ExerciseLibrary.get("bench")!, working: 80)
        XCTAssertEqual(w.first?.weight, 20)
        XCTAssertTrue(w.allSatisfy { $0.weight < 80 })
        XCTAssertEqual(Progression.plates(for: 100), [25, 15])
        XCTAssertEqual(Progression.plates(for: 20), [])
    }

    func testPlateau() {
        let s = [
            session("bench", [(70, 6)], daysAgo: 40), session("bench", [(70, 6)], daysAgo: 30),
            session("bench", [(70, 6)], daysAgo: 18), session("bench", [(70, 6)], daysAgo: 10), session("bench", [(70, 5)], daysAgo: 3)
        ]
        XCTAssertTrue(Progression.isPlateaued(s, exerciseID: "bench", bodyWeight: 80))
    }

    func testHardSetVolume() {
        let s = session("bench", [(60, 8), (60, 8), (60, 8)], daysAgo: 0)
        let v = Volume.hardSets([s], from: Date().addingTimeInterval(-86_400), to: Date().addingTimeInterval(86_400))
        XCTAssertEqual(v[.chest], 3)
        XCTAssertEqual(v[.arms], 1.5)
    }
}

final class PlannerTests: XCTestCase {
    private func profile(_ fights: [FightSession], gymDays: Int = 3) -> Profile {
        var p = Profile()
        p.fightSessions = fights
        p.gymDays = gymDays
        return p
    }

    /// Mon/Wed/Fri evening kickboxing with Friday sparring.
    private var typical: Profile {
        profile([FightSession(weekday: 1, time: .evening, intensity: .hard),
                 FightSession(weekday: 3, time: .evening, intensity: .technique),
                 FightSession(weekday: 5, time: .evening, intensity: .sparring)])
    }

    func testNoLegsWithin48hOfSparring() {
        let plan = WeekPlanner.plan(typical)
        XCTAssertEqual(plan.count, 7)
        for d in plan where d.gym?.hasLegs == true {
            XCTAssertFalse([3, 4, 5].contains(d.weekday), "Legs on \(Weekday.short(d.weekday)) are too close to Friday sparring")
            XCTAssertFalse(d.lightLegs)
        }
    }

    func testAllSessionsPlacedOnDistinctDays() {
        for days in 2...4 {
            let plan = WeekPlanner.plan(profile(typical.fightSessions, gymDays: days))
            let gym = plan.compactMap(\.gym)
            XCTAssertEqual(gym.count, SessionType.rotation(gymDays: days).count)
            XCTAssertEqual(Set(gym).count, gym.count)
        }
    }

    func testUpperSessionsSpreadOut() {
        let plan = WeekPlanner.plan(typical)
        let a = plan.first { $0.gym == .upperA }!.weekday
        let b = plan.first { $0.gym == .upperB }!.weekday
        let gap = min(abs(a - b), 7 - abs(a - b))
        XCTAssertGreaterThanOrEqual(gap, 2)
    }

    func testNoGymOnSparringDayWhenAvoidable() {
        let plan = WeekPlanner.plan(typical)
        XCTAssertNil(plan[4].gym)
    }

    func testKeepsARestDay() {
        let plan = WeekPlanner.plan(typical)
        XCTAssertTrue(plan.contains { $0.isRest })
    }

    func testGymTimeOppositeKickboxing() {
        let plan = WeekPlanner.plan(typical)
        for d in plan where d.gym != nil && d.fight != nil {
            XCTAssertNotEqual(d.gymTime, d.fight?.time)
        }
    }

    func testSparringEveryOtherDayFallsBackToLightLegs() {
        let p = profile([1, 3, 5, 7].map { FightSession(weekday: $0, time: .evening, intensity: .sparring) })
        let plan = WeekPlanner.plan(p)
        let legs = plan.first { $0.gym?.hasLegs == true }
        XCTAssertNotNil(legs)
        XCTAssertTrue(legs!.lightLegs)
    }

    func testNoKickboxing() {
        let plan = WeekPlanner.plan(profile([]))
        XCTAssertEqual(plan.compactMap(\.gym).count, 3)
    }

    func testTemplatesRespectEquipment() {
        var p = Profile()
        p.setup = .home
        for type in SessionType.allCases {
            for item in Templates.build(type, profile: p) {
                XCTAssertTrue(item.exercise!.isAvailable(with: p.gear), "\(item.exerciseID) needs gear a home setup doesn't have")
            }
        }
        p.setup = .fullGym
        XCTAssertEqual(Templates.build(.upperA, profile: p).first?.exerciseID, "bench")
    }

    func testPlyoContactsScaleWithExperience() {
        var p = Profile()
        p.experience = .advanced
        let contacts = Templates.build(.lower, profile: p)
            .filter { $0.exercise?.kind == .plyo }
            .reduce(0) { $0 + $1.sets * ($1.exercise?.repRange.lowerBound ?? 0) }
        XCTAssertGreaterThanOrEqual(contacts, 45)
        XCTAssertLessThanOrEqual(contacts, 75)
        XCTAssertTrue(Templates.build(.lower, profile: p, light: true).allSatisfy { $0.exercise?.kind != .plyo })
        XCTAssertTrue(Templates.build(.lower, profile: p, mode: .easy).allSatisfy { $0.exercise?.kind != .plyo })
    }
}

final class LoadAndCoachTests: XCTestCase {
    func testTrimpRisesWithHeartRate() {
        let easy = (0..<60).map { HRSample(t: Double($0) * 60, bpm: 110) }
        let hard = (0..<60).map { HRSample(t: Double($0) * 60, bpm: 170) }
        let a = Load.trimp(easy, restingHR: 60, maxHR: 190, sex: .male)
        let b = Load.trimp(hard, restingHR: 60, maxHR: 190, sex: .male)
        XCTAssertGreaterThan(b, a * 2)
    }

    func testFightLoadsFillScheduleWithoutHealth() {
        var p = Profile()
        p.createdAt = Date().addingTimeInterval(-30 * 86_400)
        p.fightSessions = [FightSession(weekday: 2, time: .morning, intensity: .sparring)]
        let loads = Load.fightLoads(health: [], profile: p)
        XCTAssertGreaterThanOrEqual(loads.count, 3)
        XCTAssertTrue(loads.allSatisfy { $0.isSparring && !$0.fromHealth })
    }

    func testReadiness() {
        let good = Readiness.compute(form: 5, check: MorningCheck(sleepHours: 8, soreness: 1), history: [], hoursSinceHard: 48)
        XCTAssertEqual(good.verdict, .primed)
        let bad = Readiness.compute(form: -30, check: MorningCheck(sleepHours: 4.5, soreness: 5), history: [], hoursSinceHard: 10)
        XCTAssertEqual(bad.verdict, .recover)
        XCTAssertEqual(Readiness.compute(form: nil, check: nil, history: [], hoursSinceHard: nil).score, 65)
    }

    func testCoachFightWeek() {
        var p = Profile()
        p.fightDate = Date().addingTimeInterval(3 * 86_400)
        let a = Coach.today(profile: p, plan: WeekPlanner.plan(p), sessions: [], fights: [],
                            readiness: Readiness(score: 80, parts: []), check: nil)
        XCTAssertNil(a.session)
        XCTAssertEqual(a.title, "Fight week")
    }

    func testCoachRecoverDay() {
        var p = Profile()
        p.gymDays = 4
        let plan = WeekPlanner.plan(p)
        let wd = Weekday.of(Date())
        guard plan[wd - 1].gym != nil else { return }
        let a = Coach.today(profile: p, plan: plan, sessions: [], fights: [],
                            readiness: Readiness(score: 20, parts: []), check: nil)
        XCTAssertEqual(a.session, .zone2)
    }

    func testReviewFindsPR() {
        var p = Profile(); p.bodyWeight = 80
        let old = WorkoutSession(start: Date().addingTimeInterval(-7 * 86_400), end: Date().addingTimeInterval(-7 * 86_400 + 3600),
                                 sessionType: .upperA, sets: [LoggedSet(exerciseID: "bench", weight: 60, reps: 8)])
        let new = WorkoutSession(start: Date(), end: Date().addingTimeInterval(3600),
                                 sessionType: .upperA, sets: [LoggedSet(exerciseID: "bench", weight: 65, reps: 8)])
        let r = Coach.review(new, previous: [old], profile: p, fights: [])
        XCTAssertTrue(r.lines.contains { $0.contains("Bench press") })
    }

    func testWeekdayWrap() {
        XCTAssertEqual(Weekday.wrap(8), 1)
        XCTAssertEqual(Weekday.wrap(0), 7)
        XCTAssertEqual(Weekday.wrap(-1), 6)
    }
}
