import SwiftUI

// Карточка задачи на карточке плана — она заменяет строку задачи во всех
// списках задач (решение владельца 19.11.2026, макет `task-plan-card.html`).
//
// Шапка: название, ниже плашка категории (проект задачи), дата создания и номер
// задачи справа. Дальше блок «Команда»:
//   • плана нет — блока нет совсем;
//   • план сформирован, но не утверждён — только роли (кружок + имя), без
//     времени, без ганта, без колец и шкалы;
//   • план утверждён — полосы как в макете, со шкалой времени снизу.
// Статусы (ждёт ответа владельца, состояние агента, слияние) — отдельной строкой
// под шапкой, только когда они есть (владелец 20.11.2026).

/// Одинаковая рамка и отступы для карточек списка, независимо от типа данных.
struct TFDirectoryCardAppearance: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme

    private var cardBorder: Color {
        colorScheme == .dark ? Color.white.opacity(0.22) : Color.primary.opacity(0.08)
    }

    func body(content: Content) -> some View {
        content
            .padding(.horizontal, 12)
            .padding(.top, 12)
            .padding(.bottom, 10)
            .background {
                RoundedRectangle(cornerRadius: TFRadius.xl)
                    .fill(Color.tfTaskListCard)
                    .overlay {
                        RoundedRectangle(cornerRadius: TFRadius.xl)
                            .strokeBorder(cardBorder, lineWidth: TFBorder.width)
                    }
            }
            .padding(.horizontal, TFSpacing.lg)
            .padding(.vertical, 4)
    }
}

/// Всё, что карточке нужно знать о плане задачи. `planStatus` различает
/// черновик и утверждение, остальное приходит готовым с сервера.
struct TaskPlanCardData: Equatable {
    let planStatus: String?
    let steps: [TaskPlanStepLine]
    let doneCount: Int
    let totalCount: Int
    let totalMinutes: Int?

    var isDraft: Bool {
        planStatus == "draft"
    }

    var isApproved: Bool {
        planStatus == "approved"
    }

    /// План есть (черновой или утверждённый) — только тогда рисуем «Команду».
    var hasPlan: Bool {
        planStatus != nil
    }
}

