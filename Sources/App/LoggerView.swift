import SwiftUI

/// The live logger: pre-filled numbers, one big Done button, rest timer.
struct LoggerView: View {
    @ObservedObject var workout: LiveWorkout
    let onClose: (WorkoutSession?) -> Void

    @EnvironmentObject private var store: Store
    @State private var showFinish = false
    @State private var showEnd = false
    @State private var showSwap = false
    @State private var showCue = false
    /// FIGHT's "Gloves on" countdown, LIFT style. Skipped for a restored workout and in screenshots.
    @State private var getReady: Int? = nil

    var body: some View {
        VStack(spacing: 0) {
            topBar
            ScrollView {
                VStack(spacing: 18) {
                    if let bpm = workout.bpm {
                        LiveZoneBand(bpm: bpm, maxHR: store.profile?.maxHR ?? 190,
                                     average: hrStats.avg, maximum: hrStats.max, compact: true)
                    }
                    if let c = workout.current {
                        header(c)
                        if workout.isResting { restPanel }
                        numbers(c)
                        if let n = workout.nextPreview {
                            Text(n).font(.subheadline).foregroundStyle(.secondary)
                        }
                    }
                    exerciseList.id("list")
                }
                .padding(16)
            }
            .demoScroll()
            bottomButton
        }
        .background(Theme.canvas.ignoresSafeArea())
        .overlay { if let i = workout.effortPrompt { effortOverlay(i) } }
        .overlay { if let left = getReady { getReadyView(left) } }
        .overlay { if let w = workout.warmup { warmupView(w) } }
        .task {
            if Demo.isActive && !(Demo.at("logger") && Demo.anchor == "warmup") { workout.warmup = nil }
            if Demo.at("logger") && Demo.anchor == "finish" { showFinish = true }
            if Demo.at("logger") && Demo.anchor == "ready" { getReady = 3; return }
            guard !Demo.isActive, workout.items.allSatisfy({ $0.done.isEmpty }) else { workout.warmup = nil; return }
            // The general warm-up comes first; the countdown starts once it's done or skipped.
            while workout.warmup != nil {
                try? await Task.sleep(for: .milliseconds(250))
                if Task.isCancelled { return }
            }
            getReady = 3
            while let left = getReady, left > 0 {
                try? await Task.sleep(for: .seconds(1))
                guard getReady != nil else { return }
                getReady = left - 1 > 0 ? left - 1 : nil
            }
        }
        .sheet(isPresented: $showFinish) {
            FinishSheet { rpe in
                showFinish = false
                onClose(workout.finish(rpe: rpe))
            }
            .presentationDetents([.medium])
        }
        .confirmationDialog("End workout?", isPresented: $showEnd, titleVisibility: .visible) {
            Button("Finish and save") { showFinish = true }
            Button("Discard workout", role: .destructive) {
                workout.discard()
                onClose(nil)
            }
        }
        .confirmationDialog("Swap exercise", isPresented: $showSwap, titleVisibility: .visible) {
            if let c = workout.current, let p = store.profile {
                ForEach(c.planned.alternatives, id: \.self) { id in
                    if let ex = ExerciseLibrary.get(id) {
                        Button(ex.name) {
                            let old = c.planned.exerciseID
                            workout.swap(to: id, profile: p, sessions: store.sessions)
                            // Keep the swap for next time.
                            var q = p
                            q.recordSwap(from: old, to: id)
                            store.saveProfile(q)
                        }
                    }
                }
            }
        }
    }

    // MARK: Parts

