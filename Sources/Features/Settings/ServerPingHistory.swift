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
        let waveIndex: Int?
    }

    private var sweepOrigin: TimeInterval?
    private var nextWave = 0
    static let window: TimeInterval = 90
    private var probes: [Probe] = []

    var latestTime: TimeInterval? { probes.last?.at }

    enum Signal { case waiting, responding, unreachable }

    var signal: Signal {
        guard let last = probes.last else { return .waiting }
        return last.ms == nil ? .unreachable : .responding
    }

    struct TraceDot: Equatable {
        let level: Double
        let intensity: Double
    }

    private static let sweepDuration: TimeInterval = 5
    private static let waveDuration: TimeInterval = 0.96
    // Visual variations, not a millisecond scale. A shape stays fixed once triggered.
    private static let waves: [[Double]] = [
        [0, 0.12, 0, -0.15, 1, -0.47, 0, 0.27, 0.11, 0],
        [0, 0.08, 0, -0.20, 0.88, -0.59, 0, 0.35, 0.09, 0],
        [0, 0.17, 0.04, -0.10, 0.96, -0.36, 0.04, 0.19, 0.05, 0],
        [0, 0.10, 0, -0.13, 0.92, -0.43, 0.02, 0.28, 0.13, 0],
    ]

    /// Each LED keeps its most recently written sample until the next sweep.
    /// Brightness decays with time since the write, without a change at the seam.
    func trace(columns: Int, now: TimeInterval? = nil) -> [TraceDot] {
        guard columns > 1, let latest = latestTime else { return [] }
        guard signal == .responding, let origin = sweepOrigin else {
            return Array(repeating: TraceDot(level: 0, intensity: 1), count: columns)
        }

        // Without an animation clock, show a stable frame rather than a moving cursor.
        let time = max(latest, now ?? (latest + 0.47))
        let secondsPerDot = Self.sweepDuration / Double(columns)
        let tick = Int(((time - origin) / secondsPerDot + 1e-8).rounded(.down))
        let head = tick % columns
        let cutoff = max(origin, time - Self.waveDuration - Self.sweepDuration - 3 * secondsPerDot)
        let recent = probes.reversed().prefix { $0.at >= cutoff }
            .compactMap { probe in
                probe.waveIndex.map { index in
                    (at: probe.at + Double(2 + index % 2) * secondsPerDot, index: index)
                }
            }

        return (0..<columns).map { column in
            let age = (head - column + columns) % columns
            let lastWritten = tick - age
            guard lastWritten >= 0 else { return TraceDot(level: 0, intensity: 0) }

            let ahead = (column - head + columns) % columns
            let strength: Double
            if ahead == 0 {
                strength = 1
            } else if ahead <= 4 {
                // The gap keeps its width even when it straddles the edges.
                strength = Double(ahead) * 0.0125
            } else {
                // Screen position and sweep number don't change a dot's age.
                let progress = Double(age) / Double(columns - 4)
                strength = 0.05 + 0.95 * (1 - pow(progress, 2.4))
            }

            // Leave geometry at its original x coordinate until the cursor
            // writes this LED again; no tooth is moved or stretched on wrap.
            let sampledAt = origin + Double(lastWritten) * secondsPerDot
            guard let beat = recent.first(where: { $0.at <= sampledAt }),
                  sampledAt - beat.at < Self.waveDuration else {
                return TraceDot(level: 0, intensity: strength)
            }
            let wave = Self.waves[beat.index]
            let point = (sampledAt - beat.at) / Self.waveDuration * Double(wave.count - 1)
            let left = min(wave.count - 2, Int(point))
            let fraction = point - Double(left)
            let value = wave[left] + fraction * (wave[left + 1] - wave[left])
            return TraceDot(level: value, intensity: strength)
        }
    }

    mutating func record(ms: Int?, at: TimeInterval) {
        let previous = probes.last
        if ms == nil {
            sweepOrigin = nil
        } else if previous?.ms == nil || at - (previous?.at ?? at) > 10 {
            sweepOrigin = at
        }
        let startsBeat = ms != nil && ms != previous?.ms
        let waveIndex = startsBeat ? nextWave : nil
        if startsBeat { nextWave = (nextWave + 1) % Self.waves.count }
        probes.removeAll { $0.at < at - Self.window }
        if probes.count >= 48 { probes.removeFirst() }
        probes.append(Probe(at: at, ms: ms, waveIndex: waveIndex))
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
                current.append(Sample(at: probe.at, ms: ms, startsBeat: probe.waveIndex != nil))
            } else if !current.isEmpty {
                result.append(current)
                current = []
            }
        }
        if !current.isEmpty { result.append(current) }
        return result
    }
}
