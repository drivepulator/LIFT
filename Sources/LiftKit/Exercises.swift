import Foundation

/// The body parts LIFT ranks and counts volume for.
enum Muscle: String, Codable, CaseIterable, Identifiable {
    case chest, shoulders, back, posteriorChain, quads, arms, core, neck

    var id: String { rawValue }

    var name: String {
        switch self {
        case .chest: return "Chest"
        case .shoulders: return "Shoulders"
        case .back: return "Back"
        case .posteriorChain: return "Posterior chain"
        case .quads: return "Quads"
        case .arms: return "Arms"
        case .core: return "Core"
        case .neck: return "Neck"
        }
    }

    /// Weekly hard-set target range. Growth muscles get 10–20; quads get a
    /// maintenance dose because kickboxing already loads the legs.
    var weeklySetTarget: ClosedRange<Double> {
        switch self {
        case .chest, .back, .shoulders, .posteriorChain: return 10...20
        case .arms: return 6...14
        case .quads: return 4...10
        case .core, .neck: return 4...10
        }
    }

    /// Body parts that get a strength level (core and neck are tracked for volume only).
    static let ranked: [Muscle] = [.chest, .shoulders, .back, .posteriorChain, .quads, .arms]
}

enum ExerciseKind: String, Codable {
    case compound, accessory, plyo, cardio, core
}

enum Equipment: String, Codable, CaseIterable {
    case barbell, dumbbells, machines, cables, pullUpBar, bench, box, bike, bands
}

/// What the user trains with. Picked once in onboarding.
enum GymSetup: String, Codable, CaseIterable, Identifiable {
    case fullGym, dumbbells, home

    var id: String { rawValue }

    var name: String {
        switch self {
        case .fullGym: return "Full gym"
        case .dumbbells: return "Dumbbells + bench"
        case .home: return "Home / bodyweight"
        }
    }

    var detail: String {
        switch self {
        case .fullGym: return "Barbells, racks, cables, machines"
        case .dumbbells: return "Dumbbells, a bench and a pull-up bar"
        case .home: return "Pull-up bar and resistance bands"
        }
    }

    var equipment: Set<Equipment> {
        switch self {
        case .fullGym: return Set(Equipment.allCases)
        case .dumbbells: return [.dumbbells, .bench, .pullUpBar, .box, .bands]
        case .home: return [.pullUpBar, .bands]
        }
    }
}

/// How a set is measured.
enum SetUnit: String, Codable {
    case reps, contacts, minutes
}

struct Exercise: Identifiable, Hashable {
    let id: String
    let name: String
    let primary: [Muscle]
    let secondary: [Muscle]
    let kind: ExerciseKind
    let equipment: Set<Equipment>
    let repRange: ClosedRange<Int>
    /// Weight added when the rep range is beaten.
    let increment: Double
    /// Weights are rounded to this step.
    let step: Double
    let isLowerBody: Bool
    /// Load = body weight + added weight (pull-ups, dips).
    let isBodyweight: Bool
    /// Strength thresholds as a multiple of body weight for a man at the
    /// reference weight: [novice, intermediate, advanced, elite]. Nil = not ranked.
    let standard: [Double]?
    let restSeconds: Int
    let unit: SetUnit
    /// Starting weight before any history (kg).
    let startWeight: Double
    let cue: String

    func isAvailable(with gear: Set<Equipment>) -> Bool {
        equipment.isSubset(of: gear)
    }

    /// Whether the logger shows a weight. For bodyweight lifts it's the added weight.
    var usesWeight: Bool { unit == .reps && step > 0 }
}