    /// The general warm-up before the first lift: a short list, one button.
    private func warmupView(_ steps: [String]) -> some View {
        ZStack {
            Theme.canvas.ignoresSafeArea()
            VStack(alignment: .leading, spacing: 16) {
                Text("WARM-UP · ABOUT 5 MIN").font(.caption.weight(.heavy)).foregroundStyle(Theme.accent)
                Text("Get warm first").font(.largeTitle.weight(.bold))
                Text("Raises your temperature and wakes up the muscles you're about to load. Warm-ups like this cut injuries by about a third.")
                    .font(.subheadline).foregroundStyle(.secondary)
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(Array(steps.enumerated()), id: \.offset) { i, step in
                        HStack(alignment: .top, spacing: 12) {
                            Text("\(i + 1)").font(Theme.number(17)).foregroundStyle(Theme.accent).frame(width: 22)
                            Text(step).font(.body)
                        }
                    }
                }
                .card()
                Spacer()
                Button { workout.finishWarmup() } label: { Label("I'm warm", systemImage: "flame.fill") }
                    .buttonStyle(PrimaryButtonStyle())
                Button("Skip") { workout.finishWarmup() }
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
            .padding(20)
        }
    }

    private var topBar: some View {
        HStack {
            Button { showEnd = true } label: {
                Image(systemName: "xmark").font(.headline).frame(width: 44, height: 44)
            }
            Spacer()
            VStack(spacing: 0) {
                Text(workout.type.name).font(.caption.weight(.heavy)).foregroundStyle(.secondary)
                Text(clock(workout.elapsed))
                    .font(.headline.monospacedDigit())
            }
            Spacer()
            Color.clear.frame(width: 44, height: 44)
        }
        .padding(.horizontal, 12)
    }