/// Сама карточка: шапка и блок «Команда».
struct TaskPlanCardBody: View {
    let task: ApiTask
    /// Название проекта-категории (смысл/область задачи). `nil` — плашки нет.
    let categoryName: String?
    let card: TaskPlanCardData?
    /// У задачи есть дочерние: слева от названия шеврон раскрытия.
    var showsDisclosure: Bool = false
    var isExpanded: Bool = false
    var onDisclosureTap: (() -> Void)?
    /// Превью рабочего процесса вместо прежнего блока «Команда»/ганта.
    var workflowPreview: TaskPreviewWorkflow?
    var onOpenGraph: (() -> Void)?
    @Environment(\.colorScheme) private var colorScheme
    /// «Команда» свёрнута (владелец 20.11.2026: аккордеон, свернуть в любой момент).
    /// Выбор помнится по задаче и переживает перезапуск.
    @State private var teamCollapsed = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            title
            meta.padding(.top, 5)
            if hasStatus {
                statusLine.padding(.top, 5)
            }
            if let workflowPreview, !workflowPreview.nodes.isEmpty {
                workflowBlock(workflowPreview)
                    .padding(.top, 10)
            } else if let card, card.hasPlan, !card.steps.isEmpty {
                planBlock(card)
                    .padding(.top, 10)
            }
        }
        .modifier(TFDirectoryCardAppearance())
        .onAppear { teamCollapsed = TeamCollapseStore.isCollapsed(task.id) }
    }

    private var stroke: Color {
        colorScheme == .dark ? Color.white.opacity(0.09) : Color.primary.opacity(0.08)
    }

    private var title: some View {
        // Это не строка списка, а шапка карточки: шеврон раскрывает дочерние.
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            if showsDisclosure {
                Image(systemName: "chevron.right") // design-system-guard: ignore
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Color.tfSub)
                    .rotationEffect(.degrees(isExpanded ? 90 : 0))
                    .contentShape(Rectangle())
                    .highPriorityGesture(TapGesture().onEnded { onDisclosureTap?() })
                    .accessibilityLabel(isExpanded ? "Свернуть подзадачи" : "Показать подзадачи")
            }
            Text(task.title)
                .tfText(.listTitle)
                .foregroundStyle(Color.tfText)
                .strikethrough(task.status == .completed, color: Color.tfSub)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    /// Статусы карточки (владелец 20.11.2026: «куда мы все статусы потеряли»):
    /// ждёт ответа владельца, состояние агента, слияние как у pull request.
    /// В старой строке задачи они были, карточка плана их не рисовала.
    private var hasStatus: Bool {
        TaskOwnerQuestion.showsStatus(task)
            || DirectoryAgentStateTag.text(task) != nil
            || TFMergeStatusTag.style(task.mergeStatus) != nil
    }

    /// Роли шагов, на которых карточка заблокирована (состояние шага «blocked»
    /// из плана); пусто, если карточка не заблокирована или плана нет.
    private var blockerNames: String {
        guard task.listAgentState == .blocked, let card else { return "" }
        var seen = Set<String>()
        return card.steps
            .filter { $0.state == "blocked" }
            .map { TFPlanStepRow.title(for: $0, roleTitle: { _ in nil }) }
            .filter { seen.insert($0).inserted }
            .joined(separator: ", ")
    }

    private var statusLine: some View {
        HStack(spacing: 10) {
            if TaskOwnerQuestion.showsStatus(task) {
                Label(TFAwaitingOwnerTag.text, systemImage: TFAwaitingOwnerTag.icon)
                    .foregroundStyle(TFAwaitingOwnerTag.color)
                    .accessibilityIdentifier("directory.task.awaitingOwner")
            }
            if let status = DirectoryAgentStateTag.text(task) {
                // «Заблокировано» без слов, на ком, бесполезно (владелец 20.11.2026):
                // план в карточке нужен, чтобы сразу увидеть, на ком встали.
                Text(blockerNames.isEmpty ? status : "\(status): \(blockerNames)")
                    .foregroundStyle(DirectoryAgentStateTag.color(task))
                    .accessibilityIdentifier("directory.task.agentState")
            }
            if let merge = TFMergeStatusTag.style(task.mergeStatus) {
                Image(systemName: merge.icon)
                    .foregroundStyle(merge.color)
                    .accessibilityLabel(merge.text)
                    .accessibilityIdentifier("directory.task.mergeStatus")
            }
            Spacer(minLength: 0)
        }
        .tfText(.micro)
        .fontWeight(.semibold)
        .lineLimit(1)
    }

    private var meta: some View {
        HStack(spacing: 8) {
            if let categoryName, !categoryName.isEmpty {
                HStack(spacing: 5) {
                    Circle()
                        .fill(Color.tfPurple)
                        .frame(width: 5, height: 5)
                    Text(categoryName)
                        .tfText(.micro)
                        .fontWeight(.semibold)
                        .foregroundStyle(Color.tfPurple)
                        .lineLimit(1)
                }
                .padding(.horizontal, 8)
                .frame(height: 20)
                .background(Color.tfPurple.opacity(0.16))
                .clipShape(Capsule())
            }
            Text(Self.createdText(task.createdAt))
                .tfText(.micro)
                .monospacedDigit()
                .foregroundStyle(Color.tfDim)
                .lineLimit(1)
            Spacer(minLength: 0)
            Text(TaskNumber.text(forCreatedAt: task.createdAt) ?? "")
                .tfText(.micro)
                .monospacedDigit()
                .foregroundStyle(Color.tfDim)
                .lineLimit(1)
        }
    }

    /// Превью рабочего процесса в карточке: только шапка (решение владельца
    /// 20.12.2026) — иконка, название шаблона, счётчик этапов и статус.
    /// Мини-граф из карточки убран: полотно открывается по нажатию.
    private func workflowBlock(_ workflow: TaskPreviewWorkflow) -> some View {
        let status = workflowStatus(workflow)
        return HStack(spacing: TFSpacing.sm) {
            Image(systemName: "point.3.connected.trianglepath.dotted")
                .tfTypeFont(size: 15, weight: .semibold)
                .foregroundStyle(Color.tfSub)
                .frame(width: 32, height: 32)
                .background(Color.tfCard2,
                            in: RoundedRectangle(cornerRadius: TFRadius.md, style: .continuous))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(workflow.templateName)
                    .tfText(.body)
                    .foregroundStyle(Color.tfText)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Text("\(workflow.doneCount) из \(workflow.nodes.count) этапов")
                    .tfText(.caption)
                    .foregroundStyle(Color.tfSub)
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
            HStack(spacing: 4) {
                Circle()
                    .fill(status.tint)
                    .frame(width: 6, height: 6)
                Text(status.label)
                    .tfText(.caption)
                    .foregroundStyle(status.tint)
                    .lineLimit(1)
            }
        }
        .padding(.vertical, 8)
        .overlay(alignment: .top) {
            Rectangle().fill(stroke).frame(height: 1)
        }
        .contentShape(Rectangle())
        .highPriorityGesture(TapGesture().onEnded { onOpenGraph?() }, including: onOpenGraph == nil ? .none : .all)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel("Рабочий процесс, \(workflow.templateName), \(workflow.doneCount) из \(workflow.nodes.count) этапов, \(status.label), открыть граф")
        .accessibilityIdentifier("task.plan.workflow")
    }

    /// Статус превью по пройденным этапам: все, часть или ни одного.
    private func workflowStatus(_ workflow: TaskPreviewWorkflow) -> WorkflowStatusStyle {
        if !workflow.nodes.isEmpty, workflow.doneCount >= workflow.nodes.count {
            return WorkflowStatusStyle("succeeded")
        }
        if workflow.doneCount > 0 { return WorkflowStatusStyle("running") }
        return WorkflowStatusStyle("pending")
    }

    /// «Команда»: заголовок со счётом (только у утверждённого плана), строки
    /// ролей и шкала времени.
    private func planBlock(_ card: TaskPlanCardData) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Image(systemName: "chevron.down") // design-system-guard: ignore
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(Color.tfDim)
                    .rotationEffect(.degrees(teamCollapsed ? -90 : 0))
                Text("КОМАНДА")
                    .tfText(.micro)
                    .fontWeight(.semibold)
                    .foregroundStyle(Color.tfDim)
                Spacer(minLength: 0)
                if card.isApproved {
                    Text(Self.countText(card))
                        .tfText(.micro)
                        .fontWeight(.semibold)
                        .monospacedDigit()
                        .foregroundStyle(Color.tfSub)
                        .lineLimit(1)
                }
            }
            .padding(.bottom, teamCollapsed ? 0 : 6)
            .contentShape(Rectangle())
            // Нажатие на заголовок сворачивает и разворачивает «Команду»; тап по
            // остальной карточке по-прежнему открывает задачу.
            .highPriorityGesture(TapGesture().onEnded {
                withAnimation(.snappy) { teamCollapsed.toggle() }
                TeamCollapseStore.set(teamCollapsed, for: task.id)
            })
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isButton)
            .accessibilityLabel(teamCollapsed ? "Команда, свёрнуто" : "Команда, развёрнуто")
            .accessibilityHint(teamCollapsed ? "Нажмите, чтобы развернуть" : "Нажмите, чтобы свернуть")
            if teamCollapsed {
                EmptyView()
            } else if card.isApproved {
                TFPlanStepRows(lines: card.steps)
            } else {
                // Черновик: только роли — время и гант появятся после утверждения.
                VStack(spacing: 3) {
                    ForEach(card.steps) { line in
                        HStack(spacing: 8) {
                            TFPlanRoleDot(title: TFPlanStepRow.title(for: line, roleTitle: { _ in nil }), tint: TFPlanStepRow.tint(for: line))
                                .frame(width: 16, height: 16)
                            Text(TFPlanStepRow.title(for: line, roleTitle: { _ in nil }))
                                .tfText(.meta)
                                .fontWeight(.semibold)
                                .foregroundStyle(Color.tfText)
                                .lineLimit(1)
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 8)
                        .frame(height: 30)
                    }
                }
            }
        }
        .padding(.top, 8)
        .overlay(alignment: .top) {
            Rectangle()
                .fill(stroke)
                .frame(height: 1)
        }
    }

    /// Счёт блока: «2 из 5 · 1 ч 26 мин». Минуты — только когда есть что считать.
    static func countText(_ card: TaskPlanCardData) -> String {
        let base = "\(card.doneCount) из \(card.totalCount)"
        guard let minutes = card.totalMinutes, minutes > 0 else { return base }
        let hours = minutes / 60
        let rest = minutes % 60
        let duration = if hours > 0, rest > 0 {
            "\(hours) ч \(rest) мин"
        } else if hours > 0 {
            "\(hours) ч"
        } else {
            "\(rest) мин"
        }
        return "\(base) · \(duration)"
    }

    /// Дата создания как в макете: «15 ноя, 18:26» по Москве.
    static func createdText(_ raw: String?) -> String {
        guard let date = DateFormats.sqliteUTC(raw) else { return "" }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Moscow") ?? .current
        let comps = calendar.dateComponents([.day, .month, .hour, .minute], from: date)
        guard let day = comps.day, let month = comps.month, let hour = comps.hour, let minute = comps.minute else {
            return ""
        }
        let monthName = DirectoryDate.monthsShort[max(0, min(11, month - 1))]
        return String(format: "%d %@, %02d:%02d", day, monthName, hour, minute)
    }
}

/// Какие карточки владелец свернул в блоке «Команда». Хранится в UserDefaults
/// множеством id задач; ограничено, чтобы не расти бесконечно.
enum TeamCollapseStore {
    private static let key = "taskflow_team_collapsed_task_ids"
    private static let limit = 500

    static func isCollapsed(_ taskID: String, defaults: UserDefaults = .standard) -> Bool {
        (defaults.array(forKey: key) as? [String] ?? []).contains(taskID)
    }

    static func set(_ collapsed: Bool, for taskID: String, defaults: UserDefaults = .standard) {
        var ids = defaults.array(forKey: key) as? [String] ?? []
        ids.removeAll { $0 == taskID }
        if collapsed {
            ids.append(taskID)
        }
        if ids.count > limit {
            ids = Array(ids.suffix(limit))
        }
        defaults.set(ids, forKey: key)
    }
}
