import SwiftUI

/// Пояснение к одному полю узла графа: что вписать, на что это влияет и как
/// работает сам узел. Подсказка не живёт в placeholder: placeholder исчезает
/// с первым символом, а пояснение нужно и когда поле уже заполнено
/// (владелец 20.12.2026).
struct WorkflowFieldHelpEntry: Hashable {
    let title: String
    /// Реальный формат или пример для поля ввода. `nil` у меню и переключателей.
    let placeholder: String?
    let what: String
    let affects: String
    let node: String

    /// Якорь для прокрутки к раскрытому пояснению: подпись плюс пример,
    /// чтобы два поля с одинаковой подписью не совпали.
    var revealID: String { "workflow.help.\(title).\(placeholder ?? "menu")" }
}

/// Одна таблица подсказок на все поверхности графа: шторку узла запуска,
/// добавление узла и редактор схемы. Ключ — вид узла и имя поля; поля,
/// общие для всех видов, лежат в `common`. Текст пишется один раз здесь,
/// поэтому подсказка одинакова везде, где поле показано.
enum WorkflowFieldHelp {
    static func entry(_ field: String, kind: FactoryNodeKind) -> WorkflowFieldHelpEntry? {
        guard let base = table[kind]?[field] ?? common[field] else { return nil }
        // «Как работает узел» у полей одного вида одно и то же — берём из nodeHow.
        guard base.node.isEmpty, let how = nodeHow[kind] else { return base }
        return WorkflowFieldHelpEntry(title: base.title, placeholder: base.placeholder,
                                      what: base.what, affects: base.affects, node: how)
    }

    /// Подсказка к выбору вида узла: что это за вид и как он работает.
    static func nodeEntry(_ kind: FactoryNodeKind) -> WorkflowFieldHelpEntry {
        WorkflowFieldHelpEntry(
            title: "Вид узла",
            placeholder: nil,
            what: "Сейчас выбран «\(kind.title)». \(kind.nodeDescription)",
            affects: "Вид решает, какие поля появятся ниже и что узел сделает при запуске.",
            node: nodeHow[kind] ?? ""
        )
    }

    /// Поля, у которых формат и так понятен по подписи: у них «?» не нужен.
    /// Знак вопроса остаётся только там, где легко ошибиться в формате
    /// (имя события, дата, путь, ключ, список).
    private static let obviousFields: Set<String> = [
        "title", "seconds", "max_iterations", "op", "mode",
        "include_task_attachments", "prompt", "instruction",
    ]

    static func needsInlineHelp(_ field: String) -> Bool {
        !obviousFields.contains(field)
    }

    // MARK: Общие поля

    private static let common: [String: WorkflowFieldHelpEntry] = [
        "title": WorkflowFieldHelpEntry(
            title: "Название узла",
            placeholder: "Например: Проверить отчёт",
            what: "Короткое имя этапа. Его видно на полотне, в списке узлов и в шторке.",
            affects: "Только подпись: на выполнение не влияет.",
            node: "Узлы в графе различаются по имени и виду; связи между ними решают, кто получит результат."
        ),
    ]

    // MARK: Таблица вид × поле

