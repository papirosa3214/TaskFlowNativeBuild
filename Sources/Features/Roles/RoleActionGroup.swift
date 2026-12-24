import SwiftUI

/// Кусок хода: реплика отдельно, а подряд идущие действия (шаги и
/// размышления) — одной группой.
enum RoleLiveSegment {
    case single(RoleChatLiveItem)
    case actions([RoleChatLiveItem])

    /// Группа — от двух действий подряд; одиночное действие остаётся строкой.
    ///
    /// `groupsSingleAction` — одиночное действие тоже полосой. Пока ход идёт,
    /// высота живого пузыря должна быть постоянной: полоса то появляется, то
    /// исчезает, а лента привязана к низу — и от этого она прыгает вверх-вниз
    /// (владелец 25.10.2026).
    static func split(_ items: [RoleChatLiveItem], grouping: Bool,
                      groupsSingleAction: Bool = false) -> [RoleLiveSegment] {
        guard grouping else { return items.map { .single($0) } }
        var result: [RoleLiveSegment] = []
        var run: [RoleChatLiveItem] = []
        func flush() {
            if run.count >= 2 || (groupsSingleAction && run.count == 1) {
                result.append(.actions(run))
            } else {
                result += run.map { .single($0) }
            }
            run = []
        }
        for item in items {
            if case .text = item { flush(); result.append(.single(item)) } else { run.append(item) }
        }
        flush()
        return result
    }
}

extension RoleLiveSegment {
    /// Идентичность сегмента в списке — по содержимому, а не по номеру.
    ///
    /// Номер менялся, как только в середину хода приходил текст: сегменты
    /// правее получали новые номера, `ForEach` пересоздавал их, у них заново
    /// шло появление (мигание строк) и сбрасывалось раскрытие блока — а
    /// раскрытое окошко размышлений это до 132 pt высоты (ревью ленты п.1.9).
    static func identities(_ segments: [RoleLiveSegment]) -> [String] {
        var textOrdinal = 0
        return segments.map { segment in
            switch segment {
            case .single(let item):
                if case .text = item {
                    textOrdinal += 1
                    return "text:\(textOrdinal)"
                }
                return "item:" + (item.actionID ?? item.id)
            case .actions(let items):
                return "actions:" + (items.first?.actionID ?? items.first?.id ?? "empty")
            }
        }
    }
}

