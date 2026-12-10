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

    private static let sweepDuration: TimeInterval = 6
    private static let waveDuration: TimeInterval = 1.15
    // Visual variations, not a millisecond scale. A shape stays fixed once triggered.
    private static let waves: [[Double]] = [
        [0, 0.12, 0, -0.15, 1, -0.47, 0, 0.27, 0.11, 0],
        [0, 0.08, 0, -0.20, 0.88, -0.59, 0, 0.35, 0.09, 0],
        [0, 0.17, 0.04, -0.10, 0.96, -0.36, 0.04, 0.19, 0.05, 0],
    ]

    /// Scan a stationary LED grid from left to right, treating its edges as
    /// adjacent. The glow extends *ahead* of the head, not behind it.
    func trace(columns: Int, now: TimeInterval? = nil) -> [TraceDot] {
        guard columns > 1, let latest = latestTime else { return [] }
        guard signal == .responding, let origin = sweepOrigin else {
            return Array(repeating: TraceDot(level: 0, intensity: 1), count: columns)
        }

        // Without an animation clock, show a stable frame rather than a moving cursor.
        let time = max(latest, now ?? (latest + 0.56))
        let phase = (time - origin).truncatingRemainder(dividingBy: Self.sweepDuration)
        let head = Int((phase / Self.sweepDuration * Double(columns) + 1e-8).rounded(.down)) % columns
        let tail = min(columns, max(9, Int(Double(columns) * 0.34)))
        let nearCount = max(1, tail - 4)
        let secondsPerDot = Self.sweepDuration / Double(columns)
        let recent = probes.reversed().prefix { $0.at >= max(origin, time - Self.waveDuration - Double(tail) * secondsPerDot) }
            .compactMap { probe in probe.waveIndex.map { (at: probe.at, index: $0) } }

        return (0..<columns).map { column in
            let ahead = (column - head + columns) % columns
            guard ahead < tail else { return TraceDot(level: 0, intensity: 0) }
            let strength: Double
            if ahead >= nearCount {
                strength = 0.05 * Double(tail - ahead) / 4
            } else {
                strength = 0.06 + 0.94 * pow(1 - Double(ahead) / Double(nearCount), 1.30)
            }

            // Place the sampled contours in front of the cursor and never
            // pre-animate a change that hasn't yet been measured.
            let sampledAt = time - Double(ahead) * secondsPerDot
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
