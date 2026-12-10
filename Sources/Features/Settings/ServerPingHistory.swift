import Foundation

/// A short rolling history of completed HTTP probes, with explicit gaps.
struct ServerPingHistory {
    struct Sample {
        let at: TimeInterval
        let ms: Int
    }

    private struct Probe {
        let at: TimeInterval
        let ms: Int?
    }

    static let window: TimeInterval = 90
    private var probes: [Probe] = []

    var latestTime: TimeInterval? { probes.last?.at }

    mutating func record(ms: Int?, at: TimeInterval) {
        probes.removeAll { $0.at < at - Self.window }
        if probes.count >= 48 { probes.removeFirst() }
        probes.append(Probe(at: at, ms: ms))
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
                current.append(Sample(at: probe.at, ms: ms))
            } else if !current.isEmpty {
                result.append(current)
                current = []
            }
        }
        if !current.isEmpty { result.append(current) }
        return result
    }
}
