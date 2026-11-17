import Foundation

// ═══════════ Границы кода в Markdown ═══════════
//
// Синтаксис, общий для блочных оград и inline-кода. Здесь только распознавание
// границ по строкам и индексам: `NoteBlock` и `RichRun` строит
// `MarkdownParser`. Второго разбора Markdown и второго рендерера нет.
//
// Ограда открывается тремя и более одинаковыми обратными кавычками или
// тильдами; остаток строки — язык. Закрывает её ряд того же символа не короче
// открывающего, после которого нет ничего, кроме пробелов. Ряд другого
// символа, короткий ряд и строка с текстом после ряда закрытием не считаются.
//
// Inline-код — открывающий ряд обратных кавычек и ближайший закрывающий ряд
// ровно той же длины. Более короткие и более длинные ряды внутри буквальны.

enum MarkdownCodeSyntax {

    struct Fence: Equatable {
        let marker: Character
        let length: Int
        let language: String?
    }

    /// Строка открытия ограды: 3+ одинаковых ` или ~, язык — остаток строки.
    static func openingFence(_ line: String) -> Fence? {
        let text = line.trimmingCharacters(in: .whitespaces)
        guard let marker = text.first, marker == "`" || marker == "~" else { return nil }
        let run = text.prefix { $0 == marker }
        guard run.count >= 3 else { return nil }
        let info = text.dropFirst(run.count).trimmingCharacters(in: .whitespaces)
        return Fence(marker: marker, length: run.count, language: info.isEmpty ? nil : info)
    }

    /// Строка закрытия: тот же символ, ряд не короче открытия, после ряда
    /// только пробелы.
    static func closesFence(_ line: String, fence: Fence) -> Bool {
        let text = line.trimmingCharacters(in: .whitespaces)
        guard let marker = text.first, marker == fence.marker else { return false }
        let run = text.prefix { $0 == marker }
        guard run.count >= fence.length else { return false }
        return text.dropFirst(run.count).allSatisfy { $0 == " " || $0 == "\t" }
    }

    /// Незакрытая ограда в наборе строк: нужна делению живого текста на
    /// устойчивую часть и хвост.
    static func openFence(in lines: [String]) -> Fence? {
        var open: Fence?
        for line in lines {
            if let current = open {
                if closesFence(line, fence: current) { open = nil }
            } else if let fence = openingFence(line) {
                open = fence
            }
        }
        return open
    }

    /// Длина ряда маркеров в позиции; используется и для кавычек, и для `*`.
    static func runLength(_ source: String, at index: String.Index, marker: Character) -> Int {
        var end = index
        while end < source.endIndex, source[end] == marker {
            end = source.index(after: end)
        }
        return source.distance(from: index, to: end)
    }

    /// Ближайший ряд обратных кавычек ровно той же длины — закрывающая пара
    /// inline-кода. Ряды другой длины пропускаются целиком.
    static func closingBacktickRun(_ source: String, from start: String.Index, length: Int) -> Range<String.Index>? {
        var i = start
        while i < source.endIndex {
            guard source[i] == "`" else {
                i = source.index(after: i)
                continue
            }
            let runLength = runLength(source, at: i, marker: "`")
            let end = source.index(i, offsetBy: runLength)
            if runLength == length { return i..<end }
            i = end
        }
        return nil
    }
}
