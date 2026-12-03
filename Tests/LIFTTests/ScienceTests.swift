import XCTest

final class ScienceTests: XCTestCase {
    private let day: TimeInterval = 86_400

    // MARK: Taper

    func testTaperHalvesSetsAndKeepsSomeJumps() {
        let p = Profile()
        let normal = Templates.build(.upperA, profile: p)
        let taper = Templates.build(.upperA, profile: p, mode: .taper)
        let n = normal.reduce(0) { $0 + $1.sets }, t = taper.reduce(0) { $0 + $1.sets }
        XCTAssertLessThanOrEqual(Double(t), Double(n) * 0.6, "about 40–60 % less volume")
        XCTAssertEqual(normal.map(\.exerciseID), taper.map(\.exerciseID))

        let lowerTaper = Templates.build(.lower, profile: p, mode: .taper)
        XCTAssertTrue(lowerTaper.contains { $0.exercise?.kind == .plyo }, "a taper keeps some plyos")
        XCTAssertFalse(Templates.build(.lower, profile: p, mode: .easy).contains { $0.exercise?.kind == .plyo })
    }

    func testFightFiveDaysOutStillLifts() {
        var p = Profile()
        p.fightDate = Date().addingTimeInterval(5 * day)
        let a = Coach.today(profile: p, plan: WeekPlanner.plan(p), sessions: [], fights: [],
                            readiness: Readiness(score: 80, parts: []), check: nil)
        XCTAssertNotEqual(a.title, "Fight week")
        if a.session != nil { XCTAssertEqual(a.mode, .taper) }
    }

    // MARK: Deload

    private func steadySessions(weeks: Int) -> [WorkoutSession] {
        (0..<(weeks * 2)).map { i in
            let s = Date().addingTimeInterval(-Double(i) * 3.5 * day)
            return WorkoutSession(start: s, end: s.addingTimeInterval(3600), sessionType: .upperA,
                                  sets: [LoggedSet(exerciseID: "bench", weight: 60, reps: 8)])
        }
    }

    func testDeloadOnlyWhenRecoveryIsDown() {
        var p = Profile()
        p.createdAt = Date().addingTimeInterval(-60 * day)
        let s = steadySessions(weeks: 6)
        XCTAssertNil(Coach.deloadSuggestion(profile: p, sessions: s, recentReadiness: [70, 72, 68]))
        XCTAssertNotNil(Coach.deloadSuggestion(profile: p, sessions: s, recentReadiness: [30, 35, 38]))
        XCTAssertNil(Coach.deloadSuggestion(profile: p, sessions: s, recentReadiness: [30, 35]), "too few checks to judge")
        p.deloadUntil = Date().addingTimeInterval(-10 * day)
        XCTAssertNil(Coach.deloadSuggestion(profile: p, sessions: s, recentReadiness: [30, 35, 38]), "just had one")
    }

    // MARK: HRV

    private func check(_ hrv: Double, _ method: String, daysAgo: Double) -> MorningCheck {
        var c = MorningCheck()
        c.date = Date().addingTimeInterval(-daysAgo * day)
        c.hrv = hrv
        c.hrvMethod = method
        return c
    }

    private func hrvPart(_ r: Readiness) -> Readiness.Part? { r.parts.first { $0.name == "HRV" } }

    func testHRVMethodsAreNeverMixed() {
        let history = (1...20).map { check($0 % 2 == 0 ? 70 : 90, "rmssd", daysAgo: Double($0)) }
        let watch = check(40, "sdnn", daysAgo: 0)
        XCTAssertNil(hrvPart(Readiness.compute(form: nil, check: watch, history: history, hoursSinceHard: nil)))
        let strap = check(80, "rmssd", daysAgo: 0)
        XCTAssertNotNil(hrvPart(Readiness.compute(form: nil, check: strap, history: history, hoursSinceHard: nil)))
    }

    func testOneLowMorningDoesNotTankHRV() {
        let history = (1...20).map { check($0 % 2 == 0 ? 70 : 90, "rmssd", daysAgo: Double($0)) }
        let low = check(50, "rmssd", daysAgo: 0)
        let part = hrvPart(Readiness.compute(form: nil, check: low, history: history, hoursSinceHard: nil))
        XCTAssertNotNil(part)
        XCTAssertGreaterThan(part?.rating ?? 0, 0.3)
    }

    func testOnlyStrapHRVGoesToFight() {
        let watch = check(40, "sdnn", daysAgo: 0)
        XCTAssertNil(FamilyLink.entry(profile: Profile(), sessions: [], check: watch, readiness: 70).check?.hrv)
        let strap = check(80, "rmssd", daysAgo: 0)
        XCTAssertEqual(FamilyLink.entry(profile: Profile(), sessions: [], check: strap, readiness: 70).check?.hrv, 80)
    }

    // MARK: Rest

    func testHeartRateCueWaitsOnCompounds() {
        XCTAssertEqual(Rest.earliestHRCue(planned: 180, kind: .compound), 144)
        XCTAssertEqual(Rest.earliestHRCue(planned: 90, kind: .compound), 120)
        XCTAssertEqual(Rest.earliestHRCue(planned: 90, kind: .accessory), 45)
    }
}