    private static let table: [FactoryNodeKind: [String: WorkflowFieldHelpEntry]] = [
        .trigger: [
            "event": WorkflowFieldHelpEntry(
                title: "Событие",
                placeholder: "task.created",
                what: "Одно событие запуска процесса, записанное через точку: task.created, task.updated.",
                affects: "Узел сработает только на это событие. Если поле пустое, работает список «События»; если пусты оба, триггер запускается на любое событие.",
                node: ""
            ),
            "events": WorkflowFieldHelpEntry(
                title: "События",
                placeholder: "task.created task.updated",
                what: "Несколько событий через пробел.",
                affects: "Узел срабатывает на любое из них. Заполненное «Событие» тоже учитывается.",
                node: ""
            ),
        ],
        .context: [
            "sources": WorkflowFieldHelpEntry(
                title: "Источники контекста",
                placeholder: "task attachments history",
                what: "Ключевые слова через пробел: task — карточка задачи, attachments — её вложения, history — история.",
                affects: "Что именно попадёт на вход следующим узлам. Пустое поле — базовый контекст карточки.",
                node: ""
            ),
        ],
        .script: [
            "builtin": WorkflowFieldHelpEntry(
                title: "Встроенный скрипт",
                placeholder: "noop",
                what: "Имя готового серверного скрипта. Сейчас это noop (ничего не делает) и git-чтение из белого списка.",
                affects: "Если поле заполнено, сервер выполняет его вместо команды ниже.",
                node: ""
            ),
            "command": WorkflowFieldHelpEntry(
                title: "Команда",
                placeholder: "git log -1 --oneline",
                what: "Команда оболочки через пробел: сначала программа, потом её аргументы.",
                affects: "Её вывод становится результатом узла и уходит следующим узлам.",
                node: ""
            ),
        ],
        .wait: [
            "seconds": WorkflowFieldHelpEntry(
                title: "Секунды паузы",
                placeholder: "30",
                what: "Целое число секунд от 0 до 300.",
                affects: "Сколько ветка ждёт перед продолжением (не дольше 5 минут). Если задано «Ждать до», берётся больший из двух сроков. 0 или пусто — без паузы.",
                node: ""
            ),
            "until": WorkflowFieldHelpEntry(
                title: "Ждать до",
                placeholder: "2026-12-20T18:00:00Z",
                what: "Дата и время: год-месяц-деньTчасы:минуты:секунды и часовой пояс (Z или +03:00).",
                affects: "Если заполнено, узел ждёт до этого момента (не дольше 5 минут). Если заданы и «Секунды паузы», берётся больший срок.",
                node: ""
            ),
        ],
        .loop: [
            "builtin": WorkflowFieldHelpEntry(
                title: "Скрипт цикла",
                placeholder: "noop",
                what: "Имя встроенного скрипта, который выполняется на каждой итерации.",
                affects: "Что именно повторяется. Пустое поле — повторяется только проверка условия.",
                node: ""
            ),
            "max_iterations": WorkflowFieldHelpEntry(
                title: "Максимум итераций",
                placeholder: "5",
                what: "Целое число от 1 до 50.",
                affects: "Защита от бесконечного цикла: когда лимит исчерпан, цикл завершается и отдаёт результат дальше.",
                node: ""
            ),
            "op": WorkflowFieldHelpEntry(
                title: "Условие повтора",
                placeholder: nil,
                what: "Как проверять поле результата: заполнено, равно, содержит, больше и так далее.",
                affects: "От оператора зависит, нужен ли блок «Значение» и когда цикл остановится.",
                node: ""
            ),
            "expected": WorkflowFieldHelpEntry(
                title: "Значение",
                placeholder: "done",
                what: "С чем сравнивать поле результата. Для «Больше» и «Меньше» вводите число, для остальных операторов — текст.",
                affects: "Показывается только у операторов, которым нужно значение. Цикл продолжается, пока сравнение выполняется.",
                node: ""
            ),
            "path": WorkflowFieldHelpEntry(
                title: "Поле результата",
                placeholder: "result.status",
                what: "Имя поля ответа, которое проверяется на каждой итерации. Вложенность — через точку.",
                affects: "Если поле пустое или его нет в ответе, проверка не сработает и цикл остановится по лимиту.",
                node: ""
            ),
            "top_key": WorkflowFieldHelpEntry(
                title: "Ключ итога",
                placeholder: "result",
                what: "Имя, под которым итог цикла уйдёт следующим узлам.",
                affects: "Подпись в результате. Пустое — имя по умолчанию.",
                node: ""
            ),
        ],
        .condition: [
            "path": WorkflowFieldHelpEntry(
                title: "Поле результата",
                placeholder: "status",
                what: "Имя поля ответа предыдущего узла, которое проверяется. Вложенные поля — через точку: result.status.",
                affects: "От него зависит, какая ветка сработает.",
                node: ""
            ),
            "op": WorkflowFieldHelpEntry(
                title: "Условие",
                placeholder: nil,
                what: "Как сравнивать поле: заполнено, равно, содержит, больше и так далее.",
                affects: "От оператора зависит, нужен ли блок «Значение» и какая ветка сработает.",
                node: ""
            ),
            "expected": WorkflowFieldHelpEntry(
                title: "Значение",
                placeholder: "done",
                what: "С чем сравнивать поле. Для «Больше» и «Меньше» вводите число, для остальных операторов — текст.",
                affects: "Показывается только у операторов, которым нужно значение.",
                node: ""
            ),
            "source": WorkflowFieldHelpEntry(
                title: "Источник",
                placeholder: "node_1",
                what: "Ключ узла, чей результат проверять, если это не предыдущий узел.",
                affects: "Пустое поле — берётся результат предыдущего узла.",
                node: ""
            ),
            "true_key": WorkflowFieldHelpEntry(
                title: "Ветка «да»",
                placeholder: "node_2",
                what: "Ключ узла, куда идти, если условие выполнено.",
                affects: "Пустое — идём по обычной связи графа.",
                node: ""
            ),
            "false_key": WorkflowFieldHelpEntry(
                title: "Ветка «нет»",
                placeholder: "node_3",
                what: "Ключ узла, куда идти, если условие не выполнено.",
                affects: "Пустое — ветка завершается.",
                node: ""
            ),
        ],
        .skill: [
            "skill_id": WorkflowFieldHelpEntry(
                title: "Навык",
                placeholder: "task-execute",
                what: "Идентификатор навыка: task-execute (работа по задаче) или task-review (проверка).",
                affects: "Определяет, что умеет узел и какие инструменты получит.",
                node: ""
            ),
            "prompt": WorkflowFieldHelpEntry(
                title: "Запрос навыку",
                placeholder: "Проверь задачу и верни отчёт",
                what: "Текст задания навыку. Можно ссылаться на результат предыдущих узлов.",
                affects: "Что именно навык сделает с входными данными.",
                node: ""
            ),
            "tool_preset": WorkflowFieldHelpEntry(
                title: "Набор инструментов",
                placeholder: "read_only",
                what: "Имя набора: read_only (только чтение) или edit_test (правки и тесты).",
                affects: "Ограничивает, какими инструментами пользуется навык. Пустое — набор по умолчанию.",
                node: ""
            ),
        ],
        .worker: [
            "skill_id": WorkflowFieldHelpEntry(
                title: "Навык",
                placeholder: "task-execute",
                what: "Идентификатор навыка, который выполняет работу: task-execute или task-review.",
                affects: "От него зависят доступные инструменты исполнителя.",
                node: ""
            ),
            "instruction": WorkflowFieldHelpEntry(
                title: "Инструкция",
                placeholder: "Разбей задачу на подзадачи",
                what: "Главное задание исполнителю: что именно сделать.",
                affects: "Запрос ниже дополняет её данными, но не заменяет.",
                node: ""
            ),
            "prompt": WorkflowFieldHelpEntry(
                title: "Запрос",
                placeholder: "Результат предыдущего узла",
                what: "Дополнительный текст к инструкции: контекст, данные, результат прошлого узла.",
                affects: "Что исполнитель увидит вместе с инструкцией.",
                node: ""
            ),
            "tool_preset": WorkflowFieldHelpEntry(
                title: "Набор инструментов",
                placeholder: "edit_test",
                what: "Имя набора: read_only (только чтение) или edit_test (правки и тесты).",
                affects: "Ограничивает, какими инструментами пользуется исполнитель. Пустое — набор по умолчанию.",
                node: ""
            ),
        ],
        .text: [
            "text": WorkflowFieldHelpEntry(
                title: "Текст",
                placeholder: "Итог: {{input}}",
                what: "Шаблон результата. Подстановки пишутся в двойных фигурных скобках: {{input}}, {{output}}.",
                affects: "Что уйдёт следующим узлам как текст.",
                node: ""
            ),
            "from_input": WorkflowFieldHelpEntry(
                title: "Входное поле",
                placeholder: "output",
                what: "Поле предыдущего узла, которое подставляется в шаблон.",
                affects: "Пустое — берётся весь вход.",
                node: ""
            ),
            "format": WorkflowFieldHelpEntry(
                title: "Формат результата",
                placeholder: "markdown",
                what: "Как оформить итог: plain, markdown или json.",
                affects: "От этого зависит, как следующие узлы разберут текст.",
                node: ""
            ),
        ],
        .attachment: [
            "paths": WorkflowFieldHelpEntry(
                title: "Пути к файлам",
                placeholder: "uploads/report.pdf uploads/photo.jpg",
                what: "Пути к файлам на сервере через пробел.",
                affects: "Эти файлы приложатся к входу следующих узлов.",
                node: ""
            ),
            "attachment_ids": WorkflowFieldHelpEntry(
                title: "ID вложений",
                placeholder: "att_123 att_456",
                what: "Идентификаторы уже загруженных вложений карточки через пробел.",
                affects: "Приложатся только эти вложения, если не включены все вложения задачи.",
                node: ""
            ),
            "include_task_attachments": WorkflowFieldHelpEntry(
                title: "Вложения задачи",
                placeholder: nil,
                what: "«Да» приложит все файлы карточки, «Нет» — только выбранные выше.",
                affects: "Может добавить к входу лишние файлы, если в карточке их много.",
                node: ""
            ),
        ],
        .merge: [
            "include": WorkflowFieldHelpEntry(
                title: "Ветки",
                placeholder: "node_2 node_3",
                what: "Ключи веток через пробел, которые нужно слить.",
                affects: "Пустое поле — сливаются все входящие ветки.",
                node: ""
            ),
            "mode": WorkflowFieldHelpEntry(
                title: "Режим слияния",
                placeholder: nil,
                what: "«Все ветки» ждёт завершения каждой, «Любая ветка» продолжает после первой завершившейся.",
                affects: "Как скоро узел продолжит работу и что попадёт дальше.",
                node: ""
            ),
        ],
    ]

