import XCTest

final class PlanChangesTests: XCTestCase {
    func testSwapSticksUntilSwappedBack() {
        var p = Profile()
        XCTAssertEqual(Templates.build(.upperA, profile: p).first?.exerciseID, "bench")
        p.recordSwap(from: "bench", to: "db_bench")
        let swapped = Templates.build(.upperA, profile: p)
        XCTAssertEqual(swapped.first?.exerciseID, "db_bench")
        XCTAssertTrue(swapped.first?.alternatives.contains("bench") == true)
        p.recordSwap(from: "db_bench", to: "push_up")
        XCTAssertEqual(p.swaps, ["bench": "push_up"], "a chain of swaps still points back to the plan's pick")
        p.recordSwap(from: "push_up", to: "bench")
        XCTAssertTrue(p.swaps.isEmpty)
        XCTAssertNil(p.swapsRaw)
    }

    func testNewLiftStartsFromARelatedOne() {
        var p = Profile(); p.bodyWeight = 80
        let s = WorkoutSession(start: Date().addingTimeInterval(-3 * 86_400), end: Date().addingTimeInterval(-3 * 86_400 + 3600),
                               sessionType: .upperA, sets: [LoggedSet(exerciseID: "bench", weight: 80, reps: 8)])
        let db = ExerciseLibrary.get("db_bench")!
        let guess = Progression.startingWeight(db, profile: p, sessions: [s])
        XCTAssertGreaterThan(guess, ExerciseLibrary.get("db_bench")!.startWeight, "uses the bench numbers")
        XCTAssertLessThan(guess, 80, "lighter than the barbell")
        XCTAssertEqual(Progression.startingWeight(db, profile: p, sessions: []), p.units.roundKg(db.startWeight, for: db))
    }

    func testFourDaysTrainsLegsTwiceApart() {
        var p = Profile(); p.gymDays = 4
        XCTAssertEqual(SessionType.rotation(gymDays: 4), [.upperA, .lower, .upperB, .lowerB])
        let plan = WeekPlanner.plan(p)
        let legDays = plan.filter { $0.gym?.hasLegs == true }.map(\.weekday)
        XCTAssertEqual(legDays.count, 2)
        if legDays.count == 2 {
            let gap = abs(legDays[0] - legDays[1])
            XCTAssertGreaterThanOrEqual(min(gap, 7 - gap), 2)
        }
        let a = Templates.build(.lower, profile: p).filter { $0.exercise?.kind != .plyo }.reduce(0) { $0 + $1.sets }
        let b = Templates.build(.lowerB, profile: p).filter { $0.exercise?.kind != .plyo }.reduce(0) { $0 + $1.sets }
        XCTAssertLessThan(b, a, "the second leg day is the lighter one")
    }
}
