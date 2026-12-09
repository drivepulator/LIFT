import XCTest

final class UnitsTests: XCTestCase {
    func testPoundPlates() {
        let lb = WeightUnit.lb
        XCTAssertEqual(lb.plates(forKg: lb.toKg(135)), [45])
        XCTAssertEqual(lb.plates(forKg: lb.toKg(225)), [45, 45])
        XCTAssertEqual(lb.plates(forKg: lb.toKg(155)), [45, 10])
        XCTAssertEqual(WeightUnit.kg.plates(forKg: 60), [20])
        XCTAssertEqual(WeightUnit.kg.plates(forKg: 20), [])
    }

    func testRoundingBuildsRealLoads() {
        let bench = ExerciseLibrary.get("bench")!
        // 60 kg = 132.3 lb → 130 lb on a plate-loaded bar (5 lb steps).
        XCTAssertEqual(WeightUnit.lb.show(WeightUnit.lb.roundKg(60, for: bench)), 130, accuracy: 0.001)
        XCTAssertEqual(WeightUnit.kg.roundKg(61.1, for: bench), 60, accuracy: 0.001)
        XCTAssertEqual(WeightUnit.lb.text(WeightUnit.lb.toKg(135)), "135 lb")
        XCTAssertEqual(WeightUnit.kg.text(62.5), "62.5 kg")
    }

    func testPoundIncrements() {
        let squat = ExerciseLibrary.get("front_squat")!
        let bench = ExerciseLibrary.get("bench")!
        XCTAssertEqual(WeightUnit.lb.increment(for: squat), 10)
        XCTAssertEqual(WeightUnit.lb.increment(for: bench), 5)
        XCTAssertEqual(WeightUnit.lb.bar, 45)
    }

    func testProgressionStaysOnPoundLoads() {
        var p = Profile()
        p.bodyWeight = 90
        p.units = .lb
        let bench = ExerciseLibrary.get("bench")!
        let start = Progression.startingWeight(bench, profile: p)
        let shown = WeightUnit.lb.show(start)
        XCTAssertEqual(shown.truncatingRemainder(dividingBy: 5), 0, accuracy: 0.001)
    }

    func testOldProfilesDefaultToKg() throws {
        let p = Profile()
        let data = try JSONEncoder().encode(p)
        var json = try JSONSerialization.jsonObject(with: data) as! [String: Any]
        json.removeValue(forKey: "unitRaw")
        json.removeValue(forKey: "squatRaw")
        let back = try JSONDecoder().decode(Profile.self, from: JSONSerialization.data(withJSONObject: json))
        XCTAssertEqual(back.units, .kg)
        XCTAssertFalse(back.includeSquat)
    }
}

final class PlanCoverageTests: XCTestCase {
    private var typical: Profile {
        var p = Profile()
        p.gymDays = 3
        p.fightSessions = [FightSession(weekday: 1, time: .evening, intensity: .hard),
                           FightSession(weekday: 3, time: .evening, intensity: .technique),
                           FightSession(weekday: 5, time: .evening, intensity: .sparring)]
        return p
    }

    func testFrontSquatIsOptIn() {
        var p = typical
        let without = Templates.build(.lower, profile: p).map(\.exerciseID)
        XCTAssertFalse(without.contains("front_squat"))
        p.includeSquat = true
        let with = Templates.build(.lower, profile: p)
        let squat = with.first { $0.exerciseID == "front_squat" }
        XCTAssertEqual(squat?.sets, 2)
        XCTAssertTrue(Templates.rankedMuscles(plan: WeekPlanner.plan(p), profile: p).contains(.quads))
    }

    func testPlanCoversUpperBodyAndPosteriorChain() {
        let p = typical
        let ranked = Templates.rankedMuscles(plan: WeekPlanner.plan(p), profile: p)
        for m in [Muscle.chest, .back, .shoulders, .posteriorChain] { XCTAssertTrue(ranked.contains(m), m.name) }
    }

    func testPlannedRemainingShrinksThroughTheWeek() {
        let p = typical
        let plan = WeekPlanner.plan(p)
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "UTC")!
        cal.firstWeekday = 2
        let monday = cal.date(from: DateComponents(year: 2026, month: 11, day: 30, hour: 6))!
        let sunday = cal.date(from: DateComponents(year: 2026, month: 12, day: 6, hour: 22))!
        let early = Volume.plannedRemaining(plan: plan, profile: p, sessions: [], now: monday, calendar: cal)
        let late = Volume.plannedRemaining(plan: plan, profile: p, sessions: [], now: sunday, calendar: cal)
        XCTAssertGreaterThan(early[.chest] ?? 0, 0)
        XCTAssertGreaterThanOrEqual(early[.chest] ?? 0, late[.chest] ?? 0)
        XCTAssertGreaterThan(early.values.reduce(0, +), late.values.reduce(0, +))
    }
}

