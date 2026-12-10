import XCTest

/// The live-session rules: stages, skipping warm-ups, fixing logged sets; strap discovery; the summary.
final class WorkoutTests: XCTestCase {
    private func item(_ id: String = "bench", sets: Int = 3, warmups: Int = 2) -> WorkoutItem {
        WorkoutItem(planned: PlannedExercise(exerciseID: id, sets: sets, alternatives: []),
                    warmups: (0..<warmups).map { SetTarget(weight: Double(20 + $0 * 10), reps: 5) },
                    target: SetTarget(weight: 60, reps: 8))
    }

    private func logged(_ id: String = "bench", _ w: Double, _ r: Int, warm: Bool = false) -> LoggedSet {
        LoggedSet(exerciseID: id, weight: w, reps: r, isWarmup: warm)
    }

    // MARK: Stages

    func testSetsCanOnlyBeLoggedWhileLifting() {
        XCTAssertFalse(WorkoutStage.warmup.canLog)
        XCTAssertFalse(WorkoutStage.countdown.canLog)
        XCTAssertTrue(WorkoutStage.lifting.canLog)
    }

    // MARK: Skipping warm-ups

    func testSkippingTheWarmUpDropsEveryWarmUpSet() {
        var items = [item("bench"), item("row", warmups: 1), item("plank", warmups: 0)]
        WorkoutRules.skipWarmupSets(&items)
        XCTAssertTrue(items.allSatisfy { !$0.inWarmup })
        XCTAssertTrue(items.allSatisfy { $0.warmups.isEmpty })
        XCTAssertEqual(items.map(\.planned.sets), [3, 3, 3], "working sets untouched")
    }

    func testSkippingTheRestOfTheWarmUpSetsKeepsTheOnesDone() {
        var i = item(warmups: 3)
        i.done = [logged(20, 5, warm: true)]
        WorkoutRules.skipWarmupSets(&i)
        XCTAssertEqual(i.warmups.count, 1)
        XCTAssertEqual(i.warmupsDone, 1)
        XCTAssertFalse(i.inWarmup)
    }

    // MARK: Fixing sets

    func testEditChangesOnlyThatSet() {
        var i = item(warmups: 0)
        let a = logged(60, 8), b = logged(60, 7)
        i.done = [a, b]
        WorkoutRules.edit(&i, setID: b.id, weight: 62.5, reps: 6)
        XCTAssertEqual(i.done[0].weight, 60)
        XCTAssertEqual(i.done[1].weight, 62.5)
        XCTAssertEqual(i.done[1].reps, 6)
        WorkoutRules.edit(&i, setID: a.id, weight: -5, reps: -1)
        XCTAssertEqual(i.done[0].weight, 0)
        XCTAssertEqual(i.done[0].reps, 0)
    }

    func testDeletingASetPutsItBackInThePlanAndAsksEffortAgain() {
        var i = item(sets: 2, warmups: 0)
        let a = logged(60, 8), b = logged(60, 8)
        i.done = [a, b]
        i.effortAsked = true
        XCTAssertTrue(i.isComplete)
        WorkoutRules.delete(&i, setID: b.id)
        XCTAssertFalse(i.isComplete)
        XCTAssertFalse(i.effortAsked)
        XCTAssertEqual(WorkoutRules.remaining(i).count, 1)
    }

    func testRemainingListsWarmUpsThenWorkingSets() {
        var i = item(sets: 3, warmups: 2)
        i.done = [logged(20, 5, warm: true)]
        let r = WorkoutRules.remaining(i)
        XCTAssertEqual(r.map(\.label), ["Warm-up 2", "Set 1", "Set 2", "Set 3"])
        XCTAssertEqual(r.map(\.isWarmup), [true, false, false, false])
        XCTAssertEqual(r[1].weight, 60)
        i.nextWeight = 62.5
        XCTAssertEqual(WorkoutRules.remaining(i)[1].weight, 62.5, "an autoregulated weight shows up in the plan")
    }

    // MARK: Strap discovery