enum ExerciseLibrary {
    static let all: [Exercise] = [
        // MARK: Push
        ex("bench", "Bench press", [.chest], [.shoulders, .arms], .compound, [.barbell, .bench], 6...10, 2.5, 2.5,
           standard: [0.75, 1.0, 1.5, 2.0], rest: 150, start: 20, cue: "Shoulder blades pinched, feet planted, bar to mid-chest."),
        ex("incline_bench", "Incline bench press", [.chest], [.shoulders, .arms], .compound, [.barbell, .bench], 6...10, 2.5, 2.5,
           standard: [0.6, 0.85, 1.25, 1.6], rest: 150, start: 20, cue: "Bench at 30°. Bar to upper chest."),
        ex("db_bench", "Dumbbell bench press", [.chest], [.shoulders, .arms], .compound, [.dumbbells, .bench], 8...12, 2, 2,
           standard: [0.5, 0.7, 1.0, 1.3], rest: 120, start: 16, cue: "Weight = both dumbbells together."),
        ex("db_incline", "Incline dumbbell press", [.chest], [.shoulders], .accessory, [.dumbbells, .bench], 8...12, 2, 2,
           standard: nil, rest: 90, start: 16, cue: "Weight = both dumbbells together."),
        ex("push_up", "Push-up", [.chest], [.shoulders, .arms, .core], .compound, [], 8...20, 0, 0, bodyweight: true,
           standard: nil, rest: 90, start: 0, cue: "Body in one line. Chest to a fist off the floor."),
        ex("ohp", "Overhead press", [.shoulders], [.arms, .core], .compound, [.barbell], 6...10, 2.5, 2.5,
           standard: [0.5, 0.75, 1.0, 1.25], rest: 150, start: 20, cue: "Squeeze glutes, press up and slightly back."),
        ex("db_ohp", "Dumbbell shoulder press", [.shoulders], [.arms], .compound, [.dumbbells], 8...12, 2, 2,
           standard: [0.35, 0.5, 0.7, 0.9], rest: 120, start: 12, cue: "Weight = both dumbbells together."),
        ex("pike_push_up", "Pike push-up", [.shoulders], [.arms], .compound, [], 6...15, 0, 0, bodyweight: true,
           standard: nil, rest: 90, start: 0, cue: "Hips high, head between the hands."),
        ex("dips", "Dips", [.chest, .arms], [.shoulders], .compound, [.pullUpBar], 6...12, 2.5, 2.5, bodyweight: true,
           standard: nil, rest: 120, start: 0, cue: "Lean slightly forward, shoulders down."),

        // MARK: Pull
        ex("row", "Barbell row", [.back], [.arms, .posteriorChain], .compound, [.barbell], 6...10, 2.5, 2.5,
           standard: [0.6, 0.9, 1.2, 1.5], rest: 150, start: 30, cue: "Torso ~45°, pull to the belly button."),
        ex("db_row", "One-arm dumbbell row", [.back], [.arms], .compound, [.dumbbells, .bench], 8...12, 2, 2,
           standard: [0.3, 0.45, 0.6, 0.8], rest: 90, start: 16, cue: "One dumbbell. Pull the elbow to the hip."),
        ex("pull_up", "Pull-up", [.back], [.arms], .compound, [.pullUpBar], 4...10, 2.5, 2.5, bodyweight: true,
           standard: [1.0, 1.25, 1.5, 1.75], rest: 150, start: 0, cue: "Full hang to chin over bar. Add weight when you hit 10."),
        ex("lat_pulldown", "Lat pulldown", [.back], [.arms], .compound, [.cables], 8...12, 5, 5,
           standard: nil, rest: 90, start: 30, cue: "Pull the bar to the top of the chest, elbows down."),
        ex("cable_row", "Seated cable row", [.back], [.arms], .compound, [.cables], 8...12, 5, 5,
           standard: nil, rest: 90, start: 30, cue: "Chest up, squeeze the shoulder blades."),
        ex("band_row", "Band row", [.back], [.arms], .accessory, [.bands], 12...20, 0, 0,
           standard: nil, rest: 60, start: 0, cue: "Pause one second with the hands at the ribs."),
        ex("face_pull", "Face pull", [.shoulders], [.back], .accessory, [.cables], 12...20, 2.5, 2.5,
           standard: nil, rest: 60, start: 10, cue: "Pull to the forehead, thumbs back. Balances all that punching."),
        ex("band_pull_apart", "Band pull-apart", [.shoulders], [.back], .accessory, [.bands], 15...25, 0, 0,
           standard: nil, rest: 45, start: 0, cue: "Arms straight, band to the chest."),

        // MARK: Legs and posterior chain
        ex("squat", "Back squat", [.quads], [.posteriorChain, .core], .compound, [.barbell], 5...8, 5, 2.5,
           standard: [1.0, 1.5, 2.0, 2.5], rest: 180, start: 20, lower: true, cue: "Break at hips and knees together, depth below parallel."),
        ex("front_squat", "Front squat", [.quads], [.core], .compound, [.barbell], 5...8, 5, 2.5,
           standard: [0.8, 1.2, 1.6, 2.0], rest: 180, start: 20, lower: true, cue: "Elbows high, torso upright."),
        ex("goblet_squat", "Goblet squat", [.quads], [.core], .compound, [.dumbbells], 8...15, 2, 2,
           standard: nil, rest: 90, start: 12, lower: true, cue: "Hold the dumbbell at the chest, sit between the heels."),
        ex("split_squat", "Bulgarian split squat", [.quads], [.posteriorChain], .compound, [.bench], 8...12, 2, 2,
           standard: nil, rest: 90, start: 0, lower: true, cue: "Back foot on the bench. Weight = both dumbbells, 0 for bodyweight."),
        ex("leg_press", "Leg press", [.quads], [.posteriorChain], .compound, [.machines], 8...12, 10, 5,
           standard: nil, rest: 120, start: 60, lower: true, cue: "Feet shoulder width, lower until hips start to curl."),
        ex("deadlift", "Deadlift", [.posteriorChain], [.back, .quads], .compound, [.barbell], 3...6, 5, 2.5,
           standard: [1.25, 1.75, 2.25, 3.0], rest: 180, start: 40, lower: true, cue: "Bar over mid-foot, push the floor away."),
        ex("rdl", "Romanian deadlift", [.posteriorChain], [.back], .compound, [.barbell], 6...10, 5, 2.5,
           standard: [0.9, 1.3, 1.7, 2.2], rest: 150, start: 40, lower: true, cue: "Soft knees, push the hips back until the hamstrings stretch."),
        ex("db_rdl", "Dumbbell Romanian deadlift", [.posteriorChain], [.back], .compound, [.dumbbells], 8...12, 2, 2,
           standard: [0.6, 0.9, 1.2, 1.5], rest: 120, start: 20, lower: true, cue: "Weight = both dumbbells together."),
        ex("hip_thrust", "Hip thrust", [.posteriorChain], [.quads], .compound, [.barbell, .bench], 8...12, 5, 2.5,
           standard: [1.0, 1.75, 2.5, 3.0], rest: 120, start: 40, lower: true, cue: "Upper back on the bench, chin tucked, lock out with the glutes."),
        ex("sl_hip_thrust", "Single-leg hip thrust", [.posteriorChain], [], .accessory, [], 10...20, 0, 0, bodyweight: true,
           standard: nil, rest: 60, start: 0, lower: true, cue: "Each side. Drive through the heel."),
        ex("nordic", "Nordic curl", [.posteriorChain], [], .accessory, [], 3...8, 0, 0, bodyweight: true,
           standard: nil, rest: 120, start: 0, lower: true, cue: "Anchor the heels, lower as slowly as you can. Cuts hamstring injuries in half."),
        ex("leg_curl", "Leg curl", [.posteriorChain], [], .accessory, [.machines], 10...15, 5, 2.5,
           standard: nil, rest: 75, start: 20, lower: true, cue: "Slow on the way down."),
        ex("back_extension", "Back extension", [.posteriorChain], [.back], .accessory, [.bench], 10...15, 2.5, 2.5,
           standard: nil, rest: 75, start: 0, lower: true, cue: "Round down, squeeze the glutes up. Add a plate when easy."),

        // MARK: Arms
        ex("curl", "Dumbbell curl", [.arms], [], .accessory, [.dumbbells], 10...15, 2, 2,
           standard: nil, rest: 60, start: 16, cue: "Weight = both dumbbells together. No swinging."),
        ex("band_curl", "Band curl", [.arms], [], .accessory, [.bands], 12...20, 0, 0,
           standard: nil, rest: 45, start: 0, cue: "Elbows pinned to the sides."),
        ex("pushdown", "Triceps pushdown", [.arms], [], .accessory, [.cables], 10...15, 2.5, 2.5,
           standard: nil, rest: 60, start: 15, cue: "Elbows still, full lockout."),
        ex("skull_crusher", "Dumbbell skull crusher", [.arms], [], .accessory, [.dumbbells, .bench], 10...15, 2, 2,
           standard: nil, rest: 60, start: 12, cue: "Weight = both dumbbells together."),
        ex("lateral_raise", "Lateral raise", [.shoulders], [], .accessory, [.dumbbells], 12...20, 2, 2,
           standard: nil, rest: 60, start: 10, cue: "Weight = both dumbbells together. Lead with the elbows."),

        // MARK: Core and neck
        ex("pallof", "Pallof press", [.core], [], .core, [.bands], 10...15, 0, 0,
           standard: nil, rest: 45, start: 0, cue: "Each side. Resist the twist; that's what holds your guard together."),
        ex("hanging_leg_raise", "Hanging leg raise", [.core], [], .core, [.pullUpBar], 8...15, 0, 0,
           standard: nil, rest: 60, start: 0, cue: "No swinging. Knees to chest if straight legs are too hard."),
        ex("plank", "Plank", [.core], [], .core, [], 30...60, 0, 0,
           standard: nil, rest: 45, start: 0, cue: "Reps = seconds. Squeeze glutes and abs."),
        ex("neck_flexion", "Neck curl", [.neck], [], .accessory, [], 15...25, 1.25, 1.25,
           standard: nil, rest: 45, start: 0, cue: "Lying on a bench, plate on the forehead on a towel. Slow."),
        ex("neck_extension", "Neck extension", [.neck], [], .accessory, [], 15...25, 1.25, 1.25,
           standard: nil, rest: 45, start: 0, cue: "Face down, plate on the back of the head on a towel. Slow."),

        // MARK: Plyometrics (counted in foot contacts)
        ex("box_jump", "Box jump", [.quads], [.posteriorChain], .plyo, [.box], 5...5, 0, 0,
           standard: nil, rest: 60, start: 0, lower: true, unit: .contacts, cue: "Max height, land soft, step down."),
        ex("squat_jump", "Squat jump", [.quads], [.posteriorChain], .plyo, [], 5...5, 0, 0,
           standard: nil, rest: 60, start: 0, lower: true, unit: .contacts, cue: "Quarter-squat, explode, stick the landing."),
        ex("broad_jump", "Broad jump", [.posteriorChain], [.quads], .plyo, [], 4...4, 0, 0,
           standard: nil, rest: 75, start: 0, lower: true, unit: .contacts, cue: "Swing the arms, jump far, land and hold."),
        ex("lateral_bound", "Lateral bound", [.posteriorChain], [.quads], .plyo, [], 6...6, 0, 0,
           standard: nil, rest: 60, start: 0, lower: true, unit: .contacts, cue: "Side to side, stick each landing for a second."),
        ex("plyo_push_up", "Plyo push-up", [.chest], [.arms], .plyo, [], 5...5, 0, 0,
           standard: nil, rest: 60, start: 0, unit: .contacts, cue: "Explode so the hands leave the floor."),

        // MARK: Cardio
        ex("zone2_bike", "Zone 2 bike or rower", [], [], .cardio, [.bike], 20...40, 0, 0,
           standard: nil, rest: 0, start: 0, unit: .minutes, cue: "Easy: you can talk in full sentences. Bike beats running for not hurting leg gains."),
        ex("zone2_walk", "Zone 2 incline walk", [], [], .cardio, [], 20...40, 0, 0,
           standard: nil, rest: 0, start: 0, unit: .minutes, cue: "Brisk uphill walk or very easy jog. Nose-breathing pace."),
    ]

