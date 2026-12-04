import Foundation

/// Everything LIFT knows, in one JSON file you can keep in Files or iCloud Drive and restore later.
struct Backup: Codable {
    var app = "LIFT"
    var version = 1
    var exported: Date
    var profile: Profile?
    var sessions: [WorkoutSession]
    var checks: [MorningCheck]
    var weighIns: [WeighIn]

    enum Problem: LocalizedError {
        case notLift, newer
        var errorDescription: String? {
            switch self {
            case .notLift: return "That file isn't a LIFT backup."
            case .newer: return "That backup is from a newer LIFT. Update the app first."
            }
        }
    }

    func encoded() throws -> Data {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try e.encode(self)
    }

    static func decode(_ data: Data) throws -> Backup {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        let b: Backup
        do { b = try d.decode(Backup.self, from: data) } catch { throw Problem.notLift }
        guard b.app == "LIFT" else { throw Problem.notLift }
        guard b.version <= 1 else { throw Problem.newer }
        return b
    }

    static func fileName(_ date: Date = Date()) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return "LIFT backup \(f.string(from: date)).json"
    }
}