    private func dev(_ name: String, hr: Bool = false, connected: Bool = false, rssi: Int = -60) -> StrapCandidate {
        StrapCandidate(id: UUID(), name: name, rssi: rssi, advertisesHR: hr, alreadyConnected: connected)
    }

    func testGarminAndStrapNamesLookLikeHeartRate() {
        for n in ["Forerunner 265", "fenix 7", "HRM-Pro", "Polar H10 1234", "TICKR X", "Venu 3", "Coospo H6", "Watch HR"] {
            XCTAssertTrue(StrapMatch.looksLikeHeartRate(name: n), n)
        }
        for n in ["JBL Flip 5", "Shon's AirPods", "Thrust", ""] {
            XCTAssertFalse(StrapMatch.looksLikeHeartRate(name: n), n)
        }
    }

    func testLikelySensorsComeFirst() {
        let speaker = dev("JBL Flip", rssi: -30)
        let garmin = dev("Forerunner 255", rssi: -80)
        let strap = dev("Sensor", hr: true, rssi: -70)
        XCTAssertEqual(StrapMatch.sorted([speaker, garmin, strap]).map(\.name), ["Sensor", "Forerunner 255", "JBL Flip"])
    }

    func testAutoPickOnlyConnectsWhenItIsSafe() {
        let a = dev("Polar H10", hr: true), b = dev("HRM-Dual", hr: true), watch = dev("Forerunner 265", hr: true, connected: true)
        // One heart-rate device around: take it.
        XCTAssertEqual(StrapMatch.autoPick([a, dev("JBL")], savedID: nil, savedName: nil), a.id)
        // Two: the user chooses.
        XCTAssertNil(StrapMatch.autoPick([a, b], savedID: nil, savedName: nil))
        // A watch already connected to the phone wins over straps nearby.
        XCTAssertEqual(StrapMatch.autoPick([a, b, watch], savedID: nil, savedName: nil), watch.id)
        // Paired before: only that one, by id or by name.
        XCTAssertEqual(StrapMatch.autoPick([a, b], savedID: b.id, savedName: "HRM-Dual"), b.id)
        let renamed = dev("Polar H10", hr: true)
        XCTAssertEqual(StrapMatch.autoPick([renamed, b], savedID: UUID(), savedName: "polar h10"), renamed.id)
        XCTAssertNil(StrapMatch.autoPick([b], savedID: UUID(), savedName: "Polar H10"), "never someone else's strap")
    }

    // MARK: Summary

    func testSummaryShowsBestsLastTimeAndNextTarget() {
        var p = Profile()
        p.bodyWeight = 80
        let t0 = Date().addingTimeInterval(-7 * 86_400)
        let last = WorkoutSession(start: t0, end: t0.addingTimeInterval(3600), sessionType: .upperA,
                                  sets: [logged(60, 8), logged(60, 8), logged(60, 7)])
        let t1 = Date().addingTimeInterval(-3600)
        let now = WorkoutSession(start: t1, end: t1.addingTimeInterval(3600), sessionType: .upperA,
                                 sets: [logged(20, 5, warm: true), logged(60, 10), logged(60, 10), logged(60, 10)])
        let s = SessionSummary.build(session: now, previous: [last, now], profile: p)
        XCTAssertEqual(s.lines.count, 1)
        let bench = s.lines[0]
        XCTAssertEqual(bench.sets.count, 3, "warm-up sets aren't working sets")
        XCTAssertEqual(bench.warmupSets, 1)
        XCTAssertEqual(bench.lastTime.map(\.reps), [8, 8, 7])
        XCTAssertTrue(bench.isPR)
        XCTAssertEqual(s.prCount, 1)
        // Top of the 6–10 range on every set: more weight next time.
        XCTAssertGreaterThan(bench.next?.weight ?? 0, 60)
        XCTAssertEqual(bench.next?.reps, 6)
        XCTAssertEqual(s.workSets, 3)
        XCTAssertGreaterThan(s.tonnageChange ?? 0, 0)
    }
}
