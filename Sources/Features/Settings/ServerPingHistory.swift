import Foundation

/// A short rolling history of completed HTTP probes, with explicit gaps.
struct ServerPingHistory {
    struct Sample {
        let at: TimeInterval
        let ms: Int
        let startsBeat: Bool
    }

    private struct Probe {
        let at: TimeInterval
        let ms: Int?
        let startsBeat: Bool
    }

    static let window: TimeInterval = 90
    private var probes: [Probe] = []

    var latestTime: TimeInterval? { probes.last?.at }

    enum Signal { case waiting, responding, unreachable }

    var signal: Signal {
        guard let last = probes.last else { return .waiting }
        return last.ms == nil ? .unreachable : .responding
    }

    private static let traceSpan: TimeInterval = 6

    var hasRecentBeat: Bool {
        guard signal == .responding, let end = latestTime else { return false }
        return runs.last?.contains { $0.startsBeat && end - $0.at < Self.traceSpan } ?? false
    }

    /// Pulse geometry is a connection indicator, not a millisecond scale.
    /// A beat marks a changed reading, not every successful probe. Failed
    /// probes show a flat line until the next successful reply.
    func trace(columns: Int, now: TimeInterval? = nil) -> [Double] {
        guard columns > 1, signal != .waiting, let latest = latestTime else { return [] }
        let end = max(latest, now ?? latest)
        guard signal == .responding else { return Array(repeating: 0, count: columns) }

        let beats = (runs.last ?? []).filter(\.startsBeat)
        let shape: [Double] = [0, 0, 0.13, 0.14, 0, -0.15, 1, -0.52, 0, 0.08, 0.36, 0.32, 0.15, 0, 0]
        let viewport = Self.traceSpan
        let pulseWidth: TimeInterval = 1.65
        return (0..<columns).map { column in
            let time = end - viewport * (1 - Double(column) / Double(columns - 1))
            guard let beat = beats.first(where: { $0.at >= time }),
                  beat.at - time < pulseWidth else { return 0 }
            let index = (1 - (beat.at - time) / pulseWidth) * Double(shape.count - 1)
            let left = min(shape.count - 2, Int(index))
            let fraction = index - Double(left)
            return shape[left] + fraction * (shape[left + 1] - shape[left])
        }
    }

    mutating func record(ms: Int?, at: TimeInterval) {
        // Compare the same rounded number shown next to the graph.
        let startsBeat = ms != nil && ms != probes.last?.ms
        probes.removeAll { $0.at < at - Self.window }
        if probes.count >= 48 { probes.removeFirst() }
        probes.append(Probe(at: at, ms: ms, startsBeat: startsBeat))
    }

    var runs: [[Sample]] {
        var result: [[Sample]] = []
        var current: [Sample] = []
        for probe in probes {
            if let previous = current.last, probe.at - previous.at > 10 {
                result.append(current)
                current = []
            }
            if let ms = probe.ms {
                current.append(Sample(at: probe.at, ms: ms, startsBeat: probe.startsBeat))
            } else if !current.isEmpty {
                result.append(current)
                current = []
            }
        }
        if !current.isEmpty { result.append(current) }
        return result
    }
}
