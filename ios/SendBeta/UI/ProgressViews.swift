import SwiftUI
import Charts

/// "How high did I get?" over a route's attempts: the high point the analysis measured on each
/// analysed video, with falls in coral and sends in green.
struct HighPointChart: View {
    let attempts: [Attempt] // oldest first

    private struct Point: Identifiable {
        let id: Int
        let number: Int
        let height: Double
        let sent: Bool
    }

    private var points: [Point] {
        attempts.enumerated().compactMap { i, a in
            a.highPoint.map { Point(id: i, number: i + 1, height: $0 * 100, sent: a.sent) }
        }
    }

    var body: some View {
        let points = points
        VStack(alignment: .leading, spacing: 10) {
            Eyebrow("High point progress")
            if points.count < 2 {
                Text("Analyse at least two filmed attempts to see how high you get each time.")
                    .font(.subheadline)
                    .foregroundStyle(Color.muted)
            } else {
                Text(trend(points)).font(.headline).foregroundStyle(Color.ink)
                Chart(points) { p in
                    LineMark(x: .value("Attempt", p.number), y: .value("High point", p.height))
                        .foregroundStyle(Color.ink.opacity(0.35))
                        .interpolationMethod(.monotone)
                    PointMark(x: .value("Attempt", p.number), y: .value("High point", p.height))
                        .foregroundStyle(p.sent ? Color.sbGreen : Color.coral)
                        .symbolSize(70)
                }
                .chartYScale(domain: 0...100)
                .chartYAxis {
                    AxisMarks(values: [0, 50, 100]) { v in
                        AxisGridLine()
                        AxisValueLabel { Text("\(v.as(Int.self) ?? 0)%") }
                    }
                }
                .chartXAxis {
                    AxisMarks(values: points.map(\.number)) { v in
                        AxisValueLabel { Text("#\(v.as(Int.self) ?? 0)") }
                    }
                }
                .frame(height: 160)
                HStack(spacing: 14) {
                    legend(.coral, "Fell")
                    legend(.sbGreen, "Sent")
                    Spacer()
                    Text("Same camera spot = fair comparison").font(.caption2).foregroundStyle(Color.muted)
                }
            }
        }
        .card()
    }

    private func trend(_ points: [Point]) -> String {
        let falls = points.filter { !$0.sent }
        guard let last = falls.last, let first = falls.first, falls.count >= 2 else {
            return points.last?.sent == true ? "Sent! Topped out at \(Int(points.last!.height))%." : "Keep filming your attempts."
        }
        let best = falls.map(\.height).max() ?? 0
        let delta = Int((last.height - first.height).rounded())
        if delta > 0 { return "Up \(delta)% since your first filmed go · best \(Int(best))%" }
        if delta < 0 { return "Best so far \(Int(best))% · latest go was \(-delta)% lower than your first" }
        return "Holding steady at about \(Int(last.height))%"
    }

    private func legend(_ color: Color, _ text: String) -> some View {
        HStack(spacing: 4) {
            Circle().fill(color).frame(width: 8, height: 8)
            Text(text).font(.caption2).foregroundStyle(Color.muted)
        }
    }
}