    // MARK: Как работает узел

    /// Одна фраза на вид узла: её получает каждая подсказка этого вида,
    /// чтобы не повторять один и тот же текст в таблице.
    private static let nodeHow: [FactoryNodeKind: String] = [
        .trigger: "Триггер стоит в начале графа: получает событие и данные карточки и передаёт их первому рабочему узлу.",
        .context: "Узел собирает контекст карточки и прикладывает его к входу следующих узлов; сам работу не выполняет.",
        .script: "Узел выполняет команду на сервере и передаёт её вывод следующим узлам.",
        .skill: "Узел запускает навык агента: навык получает запрос и работает с инструментами из набора.",
        .worker: "Узел-исполнитель: агент или роль выполняет инструкцию и возвращает ответ с артефактами.",
        .condition: "Узел проверяет поле результата и пропускает дальше только совпавшую ветку.",
        .text: "Узел собирает текст из шаблона и входных данных и отдаёт его дальше.",
        .attachment: "Узел прикладывает файлы и вложения карточки к входу следующих узлов.",
        .wait: "Узел приостанавливает ветку на заданное время или до указанного момента.",
        .merge: "Узел ждёт параллельные ветки и сливает их в один вход.",
        .loop: "Узел повторяет скрипт, пока условие выполняется и не исчерпан лимит итераций.",
    ]
}

