import SwiftUI

/// Where you are in the app. Same shape as FIGHT's AppNavigation: two tabs, a Start button, You as a sheet.
@MainActor
final class AppNav: ObservableObject {
    enum Tab { case today, progress }
    enum ProgressSegment { case sessions, trends }

    @Published var tab: Tab = .today
    @Published var progressSegment: ProgressSegment = .trends
    @Published var showingYou = false
    @Published var showingStart = false
}

/// Today · START · Progress. The same bar as FIGHT's Corner · START · Record, in blue.
struct LiftTabBar: View {
    @EnvironmentObject private var nav: AppNav
    /// Height above the home indicator, for content margins.
    static let height: CGFloat = 62

    var body: some View {
        HStack(alignment: .center, spacing: 0) {
            tab(.today, title: "Today", icon: "bolt.fill")
            Button {
                nav.tab = .today
                nav.showingStart = true
            } label: {
                ZStack {
                    Circle().fill(Theme.accent).frame(width: 64, height: 64)
                    Image(systemName: "play.fill").font(.title2.weight(.bold)).foregroundStyle(.white)
                }
                .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .offset(y: -12)
            .frame(width: 96)
            .accessibilityLabel("Start workout")
            .sensoryFeedback(.impact(weight: .medium), trigger: nav.showingStart)
            tab(.progress, title: "Progress", icon: "chart.bar.fill")
        }
        .padding(.horizontal, 24)
        .padding(.top, 6)
        .frame(maxWidth: .infinity)
        .background(.bar)
        .overlay(alignment: .top) { Divider() }
    }

    private func tab(_ t: AppNav.Tab, title: String, icon: String) -> some View {
        let selected = nav.tab == t
        return Button {
            nav.tab = t
        } label: {
            VStack(spacing: 3) {
                Image(systemName: icon).font(.title3)
                Text(title).font(.caption2.weight(.semibold))
            }
            .frame(maxWidth: .infinity, minHeight: 48)
            .foregroundStyle(selected ? Theme.accent : Color.secondary)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// Your initials in the top corner: opens You (profile and settings).
struct AvatarButton: View {
    @EnvironmentObject private var store: Store
    @EnvironmentObject private var nav: AppNav

    private var initials: String {
        let parts = (store.profile?.name ?? "").split(separator: " ").prefix(2)
        return parts.compactMap { $0.first }.map { String($0) }.joined().uppercased()
    }

    var body: some View {
        Button {
            nav.showingYou = true
        } label: {
            Group {
                if initials.isEmpty {
                    Image(systemName: "person.fill").font(.caption.weight(.bold))
                } else {
                    Text(initials).font(.caption.weight(.bold))
                }
            }
            .foregroundStyle(.white)
            .frame(width: 34, height: 34)
            .background(Theme.accent, in: Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("You and settings")
    }
}

/// Strap status in the top corner, like FIGHT's Sensors button.
struct StrapButton: View {
    @EnvironmentObject private var monitor: HeartRateMonitor
    var demo = false
    @State private var showing = false

    var body: some View {
        Button { showing = true } label: {
            Label("Heart-rate strap", systemImage: monitor.isConnected ? "heart.circle.fill" : "antenna.radiowaves.left.and.right")
        }
        .sheet(isPresented: $showing) { StrapView().presentationDetents([.medium, .large]) }
        .task { if demo && Demo.at("strap") { showing = true } }
    }
}

extension View {
    /// The family toolbar: strap and your initials, top right.
    func familyToolbar(demoStrap: Bool = false) -> some View {
        toolbar {
            ToolbarItem(placement: .topBarTrailing) { StrapButton(demo: demoStrap) }
            ToolbarItem(placement: .topBarTrailing) { AvatarButton() }
        }
    }
}

/// What the Start button opens: today's session first, everything else under it.
struct StartSheet: View {
    @EnvironmentObject private var store: Store
    @EnvironmentObject private var monitor: HeartRateMonitor
    @Environment(\.dismiss) private var dismiss
    let start: (SessionType, SessionMode, Bool) -> Void

    var body: some View {
        let advice = store.advice
        let others = (SessionType.rotation(gymDays: store.profile?.gymDays ?? 3) + [.zone2]).filter { $0 != advice.session }
        NavigationStack {
            ScrollView {
                VStack(spacing: 12) {
                    if let s = advice.session {
                        VStack(alignment: .leading, spacing: 12) {
                            Text("TODAY").font(.caption.weight(.heavy)).foregroundStyle(Theme.accent)
                            tileLabel(s, detail: advice.mode == .normal ? s.focus : "\(advice.mode.label) · \(s.focus)")
                            Button {
                                go { start(s, advice.mode, advice.light) }
                            } label: {
                                Label("Start \(s == .zone2 ? "cardio" : "workout")", systemImage: "play.fill")
                            }
                            .buttonStyle(PrimaryButtonStyle())
                        }
                        .card()
                    } else {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("TODAY").font(.caption.weight(.heavy)).foregroundStyle(Theme.accent)
                            Text(advice.title).font(.title3.weight(.bold))
                            Text("You can still train. Pick a session below.").font(.subheadline).foregroundStyle(.secondary)
                        }
                        .card()
                    }
                    ForEach(others) { t in
                        Button {
                            go { start(t, .normal, false) }
                        } label: {
                            HStack {
                                tileLabel(t, detail: t.focus)
                                Image(systemName: "chevron.right").font(.subheadline.weight(.semibold)).foregroundStyle(.tertiary)
                            }
                            .card()
                        }
                        .buttonStyle(.plain)
                    }
                    if !monitor.isConnected {
                        Text("No heart-rate strap connected. You can still train; heart rate just won't be recorded.")
                            .font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center).padding(.top, 4)
                    }
                }
                .padding()
            }
            .background(Theme.canvas.ignoresSafeArea())
            .navigationTitle("Start")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } } }
        }
        .presentationDragIndicator(.visible)
    }

    /// Close the sheet first, then open the logger, so the two presentations don't collide.
    private func go(_ action: @escaping () -> Void) {
        dismiss()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: action)
    }

    private func tileLabel(_ t: SessionType, detail: String) -> some View {
        HStack(spacing: 14) {
            Image(systemName: t.symbol).font(.title2.weight(.semibold)).foregroundStyle(Theme.accent).frame(width: 44)
            VStack(alignment: .leading, spacing: 2) {
                Text(t.name).font(.title3.weight(.bold)).foregroundStyle(.primary)
                Text(detail).font(.subheadline).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
    }
}
