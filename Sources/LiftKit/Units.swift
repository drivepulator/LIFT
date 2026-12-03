import Foundation

/// Display unit. Everything is stored in kg; lb users see and step through real lb loads.
enum WeightUnit: String, Codable, CaseIterable, Identifiable {
    case kg, lb

    var id: String { rawValue }
    var label: String { rawValue }
    var name: String { self == .kg ? "Kilograms" : "Pounds" }

    static let lbPerKg = 2.20462262

    /// Default from the phone's region (US → lb).
    static var regional: WeightUnit {
        Locale.current.measurementSystem == .us ? .lb : .kg
    }

    func show(_ kg: Double) -> Double { self == .kg ? kg : kg * Self.lbPerKg }
    func toKg(_ v: Double) -> Double { self == .kg ? v : v / Self.lbPerKg }

    /// "62.5" / "135"
    func number(_ kg: Double, decimals: Bool = true) -> String {
        let v = show(kg)
        if !decimals { return String(Int(v.rounded())) }
        let r = (v * 10).rounded() / 10
        return r.rounded() == r ? String(Int(r)) : String(format: "%.1f", r)
    }

    /// "62.5 kg" / "135 lb"
    func text(_ kg: Double, decimals: Bool = true) -> String { number(kg, decimals: decimals) + " " + label }

    // MARK: Steps and increments (in this unit)

    /// The smallest change you can make on the gym floor.
    func step(for ex: Exercise) -> Double {
        guard ex.step > 0 else { return 0 }
        if self == .kg { return ex.step }
        if ex.equipment.contains(.barbell) { return 5 }          // 2.5 lb plates each side
        if ex.equipment.contains(.dumbbells) { return 10 }       // pair of dumbbells, 5 lb jumps each
        if ex.equipment.contains(.machines) { return 10 }
        if ex.id.hasPrefix("neck") { return 2.5 }
        return 5
    }

    /// The jump after beating the rep range.
    func increment(for ex: Exercise) -> Double {
        guard ex.increment > 0 else { return 0 }
        if self == .kg { return ex.increment }
        if ex.equipment.contains(.barbell) { return ex.isLowerBody ? 10 : 5 }
        return step(for: ex)
    }

    func stepKg(for ex: Exercise) -> Double { toKg(step(for: ex)) }
    func incrementKg(for ex: Exercise) -> Double { toKg(increment(for: ex)) }

    /// Rounds a kg weight to a load you can actually build in this unit, returned in kg.
    func roundKg(_ kg: Double, for ex: Exercise) -> Double {
        let s = step(for: ex)
        guard s > 0 else { return max(0, kg) }
        let v = (show(kg) / s).rounded() * s
        return max(0, toKg(v))
    }

    // MARK: Barbell

    var bar: Double { self == .kg ? 20 : 45 }
    var barKg: Double { toKg(bar) }
    var plateSizes: [Double] { self == .kg ? [25, 20, 15, 10, 5, 2.5, 1.25] : [45, 35, 25, 10, 5, 2.5] }

    /// Plates per side for a total barbell load given in kg, in this unit.
    func plates(forKg kg: Double) -> [Double] {
        var side = (show(kg) - bar) / 2
        guard side > 0.01 else { return [] }
        var out: [Double] = []
        for p in plateSizes {
            while side >= p - 0.01 { out.append(p); side -= p }
        }
        return out
    }
}

/// The unit the UI is showing right now. Set by the store from the profile.
enum Units {
    static var current: WeightUnit = .kg
}
