import WidgetKit
import SwiftUI
import ActivityKit

@main
struct LiftWidgetBundle: WidgetBundle {
    var body: some Widget {
        LiftTodayWidget()
        LiftLiveActivityWidget()
    }
}

private let accent = Color(red: 41 / 255.0, green: 121 / 255.0, blue: 255 / 255.0)

private let warm = Color.orange

private extension LiftActivityAttributes.ContentState {
    var isLifting: Bool { stage == "lifting" }
    /// Orange for anything that's warm-up, blue for working sets.
    var tint: Color { (stage == "warmup" || isWarmupSet) ? warm : accent }
}

/// Log sets from the Lock Screen without unlocking. During the warm-up it only offers "I'm warm",
/// and during the countdown nothing, so a set can't be logged before the app is ready for it.
struct LiftLiveActivityWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: LiftActivityAttributes.self) { context in
            let s = context.state
            VStack(spacing: 10) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(s.setLabel.uppercased()).font(.caption2.weight(.heavy)).foregroundStyle(s.tint)
                        Text(s.exercise).font(.headline).lineLimit(1)
                        Text(s.target)
                            .font(s.stage == "warmup" ? Font.subheadline.weight(.semibold)
                                  : Font.system(size: 26, weight: .heavy, design: .rounded).monospacedDigit())
                            .lineLimit(1)
                    }
                    Spacer()
                    VStack(alignment: .trailing, spacing: 2) {
                        if s.stage == "countdown", let end = s.countdownEnd, end > Date() {
                            Text("STARTING").font(.caption2.weight(.heavy)).foregroundStyle(.secondary)
                            Text(timerInterval: Date()...end, countsDown: true)
                                .font(.system(size: 26, weight: .heavy, design: .rounded).monospacedDigit())
                                .multilineTextAlignment(.trailing)
                                .frame(width: 90, alignment: .trailing)
                        } else if s.isResting && s.restEnd > Date() {
                            Text("REST").font(.caption2.weight(.heavy)).foregroundStyle(.secondary)
                            Text(timerInterval: Date()...s.restEnd, countsDown: true)
                                .font(.system(size: 26, weight: .heavy, design: .rounded).monospacedDigit())
                                .multilineTextAlignment(.trailing)
                                .frame(width: 90, alignment: .trailing)
                        } else if let clock = s.clockStart {
                            Text(timerInterval: clock...Date.distantFuture, countsDown: false)
                                .font(.headline.monospacedDigit())
                                .multilineTextAlignment(.trailing)
                                .frame(width: 90, alignment: .trailing)
                        }
                        if s.bpm > 0 {
                            Label("\(s.bpm)", systemImage: "heart.fill").font(.caption.weight(.bold)).foregroundStyle(.red)
                        }
                    }
                }
                if !s.finished { actionButton(s) }
            }
            .padding()
            .activityBackgroundTint(Color.black.opacity(0.85))
            .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { context in
            let s = context.state
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    VStack(alignment: .leading) {
                        Text(s.setLabel.uppercased()).font(.caption2.weight(.heavy)).foregroundStyle(s.tint)
                        Text(s.exercise).font(.headline).lineLimit(1)
                        if s.isLifting { Text(s.target).font(.title3.weight(.heavy).monospacedDigit()) }
                    }
                }
                DynamicIslandExpandedRegion(.trailing) {
                    if s.isResting && s.restEnd > Date() {
                        Text(timerInterval: Date()...s.restEnd, countsDown: true)
                            .font(.title3.weight(.heavy).monospacedDigit())
                            .frame(width: 70)
                    } else if s.bpm > 0 {
                        Label("\(s.bpm)", systemImage: "heart.fill").foregroundStyle(.red)
                    }
                }
                DynamicIslandExpandedRegion(.bottom) {
                    if !s.finished { actionButton(s) }
                }
            } compactLeading: {
                Image(systemName: s.isLifting && !s.isWarmupSet ? "dumbbell.fill" : "flame.fill").foregroundStyle(s.tint)
            } compactTrailing: {
                if s.isResting && s.restEnd > Date() {
                    Text(timerInterval: Date()...s.restEnd, countsDown: true)
                        .font(.caption.weight(.bold).monospacedDigit())
                        .frame(width: 44)
                } else if s.isLifting {
                    Text(s.target).font(.caption2.weight(.bold)).lineLimit(1).frame(maxWidth: 70)
                } else {
                    Text("Warm-up").font(.caption2.weight(.bold)).foregroundStyle(warm)
                }
            } minimal: {
                Image(systemName: s.isLifting && !s.isWarmupSet ? "dumbbell.fill" : "flame.fill").foregroundStyle(s.tint)
            }
        }
    }

    /// Lifting: always "Done set" (it works mid-rest too, and the widget can't re-render when rest runs out).
    /// Warm-up: "I'm warm". Countdown: nothing to press.
    @ViewBuilder
    private func actionButton(_ s: LiftActivityAttributes.ContentState) -> some View {
        switch s.stage {
        case "warmup":
            Button(intent: LiftSetIntent(action: "warm")) {
                Label("I'm warm", systemImage: "flame.fill")
                    .font(.subheadline.weight(.bold))
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .tint(warm)
        case "lifting":
            Button(intent: LiftSetIntent(action: "done")) {
                Label(s.isWarmupSet ? "Done warm-up set" : "Done set", systemImage: "checkmark")
                    .font(.subheadline.weight(.bold))
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .tint(s.tint)
        default:
            EmptyView()
        }
    }
}
