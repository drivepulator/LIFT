import Foundation

enum Sex: String, Codable, CaseIterable, Identifiable {
    case male, female
    var id: String { rawValue }
    var name: String { self == .male ? "Male" : "Female" }
}

enum Experience: String, Codable, CaseIterable, Identifiable {
    case new, beginner, intermediate, advanced
    var id: String { rawValue }

    var name: String {
        switch self {
        case .new: return "Brand new"
        case .beginner: return "Under a year"
        case .intermediate: return "1–3 years"
        case .advanced: return "3+ years"
        }
    }

    var detail: String {
        switch self {
        case .new: return "Never lifted, or not in a long time"
        case .beginner: return "Some lifting, still learning the moves"
        case .intermediate: return "Comfortable with the big lifts"
        case .advanced: return "Years of consistent training"
        }
    }

    /// Plyometric foot contacts per lower-body session.
    var plyoContacts: Int {
        switch self {
        case .new: return 30
        case .beginner: return 40
        case .intermediate: return 50
        case .advanced: return 60
        }
    }
}

enum TimeOfDay: String, Codable, CaseIterable, Identifiable {
    case morning, evening
    var id: String { rawValue }
    var name: String { self == .morning ? "Morning" : "Evening" }
    var hour: Int { self == .morning ? 8 : 19 }
}

enum FightIntensity: String, Codable, CaseIterable, Identifiable {
    case technique, hard, sparring
    var id: String { rawValue }

    var name: String {
        switch self {
        case .technique: return "Technique"
        case .hard: return "Hard"
        case .sparring: return "Sparring"
        }
    }

    var detail: String {
        switch self {
        case .technique: return "Drills, light pads"
        case .hard: return "Bag, pads, conditioning"
        case .sparring: return "Sparring or fight rounds"
        }
    }

    /// Typical session RPE, used when the session isn't in Apple Health.
    var typicalRPE: Double {
        switch self {
        case .technique: return 5
        case .hard: return 7
        case .sparring: return 8
        }
    }
}

/// One weekly kickboxing class. Weekday: 1 = Monday … 7 = Sunday.
struct FightSession: Codable, Hashable, Identifiable {
    var weekday: Int
    var time: TimeOfDay
    var intensity: FightIntensity
    var minutes: Int = 75

    var id: Int { weekday }
}

struct Profile: Codable, Equatable {
    var name: String = ""
    var sex: Sex = .male
    var bodyWeight: Double = 80
    var age: Int = 25
    var experience: Experience = .beginner
    var fightSessions: [FightSession] = []
    var gymDays: Int = 3
    var setup: GymSetup = .fullGym
    var restingHR: Int = 60
    var maxHR: Int = 190
    var fightDate: Date?
    var deloadUntil: Date?
    /// Weights the user said they can do, keyed by exercise ID (kg × 5 reps).
    var seedWeights: [String: Double] = [:]
    var createdAt: Date = Date()
    /// Optional so profiles saved before these settings existed still load.
    var unitRaw: WeightUnit?
    var squatRaw: Bool?
    /// Exercise swaps that stick: the plan's pick → the user's choice.
    var swapsRaw: [String: String]?
    /// Weight to make for the fight, kg. With a fight date, turns on weight-cut mode.
    var weighInTarget: Double?
    /// Most minutes a gym session should take. nil = no limit.
    var sessionMinutes: Int?
    /// Training reminders: on/off, and the time per weekday (1 = Monday) in minutes after midnight.
    var remindersOn: Bool?
    var reminderTimes: [Int: Int]?

    var units: WeightUnit {
        get { unitRaw ?? .kg }
        set { unitRaw = newValue }
    }

    /// Adds a light front squat to leg day so quads get a level.
    var includeSquat: Bool {
        get { squatRaw ?? false }
        set { squatRaw = newValue }
    }

    var swaps: [String: String] {
        get { swapsRaw ?? [:] }
        set { swapsRaw = newValue.isEmpty ? nil : newValue }
    }

    /// Remembers a swap made in the logger. Swapping back to the plan's pick forgets it.
    mutating func recordSwap(from old: String, to new: String) {
        let root = swaps.first { $0.value == old }?.key ?? old
        swaps[root] = root == new ? nil : new
    }

    var gear: Set<Equipment> { setup.equipment }

    /// Tanaka: 208 − 0.7 × age.
    static func estimatedMaxHR(age: Int) -> Int { Int((208 - 0.7 * Double(age)).rounded()) }

    var fightsByDay: [Int: FightSession] {
        Dictionary(fightSessions.map { ($0.weekday, $0) }, uniquingKeysWith: { a, _ in a })
    }

    func fightSession(on weekday: Int) -> FightSession? {
        fightSessions.first { $0.weekday == weekday }
    }
}

/// One logged set.
struct LoggedSet: Codable, Hashable, Identifiable {
    var id = UUID()
    var exerciseID: String
    /// Added weight in kg (0 for bodyweight-only work).
    var weight: Double
    /// Reps, foot contacts or minutes depending on the exercise unit.
    var reps: Int
    /// Reps in reserve: 0 = max, 1–2 = good, 3 = easy. Nil = not rated.
    var rir: Int?
    var isWarmup: Bool = false
    var completedAt: Date = Date()
    /// Heart rate when the set ended (for rest recovery).
    var endHR: Int?
    /// Heart rate 60 s into the following rest.
    var recoveryHR: Int?
}

struct HRSample: Codable, Hashable {
    var t: TimeInterval
    var bpm: Int
}

/// A finished gym session.
struct WorkoutSession: Codable, Identifiable, Hashable {
    var id = UUID()
    var start: Date
    var end: Date
    var sessionType: SessionType
    var sets: [LoggedSet]
    var hr: [HRSample] = []
    /// Session RPE 1–10 (optional).
    var rpe: Double?
    var notes: String = ""
    var savedToHealth: Bool = false

    var minutes: Double { max(1, end.timeIntervalSince(start) / 60) }
    var workSets: [LoggedSet] { sets.filter { !$0.isWarmup } }
    var averageHR: Int? {
        let v = hr.map(\.bpm).filter { $0 > 0 }
        return v.isEmpty ? nil : v.reduce(0, +) / v.count
    }
    var maxHR: Int? { hr.map(\.bpm).max() }
    var exerciseIDs: [String] {
        var seen = Set<String>()
        return sets.compactMap { seen.insert($0.exerciseID).inserted ? $0.exerciseID : nil }
    }
}

/// A morning check: all optional except the date.
struct MorningCheck: Codable, Identifiable, Hashable {
    var id = UUID()
    var date: Date = Date()
    var sleepHours: Double?
    /// 1 = fresh … 5 = very sore.
    var soreness: Int?
    var legsSore: Bool = false
    var restingHR: Int?
    var hrv: Double?
    /// "rmssd" (60 s strap reading) or "sdnn" (Apple Watch via Health). They're different measures,
    /// so each is only ever compared with its own history. nil on checks saved before this existed.
    var hrvMethod: String?
}

/// A kickboxing session counted for training load (from Apple Health or the schedule).
struct FightLoad: Codable, Hashable {
    var date: Date
    var minutes: Double
    var averageHR: Int?
    var rpe: Double
    var fromHealth: Bool
    var isSparring: Bool
    /// FIGHT's own load and hard flag for sessions it recorded (nil from Health or the schedule).
    var load: Double? = nil
    var hard: Bool? = nil

    /// Hard for readiness: FIGHT's own call when it recorded it, otherwise an effort of 7+.
    var isHard: Bool { hard ?? (rpe >= 7) }
}
