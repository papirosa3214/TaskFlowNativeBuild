import NewChatCore
import SwiftUI

/// Полоса «Действия» нового чата (владелец 20.11.2026: «так и не сделали
/// действия, как это было в сессиях удалённых — перенеси к нам»).
///
/// Подряд идущие шаги и размышления одного сообщения складываются под одну
/// полосу «Действия · N шагов». Тап раскрывает окно со списком сразу
/// на последнем действии. Порядок строк не меняется, текст их не
/// разделяет: группа — только способ показать уже готовую серверную
/// последовательность (`ARCHITECTURE-v1.md` §5, п. 1 не нарушается: ничего
/// не считается, не сортируется и не выбирается).
enum ChatV1ActionSegment: Equatable {
    case row(ChatMessageV1RenderRow)
    case actions([ChatMessageV1RenderRow])

    /// Подряд идущие `step`/`thinking` — одна группа (даже одиночное
    /// действие: высота живого пузыря постоянна, лента не прыгает,
    /// владелец 25.10.2026); остальные строки — по одной, как были.
    static func split(_ rows: [ChatMessageV1RenderRow]) -> [ChatV1ActionSegment] {
        var result: [ChatV1ActionSegment] = []
        var run: [ChatMessageV1RenderRow] = []
        func flush() {
            if !run.isEmpty { result.append(.actions(run)) }
            run = []
        }
        // Обновление статуса отдельным вызовом не создаёт ещё одну карточку.
        // Место первого блока остаётся прежним, поля берём из последней связи.
        var latest: [String: T3StepLink] = [:]
        for row in rows {
            if let link = row.t3Link { latest[link.delegationId] = link }
        }
        var shown = Set<String>()
        for row in rows {
            // Типизированный внешний вызов — самостоятельная карточка в ленте.
            if let link = row.t3Link {
                guard shown.insert(link.delegationId).inserted else { continue }
                flush()
                var card = row
                card.t3Link = latest[link.delegationId]
                result.append(.row(card))
                continue
            }
            switch row.payload {
            case .step, .thinking:
                run.append(row)
            default:
                flush()
                result.append(.row(row))
            }
        }
        flush()
        return result
    }

    /// Блок v1 → элемент прежней ленты хода (тот же перевод, что в
    /// `ChatV1ActivityBlockView`).
    static func activityItem(_ row: ChatMessageV1RenderRow) -> RoleChatLiveItem? {
        switch row.payload {
        case let .step(title, state, detail, output):
            var step = RoleChatLiveStep(
                id: row.id.blockID,
                tool: title,
                detail: detail,
                status: ChatV1StepPresentation.resolve(state: state, blockStatus: row.status).legacyStatus
            )
            // Ответ шага (MAK-160) нужен шторке: по нему она показывает
            // «Ответ» и открывает «Полный вывод» по ссылке на артефакт.
            step.output = output
            step.t3Link = row.t3Link
            return .step(step)
        case let .thinking(content, _):
            return .thinking(RoleChatThinking(
                id: row.id.blockID,
                text: content,
                isRunning: row.status == .streaming
            ))
        default:
            return nil
        }
    }
}

/// Раскрытие полос живёт у экрана (`RoleFeedExpansion`), а не в `@State`
/// строки: лента пересобирает строки и переиспользует ячейки (владелец
/// 11.11.2026). Без экрана в окружении (превью) группа держит своё.
private struct ChatV1FeedExpansionKey: EnvironmentKey {
    static let defaultValue: RoleFeedExpansion? = nil
}

typealias ChatV1ActionDetailLoader = @MainActor (String, String) async -> RoleChatLiveStep?

private struct ChatV1ActionDetailLoaderKey: EnvironmentKey {
    static let defaultValue: ChatV1ActionDetailLoader? = nil
}

extension EnvironmentValues {
    var chatV1ActionDetailLoader: ChatV1ActionDetailLoader? {
        get { self[ChatV1ActionDetailLoaderKey.self] }
        set { self[ChatV1ActionDetailLoaderKey.self] = newValue }
    }