/// Пачка действий роли одной строкой: «Действия  7 шагов · думал 1 мин ›»
/// (владелец 20.10.2026: «чтобы вся пачка инструментов фиксировалась под
/// одной полосой, щёлкнул — высветился весь перечень»). Пока ход идёт и пачка
/// последняя, под строкой виден текущий шаг.
struct RoleActionGroup<Row: View>: View {
    let items: [RoleChatLiveItem]
    let isLive: Bool
    /// Превью последнего действия под полосой — у каждой полосы, пока ход
    /// идёт. Полоса без превью и полоса с превью — разная высота, а лента
    /// привязана к низу: превью то появляется, то пропадает, и лента прыгает
    /// вверх-вниз (владелец 25.10.2026).
    var showsPreview = false
    /// Раскрыта ли эта пачка. Состояние живёт у экрана (`RoleFeedExpansion`),
    /// а не в строке: строку ленты пересобирает каждая смена версии и каждое
    /// переиспользование ячейки, и `@State` начинался заново — блок
    /// сворачивался сам при прокрутке (владелец 11.11.2026).
    var isExpanded = false
    var onToggle: () -> Void = {}
    /// Сессии (бета): свой значок вместо трёх плиток (владелец 13.11.2026).
    /// nil — как было у ролей.
    var leadingIcon: AnyView? = nil
    /// Сессии: зазор между «Действия» и строкой превью меньше (владелец
    /// 13.11.2026: «чуть уменьшить интервал»). false — как было у ролей.
    var tightPreview = false
    /// Верхняя граница развернутого списка, в обычных строках действий.
    var expandedRowLimit: Int? = nil
    /// В новом чате свёрнутая группа показывает только заголовок и число шагов.
    var usesCompactHeader = false
    /// Опциональная живая подпись нового чата; иконка и шеврон не заменяются.
    var liveHeader: AnyView? = nil
    /// До первого реального действия виден статус, но раскрывать нечего.
    var showsDisclosure = true
    @ViewBuilder let row: (RoleChatLiveItem) -> Row

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .footnote) private var expandedRowHeight: CGFloat = 24

    var body: some View {
        VStack(alignment: .leading, spacing: tightPreview && !isExpanded ? 0 : TFSpacing.sm) {
            if showsDisclosure {
                Button {
                    withAnimation(TFMotion.animation(TFMotion.standard, reduceMotion: reduceMotion)) { onToggle() }
                } label: {
                    header
                        .frame(maxWidth: .infinity, minHeight: TFHitTarget.min, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Действия роли: \(summary)")
                .accessibilityHint(isExpanded ? "Свернуть действия" : "Показать все действия")
            } else {
                header.frame(maxWidth: .infinity, minHeight: TFHitTarget.min, alignment: .leading)
            }

            if isExpanded && showsDisclosure {
                // Своя прокрутка: длинный
                // перечень не растягивает ленту чата (владелец 11.11.2026).
                expandedList
                .overlay(alignment: .leading) {
                    Rectangle().fill(Color.tfStroke).frame(width: 1)
                }
                .transition(.opacity)
            } else if !usesCompactHeader, (showsPreview || isLive), let last = items.last {
                // Превью — одна строка постоянной высоты: «думает», команда и
                // чтение файла разной высоты, лента привязана к низу, и при
                // смене шага строки над ним подпрыгивали (владелец 11.11.2026).
                // Новый шаг сменяет прежний плавным наплывом.
                ZStack(alignment: .leading) {
                    row(last)
                        .lineLimit(1)
                        .id(items.count)
                        .transition(.opacity)
                }
                .frame(maxWidth: .infinity, minHeight: Self.previewHeight,
                       maxHeight: Self.previewHeight, alignment: .leading)
                .clipped()
                .animation(TFMotion.animation(TFMotion.standard, reduceMotion: reduceMotion),
                           value: items.count)
            }
        }
    }

    @ViewBuilder
    private var expandedList: some View {
        if let limit = expandedRowLimit {
            let visible = min(items.count, limit)
            let estimated = CGFloat(visible) * expandedRowHeight + CGFloat(max(visible - 1, 0)) * TFSpacing.sm
            let maximum = CGFloat(limit) * expandedRowHeight + CGFloat(limit - 1) * TFSpacing.sm
            ScrollViewReader { proxy in
                actionScrollView
                    .defaultScrollAnchor(.bottom, for: .initialOffset)
                    .defaultScrollAnchor(.bottom, for: .sizeChanges)
                    // Exact sizes from the visible row count, never from a
                    // transient content measurement. From row six onward the
                    // outer scroll height is constant.
                    .frame(height: min(estimated, maximum))
                    .animation(TFMotion.animation(TFMotion.standard, reduceMotion: reduceMotion), value: visible)
                    .task(id: items.last?.id) {
                        guard let lastID = items.last?.id else { return }
                        try? await Task.sleep(for: .milliseconds(35))
                        guard !Task.isCancelled else { return }
                        withAnimation(TFMotion.animation(TFMotion.standard, reduceMotion: reduceMotion)) {
                            proxy.scrollTo(lastID, anchor: .bottom)
                        }
                    }
            }
        } else {
            actionScrollView
                .frame(maxHeight: UIScreen.main.bounds.height * 0.5)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var actionScrollView: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: TFSpacing.sm) {
                ForEach(items) { item in
                    if expandedRowLimit != nil {
                        row(item)
                            .frame(height: expandedRowHeight, alignment: .leading)
                            .id(item.id)
                    } else {
                        row(item)
                            .frame(minHeight: nil, alignment: .leading)
                    }
                }
            }
            .padding(.leading, TFSpacing.md)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollBounceBehavior(.basedOnSize)
    }

    /// Высота строки превью: одна строка шага с иконкой.
    private static var previewHeight: CGFloat { 32 }

    private var header: some View {
        HStack(alignment: .firstTextBaseline, spacing: TFSpacing.sm) {
            if let leadingIcon {
                leadingIcon
            } else {
                Image(systemName: "square.stack.3d.up")
                    .tfTypeFont(size: 12, weight: .medium)
                    .foregroundStyle(Color.tfDim)
                    .frame(width: 16)
            }
            if isLive, let liveHeader {
                liveHeader
            } else {
                if isLive {
                    RoleShimmerText(text: "Действия")
                } else {
                    Text("Действия").tfText(.meta).foregroundStyle(Color.tfSub)
                }
                Text(summary).tfText(.caption).foregroundStyle(Color.tfDim)
            }
            if showsDisclosure {
                Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                    .tfTypeFont(size: 10, weight: .semibold)
                    .foregroundStyle(Color.tfDim)
                    .layoutPriority(liveHeader == nil ? 0 : 1)
            }
        }
    }

    private var steps: Int {
        items.filter { if case .step = $0 { return true }; return false }.count
    }

    private var thinkingSeconds: Int {
        items.reduce(0) { sum, item in
            if case .thinking(let thinking) = item { return sum + (thinking.durationSeconds ?? 0) }
            return sum
        }
    }

    private var summary: String {
        if usesCompactHeader {
            let count = steps
            return "\(count) \(Self.plural(count))"
        }
        var parts: [String] = []
        if steps > 0 { parts.append("\(steps) \(Self.plural(steps))") }
        if thinkingSeconds >= 1 { parts.append("думал \(RoleLiveFormat.duration(seconds: thinkingSeconds))") }
        return parts.joined(separator: " · ")
    }

    static func plural(_ n: Int) -> String {
        let mod10 = n % 10, mod100 = n % 100
        if mod10 == 1 && mod100 != 11 { return "шаг" }
        if (2...4).contains(mod10) && !(12...14).contains(mod100) { return "шага" }
        return "шагов"
    }
}
