import Foundation

/// A Bluetooth device seen while looking for a heart-rate sensor.
struct StrapCandidate: Identifiable, Equatable {
    let id: UUID
    var name: String
    var rssi: Int
    /// It advertises the Heart Rate service (0x180D).
    var advertisesHR: Bool
    /// Already connected to the phone (a watch broadcasting heart rate, or a strap another app uses).
    var alreadyConnected: Bool = false

    var looksLikeHeartRate: Bool { StrapMatch.looksLikeHeartRate(name: name) }
    var isLikely: Bool { advertisesHR || alreadyConnected || looksLikeHeartRate }
}

/// Finding the right heart-rate device. Many watches (Garmin included) and some straps don't advertise
/// the Heart Rate service until connected, so LIFT scans everything and ranks by what each device says
/// and what it's called. Same approach as FIGHT.
enum StrapMatch {
    static let nameHints = [
        "hrm", "heart", "pulse", "polar", "garmin", "forerunner", "fenix", "fēnix", "venu", "vivoactive",
        "instinct", "epix", "enduro", "wahoo", "tickr", "whoop", "suunto", "coros", "scosche", "rhythm",
        "verity", "magene", "amazfit", "zepp", "xoss", "moofit", "cycplus", "kalenji", "decathlon",
        "chileaf", "coospo", "bryton", "lezyne", "myzone", "h10", "h9", "h7", "oh1", "armband", "strap"
    ]

    static func looksLikeHeartRate(name: String?) -> Bool {
        guard let n = name?.lowercased(), !n.isEmpty else { return false }
        if nameHints.contains(where: { n.contains($0) }) { return true }
        return n.range(of: #"\bhr\b"#, options: .regularExpression) != nil
    }

    /// Likely sensors first, then the strongest signal.
    static func sorted(_ c: [StrapCandidate]) -> [StrapCandidate] {
        c.sorted {
            if $0.isLikely != $1.isLikely { return $0.isLikely }
            if $0.advertisesHR != $1.advertisesHR { return $0.advertisesHR }
            return $0.rssi > $1.rssi
        }
    }

    /// The device to connect to without asking, if there's a safe choice.
    /// - A device paired before (by id, or by name since some watches change id): only that one.
    /// - Nothing paired: the one heart-rate device already connected to the phone, or else the one
    ///   device nearby that advertises heart rate. Two or more is a choice for the user.
    static func autoPick(_ c: [StrapCandidate], savedID: UUID?, savedName: String?) -> UUID? {
        if savedID != nil || savedName != nil {
            if let id = savedID, c.contains(where: { $0.id == id }) { return id }
            if let n = savedName?.lowercased(), !n.isEmpty {
                return c.first { $0.name.lowercased() == n && $0.isLikely }?.id
            }
            return nil
        }
        let connected = c.filter { $0.alreadyConnected && $0.advertisesHR }
        if connected.count == 1 { return connected[0].id }
        if !connected.isEmpty { return nil }
        let hr = c.filter(\.advertisesHR)
        return hr.count == 1 ? hr[0].id : nil
    }
}
