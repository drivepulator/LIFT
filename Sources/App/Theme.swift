import SwiftUI
import UIKit

/// LIFT's design system: FIGHT's, with one change. The accent is electric blue where FIGHT's is red.
/// Surfaces, radii, button sizes and fonts match FIGHT exactly; the shared components are in FamilyStyle.swift.
enum Theme {
    static let accent = Color(red: 41 / 255.0, green: 121 / 255.0, blue: 255 / 255.0)

    static let canvas = Color(uiColor: UIColor { t in
        t.userInterfaceStyle == .dark
            ? UIColor(red: 18 / 255.0, green: 18 / 255.0, blue: 18 / 255.0, alpha: 1)
            : .systemGroupedBackground
    })
    static let card = Color(uiColor: UIColor { t in
        t.userInterfaceStyle == .dark
            ? UIColor(red: 30 / 255.0, green: 30 / 255.0, blue: 30 / 255.0, alpha: 1)
            : .secondarySystemGroupedBackground
    })
    static let raised = Color(uiColor: UIColor { t in
        t.userInterfaceStyle == .dark
            ? UIColor(red: 38 / 255.0, green: 38 / 255.0, blue: 38 / 255.0, alpha: 1)
            : .tertiarySystemGroupedBackground
    })

    static let cardRadius: CGFloat = 18

    static func number(_ size: CGFloat) -> Font {
        .system(size: size, weight: .heavy, design: .rounded).monospacedDigit()
    }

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

/// The one main action on a screen: full width, accent, at least 52 pt tall (same as FIGHT).
struct PrimaryButtonStyle: ButtonStyle {
    var tint: Color = Theme.accent

    func makeBody(configuration: Configuration) -> some View {
        StyledLabel(configuration: configuration, tint: tint)
    }

    private struct StyledLabel: View {
        let configuration: ButtonStyleConfiguration
        let tint: Color
        @Environment(\.isEnabled) private var isEnabled

        var body: some View {
            configuration.label
                .font(.headline)
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, minHeight: 52)
                .background(tint.opacity(configuration.isPressed ? 0.8 : 1),
                            in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .opacity(isEnabled ? 1 : 0.5)
                .scaleEffect(configuration.isPressed ? 0.98 : 1)
                .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
                .contentShape(Rectangle())
        }
    }
}

struct SecondaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.primary)
            .frame(maxWidth: .infinity, minHeight: 48)
            .background(Theme.raised.opacity(configuration.isPressed ? 0.7 : 1),
                        in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

struct Card<Content: View>: View {
    private let content: Content
    init(@ViewBuilder content: () -> Content) { self.content = content() }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) { content }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous))
    }
}

struct SectionTitle: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text.uppercased())
            .font(.caption.weight(.heavy))
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// A big tappable choice row used in setup and settings.
struct ChoiceRow: View {
    let title: String
    var detail: String? = nil
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.headline).foregroundStyle(.primary)
                    if let detail { Text(detail).font(.subheadline).foregroundStyle(.secondary) }
                }
                Spacer()
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .font(.title2)
                    .foregroundStyle(selected ? Theme.accent : Color.secondary)
            }
            .padding(16)
            .frame(maxWidth: .infinity, minHeight: 60)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(selected ? Theme.accent : Color.clear, lineWidth: 2))
        }
        .buttonStyle(.plain)
    }
}

/// Tucks advanced content away. Same look as FIGHT's AdvancedSection.
struct MoreSection<Content: View>: View {
    let title: String
    @AppStorage private var open: Bool
    private let content: Content

    init(_ title: String = "More", key: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self._open = AppStorage(wrappedValue: false, "lift.more.\(key)")
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Button {
                withAnimation(.easeInOut(duration: 0.25)) { open.toggle() }
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: "slider.horizontal.3").foregroundStyle(.secondary)
                    Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(.primary)
                    Spacer()
                    Image(systemName: "chevron.down")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.secondary)
                        .rotationEffect(.degrees(open ? 0 : -90))
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
                .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 14))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityValue(open ? "Expanded" : "Collapsed")
            if open { content.transition(.opacity.combined(with: .move(edge: .top))) }
        }
    }
}

enum Haptics {
    static func tap() { UIImpactFeedbackGenerator(style: .medium).impactOccurred() }
    static func success() { UINotificationFeedbackGenerator().notificationOccurred(.success) }
    static func warning() { UINotificationFeedbackGenerator().notificationOccurred(.warning) }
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
