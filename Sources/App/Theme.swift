import SwiftUI
import UIKit

/// LIFT's brand: what makes the shared family look (Family/FamilyUI.swift) LIFT rather than FIGHT.
enum Brand {
    /// Electric blue. FIGHT's is red; everything else is shared.
    static let accent = Color(red: 41 / 255.0, green: 121 / 255.0, blue: 255 / 255.0)
    /// Where "More" sections remember being open.
    static let moreKeyPrefix = "lift.more."
}

/// LIFT's colours and fonts. Surfaces and type come from the shared family theme.
enum Theme {
    static let accent = Brand.accent
    static let canvas = FamilyTheme.canvas
    static let card = FamilyTheme.card
    static let raised = FamilyTheme.raised
    static let cardRadius = FamilyTheme.cardRadius

    static func number(_ size: CGFloat) -> Font { FamilyTheme.number(size) }

    static func color(_ level: StrengthLevel?) -> Color {
        switch level {
        case .beginner?: return Color(white: 0.55)
        case .novice?: return Color(red: 0.80, green: 0.50, blue: 0.25)
        case .intermediate?: return Color(red: 0.72, green: 0.75, blue: 0.80)
        case .advanced?: return Color(red: 0.95, green: 0.75, blue: 0.20)
        case .elite?: return Color(red: 0.91, green: 0.15, blue: 0.18)
        case nil: return Color(white: 0.3)
        }
    }

    static func color(_ verdict: Readiness.Verdict) -> Color {
        switch verdict {
        case .primed: return .green
        case .good: return accent
        case .easy: return .orange
        case .recover: return .red
        }
    }
}

extension UnitChip {
    /// kg ⇄ lb.
    init(unit: Binding<WeightUnit>) {
        self.init(metric: WeightUnit.kg.label, imperial: WeightUnit.lb.label,
                  isImperial: Binding(get: { unit.wrappedValue == .lb }, set: { unit.wrappedValue = $0 ? .lb : .kg }),
                  accessibilityName: "Weight unit")
    }
}

extension Double {
    /// A plain number: "60", "62.5" (body weight in steppers, counts).
    var kg: String { Coach.fmt(self) }
    /// A kg value in the user's unit, number only: "62.5" / "135".
    var wt: String { Units.current.number(self) }
    /// A kg value in the user's unit with its label: "62.5 kg" / "135 lb".
    var wtu: String { Units.current.text(self) }
    /// Rounded to a whole number, with label (estimated maxes, standards).
    var wtr: String { Units.current.text(self, decimals: false) }

    func rounded(toStep step: Double) -> Double {
        step > 0 ? (self / step).rounded() * step : self
    }
}
