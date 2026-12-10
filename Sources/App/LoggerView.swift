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
    /// The exercise whose sets are open in the sheet.
    @State private var openItem: ItemRef?

    var body: some View {
        VStack(spacing: 0) {
            topBar
            ScrollView {
                VStack(spacing: 18) {
                    stageBar
                    if let bpm = workout.bpm {
                        LiveZoneBand(bpm: bpm, maxHR: store.profile?.maxHR ?? 190,
                                     average: hrStats.avg, maximum: hrStats.max, compact: true)
                    }
                    if let c = workout.current {
                        header(c)
                        if c.inWarmup { warmupSetBanner(c) }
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
        .overlay {
            switch workout.stage {
            case .warmup: warmupView(workout.warmupSteps)
            case .countdown: getReadyView(workout.countdownLeft ?? LiveWorkout.countdownSeconds)
            case .lifting: EmptyView()
            }
        }
        .task {
            if Demo.at("logger") && Demo.anchor == "finish" { showFinish = true }
        }
        .sheet(item: $openItem) { ref in
            ExerciseSheet(workout: workout, index: ref.id, onSwap: {
                openItem = nil
                workout.select(ref.id)
                showSwap = true
            })
            .presentationDetents([.medium, .large])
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
                ForEach(workout.swapOptions, id: \.self) { id in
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
                StagePill(text: "STEP 1 OF 2 · WARM-UP · ABOUT 5 MIN", color: .orange)
                Text("Get warm first").font(.largeTitle.weight(.bold))
                Text("Raises your temperature and wakes up the muscles you're about to load. Warm-ups like this cut injuries by about a third.")
                    .font(.subheadline).foregroundStyle(.secondary)
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(Array(steps.enumerated()), id: \.offset) { i, step in
                        HStack(alignment: .top, spacing: 12) {
                            Text("\(i + 1)").font(Theme.number(17)).foregroundStyle(.orange).frame(width: 22)
                            Text(step).font(.body)
                        }
                    }
                }
                .card()
                Spacer()
                if let first = workout.items.first(where: { !$0.warmups.isEmpty }) {
                    Text("Then \(first.warmups.count) light warm-up sets on \(first.exercise.name.lowercased()) before your working sets.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Button { workout.finishWarmup(skipAll: false) } label: { Label("I'm warm", systemImage: "flame.fill") }
                    .buttonStyle(PrimaryButtonStyle(tint: .orange))
                Button("Skip warm-up and warm-up sets") { workout.finishWarmup(skipAll: true) }
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
            .padding(20)
        }
    }

    /// Where the session is, always at the top: warm-up sets, working sets or rest, and how far along.
    private var stageBar: some View {
        let p = workout.workProgress
        let c = workout.current
        let (text, color): (String, Color) = workout.allDone ? ("ALL SETS DONE", .green)
            : workout.isResting ? ("REST", Color.secondary)
            : c?.inWarmup == true ? ("WARM-UP SETS · DON'T COUNT", .orange)
            : ("WORKING SETS", Theme.accent)
        return VStack(spacing: 8) {
            HStack {
                StagePill(text: text, color: color)
                Spacer()
                Text("Exercise \(min(workout.index + 1, workout.items.count)) of \(workout.items.count)")
                    .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            }
            ProgressView(value: Double(p.done), total: Double(max(1, p.total)))
                .tint(workout.allDone ? .green : Theme.accent)
            HStack {
                Text("\(p.done) of \(p.total) working sets").font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
                Spacer()
            }
        }
        .accessibilityElement(children: .combine)
    }

    /// Makes it obvious that these light sets are only a ramp.
    private func warmupSetBanner(_ c: WorkoutItem) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "flame.fill").foregroundStyle(.orange)
            VStack(alignment: .leading, spacing: 4) {
                Text("Light ramp-up sets").font(.subheadline.weight(.bold))
                Text(c.exercise.usesWeight
                     ? "They don't count toward your workout. Working sets start at \((c.nextWeight ?? c.target.weight).wtu)."
                     : "They don't count toward your workout.")
                    .font(.caption).foregroundStyle(.secondary)
                Button("Skip warm-up sets") { workout.skipWarmupSets() }
                    .font(.caption.weight(.bold)).foregroundStyle(.orange)
                    .frame(minHeight: 32)
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .background(Color.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color.orange.opacity(0.4), lineWidth: 1))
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
                    if !workout.swapOptions.isEmpty {
                        Button { showSwap = true } label: { Label("Swap exercise", systemImage: "arrow.triangle.2.circlepath") }
                    }
                    Button { openItem = ItemRef(id: workout.index) } label: { Label("Sets and weights", systemImage: "list.bullet") }
                    if c.inWarmup {
                        Button { workout.skipWarmupSets() } label: { Label("Skip warm-up sets", systemImage: "flame") }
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
                Button { openItem = ItemRef(id: i) } label: {
                    HStack(spacing: 10) {
                        Image(systemName: item.isComplete ? "checkmark.circle.fill" : (i == workout.index ? "largecircle.fill.circle" : "circle"))
                            .foregroundStyle(item.isComplete ? Color.green : (i == workout.index ? Theme.accent : Color.secondary))
                        VStack(alignment: .leading, spacing: 4) {
                            Text(item.exercise.name).font(.subheadline.weight(i == workout.index ? .bold : .regular))
                            SetDots(item: item)
                        }
                        Spacer()
                        Text(summary(item)).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                        Image(systemName: "chevron.right").font(.caption.weight(.bold)).foregroundStyle(.tertiary)
                    }
                    .padding(12)
                    .background(Theme.card, in: RoundedRectangle(cornerRadius: 12))
                }
                .buttonStyle(.plain)
                .accessibilityHint("Shows each set's weight and reps")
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
                let warm = workout.current?.inWarmup == true
                Button { workout.doneSet() } label: {
                    Label(warm ? "Done warm-up set" : "Done set", systemImage: warm ? "flame.fill" : "checkmark")
                }
                .buttonStyle(PrimaryButtonStyle(tint: warm ? .orange : Theme.accent))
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
                StagePill(text: "STEP 2 OF 2 · GET READY", color: Theme.accent).padding(.top, 12)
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
                Button { workout.beginLifting() } label: {
                    VStack(spacing: 8) {
                        Image(systemName: "play.fill").font(.system(size: 30, weight: .bold))
                        Text("Start now").font(.title3.weight(.bold))
                    }
                    .frame(maxWidth: .infinity, minHeight: 120)
                }
                .buttonStyle(PrimaryButtonStyle())
                Button("Cancel") {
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
            Feedback.play(.selection)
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
                .onChange(of: rpe) { _, _ in Feedback.play(.selection) }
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

struct ItemRef: Identifiable { let id: Int }

/// A small capsule label that says which stage the session is in.
struct StagePill: View {
    let text: String
    let color: Color

    var body: some View {
        Text(text)
            .font(.caption2.weight(.heavy))
            .foregroundStyle(color)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(color.opacity(0.15), in: Capsule())
    }
}

/// One dot per set: orange for warm-up sets, blue for working sets; filled when done.
struct SetDots: View {
    let item: WorkoutItem

    var body: some View {
        HStack(spacing: 4) {
            ForEach(0..<item.warmups.count, id: \.self) { n in
                dot(filled: n < item.warmupsDone, color: .orange, size: 6)
            }
            ForEach(0..<max(item.planned.sets, item.workDone), id: \.self) { n in
                dot(filled: n < item.workDone, color: Theme.accent, size: 8)
            }
        }
        .accessibilityHidden(true)
    }

    private func dot(filled: Bool, color: Color, size: CGFloat) -> some View {
        Circle()
            .fill(filled ? color : Color.clear)
            .overlay(Circle().stroke(color.opacity(filled ? 1 : 0.5), lineWidth: 1.5))
            .frame(width: size, height: size)
    }
}

/// Every set of one exercise: what's logged (tap to fix, swipe to delete), what's left, and last time.
struct ExerciseSheet: View {
    @ObservedObject var workout: LiveWorkout
    let index: Int
    let onSwap: () -> Void

    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var editing: LoggedSet?

    var body: some View {
        NavigationStack {
            if workout.items.indices.contains(index) {
                let item = workout.items[index]
                List {
                    Section {
                        if item.done.isEmpty {
                            Text("Nothing logged yet.").foregroundStyle(.secondary)
                        }
                        ForEach(Array(item.done.enumerated()), id: \.element.id) { n, set in
                            Button { editing = set } label: {
                                row(label: label(for: set, in: item), weight: set.weight, reps: set.reps,
                                    warm: set.isWarmup, item: item, done: true)
                            }
                            .buttonStyle(.plain)
                            .swipeActions {
                                Button(role: .destructive) { workout.deleteSet(item: index, setID: set.id) } label: {
                                    Label("Delete", systemImage: "trash")
                                }
                            }
                        }
                    } header: { Text("Logged") } footer: {
                        if !item.done.isEmpty { Text("Tap a set to fix it. Swipe left to delete.") }
                    }

                    let left = WorkoutRules.remaining(item)
                    if !left.isEmpty {
                        Section("Still to do") {
                            ForEach(Array(left.enumerated()), id: \.offset) { _, r in
                                row(label: r.label, weight: r.weight, reps: r.reps, warm: r.isWarmup, item: item, done: false)
                            }
                        }
                    }

                    if let last = Progression.pastSessions(store.sessions, exerciseID: item.planned.exerciseID).last, !last.isEmpty {
                        Section("Last time") {
                            ForEach(Array(last.filter { !$0.isWarmup }.enumerated()), id: \.offset) { n, set in
                                row(label: "Set \(n + 1)", weight: set.weight, reps: set.reps, warm: false, item: item, done: false)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }

                    Section {
                        if index != workout.index {
                            Button { workout.select(index); dismiss() } label: {
                                Label("Go to this exercise", systemImage: "arrow.right.circle")
                            }
                        }
                        Button { workout.addSetTo(index) } label: { Label("Add a set", systemImage: "plus") }
                        if index == workout.index, item.inWarmup {
                            Button { workout.skipWarmupSets() } label: { Label("Skip warm-up sets", systemImage: "flame") }
                        }
                        if index == workout.index || item.done.isEmpty, !swapOptions(item).isEmpty {
                            Button { onSwap() } label: { Label("Swap exercise", systemImage: "arrow.triangle.2.circlepath") }
                        }
                    }
                }
                .navigationTitle(item.exercise.name)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
                .sheet(item: $editing) { set in
                    EditSetSheet(set: set, exercise: item.exercise) { w, r in
                        workout.editSet(item: index, setID: set.id, weight: w, reps: r)
                        editing = nil
                    }
                    .presentationDetents([.medium])
                }
            }
        }
    }

    private func swapOptions(_ item: WorkoutItem) -> [String] {
        let inSession = Set(workout.items.map(\.planned.exerciseID))
        return item.planned.alternatives.filter { !inSession.contains($0) }
    }

    private func label(for set: LoggedSet, in item: WorkoutItem) -> String {
        let same = item.done.filter { $0.isWarmup == set.isWarmup }
        let n = (same.firstIndex { $0.id == set.id } ?? 0) + 1
        return set.isWarmup ? "Warm-up \(n)" : "Set \(n)"
    }

    private func row(label: String, weight: Double, reps: Int, warm: Bool, item: WorkoutItem, done: Bool) -> some View {
        HStack {
            Image(systemName: done ? "checkmark.circle.fill" : "circle")
                .foregroundStyle(done ? (warm ? Color.orange : Color.green) : Color.secondary)
            Text(label).font(.subheadline.weight(.semibold)).foregroundStyle(warm ? Color.orange : Color.primary)
            Spacer()
            Text(item.exercise.usesWeight ? "\(weight.wtu) × \(reps)" : "\(reps) \(unit(item))")
                .font(.body.monospacedDigit().weight(.semibold))
        }
        .contentShape(Rectangle())
    }

    private func unit(_ item: WorkoutItem) -> String {
        switch item.exercise.unit {
        case .contacts: return "jumps"
        case .minutes: return "min"
        default: return item.exercise.id == "plank" ? "sec" : "reps"
        }
    }
}

/// Fix one logged set.
struct EditSetSheet: View {
    let exercise: Exercise
    let onSave: (Double, Int) -> Void
    @State private var weight: Double
    @State private var reps: Int

    init(set: LoggedSet, exercise: Exercise, onSave: @escaping (Double, Int) -> Void) {
        self.exercise = exercise
        self.onSave = onSave
        _weight = State(initialValue: set.weight)
        _reps = State(initialValue: set.reps)
    }

    var body: some View {
        VStack(spacing: 14) {
            Text("Fix this set").font(.title3.weight(.bold))
            if exercise.usesWeight {
                let u = Units.current
                NumberRow(label: u.label, text: weight.wt,
                          minus: { weight = u.roundKg(max(0, weight - u.stepKg(for: exercise)), for: exercise) },
                          plus: { weight = u.roundKg(weight + u.stepKg(for: exercise), for: exercise) })
            }
            NumberRow(label: "reps", text: "\(reps)", minus: { reps = max(0, reps - 1) }, plus: { reps += 1 })
            Button("Save") { onSave(weight, reps) }.buttonStyle(PrimaryButtonStyle())
        }
        .padding(20)
    }
}
