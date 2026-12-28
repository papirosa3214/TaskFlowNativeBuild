import Foundation

/// Локальное предпочтение внешнего вида; серверный ход и его состояние не меняются.
enum ChatV1ActionIndicatorStyle: String, CaseIterable, Identifiable {
    case geometry
    case terminal

    static let storageKey = "chat.actionIndicatorStyle"
    static let defaultStyle: Self = .geometry

    var id: String { rawValue }

    var title: String {
        switch self {
        case .geometry: "Объёмные фигуры"
        case .terminal: "Терминал"
        }
    }
}

/// Пять дискретных кадров по 300 мс. Координаты в сетке 48×48; рамка
/// не входит в кадры, чтобы при их смене оставалась абсолютно неподвижной.
enum ChatV1TerminalFrame: Equatable {
    case prompt
    case promptWithoutCursor
    case indentedOutput
    case shiftedOutput

    static let interval: TimeInterval = 0.3
    private static let sequence: [Self] = [
        .prompt, .promptWithoutCursor, .prompt, .indentedOutput, .shiftedOutput
    ]

    static func at(elapsed: TimeInterval) -> Self {
        guard elapsed.isFinite, elapsed > 0 else { return .prompt }
        let tick = (elapsed / interval).truncatingRemainder(dividingBy: Double(sequence.count))
        guard tick.isFinite else { return .prompt }
        // Компенсируем только погрешность Date/Double на границе такта.
        let index = Int((tick + 0.000001).rounded(.down)) % sequence.count
        return sequence[index]
    }

    var strokes: [[CGPoint]] {
        let promptMark = [CGPoint(x: 14, y: 19), CGPoint(x: 20, y: 24), CGPoint(x: 14, y: 29)]
        switch self {
        case .prompt:
            return [promptMark, horizontal(from: 25, y: 29)]
        case .promptWithoutCursor:
            return [promptMark]
        case .indentedOutput:
            return [horizontal(from: 23, y: 15), horizontal(from: 14, y: 24), horizontal(from: 14, y: 33)]
        case .shiftedOutput:
            return [horizontal(from: 14, y: 19.5), horizontal(from: 14, y: 28.5)]
        }
    }

    private func horizontal(from x: CGFloat, y: CGFloat) -> [CGPoint] {
        [CGPoint(x: x, y: y), CGPoint(x: 34, y: y)]
    }
}