    var chatV1FeedExpansion: RoleFeedExpansion? {
        get { self[ChatV1FeedExpansionKey.self] }
        set { self[ChatV1FeedExpansionKey.self] = newValue }
    }
}

struct ChatV1ActionsGroupView: View {
    let rows: [ChatMessageV1RenderRow]
    /// Ход ещё идёт и эта группа — последняя в сообщении.
    let isLive: Bool
    var workStartedAt: Date? = nil
    var precedingStepCount = 0

    @Environment(\.chatV1FeedExpansion) private var shared
    @StateObject private var own = RoleFeedExpansion()

    var body: some View {
        ChatV1ActionsGroupBody(rows: rows, isLive: isLive, workStartedAt: workStartedAt,
                               precedingStepCount: precedingStepCount, store: shared ?? own)
    }
}

private struct ChatV1ActionsGroupBody: View {
    let rows: [ChatMessageV1RenderRow]
    let isLive: Bool
    let workStartedAt: Date?
    let precedingStepCount: Int
    @ObservedObject var store: RoleFeedExpansion
    @Environment(\.chatV1ActionDetailLoader) private var actionDetailLoader
    /// Сколько работы показывать — одна настройка на все чаты (шторка «Чат»,
    /// владелец 14.10.2026): «Минимум» — только ответ, «Стандарт» — полоса,
    /// «Подробно» — строки подряд, всё развёрнуто.
    @AppStorage(RoleWorkDetailLevel.storageKey) private var detailLevel = RoleWorkDetailLevel.standard
    @State private var detail: RoleLiveDetail?

