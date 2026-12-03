import SwiftUI

// The family look, ported from FIGHT (Theme.swift, SimpleUI.swift, HoldCountdown.swift) so both apps
// feel like one product. Only the accent differs: FIGHT is red, LIFT is blue. When one app's version
// of these changes, copy it across.

// MARK: - Cards

/// The standard rounded card used across the app.
struct CardBackground: ViewModifier {
    var tint: Color? = nil
    func body(content: Content) -> some View {
        content
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background((tint ?? Theme.card).opacity(tint == nil ? 1 : 0.12),
                        in: RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous))
    }
}

extension View {
    func card(tint: Color? = nil) -> some View { modifier(CardBackground(tint: tint)) }
}

// MARK: - Numbers

/// A big number with a small label under it.
struct BigNumber: View {
    let value: String
    let label: String
    var size: CGFloat = 26

    var body: some View {
        VStack(spacing: 2) {
            Text(value)
                .font(Theme.number(size))
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Heart rate

/// Heart-rate zones by % of max, with FIGHT's names and colours.
struct HRZone {
    let number: Int
    let name: String
    let color: Color

    static func of(_ bpm: Int, maxHR: Int) -> HRZone {
        let pct = Double(bpm) / Double(max(maxHR, 1))
        switch pct {
        case ..<0.60: return HRZone(number: 1, name: "Zone 1 • Recovery", color: .blue)
        case ..<0.70: return HRZone(number: 2, name: "Zone 2 • Aerobic Base", color: .green)
        case ..<0.80: return HRZone(number: 3, name: "Zone 3 • Tempo", color: .yellow)
        case ..<0.90: return HRZone(number: 4, name: "Zone 4 • Threshold", color: .orange)
        default: return HRZone(number: 5, name: "Zone 5 • Anaerobic Peak", color: .red)
        }
    }
}

/// Live heart rate in a band tinted by the zone you're in (FIGHT's LiveZoneBand).
/// `compact` is the one-line version the logger uses so the numbers stay on screen.
struct LiveZoneBand: View {
    let bpm: Int
    let maxHR: Int
    let average: Int
    let maximum: Int
    var compact = false
    /// Off when idle (no workout running), so there's no empty avg/max.
    var showStats = true
    @ScaledMetric(relativeTo: .largeTitle) private var size: CGFloat = 72

    var body: some View {
        let live = bpm > 0
        let zone = HRZone.of(bpm, maxHR: maxHR)
        let color = live ? zone.color : Color.secondary
        Group {
            if compact {
                HStack(spacing: 10) {
                    Image(systemName: "heart.fill")
                        .foregroundStyle(color)
                        .symbolEffect(.pulse, isActive: live)
                    Text(live ? "\(bpm)" : "--")
                        .font(Theme.number(30))
                        .contentTransition(.numericText())
                        .animation(.default, value: bpm)
                    Text(live ? "Z\(zone.number)" : "No signal")
                        .font(.caption.weight(.bold))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(color.opacity(0.22), in: Capsule())
                        .foregroundStyle(color)
                    Spacer()
                    BigNumber(value: average > 0 ? "\(average)" : "--", label: "avg", size: 17).frame(width: 44)
                    BigNumber(value: maximum > 0 ? "\(maximum)" : "--", label: "max", size: 17).frame(width: 44)
                }
                .padding(.vertical, 8)
                .padding(.horizontal, 14)
            } else {
                VStack(spacing: 8) {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Image(systemName: "heart.fill")
                            .font(.title2)
                            .foregroundStyle(color)
                            .symbolEffect(.pulse, isActive: live)
                        Text(live ? "\(bpm)" : "--")
                            .font(Theme.number(size))
                            .contentTransition(.numericText())
                            .animation(.default, value: bpm)
                            .lineLimit(1)
                            .minimumScaleFactor(0.5)
                        Text("bpm").font(.headline).foregroundStyle(.secondary)
                    }
                    Text(live ? zone.name : "No signal")
                        .font(.subheadline.weight(.bold))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 4)
                        .background(color.opacity(0.22), in: Capsule())
                        .foregroundStyle(color)
                    if showStats {
                        HStack {
                            BigNumber(value: average > 0 ? "\(average)" : "--", label: "avg", size: 20)
                            BigNumber(value: maximum > 0 ? "\(maximum)" : "--", label: "max", size: 20)
                        }
                    }
                }
                .padding(.vertical, 18)
                .padding(.horizontal, 12)
            }
        }
        .frame(maxWidth: .infinity)
        .background(color.opacity(0.12), in: RoundedRectangle(cornerRadius: compact ? 16 : 22, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: compact ? 16 : 22, style: .continuous)
            .strokeBorder(color.opacity(0.5), lineWidth: 1.5))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(live ? "Heart rate \(bpm), \(zone.name). Average \(average), max \(maximum)." : "No heart-rate signal")
    }
}

// MARK: - Hold to end

/// The "hold to end" countdown, kept apart from the button's looks so redraws can't reset it.
@MainActor
final class HoldCountdown: ObservableObject {
    let seconds: Int
    /// Seconds left while held (3, 2, 1); nil when not held.
    @Published private(set) var remaining: Int?
    /// Bumped each time a hold runs all the way (for the success buzz).
    @Published private(set) var completions = 0
    var onComplete: (() -> Void)?
    private var task: Task<Void, Never>?

