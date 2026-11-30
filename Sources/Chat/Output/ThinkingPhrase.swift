import Foundation

/// Ключевая фраза живого размышления — то, что видно рядом со словом «Думает».
///
/// Владелец 30.11.2026: «как в T3 Code — размышления сразу преобразуются в
/// ключевую фразу, а не просто надпись “думает”». Берём последнюю **законченную**
/// фразу: недописанная дёргалась бы на каждом слове. Это подстрока уже
/// полученного текста, как секундомер хода, — не разметка ответа и не разбор
/// предметных данных, поэтому живёт на клиенте.
///
/// Отдельный файл — чтобы правило проверялось на хосте стендом
/// `Tools/test_chat_composer_work_status.py` (без симулятора, правило владельца
/// 25.10.2026).
enum ThinkingPhrase {
    /// Длиннее в строку состояния не влезает: строка шага выше не растёт.
    static let maxLength = 120

    private static let enders = "!.?…:"

    /// Последняя законченная фраза; `""` — законченных фраз ещё нет.
    static func live(_ text: String?) -> String {
        guard let text, !text.isEmpty else { return "" }
        let cleaned = strip(text)
        var finished: [String] = []
        var current = ""
        for character in cleaned {
            if character == "\n" {
                push(&finished, &current)
                continue
            }
            current.append(character)
            if enders.contains(character) { push(&finished, &current) }
        }
        // Хвост без знака конца — недописанная фраза, её не показываем.
        for part in finished.reversed() where part.count >= 3 { return clip(part) }
        return ""
    }

    private static func push(_ finished: inout [String], _ current: inout String) {
        let phrase = current.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
        if !phrase.isEmpty { finished.append(phrase) }
        current = ""
    }

    /// Разметка в живой строке не читается: оставляем слова и знаки.
    private static func strip(_ text: String) -> String {
        var out = text
        for marker in ["```", "**", "__", "`", "#", "~~"] {
            out = out.replacingOccurrences(of: marker, with: "")
        }
        return out
    }

    private static func clip(_ phrase: String) -> String {
        guard phrase.count > maxLength else { return phrase }
        return String(phrase.prefix(maxLength - 1)).trimmingCharacters(in: .whitespaces) + "…"
    }
}