    var body: some View {
        // Тождество группы — по первому блоку: приход новых шагов в конец
        // группы раскрытие не сбрасывает.
        let first = rows.first
        let key = RoleFeedExpansionKey.actions(
            row: first?.id.messageID ?? "",
            group: "actions:" + (first?.id.blockID ?? "empty")
        )
        // Вибрация при каждой смене действия: новый шаг или смена состояния
        // последнего (владелец 20.11.2026, как в старом чате).
        let pulse = "\(rows.count)|\(rows.last.map { String(describing: $0.status) } ?? "")"
        let items = rows.compactMap(ChatV1ActionSegment.activityItem)
        Group {
            switch detailLevel {
            case .minimal:
                EmptyView()
            case .detailed:
                VStack(alignment: .leading, spacing: TFSpacing.xs) {
                    ForEach(items) { item in itemView(item) }
                }
            case .standard:
                // «Стандарт» (владелец 20.10.2026): подряд идущие шаги и
                // размышления — одной строкой, тап раскрывает весь список.
                RoleActionGroup(
                    items: items,
                    isLive: isLive,
                    isExpanded: store.isExpanded(key),
                    onToggle: { store.toggle(key) },
                    // Три точки в 3D вместо трёх плиток — только пока действие
                    // идёт; закончилось — без значка, одно слово «Действия»
                    // (владелец 13.11.2026).
                    leadingIcon: isLive
                        ? AnyView(ChatV1DotsGlyph(isAnimating: true)
                            .alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + 4 })
                        : AnyView(EmptyView()),
                    tightPreview: true,
                    expandedRowLimit: 5,
                    usesCompactHeader: true,
                    liveHeader: isLive ? AnyView(ChatV1ActionWorkTitle(
                        stepCount: items.count(where: \.isStep),
                        precedingStepCount: precedingStepCount,
                        startedAt: workStartedAt
                    )) : nil,
                    showsDisclosure: !items.isEmpty
                ) { item in
                    itemView(item)
                }
            }
        }
        .tfSheet(item: $detail) { selected in
            ChatV1SelectedActionSheet(selection: $detail, initial: selected,
                                      stepDetailLoader: stepLoader(messageID: rows.first?.id.messageID))
        }
        .onChange(of: items) { _, latest in
            if let step = detail?.updatedStep(in: latest) {
                detail = .step(step)
            }
        }
        .sensoryFeedback(.impact(weight: .light, intensity: 0.8), trigger: pulse) { _, _ in
            isLive
        }
    }

    private func stepLoader(messageID: String?) -> ((String) async -> RoleChatLiveStep?)? {
        guard let messageID, let actionDetailLoader else { return nil }
        return { stepID in await actionDetailLoader(messageID, stepID) }
    }

    /// Один шаг или размышление — по правилам прежних сессий: тап по шагу и по
    /// законченному размышлению открывает шторку; бегущее «Думает…» из ленты
    /// убрано (владелец 11.11.2026, индикатор работы — в пилюле над полем
    /// ввода), остаётся строка с текстом размышления, если он пришёл.
    @ViewBuilder
    private func itemView(_ item: RoleChatLiveItem) -> some View {
        let expanded = detailLevel == .detailed
        switch item {
        case .step(let step):
            let hasDetail = !(step.detail ?? "").isEmpty
            Button { detail = .step(step) } label: {
                VStack(alignment: .leading, spacing: TFSpacing.xs) {
                    RoleLiveStepRow(step: step, showsDetail: !(expanded && hasDetail))
                    if expanded, hasDetail, RoleLiveStepRow.intentPhrase(step.detail) == nil, let text = step.detail {
                        // «Подробно»: команда или путь целиком, окошком с кодом.
                        Text(text)
                            .font(.tfChat(.mono, design: .monospaced))
                            .foregroundStyle(Color.tfText)
                            .multilineTextAlignment(.leading)
                            .padding(TFSpacing.sm)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Color.tfCard, in: RoundedRectangle(cornerRadius: TFRadius.md))
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint("Показать подробности")
        case .thinking(let thinking):
            let hasText = !thinking.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            if thinking.isRunning {
                if hasText || !expanded {
                    RoleThinkingLiveRow(thinking: thinking, startsExpanded: expanded,
                        onOpenDetails: expanded ? nil : { detail = .thinking(thinking) })
                }
            } else {
                Button { detail = .thinking(thinking) } label: {
                    RoleThinkingDoneRow(thinking: thinking)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityHint("Показать размышления")
                if expanded, hasText {
                    RoleThinkingWindow(text: thinking.text)
                }
            }
        case .text:
            EmptyView()
        }
    }
}

/// Читает актуальный шаг в самой шторке, а не только снимок при тапе.
private struct ChatV1SelectedActionSheet: View {
    @Binding var selection: RoleLiveDetail?
    let initial: RoleLiveDetail
    let stepDetailLoader: ((String) async -> RoleChatLiveStep?)?

    var body: some View {
        RoleLiveDetailSheet(detail: selection ?? initial, stepDetailLoader: stepDetailLoader,
                            tryCompletedOutputLookup: true)
    }
}

/// Одна маска блика на слове, числе шагов и таймере; красный индикатор
/// и шеврон остаются отдельными элементами заголовка.
private struct ChatV1ActionWorkTitle: View {
    let stepCount: Int
    let precedingStepCount: Int
    let startedAt: Date?

    private var title: String {
        let words = TFActivityWords.all
        let index = (precedingStepCount + stepCount) % words.count
        return "\(words[index])… · \(stepCount) \(RoleActionGroup<EmptyView>.plural(stepCount))"
    }

    var body: some View {
        Group {
            if let startedAt {
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    let clock = ChatComposerWorkStatus.clock(from: startedAt, to: context.date)
                    RoleShimmerText(text: "\(title) · \(clock)")
                }
            } else {
                RoleShimmerText(text: title)
            }
        }
        .lineLimit(1)
        .monospacedDigit()
        .accessibilityIdentifier("chat.actions.working")
    }
}

extension ChatV1StepPresentation {
    /// Состояние блока в состояние прежнего вида шага.
    var legacyStatus: RoleChatLiveStep.Status {
        switch self {
        case .running: .running
        case .done: .done
        case .error: .error
        }
    }
}
