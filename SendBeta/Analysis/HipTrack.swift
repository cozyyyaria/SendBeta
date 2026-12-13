import Foundation

/// The climber's hip path over time (from the pose analysis), kept with each attempt so two
/// attempts can be compared without analysing their videos again.
struct HipTrack: Equatable, Sendable {
    struct Sample: Equatable, Sendable {
        let timeMs: Int
        let point: NormPoint
    }

    let samples: [Sample] // oldest first

    init(samples: [Sample]) { self.samples = samples.sorted { $0.timeMs < $1.timeMs } }

    init(frames: [PoseFrame]) {
        self.init(samples: frames.compactMap { f in f.hipCenter.map { Sample(timeMs: f.timeMs, point: $0) } })
    }

    var isEmpty: Bool { samples.isEmpty }
    var points: [NormPoint] { samples.map(\.point) }

    /// Hip position at [timeMs], blended between samples; nil before the first or after the last one.
    func position(at timeMs: Int) -> NormPoint? {
        guard let first = samples.first, let last = samples.last,
              timeMs >= first.timeMs, timeMs <= last.timeMs else { return nil }
        var lo = 0, hi = samples.count - 1
        while hi - lo > 1 {
            let mid = (lo + hi) / 2
            if samples[mid].timeMs <= timeMs { lo = mid } else { hi = mid }
        }
        let a = samples[lo], b = samples[hi]
        let span = b.timeMs - a.timeMs
        guard span > 0 else { return a.point }
        let t = Double(timeMs - a.timeMs) / Double(span)
        return NormPoint(x: a.point.x + (b.point.x - a.point.x) * t, y: a.point.y + (b.point.y - a.point.y) * t)
    }

    /// Samples from [fromMs] on, with times relative to it (to line two attempts up on their Start marker).
    func shifted(by fromMs: Int) -> HipTrack {
        HipTrack(samples: samples.filter { $0.timeMs >= fromMs }.map { Sample(timeMs: $0.timeMs - fromMs, point: $0.point) })
    }

    // MARK: JSON: compact [[t, x, y], …] with 3 decimals

    func toJSON() -> String? {
        guard !samples.isEmpty else { return nil }
        let rows = samples.map { s in
            "[\(s.timeMs),\(String(format: "%.3f", s.point.x)),\(String(format: "%.3f", s.point.y))]"
        }
        return "[" + rows.joined(separator: ",") + "]"
    }

    static func fromJSON(_ json: String?) -> HipTrack? {
        guard let json, let data = json.data(using: .utf8),
              let rows = try? JSONDecoder().decode([[Double]].self, from: data) else { return nil }
        let samples = rows.compactMap { r in
            r.count == 3 ? Sample(timeMs: Int(r[0]), point: NormPoint(x: r[1], y: r[2])) : nil
        }
        return samples.isEmpty ? nil : HipTrack(samples: samples)
    }
}
