import SwiftUI
import Testing

@testable import TaskFlow

/// Регрессия на жалобу владельца 19.11.2026: подписи месяцев на карте
/// налезали друг на друга — «MayJun» слитно. Граница месяца попадает на две
/// соседние недели (неделя с 30 апреля и неделя с 7 мая), а шаг недели вдвое
/// уже подписи месяца.
struct HeatmapMonthLabelsTests {

    /// Месяцы по неделям: 26 колонок, `boundaries` — «с какой недели какой месяц».
    private func months(_ boundaries: [Int: Int]) -> [Int] {
        (0..<26).map { week in
            boundaries.keys.filter { $0 <= week }.max().map { boundaries[$0]! } ?? 1
        }
    }

    private let labels = ["янв", "февр", "март", "апр", "май", "июнь", "июль",
                          "авг", "сент", "окт", "нояб", "дек"]
    private func label(_ month: Int) -> String { labels[month - 1] }

    // MARK: - Граница месяца на двух соседних неделях

    /// Месяц сменился на неделе 3 и снова на неделе 4 — две подписи подряд.
    /// Подпись ставится там, где месяц начинается, то есть у второй; первая
    /// (конец прошлого месяца) не рисуется вовсе.
    @Test("Из двух подписей на соседних неделях остаётся начало нового месяца")
    func adjacentWeeksKeepTheNewMonth() {
        let perWeek = months([0: 4, 3: 5, 4: 6, 9: 7])
        let pitch: CGFloat = 13.8
        let placements = HeatmapMonthLabels.placements(
            HeatmapMonthLabels.candidates(months: perWeek,
                                          labels: perWeek.map(label),
                                          position: { CGFloat($0) * pitch }),
            width: { _ in 24 })

        #expect(!placements.contains { $0.week == 3 },
                "подпись на последней неделе апреля слипалась с майской: \(placements.map(\.text))")
        #expect(placements.map(\.week) == [0, 4, 9])
    }

    /// Без соседства граница месяца рисуется как раньше — по одной подписи.
    @Test("Обычная граница месяца подписана один раз")
    func plainBoundariesAreKept() {
        let perWeek = months([0: 1, 5: 2, 9: 3, 14: 4, 18: 5, 23: 6])
        let placements = HeatmapMonthLabels.placements(
            HeatmapMonthLabels.candidates(months: perWeek,
                                          labels: perWeek.map(label),
                                          position: { CGFloat($0) * 13.8 }),
            width: { _ in 20 })

        #expect(placements.map(\.text) == ["янв", "февр", "март", "апр", "май", "июнь"])
    }

    // MARK: - Подпись, которая не влезает до следующей

    /// Даже без соседних недель подпись шире шага до следующей — вторая
    /// пропускается, чтобы не наложиться.
    @Test("Подпись шире расстояния до следующей не рисуется")
    func tooWideLabelIsSkipped() {
        let perWeek = months([0: 1, 12: 2])
        let placements = HeatmapMonthLabels.placements(
            HeatmapMonthLabels.candidates(months: perWeek,
                                          labels: perWeek.map(label),
                                          position: { CGFloat($0) * 13.8 }),
            width: { _ in 200 })

        #expect(placements.map(\.text) == ["янв"],
                "вторая подпись налезла бы на первую: \(placements.map(\.text))")
    }

    /// Узкие кегли (мелкая шкала шрифта) — обе подписи на месте.
    @Test("Узкие подписи не пропадают")
    func narrowLabelsAreKept() {
        let perWeek = months([0: 1, 4: 2])
        let placements = HeatmapMonthLabels.placements(
            HeatmapMonthLabels.candidates(months: perWeek,
                                          labels: perWeek.map(label),
                                          position: { CGFloat($0) * 13.8 }),
            width: { _ in 10 })

        #expect(placements.map(\.text) == ["янв", "февр"])
    }

    /// Соседние подписи не перекрываются: между правым краем одной и началом
    /// следующей остаётся просвет. Проверяем на всех 26 неделях.
    @Test("Ни одна пара подписей не перекрывается")
    func placementsNeverOverlap() {
        let perWeek = months([0: 4, 3: 5, 4: 6, 9: 7, 13: 8, 18: 9, 22: 10])
        let width: CGFloat = 24
        let pitch: CGFloat = 13.8
        let placements = HeatmapMonthLabels.placements(
            HeatmapMonthLabels.candidates(months: perWeek,
                                          labels: perWeek.map(label),
                                          position: { CGFloat($0) * pitch }),
            width: { _ in width })

        for (left, right) in zip(placements, placements.dropFirst()) {
            #expect(CGFloat(right.week - left.week) * pitch >= width,
                    "подписи \(left.text) и \(right.text) стоят вплотную")
        }
    }
}