final class FamilyLinkTests: XCTestCase {
    private let cal: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }()
    private var now: Date { cal.date(from: DateComponents(year: 2026, month: 12, day: 3, hour: 9))! }

    private func fightEntry() -> FamilyEntry {
        let tue = now.addingTimeInterval(-2 * 86_400)
        let wed = now.addingTimeInterval(-1 * 86_400)
        return FamilyEntry(app: FamilyLink.fight, updated: now, readiness: 70,
                           check: FamilyCheck(date: now.addingTimeInterval(-3_600), sleepHours: 7, soreness: 2,
                                              legsSore: true, restingHR: 52, hrv: 80),
                           fightDate: now.addingTimeInterval(30 * 86_400),
                           sessions: [FamilySession(date: tue, minutes: 90, kind: .sparring, rpe: 8, averageHR: 150, legs: true),
                                      FamilySession(date: wed, minutes: 60, kind: .kickboxing, rpe: 6, averageHR: nil, legs: false),
                                      FamilySession(date: wed, minutes: 50, kind: .gym, rpe: 7, averageHR: nil, legs: false)])
    }

    func testFightsOwnSessionsWinOverHealth() {
        let health = [FightLoad(date: now.addingTimeInterval(-2 * 86_400), minutes: 85, averageHR: 150, rpe: 8,
                                fromHealth: true, isSparring: true),
                      FightLoad(date: now.addingTimeInterval(-5 * 86_400), minutes: 45, averageHR: 140, rpe: 6,
                                fromHealth: true, isSparring: false)]
        let f = FamilyLink.fights(fightEntry(), health: health, calendar: cal)
        XCTAssertEqual(f.map(\.minutes), [45, 90, 60], "FIGHT's copy replaces Health's; other days stay")
        XCTAssertEqual(FamilyLink.fights(fightEntry(), health: [], calendar: cal).filter(\.isSparring).count, 1)
        XCTAssertTrue(FamilyLink.fights(nil, health: []).isEmpty)
    }

    func testImportsTodaysCheckOnlyWhenLiftHasNone() {
        let c = FamilyLink.importedCheck(fightEntry(), own: nil, now: now, calendar: cal)
        XCTAssertEqual(c?.restingHR, 52)
        XCTAssertEqual(c?.legsSore, true)
        XCTAssertNil(FamilyLink.importedCheck(fightEntry(), own: MorningCheck(), now: now, calendar: cal))
        XCTAssertNil(FamilyLink.importedCheck(fightEntry(), own: nil, now: now.addingTimeInterval(86_400), calendar: cal))
    }

    func testFightDateIsTakenOnce() {
        var p = Profile()
        let d = FamilyLink.newFightDate(fightEntry(), profile: p, now: now)
        XCTAssertNotNil(d)
        p.fightDate = d
        XCTAssertNil(FamilyLink.newFightDate(fightEntry(), profile: p, now: now))
    }

    func testMergeKeepsOtherApps() throws {
        let file = FamilyLink.merged(nil, with: fightEntry())
        var p = Profile()
        p.bodyWeight = 90
        let mine = FamilyLink.entry(profile: p, sessions: [], check: nil, readiness: 60, now: now)
        let both = FamilyLink.merged(file, with: mine)
        XCTAssertEqual(Set(both.apps.keys), [FamilyLink.fight, FamilyLink.lift])
        let enc = JSONEncoder(); enc.dateEncodingStrategy = .iso8601
        let dec = JSONDecoder(); dec.dateDecodingStrategy = .iso8601
        XCTAssertEqual(try dec.decode(FamilyFile.self, from: enc.encode(both)), both)
    }
}

final class WeekStartTests: XCTestCase {
    private func calendar(firstWeekday: Int) -> Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        c.firstWeekday = firstWeekday
        return c
    }

    func testOrderFollowsThePhone() {
        let us = calendar(firstWeekday: 1), eu = calendar(firstWeekday: 2)
        XCTAssertEqual(Weekday.ordered(calendar: us), [7, 1, 2, 3, 4, 5, 6])
        XCTAssertEqual(Weekday.ordered(calendar: eu), [1, 2, 3, 4, 5, 6, 7])
        XCTAssertEqual(Weekday.position(7, calendar: us), 0)
        XCTAssertEqual(Weekday.position(6, calendar: us), 6)
        XCTAssertEqual(Weekday.position(7, calendar: eu), 6)
        XCTAssertEqual(Weekday.ordered(calendar: calendar(firstWeekday: 7)).first, 6, "Saturday-first regions work too")
    }

    func testWeekStartsOnTheRightDay() {
        let thursday = calendar(firstWeekday: 1).date(from: DateComponents(year: 2026, month: 12, day: 3, hour: 12))!
        let us = Volume.weekStart(thursday, calendar: calendar(firstWeekday: 1))
        let eu = Volume.weekStart(thursday, calendar: calendar(firstWeekday: 2))
        XCTAssertEqual(Weekday.of(us, calendar: calendar(firstWeekday: 1)), 7, "US week starts Sunday")
        XCTAssertEqual(Weekday.of(eu, calendar: calendar(firstWeekday: 2)), 1, "EU week starts Monday")
        XCTAssertEqual(eu.timeIntervalSince(us), 86_400, accuracy: 1)
    }

    func testSundayIsTheStartNotTheEndOfAUSWeek() {
        var p = Profile()
        p.gymDays = 3
        p.fightSessions = [FightSession(weekday: 1, time: .evening, intensity: .hard),
                           FightSession(weekday: 5, time: .evening, intensity: .sparring)]
        let plan = WeekPlanner.plan(p)
        let us = calendar(firstWeekday: 1), eu = calendar(firstWeekday: 2)
        let sundayMorning = us.date(from: DateComponents(year: 2026, month: 12, day: 6, hour: 6))!
        let all = Volume.plannedRemaining(plan: plan, profile: p, sessions: [], now: sundayMorning, calendar: us)
        let lastDay = Volume.plannedRemaining(plan: plan, profile: p, sessions: [], now: sundayMorning, calendar: eu)
        XCTAssertGreaterThan(all.values.reduce(0, +), lastDay.values.reduce(0, +),
                             "on a Sunday-first phone the whole week is still ahead on Sunday morning")
    }
}
