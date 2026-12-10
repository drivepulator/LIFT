import SwiftUI
import Charts

/// Shown right after a workout, and from history: what you did, what got better and what's next.
struct ReviewView: View {
    let session: WorkoutSession
    /// Just finished (not opened from history): celebrate new bests.
    var fresh = false
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var shared: SharedFile?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if let p = store.profile {
                        let r = review(p)
                        let s = summary(p)
                        hero(r, s)
                        stats(s, p)
                        exercises(s, p)
                        let notes = r.lines.filter { !r.prs.contains($0) }
                        if !notes.isEmpty {
                            Card {
                                SectionTitle("Coach")
                                ForEach(notes, id: \.self) { l in
                                    Label(l, systemImage: "checkmark.circle").font(.subheadline)
                                }
                            }
                        }
                    }
                    if session.hr.count > 10 { hrChart }
                }
                .padding(16)
            }
            .background(Theme.canvas.ignoresSafeArea())
            .navigationTitle(session.sessionType.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { share() } label: { Image(systemName: "square.and.arrow.up") }
                        .accessibilityLabel("Share summary")
                }
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
            .sheet(item: $shared) { f in ShareSheet(url: f.url) }
            .task {
                guard fresh, let p = store.profile else { return }
                let r = review(p)
                if !r.levelUps.isEmpty || !r.prs.isEmpty {
                    try? await Task.sleep(for: .milliseconds(450))
                    Feedback.play(.celebrate)
                }
            }
        }
    }

    // MARK: Data

    private var previous: [WorkoutSession] {
        store.sessions.filter { $0.id != session.id && $0.start < session.start }
    }

    private func review(_ p: Profile) -> SessionReview {
        Coach.review(session, previous: previous, profile: p, fights: store.fights, now: session.end)
    }

    private func summary(_ p: Profile) -> SessionSummary {
        SessionSummary.build(session: session, previous: previous, profile: p)
    }

    // MARK: Parts

    private func hero(_ r: SessionReview, _ s: SessionSummary) -> some View {
        Card {
            Text(session.start.formatted(.dateTime.weekday(.wide).day().month()).uppercased())
                .font(.caption.weight(.heavy)).foregroundStyle(.secondary)
            Text(r.headline).font(.title.weight(.bold))
            ForEach(r.levelUps, id: \.self) { l in
                Label(l, systemImage: "rosette").font(.headline).foregroundStyle(.yellow)
            }
            if s.prCount > 0 {
                Label("\(s.prCount) new best\(s.prCount == 1 ? "" : "s")", systemImage: "trophy.fill")
                    .font(.subheadline.weight(.bold)).foregroundStyle(.yellow)
            }
        }
    }

    private func stats(_ s: SessionSummary, _ p: Profile) -> some View {
        HStack(spacing: 10) {
            stat("\(s.minutes)", "min", nil)
            stat("\(s.workSets)", "sets", nil)
            stat(s.tonnage >= 1000 ? String(format: "%.1f t", p.units == .kg ? s.tonnage / 1000 : s.tonnage * 2.20462 / 2000)
                 : s.tonnage.wtu, "lifted", s.tonnageChange)
            if let hr = s.averageHR { stat("\(hr)", "avg bpm", nil) }
        }
    }

    private func stat(_ v: String, _ l: String, _ change: Double?) -> some View {
        VStack(spacing: 2) {
            Text(v).font(Theme.number(22)).minimumScaleFactor(0.6).lineLimit(1)
            Text(l).font(.caption).foregroundStyle(.secondary)
            if let c = change, abs(c) >= 0.01 {
                Text((c > 0 ? "+" : "") + "\(Int((c * 100).rounded())) %")
                    .font(.caption2.weight(.bold)).foregroundStyle(c > 0 ? Color.green : Color.orange)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 64)
        .padding(.vertical, 4)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 14))
    }

    private func exercises(_ s: SessionSummary, _ p: Profile) -> some View {
        Card {
            SectionTitle("Exercises")
            ForEach(s.lines) { line in
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(line.name).font(.headline)
                        Spacer()
                        if line.isPR, let c = line.change {
                            Label("Best +\(max(1, Int((c * 100).rounded()))) %", systemImage: "trophy.fill")
                                .font(.caption.weight(.bold)).foregroundStyle(.yellow)
                        }
                    }
                    Text(setsText(line.sets, line.usesWeight))
                        .font(.subheadline.monospacedDigit().weight(.semibold))
                    if !line.lastTime.isEmpty {
                        Text("Last time: " + setsText(line.lastTime, line.usesWeight))
                            .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                    }
                    if let n = line.nextHint(units: p.units) {
                        Label(n, systemImage: "arrow.up.right").font(.caption.weight(.semibold)).foregroundStyle(Theme.accent)
                    }
                }
                if line.id != s.lines.last?.id { Divider() }
            }
        }
    }

    private func setsText(_ sets: [LoggedSet], _ usesWeight: Bool) -> String {
        sets.map { usesWeight ? "\($0.weight.wt)×\($0.reps)" : "\($0.reps)" }.joined(separator: "  ")
    }

    private var hrChart: some View {
        Card {
            SectionTitle("Heart rate")
            Chart {
                ForEach(session.hr, id: \.t) { s in
                    LineMark(x: .value("Min", s.t / 60), y: .value("BPM", s.bpm))
                        .foregroundStyle(.red)
                }
                ForEach(session.workSets) { set in
                    RuleMark(x: .value("Set", set.completedAt.timeIntervalSince(session.start) / 60))
                        .foregroundStyle(Theme.accent.opacity(0.25))
                }
            }
            .chartXAxisLabel("minutes")
            .frame(height: 160)
            if let a = session.averageHR, let m = session.maxHR {
                Text("Average \(a) bpm · peak \(m) bpm").font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    // MARK: Share

    @MainActor private func share() {
        guard let p = store.profile else { return }
        let card = SummaryShareCard(session: session, summary: summary(p), headline: review(p).headline, units: p.units)
            .environment(\.colorScheme, .dark)
        let renderer = ImageRenderer(content: card)
        renderer.scale = 3
        guard let data = renderer.uiImage?.pngData() else { return }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("LIFT \(session.sessionType.name).png")
        do {
            try data.write(to: url, options: .atomic)
            Feedback.play(.selection)
            shared = SharedFile(url: url)
        } catch {
            Feedback.play(.warning)
        }
    }
}

/// The picture that gets shared: the session at a glance.
struct SummaryShareCard: View {
    let session: WorkoutSession
    let summary: SessionSummary
    let headline: String
    let units: WeightUnit

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("LIFT").font(.system(size: 20, weight: .black, design: .rounded)).foregroundStyle(Theme.accent)
                Spacer()
                Text(session.start.formatted(date: .abbreviated, time: .omitted)).font(.caption).foregroundStyle(.secondary)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(session.sessionType.name.uppercased()).font(.caption.weight(.heavy)).foregroundStyle(.secondary)
                Text(headline).font(.title2.weight(.bold)).foregroundStyle(.white)
            }
            HStack(spacing: 8) {
                tile("\(summary.minutes)", "min")
                tile("\(summary.workSets)", "sets")
                tile(units.number(summary.tonnage, decimals: false), units.label + " lifted")
                if let hr = summary.averageHR { tile("\(hr)", "avg bpm") }
            }
            VStack(alignment: .leading, spacing: 8) {
                ForEach(summary.lines.prefix(6)) { line in
                    HStack {
                        Text(line.name).font(.subheadline.weight(.semibold)).foregroundStyle(.white).lineLimit(1)
                        if line.isPR { Image(systemName: "trophy.fill").font(.caption).foregroundStyle(.yellow) }
                        Spacer()
                        Text(top(line)).font(.subheadline.monospacedDigit().weight(.bold)).foregroundStyle(.white)
                    }
                }
            }
            .padding(12)
            .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 14))
        }
        .padding(20)
        .frame(width: 360)
        .background(Color(red: 0.06, green: 0.07, blue: 0.09))
    }

    private func tile(_ v: String, _ l: String) -> some View {
        VStack(spacing: 2) {
            Text(v).font(.system(size: 20, weight: .heavy, design: .rounded)).foregroundStyle(.white)
                .minimumScaleFactor(0.6).lineLimit(1)
            Text(l).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
        }
        .frame(maxWidth: .infinity, minHeight: 54)
        .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 12))
    }

    /// The heaviest set ("62.5 kg × 8"), or the sets count for bodyweight work.
    private func top(_ line: SessionSummary.Line) -> String {
        guard line.usesWeight, let t = line.sets.max(by: { ($0.weight, $0.reps) < ($1.weight, $1.reps) }) else {
            return "\(line.sets.count) × \(line.sets.map(\.reps).max() ?? 0)"
        }
        return "\(units.text(t.weight)) × \(t.reps)"
    }
}