    init(seconds: Int = 3) { self.seconds = max(1, seconds) }

    var isHolding: Bool { remaining != nil }

    func press() {
        guard task == nil else { return }
        remaining = seconds
        let total = seconds
        task = Task { @MainActor [weak self] in
            for left in stride(from: total - 1, through: 0, by: -1) {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                guard let self, !Task.isCancelled else { return }
                if left == 0 {
                    self.task = nil
                    self.remaining = nil
                    self.completions += 1
                    self.onComplete?()
                    return
                }
                self.remaining = left
            }
        }
    }

    func release() {
        task?.cancel()
        task = nil
        remaining = nil
    }
}

/// Press and hold to end, so a sweaty hand can't stop a session by accident.
struct HoldToEndButton: View {
    var title = "Hold to finish"
    var height: CGFloat = 56
    var tint: Color = Theme.accent
    let action: () -> Void

    @StateObject private var hold = HoldCountdown(seconds: 3)
    @GestureState private var pressing = false
    @State private var progress: CGFloat = 0

    var body: some View {
        ZStack {
            Label(title, systemImage: "flag.checkered").font(.headline)
                .opacity(hold.isHolding ? 0 : 1)
            VStack(spacing: 2) {
                Text("\(hold.remaining ?? hold.seconds)")
                    .font(Theme.number(28))
                    .contentTransition(.numericText(countsDown: true))
                    .animation(.default, value: hold.remaining)
            }
            .opacity(hold.isHolding ? 1 : 0)
        }
        .foregroundStyle(.primary)
        .frame(maxWidth: .infinity)
        .frame(height: height)
        .background(alignment: .leading) {
            GeometryReader { g in
                tint.opacity(0.4).frame(width: g.size.width * progress)
            }
        }
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(tint, lineWidth: 2.5))
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay {
            Color.clear
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .local)
                    .updating($pressing) { _, state, _ in state = true })
        }
        .onChange(of: pressing) { _, isPressing in
            if isPressing {
                hold.onComplete = action
                hold.press()
                withAnimation(.linear(duration: Double(hold.seconds))) { progress = 1 }
            } else {
                hold.release()
                withAnimation(.easeOut(duration: 0.2)) { progress = 0 }
            }
        }
        .onChange(of: hold.completions) { _, _ in progress = 0 }
        .sensoryFeedback(trigger: hold.remaining) { _, new in
            guard let new else { return nil }
            return .impact(weight: .heavy, intensity: new == 1 ? 1.0 : 0.75)
        }
        .sensoryFeedback(.success, trigger: hold.completions)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Finish workout")
        .accessibilityHint("Press and hold for \(hold.seconds) seconds")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { action() }
    }
}

// MARK: - Unit switch

/// A small unit switch next to a number: tap it or swipe it up/down to roll between kg and lb.
struct UnitChip: View {
    @Binding var unit: WeightUnit
    @State private var direction: Edge = .bottom

    var body: some View {
        HStack(spacing: 3) {
            Text(unit.label)
                .font(.subheadline.weight(.bold))
                .id(unit)
                .transition(.asymmetric(insertion: .move(edge: direction).combined(with: .opacity),
                                        removal: .move(edge: direction == .bottom ? .top : .bottom).combined(with: .opacity)))
            Image(systemName: "chevron.up.chevron.down")
                .font(.caption2.weight(.bold))
                .foregroundStyle(.secondary)
        }
        .frame(minWidth: 52, minHeight: 32)
        .padding(.horizontal, 6)
        .background(Color(.tertiarySystemFill), in: Capsule())
        .clipShape(Capsule())
        .contentShape(Capsule())
        .onTapGesture { flip(up: true) }
        .gesture(DragGesture(minimumDistance: 8).onEnded { v in
            if abs(v.translation.height) > abs(v.translation.width) { flip(up: v.translation.height < 0) }
        })
        .sensoryFeedback(.selection, trigger: unit)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Weight unit")
        .accessibilityValue(unit.name)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { flip(up: true) }
    }

    private func flip(up: Bool) {
        direction = up ? .bottom : .top
        withAnimation(.snappy(duration: 0.22)) { unit = unit == .kg ? .lb : .kg }
    }
}