/// Кнопка «?» у поля: тап-зона 44×44, раскрывает пояснение на месте и
/// сворачивает обратно. Системный поповер всегда со стрелкой-хвостом, поэтому
/// безхвостый вариант здесь свой; раскрытие анимируется токеном движения.
struct WorkflowFieldHelpButton: View {
    let entry: WorkflowFieldHelpEntry
    @Binding var presented: Bool

    var body: some View {
        Button {
            withAnimation(TFMotion.standard) { presented.toggle() }
        } label: {
            Image(systemName: presented ? "questionmark.circle.fill" : "questionmark.circle")
                .tfTypeFont(size: TFIconSize.xs, weight: .semibold)
                .foregroundStyle(presented ? Color.tfText : Color.tfDim)
                .frame(width: TFHitTarget.min, height: TFHitTarget.min)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Пояснение к полю «\(entry.title)»")
        .accessibilityHint("Что вписать, на что влияет и как работает узел")
        .accessibilityAddTraits(presented ? .isSelected : [])
    }
}

/// Строка поля с подписью и «?»: общая для названия узла и выбора вида
/// в шторке узла, при добавлении и в редакторе схемы.
struct WorkflowLabeledField<Control: View>: View {
    let label: String
    let entry: WorkflowFieldHelpEntry?
    @ViewBuilder var control: () -> Control