    private static let byID: [String: Exercise] = Dictionary(uniqueKeysWithValues: all.map { ($0.id, $0) })

    static func get(_ id: String) -> Exercise? { byID[id] }

    /// Lifts with a strength standard, in display order.
    static var rankedLifts: [Exercise] { all.filter { $0.standard != nil } }

    // swiftlint:disable:next function_parameter_count
    private static func ex(_ id: String, _ name: String, _ primary: [Muscle], _ secondary: [Muscle],
                           _ kind: ExerciseKind, _ equipment: Set<Equipment>, _ reps: ClosedRange<Int>,
                           _ increment: Double, _ step: Double, bodyweight: Bool = false,
                           standard: [Double]?, rest: Int, start: Double, lower: Bool = false,
                           unit: SetUnit = .reps, cue: String) -> Exercise {
        Exercise(id: id, name: name, primary: primary, secondary: secondary, kind: kind, equipment: equipment,
                 repRange: reps, increment: increment, step: step, isLowerBody: lower, isBodyweight: bodyweight,
                 standard: standard, restSeconds: rest, unit: unit, startWeight: start, cue: cue)
    }
}

/// Rest between sets. Heavy compound lifts need 2–3 minutes to keep reps and strength gains up
/// (Schoenfeld 2016; de Salles 2009); single-joint and core work recover in about a minute.
enum Rest {
    /// The earliest point (seconds into rest) a heart-rate "you're recovered" cue may show.
    /// Heart rate settles well before the muscles do, so for compounds it never fires before 2 minutes.
    static func earliestHRCue(planned: Int, kind: ExerciseKind) -> Double {
        kind == .compound ? max(120, 0.8 * Double(planned)) : 45
    }
}
