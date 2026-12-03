import CoreGraphics
import Foundation

/// Жест микрофона в композере Chat V1: тап — прежняя диктовка, удержание с
/// протяжкой вверх — живой звонок, отпускание снаружи — отмена.
///
/// Логика вынесена из вида: её проверяет host-тест, а не глаз на телефоне.
/// Правила из согласованного проекта (03.12.2026):
///   • тап и удержание взаимоисключающи — удержание не запускает обычный тап;
///   • выбор звонка есть только там, где звонок доступен (личная переписка
///     с Помощником) и только при скрытой клавиатуре;
///   • палец, отпущенный выше порога, выбирает звонок; ниже — диктовку;
///   • уход вниз или возврат к исходной точке — отмена, а не отправка.
public enum ChatComposerGesture {
    /// Порог «это ещё тап, а не удержание», секунды.
    public static let holdThreshold: TimeInterval = 0.35
    /// Порог протяжки вверх, points: выше — звонок.
    public static let callDragDistance: CGFloat = 56
    /// Порог отмены: уход ниже старта на столько — отмена выбора.
    public static let cancelDistance: CGFloat = 48

    public enum Decision: Equatable {
        /// Короткое касание без движения — диктовка.
        case tap
        /// Удержание без выбора звонка — остаёмся в диктовке (звонок недоступен).
        case holdDictation
        /// Отпустили на пункте «живой звонок».
        case call
        /// Отпустили в пустоте или вернули палец — ничего не запускаем.
        case cancel
    }

    /// - Parameters:
    ///   - held: сколько держали палец, секунды.
    ///   - startY: точка нажатия по вертикали (экранные координаты, вниз — рост).
    ///   - endY: точка отпускания.
    ///   - keyboardVisible: клавиатура поднята — выбор звонка спрятан.
    ///   - callAvailable: в этом чате звонок вообще доступен.
    public static func decide(
        held: TimeInterval,
        startY: CGFloat,
        endY: CGFloat,
        keyboardVisible: Bool,
        callAvailable: Bool
    ) -> Decision {
        let drag = startY - endY // вверх — положительное
        if held < holdThreshold, abs(drag) < cancelDistance / 4 {
            return .tap
        }
        // Клавиатура или недоступный звонок — выбора нет, остаётся диктовка.
        guard callAvailable, !keyboardVisible else {
            return drag < -cancelDistance ? .cancel : .holdDictation
        }
        if drag <= -cancelDistance { return .cancel }
        if drag >= callDragDistance { return .call }
        return .cancel
    }
}


/// Жест круглой кнопки «+»: тап открывает вложения, удержание — шторку
/// контекста. Одно не запускает другое: как только порог пройден, отпускание
/// уже не считается тапом (пункт ревью 1 плана композера).
public enum ChatComposerPressGesture {
    /// Порог удержания для кнопки «+», секунды.
    public static let holdThreshold: TimeInterval = 0.45

    public enum Decision: Equatable {
        case tap
        case hold
    }

    public static func decide(held: TimeInterval) -> Decision {
        held >= holdThreshold ? .hold : .tap
    }
}