    @State private var helpOpen = false

    var body: some View {
        VStack(alignment: .leading, spacing: TFSpacing.xs) {
            Text(label)
                .tfText(.meta)
                .foregroundStyle(Color.tfSub)
            HStack(spacing: TFSpacing.xs) {
                control()
                if let entry {
                    WorkflowFieldHelpButton(entry: entry, presented: $helpOpen)
                }
            }
            if helpOpen, let entry {
                WorkflowFieldHelpContent(entry: entry)
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
    }
}

/// «?» отдельным блоком там, где нет общей строки поля: пояснение
/// раскрывается под кнопкой с тем же переходом, что и у строки поля.
struct WorkflowFieldHelpDisclosure: View {
    let entry: WorkflowFieldHelpEntry
    @State private var presented = false

    var body: some View {
        VStack(alignment: .leading, spacing: TFSpacing.xs) {
            WorkflowFieldHelpButton(entry: entry, presented: $presented)
            if presented {
                WorkflowFieldHelpContent(entry: entry)
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
    }
}

/// Якорь раскрытого пояснения для внешней прокрутки: форма читает
/// последнее раскрытое пояснение и прокручивает к нему, чтобы ответ не
/// появлялся за нижним краем.
struct WorkflowHelpRevealPreferenceKey: PreferenceKey {
    static var defaultValue: String? { nil }
    static func reduce(value: inout String?, nextValue: () -> String?) {
        if let next = nextValue() { value = next }
    }
}

/// Содержимое пояснения: пример, что вписать, на что влияет, как работает узел.
struct WorkflowFieldHelpContent: View {
    let entry: WorkflowFieldHelpEntry

    var body: some View {
        VStack(alignment: .leading, spacing: TFSpacing.md) {
            Text(entry.title)
                .tfText(.meta)
                .foregroundStyle(Color.tfText)
                .fixedSize(horizontal: false, vertical: true)
            if let placeholder = entry.placeholder {
                example(placeholder)
            }
            block("Что вписать", text: entry.what)
            block("На что влияет", text: entry.affects)
            if !entry.node.isEmpty {
                block("Как работает узел", text: entry.node)
            }
        }
        .padding(TFSpacing.md)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.tfCard2, in: RoundedRectangle(cornerRadius: TFRadius.md, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: TFRadius.md, style: .continuous)
                .strokeBorder(Color.tfStroke, lineWidth: 1)
        }
        .accessibilityIdentifier("workflow.fieldhelp.inline")
        .id(entry.revealID)
        .preference(key: WorkflowHelpRevealPreferenceKey.self, value: entry.revealID)
    }

    private func example(_ placeholder: String) -> some View {
        VStack(alignment: .leading, spacing: TFSpacing.xs) {
            Text("Пример")
                .tfText(.meta)
                .foregroundStyle(Color.tfSub)
                .accessibilityAddTraits(.isHeader)
            Text(placeholder)
                .tfText(.input)
                .monospaced()
                .foregroundStyle(Color.tfText)
                .padding(TFSpacing.sm)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.tfFieldDark, in: RoundedRectangle(cornerRadius: TFRadius.md, style: .continuous))
                .textSelection(.enabled)
        }
        .accessibilityElement(children: .combine)
    }

    private func block(_ title: String, text: String) -> some View {
        VStack(alignment: .leading, spacing: TFSpacing.xs) {
            Text(title)
                .tfText(.meta)
                .foregroundStyle(Color.tfSub)
                .accessibilityAddTraits(.isHeader)
            Text(text)
                .tfText(.body)
                .foregroundStyle(Color.tfText)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
        }
        .accessibilityElement(children: .combine)
    }
}
