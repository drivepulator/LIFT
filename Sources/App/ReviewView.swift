import SwiftUI
import Charts

/// Shown right after a workout, and from history.
struct ReviewView: View {
    let session: WorkoutSession
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if let p = store.profile {
                        let previous = store.sessions.filter { $0.id != session.id && $0.start < session.start }
                        let r = Coach.review(session, previous: previous, profile: p, fights: store.fights, now: session.end)
                        Card {
                            Text(r.headline).font(.title.weight(.bold))
                            ForEach(r.levelUps, id: \.self) { l in
                                Label(l, systemImage: "rosette").font(.headline).foregroundStyle(.yellow)
                            }
                            ForEach(r.lines, id: \.self) { l in
                                Label(l, systemImage: "checkmark.circle").font(.subheadline)
                            }
                        }
                        stats(p)
                    }
                    if session.hr.count > 10 { hrChart }
                    sets
                }
                .padding(16)
            }
            .background(Theme.canvas.ignoresSafeArea())
            .navigationTitle(session.sessionType.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }

    private func stats(_ p: Profile) -> some View {
        HStack(spacing: 10) {
            stat("\(Int(session.minutes))", "min")
            stat("\(session.workSets.count)", "sets")
            stat(Volume.tonnage(session, bodyWeight: p.bodyWeight) >= 1000
                 ? String(format: "%.1f t", Volume.tonnage(session, bodyWeight: p.bodyWeight) / 1000)
                 : "\(Int(Volume.tonnage(session, bodyWeight: p.bodyWeight))) kg", "lifted")
            if let hr = session.averageHR { stat("\(hr)", "avg bpm") }
        }
    }

    private func stat(_ v: String, _ l: String) -> some View {
        VStack(spacing: 2) {
            Text(v).font(Theme.number(22))
            Text(l).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, minHeight: 64)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 14))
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
        }
    }

    private var sets: some View {
        Card {
            SectionTitle("Sets")
            ForEach(session.exerciseIDs, id: \.self) { id in
                if let ex = ExerciseLibrary.get(id) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(ex.name).font(.headline)
                        Text(session.sets.filter { $0.exerciseID == id }.map { s in
                            let w = ex.usesWeight ? "\(s.weight.kg)×" : ""
                            return (s.isWarmup ? "(" : "") + w + "\(s.reps)" + (s.isWarmup ? ")" : "")
                        }.joined(separator: "  "))
                        .font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
                    }
                }
            }
        }
    }
}
