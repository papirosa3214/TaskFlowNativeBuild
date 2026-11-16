import Foundation

/// Общие правила v1 для трёх моделей. Только проверка, без разбора payload.
enum MessageV1Validation {
    static let maxSafeInteger = 9_007_199_254_740_991.0

    /// Целое в границах JS safe integer. NaN/Infinity/дробное — отказ.
    static func safeInteger(_ value: JSONValue?, minimum: Int) -> Int? {
        guard case let .number(number)? = value,
              number.isFinite,
              number.rounded() == number,
              abs(number) <= maxSafeInteger
        else { return nil }
        let integer = Int(number)
        guard integer >= minimum else { return nil }
        return integer
    }

    /// Непробельная строка. Пробелы по краям сохраняются, ID не нормализуется.
    static func nonBlankString(_ value: JSONValue?) -> String? {
        guard let text = value?.stringValue,
              !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else { return nil }
        return text
    }

    /// Обязательный ID: ключ должен существовать; null допустим; строка
    /// не должна быть пустой или пробельной.
    static func identifier(_ value: JSONValue?) -> (valid: Bool, value: String?) {
        guard let value else { return (false, nil) }
        if value.isNull { return (true, nil) }
        guard let text = nonBlankString(value) else { return (false, nil) }
        return (true, text)
    }
}