    private func header(_ c: WorkoutItem) -> some View {
        VStack(spacing: 6) {
            HStack {
                Text(workout.setLabel.uppercased())
                    .font(.caption.weight(.heavy))
                    .foregroundStyle(c.inWarmup ? Color.orange : Theme.accent)
                Spacer()
                Menu {
                    Button { showCue = true } label: { Label("How to do it", systemImage: "info.circle") }
                    if !c.planned.alternatives.isEmpty {
                        Button { showSwap = true } label: { Label("Swap exercise", systemImage: "arrow.triangle.2.circlepath") }
                    }
                    Button { workout.addSet() } label: { Label("Add a set", systemImage: "plus") }
                    Button { workout.skipExercise() } label: { Label("Skip exercise", systemImage: "forward.fill") }
                } label: {
                    Image(systemName: "ellipsis.circle").font(.title2).frame(width: 44, height: 44)
                }
            }
            Text(c.exercise.name)
                .font(.largeTitle.weight(.bold))
                .frame(maxWidth: .infinity, alignment: .leading)
                .minimumScaleFactor(0.6)
                .lineLimit(2)
            if let s = workout.supersetLabel {
                Label(s, systemImage: "arrow.left.arrow.right")
                    .font(.subheadline.weight(.semibold)).foregroundStyle(Theme.accent)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            if let note = workout.adjustNote {
                Label(note, systemImage: "scalemass")
                    .font(.subheadline.weight(.semibold)).foregroundStyle(.orange)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            if showCue || c.done.isEmpty {
                Text(c.exercise.cue).font(.subheadline).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private var restPanel: some View {
        VStack(spacing: 8) {
            Text("REST").font(.caption.weight(.heavy)).foregroundStyle(.secondary)
            Text(clock(TimeInterval(workout.restRemaining)))
                .font(Theme.number(64))
                .foregroundStyle(workout.restReadyByHR ? Color.green : Color.primary)
            if workout.restReadyByHR {
                Label("Heart rate's back down. Go when ready.", systemImage: "heart.fill")
                    .font(.subheadline.weight(.semibold)).foregroundStyle(.green)
            }
            Button("Skip rest") { workout.skipRest() }
                .font(.subheadline.weight(.semibold))
                .frame(minHeight: 44)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.cardRadius))
    }

    private func numbers(_ c: WorkoutItem) -> some View {
        VStack(spacing: 12) {
            if c.exercise.usesWeight {
                let u = Units.current
                NumberRow(label: c.exercise.isBodyweight ? "\(u.label) added" : u.label, text: workout.weight.wt,
                          minus: { workout.weight = u.roundKg(max(0, workout.weight - u.stepKg(for: c.exercise)), for: c.exercise) },
                          plus: { workout.weight = u.roundKg(workout.weight + u.stepKg(for: c.exercise), for: c.exercise) })
                if c.exercise.equipment.contains(.barbell) {
                    let plates = u.plates(forKg: workout.weight)
                    Text(plates.isEmpty ? "Empty bar" : "Each side: " + plates.map(\.kg).joined(separator: " + "))
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            NumberRow(label: workout.unitLabel, text: "\(workout.reps)",
                      minus: { workout.reps = max(0, workout.reps - (c.exercise.unit == .minutes || c.exercise.id == "plank" ? 5 : 1)) },
                      plus: { workout.reps += (c.exercise.unit == .minutes || c.exercise.id == "plank" ? 5 : 1) })
            if !c.inWarmup && c.exercise.unit == .reps {
                Text("Target \(c.exercise.repRange.lowerBound)–\(c.exercise.repRange.upperBound) reps, stop \(workout.mode.targetRIR) short of failure")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private var exerciseList: some View {
        VStack(spacing: 8) {
            SectionTitle("Workout")
            ForEach(Array(workout.items.enumerated()), id: \.offset) { i, item in
                Button { workout.select(i) } label: {
                    HStack {
                        Image(systemName: item.isComplete ? "checkmark.circle.fill" : (i == workout.index ? "largecircle.fill.circle" : "circle"))
                            .foregroundStyle(item.isComplete ? Color.green : (i == workout.index ? Theme.accent : Color.secondary))
                        Text(item.exercise.name).font(.subheadline.weight(i == workout.index ? .bold : .regular))
                        Spacer()
                        Text(summary(item)).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                    }
                    .padding(12)
                    .background(Theme.card, in: RoundedRectangle(cornerRadius: 12))
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func clock(_ t: TimeInterval) -> String {
        let s = max(0, Int(t))
        return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60) : String(format: "%d:%02d", s / 60, s % 60)
    }

    private func summary(_ item: WorkoutItem) -> String {
        let done = "\(item.workDone)/\(item.planned.sets)"
        guard item.exercise.usesWeight else { return "\(done) × \(item.target.reps)" }
        return "\(done) · \(item.target.weight.wtu) × \(item.target.reps)"
    }

    private var bottomButton: some View {
        VStack {
            if workout.allDone {
                HoldToEndButton(title: "Hold to finish", tint: .green) { showFinish = true }
            } else {
                Button { workout.doneSet() } label: { Label("Done set", systemImage: "checkmark") }
                    .buttonStyle(PrimaryButtonStyle())
            }
        }
        .padding(16)
        .background(Theme.canvas)
    }

    private var hrStats: (avg: Int, max: Int) {
        let v = workout.hr.map(\.bpm).filter { $0 > 0 }
        guard !v.isEmpty else { return (0, 0) }
        return (v.reduce(0, +) / v.count, v.max() ?? 0)
    }

    /// "Chalk up. Brace." A short countdown before the first set, like FIGHT's before the first bell.
    private func getReadyView(_ left: Int) -> some View {
        VStack(spacing: 0) {
            VStack(spacing: 12) {
                Spacer()
                Text("Chalk up. Brace.").font(.title2.weight(.bold))
                Text("\(left)")
                    .font(Theme.number(160))
                    .contentTransition(.numericText(countsDown: true))
                    .animation(.default, value: left)
                Text(workout.type.name).font(.headline).foregroundStyle(.secondary)
                if let first = workout.current?.exercise.name {
                    Text("First up: \(first)").font(.subheadline).foregroundStyle(.secondary)
                }
                Spacer()
            }
            .frame(maxWidth: .infinity)
            VStack(spacing: 10) {
                Button { getReady = nil } label: {
                    VStack(spacing: 8) {
                        Image(systemName: "play.fill").font(.system(size: 30, weight: .bold))
                        Text("Start now").font(.title3.weight(.bold))
                    }
                    .frame(maxWidth: .infinity, minHeight: 120)
                }
                .buttonStyle(PrimaryButtonStyle())
                Button("Cancel") {
                    getReady = nil
                    workout.discard()
                    onClose(nil)
                }
                .font(.headline)
                .frame(maxWidth: .infinity, minHeight: 48)
            }
            .padding(.horizontal)
            .padding(.bottom, 8)
        }
        .background(Theme.canvas.ignoresSafeArea())
        .sensoryFeedback(.impact(weight: .light), trigger: left)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Starting in \(left) seconds")
    }

    private func effortOverlay(_ i: Int) -> some View {
        ZStack {
            Color.black.opacity(0.5).ignoresSafeArea().onTapGesture { workout.skipEffort() }
            VStack(spacing: 14) {
                Text("How was \(workout.items[i].exercise.name.lowercased())?").font(.title3.weight(.bold))
                    .multilineTextAlignment(.center)
                Text("Helps the coach pick your next weights.").font(.caption).foregroundStyle(.secondary)
                HStack(spacing: 10) {
                    effortButton("Easy", "3+ reps left", 3, i, .green)
                    effortButton("Good", "1–2 left", 2, i, Theme.accent)
                    effortButton("Max", "Nothing left", 0, i, .red)
                }
                Button("Skip") { workout.skipEffort() }.foregroundStyle(.secondary).frame(minHeight: 44)
            }
            .padding(20)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: 24))
            .padding(24)
        }
    }

    private func effortButton(_ title: String, _ sub: String, _ rir: Int, _ i: Int, _ color: Color) -> some View {
        Button {
            workout.setEffort(rir, for: i)
            Haptics.tap()
        } label: {
            VStack(spacing: 4) {
                Text(title).font(.headline)
                Text(sub).font(.caption2)
            }
            .frame(maxWidth: .infinity, minHeight: 64)
            .background(color.opacity(0.2), in: RoundedRectangle(cornerRadius: 14))
            .foregroundStyle(color)
        }
        .buttonStyle(.plain)
    }
}

struct NumberRow: View {
    let label: String
    let text: String
    let minus: () -> Void
    let plus: () -> Void

    var body: some View {
        HStack {
            round("minus", minus)
            Spacer()
            VStack(spacing: 0) {
                Text(text).font(Theme.number(56)).contentTransition(.numericText())
                Text(label).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            }
            Spacer()
            round("plus", plus)
        }
        .padding(.vertical, 8)
        .padding(.horizontal, 12)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.cardRadius))
    }

    private func round(_ icon: String, _ action: @escaping () -> Void) -> some View {
        Button {
            withAnimation(.snappy) { action() }
            UISelectionFeedbackGenerator().selectionChanged()
        } label: {
            Image(systemName: icon).font(.title2.weight(.bold)).frame(width: 64, height: 64)
                .background(Theme.raised, in: Circle())
        }
        .buttonStyle(.plain)
        .buttonRepeatBehavior(.enabled)
    }
}

struct FinishSheet: View {
    let onSave: (Double?) -> Void
    @State private var rpe: Double = 7
    @State private var rated = false

    var body: some View {
        VStack(spacing: 16) {
            Text("How hard was it overall?").font(.title2.weight(.bold))
            Text("\(Int(rpe))").font(Theme.number(56)).foregroundStyle(Theme.accent)
            Text(label).font(.subheadline).foregroundStyle(.secondary)
            Slider(value: $rpe, in: 1...10, step: 1, onEditingChanged: { _ in rated = true })
            Button("Save workout") { onSave(rated ? rpe : nil) }
                .buttonStyle(PrimaryButtonStyle())
            Button("Skip rating") { onSave(nil) }.foregroundStyle(.secondary).frame(minHeight: 44)
        }
        .padding(24)
    }

    private var label: String {
        switch Int(rpe) {
        case ...3: return "Easy"
        case 4...5: return "Moderate"
        case 6...7: return "Hard"
        case 8...9: return "Very hard"
        default: return "Max effort"
        }
    }
}
