import XCTest

/// The planned week LIFT shares with FEAST, and weigh-ins coming back from FIGHT and FEAST.
final class FamilyPlanTests: XCTestCase {
    private let cal: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }()
    /// Thursday 3 December 2026, 09:00.
    private var now: Date { cal.date(from: DateComponents(year: 2026, month: 12, day: 3, hour: 9))! }

    func testUpcomingWeek() {
        let plan = [
            // Thursday: sparring in the morning, gym in the evening.
            DayPlan(weekday: 4, fight: FightSession(weekday: 4, time: .morning, intensity: .sparring, minutes: 90),
                    gym: .upperA, gymTime: .evening, lightLegs: false, zone2: false, note: ""),
            // Saturday: gym with no class, so no planned time.
            DayPlan(weekday: 6, fight: nil, gym: .lower, gymTime: nil, lightLegs: false, zone2: false, note: ""),
            // Sunday: zone 2 only, not shared.
            DayPlan(weekday: 7, fight: nil, gym: nil, gymTime: nil, lightLegs: false, zone2: true, note: ""),
            // Monday: technique class.
            DayPlan(weekday: 1, fight: FightSession(weekday: 1, time: .evening, intensity: .technique),
                    gym: nil, gymTime: nil, lightLegs: false, zone2: false, note: "")
        ]
        let u = FamilyLink.upcoming(plan: plan, now: now, calendar: cal)
        XCTAssertEqual(u.count, 4)
        XCTAssertEqual(u[0].kind, .sparring)
        XCTAssertEqual(u[0].intensity, .hard)
        XCTAssertEqual(u[0].minutes, 90)
        XCTAssertEqual(cal.component(.hour, from: u[0].date), 8)
        XCTAssertEqual(u[1].kind, .gym)
        XCTAssertEqual(u[1].intensity, .moderate)
        XCTAssertEqual(cal.component(.hour, from: u[1].date), 19)
        XCTAssertEqual(cal.component(.day, from: u[2].date), 5) // Saturday
        XCTAssertEqual(cal.component(.hour, from: u[2].date), 19)
        XCTAssertEqual(u[3].kind, .kickboxing)
        XCTAssertEqual(u[3].intensity, .moderate)
        XCTAssertEqual(cal.component(.day, from: u[3].date), 7) // Monday
        XCTAssertTrue(u.allSatisfy { $0.date < now.addingTimeInterval(7 * 86_400) })
    }

    func testWeighInsFromFightAndFeast() {
        var f = FamilyFile()
        f.apps[FamilyLink.fight] = FamilyEntry(app: FamilyLink.fight, updated: now, bodyWeight: 81, bodyWeightDate: now)
        f.apps[FamilyLink.feast] = FamilyEntry(app: FamilyLink.feast, updated: now, bodyWeight: 80.6, bodyWeightDate: now)
        f.apps[FamilyLink.lift] = FamilyEntry(app: FamilyLink.lift, updated: now, bodyWeight: 99, bodyWeightDate: now)
        let w = FamilyLink.weighIns(f)
        XCTAssertEqual(Set(w.map(\.kg)), [81, 80.6])
        XCTAssertEqual(w.first { $0.kg == 80.6 }?.source, .feast)
        XCTAssertTrue(FamilyLink.weighIns(nil).isEmpty)
    }

    /// A file from before `upcoming` existed still reads, and FEAST's field survives LIFT's rewrite.
    func testContractCompatibility() throws {
        let old = #"{"version":1,"apps":{"fight":{"app":"fight","updated":0,"sessions":[]}}}"#
        var f = try JSONDecoder().decode(FamilyFile.self, from: Data(old.utf8))
        XCTAssertNil(f.apps["fight"]?.upcoming)
        var lift = FamilyEntry(app: FamilyLink.lift, updated: now)
        lift.upcoming = [FamilyPlannedSession(date: now, minutes: 60, kind: .gym, intensity: .moderate)]
        f = FamilyLink.merged(f, with: lift)
        let back = try JSONDecoder().decode(FamilyFile.self, from: JSONEncoder().encode(f))
        XCTAssertEqual(back.apps["lift"]?.upcoming?.count, 1)
        XCTAssertNotNil(back.apps["fight"])
    }
}
