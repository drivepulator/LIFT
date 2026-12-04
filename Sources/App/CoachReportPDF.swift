import SwiftUI
import UIKit

/// Turns the coach report into a one-file PDF to send by message or email.
@MainActor
enum CoachReportPDF {
    static func file(_ report: CoachReport) -> URL? {
        let page = CoachReportPage(report: report)
            .frame(width: 612)
            .environment(\.colorScheme, .light)
        let renderer = ImageRenderer(content: page)
        renderer.proposedSize = ProposedViewSize(width: 612, height: nil)
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        let name = "\(report.athlete) training report \(f.string(from: report.to)).pdf"
            .replacingOccurrences(of: "/", with: "-")
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        var ok = false
        renderer.render { size, draw in
            var box = CGRect(origin: .zero, size: size)
            guard let ctx = CGContext(url as CFURL, mediaBox: &box, nil) else { return }
            ctx.beginPDFPage(nil)
            draw(ctx)
            ctx.endPDFPage()
            ctx.closePDF()
            ok = true
        }
        return ok ? url : nil
    }
}

/// The report's layout: plain, printable, the important things first.
struct CoachReportPage: View {
    let report: CoachReport
    private let ink = Color(white: 0.1)
    private let soft = Color(white: 0.45)
    private let line = Color(white: 0.88)

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            header
            facts
            if !report.flags.isEmpty { flags }
            section("The week as planned") {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(report.week, id: \.self) { Text($0).font(.system(size: 11)) }
                }
            }
            if !report.lifts.isEmpty { lifts }
            volume
            if !report.sessions.isEmpty { sessions }
            if !report.checks.isEmpty { checks }
            Text("Estimated 1RM: Epley formula from sets of 12 reps or fewer, counting reps in reserve. Hard sets: working sets stopped within 4 reps of failure; helper muscles count half. Levels: body-weight strength standards. Made with LIFT.")
                .font(.system(size: 9)).foregroundStyle(soft)
        }
        .foregroundStyle(ink)
        .padding(36)
        .background(Color.white)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("TRAINING REPORT").font(.system(size: 11, weight: .heavy)).foregroundStyle(Theme.accent)
            Text(report.athlete).font(.system(size: 28, weight: .bold))
            Text("\(report.from.formatted(date: .abbreviated, time: .omitted)) – \(report.to.formatted(date: .abbreviated, time: .omitted)) · strength training alongside kickboxing")
                .font(.system(size: 12)).foregroundStyle(soft)
        }
    }

    private var facts: some View {
        let cols = [GridItem(.flexible(), alignment: .topLeading), GridItem(.flexible(), alignment: .topLeading)]
        return LazyVGrid(columns: cols, alignment: .leading, spacing: 10) {
            ForEach(report.facts, id: \.self) { f in
                VStack(alignment: .leading, spacing: 1) {
                    Text(f.label.uppercased()).font(.system(size: 8, weight: .heavy)).foregroundStyle(soft)
                    Text(f.value).font(.system(size: 13, weight: .semibold))
                }
            }
        }
    }

    private var flags: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("NEEDS A LOOK").font(.system(size: 10, weight: .heavy)).foregroundStyle(.orange)
            ForEach(report.flags, id: \.self) { f in
                HStack(alignment: .top, spacing: 6) {
                    Text("•").font(.system(size: 12, weight: .bold)).foregroundStyle(.orange)
                    Text(f).font(.system(size: 12))
                }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.orange.opacity(0.1), in: RoundedRectangle(cornerRadius: 10))
    }

    private var lifts: some View {
        section("Strength") {
            table(["Lift", "Best set", "Est. 1RM", "Change", "Level"], widths: [170, 100, 70, 60, 100]) {
                ForEach(report.lifts, id: \.self) { l in
                    row([l.name, l.best, Units.current.text(l.e1RM, decimals: false),
                         l.change.map { String(format: "%+.1f %%", $0 * 100) } ?? "–", l.level ?? "–"],
                        widths: [170, 100, 70, 60, 100])
                }
            }
        }
    }

    private var volume: some View {
        section("Hard sets per week (target 10–20, quads lower on purpose)") {
            VStack(alignment: .leading, spacing: 5) {
                ForEach(report.volume, id: \.self) { v in
                    HStack(spacing: 8) {
                        Text(v.muscle).font(.system(size: 11)).frame(width: 110, alignment: .leading)
                        GeometryReader { g in
                            let w = g.size.width
                            ZStack(alignment: .leading) {
                                Rectangle().fill(line)
                                // The target range, shaded.
                                Rectangle().fill(Color.green.opacity(0.18))
                                    .frame(width: w * (v.target.upperBound - v.target.lowerBound) / 24)
                                    .offset(x: w * v.target.lowerBound / 24)
                                Rectangle().fill(v.sets < v.target.lowerBound ? Color.orange : Theme.accent)
                                    .frame(width: max(2, w * min(v.sets, 24) / 24))
                                    .frame(height: 6)
                            }
                        }
                        .frame(height: 10)
                        Text(Coach.fmt(v.sets)).font(.system(size: 11, weight: .semibold).monospacedDigit()).frame(width: 34, alignment: .trailing)
                    }
                }
            }
        }
    }

    private var sessions: some View {
        section("Sessions") {
            table(["Date", "Session", "Min", "Sets", "RPE", "Avg HR"], widths: [90, 190, 45, 45, 45, 60]) {
                ForEach(report.sessions, id: \.self) { s in
                    row([s.date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated)), s.name, "\(s.minutes)", "\(s.sets)",
                         s.rpe.map { Coach.fmt($0) } ?? "–", s.averageHR.map { "\($0)" } ?? "–"],
                        widths: [90, 190, 45, 45, 45, 60])
                }
            }
        }
    }

    private var checks: some View {
        section("Morning checks (last 2 weeks)") {
            table(["Date", "Sleep", "Soreness", "Rest HR", "HRV"], widths: [100, 70, 80, 70, 70]) {
                ForEach(report.checks, id: \.self) { c in
                    row([c.date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated)),
                         c.sleep.map { String(format: "%.1f h", $0) } ?? "–", c.soreness.map { "\($0)/5" } ?? "–",
                         c.restingHR.map { "\($0)" } ?? "–", c.hrv.map { "\(Int($0)) ms" } ?? "–"],
                        widths: [100, 70, 80, 70, 70])
                }
            }
        }
    }

    // MARK: Building blocks

    private func section<C: View>(_ title: String, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title.uppercased()).font(.system(size: 10, weight: .heavy)).foregroundStyle(soft)
            content()
        }
    }

    private func table<C: View>(_ head: [String], widths: [CGFloat], @ViewBuilder _ rows: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 0) {
                ForEach(Array(head.enumerated()), id: \.offset) { i, h in
                    Text(h).font(.system(size: 9, weight: .heavy)).foregroundStyle(soft)
                        .frame(width: widths[i], alignment: .leading)
                }
            }
            .padding(.bottom, 4)
            Rectangle().fill(line).frame(height: 1)
            rows()
        }
    }

    private func row(_ cells: [String], widths: [CGFloat]) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                ForEach(Array(cells.enumerated()), id: \.offset) { i, c in
                    Text(c).font(.system(size: 11)).lineLimit(1).frame(width: widths[i], alignment: .leading)
                }
            }
            .padding(.vertical, 4)
            Rectangle().fill(line).frame(height: 0.5)
        }
    }
}

/// The system share sheet for a file.
struct ShareSheet: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [url], applicationActivities: nil)
    }
    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

struct SharedFile: Identifiable {
    let id = UUID()
    let url: URL
}
