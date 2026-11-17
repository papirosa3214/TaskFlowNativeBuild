import Foundation
import NewChatCore

/// Ключ widget-блока в сообщении v1 — тот же счёт, каким его ведёт сервер
/// (`server/src/lib/chatChecklist.ts:51-75`): 0-based номер блока-забора
/// ```widget по тексту сообщения, а не по числу отрисованных строк.
///
/// Считать его на телефоне не нужно: сервер кладёт номер в блок
/// (`widget_index`), и строка ленты берёт готовый номер своего блока
/// (`LOCK-CHATV1-SERVER-WIDGET-KEY-20261117`). Счёт по восстановленному тексту
/// остаётся запасом для блока без номера — старые тела и фикстуры.
///
/// Запас устроен так. Сервер идёт по оградам текста
/// (`checklistWidgetsOf`): битый JSON занимает номер, ограда без `type`
/// занимает номер, композит старого формата занимает столько номеров, сколько
/// у него частей. Блок v1 — уже проекция этого текста
/// (`server/src/lib/chatV1/markdownSegmentsV1.ts`): валидные ограды стали
/// widget-блоками, а битые и старые остались текстом. Поэтому текст собирается
/// обратно из блоков (`messageText(of:)`) и счёт идёт по нему — ровно так же,
/// как его считает сервер. Иначе сдвиг нумерации молча ставил бы галочку
/// чужому пункту.
///
/// Номер не зависит от дописывания в конец ответа: он считается от начала
/// текста, поэтому появление новых оград позже уже выданный номер не меняет.
/// Ключ живого ответа поэтому устойчив.
///
/// Сам ключ выбирает общее правило `ChecklistKeyRule`: `id`/`key`/`widget_id`
/// из JSON виджета (обрезанные до 80, с учётом пустого `id`), и только когда
/// их нет — этот номер строкой. Тот же порядок у сервера.
enum ChatV1ChecklistKey {
    /// Ограда ```widget — как у сервера в `chatChecklist.ts`
    /// (`/```widget[^\n]*\n([\s\S]*?)(?:```|$)/g`): закрытие либо ```, либо
    /// конец текста. В `roleFormat.ts:53` закрытие требует `\n` перед ```;
    /// ключи считает `chatChecklist.ts`, поэтому взят его вид.
    private static let fence = try? NSRegularExpression(
        pattern: "```widget[^\\n]*\\n([\\s\\S]*?)(?:```|$)"
    )

    /// Ключ виджета по серверному правилу.
    ///
    /// - Parameters:
    ///   - text: сырой markdown сообщения — тот же, из которого сервер собрал
    ///     блоки; `checklistWidgetsOf` считает номера по нему.
    ///   - widgetOrdinal: который по счёту widget-блок сообщения нужен (0 —
    ///     первый). Это порядок блоков, а не номер ограды: номер вернётся
    ///     ключом.
    static func widgetKey(inText text: String, widgetOrdinal: Int) -> String? {
        guard widgetOrdinal >= 0, let fence else { return nil }
        var position = 0
        var ordinal = 0
        for match in fence.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
            guard let range = Range(match.range(at: 1), in: text) else {
                position += 1
                continue
            }
            let body = String(text[range]).trimmingCharacters(in: .whitespacesAndNewlines)
            guard let parsed = try? NewChatCore.JSONValue.parse(body) else {
                position += 1  // битый JSON у сервера тоже занимает номер
                continue
            }
            // Ограда стала widget-блоком ровно тогда же, когда и у сервера:
            // JSON разобрался, это объект и `type` в нём непустой.
            let type = parsed["type"]?.stringValue ?? ""
            if !type.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                if ordinal == widgetOrdinal {
                    return ChecklistKeyRule.widget(
                        { field(parsed[$0]) },
                        position: String(position)
                    )
                }
                ordinal += 1
            }
            position += positions(of: parsed)
        }
        return nil
    }

    /// То же по `block_id` — так строку ленты связывают с её блоком.
    ///
    /// Номер сервера основной: он уже посчитан по оградам исходного текста и
    /// сохранён в блоке, поэтому ничего не пересчитывается. Счёт по
    /// восстановленному тексту — только когда номера в блоке нет.
    static func widgetKey(in message: ChatMessageV1, blockID: String) -> String? {
        var ordinal = 0
        for block in message.blocks {
            guard case let .widget(widget) = block.kind else { continue }
            if block.blockID == blockID {
                if let index = widget.widgetIndex {
                    return ChecklistKeyRule.widget(
                        { field(widget.props[$0]) },
                        position: String(index)
                    )
                }
                return widgetKey(inText: messageText(of: message), widgetOrdinal: ordinal)
            }
            ordinal += 1
        }
        return nil
    }

    /// Текст сообщения для счёта: текстовые блоки как есть, виджет и html —
    /// снова оградой (сервер их из текста вырезал, а номера считает по
    /// тексту). Прочие виды блоков оград не несут.
    static func messageText(of message: ChatMessageV1) -> String {
        var parts: [String] = []
        for block in message.blocks {
            switch block.kind {
            case let .text(_, content):
                parts.append(content)
            case let .widget(widget):
                // `MessageV1JSONPayload` не пропускает на провод не конечные
                // числа, поэтому `jsonText` у настоящего виджета не пуст.
                parts.append("```widget\n\(widget.props.jsonText ?? "")\n```")
            case let .html(page):
                parts.append("```html\n\(page.html)\n```")
            case .table, .interactive, .attachment, .step, .thinking, .unknown:
                break
            }
        }
        return parts.joined(separator: "\n")
    }

    /// Поле ключа из дерева v1: `null` и отсутствие — «поля нет» (у сервера
    /// тогда `short(undefined)` = `""`), пустая строка — поле есть.
    private static func field(_ value: NewChatCore.JSONValue?) -> String? {
        guard let value, !value.isNull else { return nil }
        if let text = value.stringValue { return text }
        if let number = value.doubleValue { return ChecklistKeyRule.numberText(number) }
        return nil
    }

    /// Сколько номеров занимает ограда. Сервер разворачивает старый формат
    /// «Помощника» по секциям (`server/src/lib/widgetNormalize.ts`,
    /// `canonicalizeWidget`), и каждая часть занимает свой номер.
    ///
    /// Ограничение: незнакомый непустой `type` вместе со старыми секциями
    /// сервер развернул бы по секциям, клиент считает такую ограду одним
    /// номером — такого текста в базе нет, `roleFormat` нормализует ограды
    /// перед сохранением.
    private static func positions(of parsed: NewChatCore.JSONValue) -> Int {
        guard case let .object(object) = parsed else { return 1 }
        if let type = object["type"]?.stringValue,
           !type.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return 1
        }
        var count = 0
        if object["metrics"]?.arrayValue != nil { count += 1 }
        if object["chart"]?.objectValue != nil { count += 1 }
        if let checklists = object["checklists"]?.arrayValue {
            count += checklists.filter { $0.objectValue != nil }.count
        }
        return max(count, 1)
    }
}

/// Отметки чек-листов ленты v1: что знает история, что уже нажато и что
/// сейчас в пути.
///
/// Одно место на экран: строка ленты получает от него готовый
/// `ChecklistSyncContext` (семя + отправка). Своего разбора виджета и своего
/// вида здесь нет — рисует по-прежнему `ChatWidgetView`.
///
/// Почему не только `seed` из строки истории:
///
/// * **Оптимистичная отметка.** Пункт показывается нажатым сразу, до ответа
///   сервера (`overlay`), иначе нажатие выглядело бы потерянным.
/// * **Перечитывание истории не откатывает.** Пришедшая позже страница несёт
///   состояние, прочитанное ДО отправки; `overlay` важнее истории, пока сервер
///   не подтвердил отметку. Подтверждение снимает запись, когда совпадает.
/// * **Двойное нажатие не шлёт второй запрос.** Пока запрос по пункту в пути,
///   второй вызов отдаёт текущее состояние и на сервер не уходит
///   (`ChecklistMessageSync` сам такой защиты не имеет).
/// * **Отказ не выдаётся за «нет связи».** Своих текстов у отказа нет:
///   `ChecklistMessageSync.reason(for:)` уже различает 404 («сообщение или чат
///   не найдены» — ответ ещё не сохранён на сервере) и прочие ошибки, и рисует
///   отказ под виджетом. Здесь ошибка только пробрасывается.
@MainActor
final class ChatV1ChecklistStore {
    /// Состояние из строк истории: что сервер сказал в последней прочитанной
    /// странице. Ключ — `message_id`.
    private var history: [String: [ChecklistItemState]] = [:]
    /// Отметки, поставленные на этом экране, но ещё не подтверждённые
    /// пришедшей следом историей: `message_id` → слот пункта → состояние.
    private var overlay: [String: [String: ChecklistItemState]] = [:]
    /// Пункты, по которым запрос уже в пути: `message_id` и слот.
    private var inFlight: Set<String> = []

    private static let separator = "\u{1F}"

    /// Новая страница истории. Подтверждённые ею отметки из `overlay`
    /// снимаются, неподтверждённые остаются — иначе перечитывание откатило бы
    /// только что поставленную отметку.
    func applyHistory(messageID: String, states: [ChecklistItemState]) {
        history[messageID] = states
        guard var marks = overlay[messageID] else { return }
        let known = Dictionary(uniqueKeysWithValues: states.map {
            (Self.slot($0.widgetKey, $0.itemKey), $0.done)
        })
        for (slot, mark) in marks where known[slot] == mark.done {
            marks[slot] = nil
        }
        overlay[messageID] = marks.isEmpty ? nil : marks
    }

    /// Что рисовать: история с наложенными отметками этого экрана.
    func seed(for messageID: String) -> [ChecklistItemState] {
        let base = history[messageID] ?? []
        guard let marks = overlay[messageID], !marks.isEmpty else { return base }
        var merged: [ChecklistItemState] = base.map { state in
            guard let mark = marks[Self.slot(state.widgetKey, state.itemKey)], mark.done != state.done else {
                return state
            }
            return ChecklistItemState(widgetKey: mark.widgetKey, itemKey: mark.itemKey, done: mark.done)
        }
        // Пункт, которого в истории ещё нет (виджет пришёл живым потоком, а
        // строки на сервере пока нет): его отметка тоже должна быть видна.
        let known = Set(base.map { Self.slot($0.widgetKey, $0.itemKey) })
        merged.append(contentsOf: marks.filter { !known.contains($0.key) }.map(\.value))
        return merged
    }

    /// Контекст отметок одной строки: семя из истории и отправка через сервер.
    /// `send` — существующий вызов `APIClient.setRoleChatChecklistItem`.
    func context(
        chatID: String,
        messageID: String,
        send: @escaping @Sendable (ChecklistItemState) async throws -> [ChecklistItemState]
    ) -> ChecklistSyncContext {
        let seed = seed(for: messageID)
        return ChecklistSyncContext(chatID: chatID, messageID: messageID, seed: seed) { item in
            try await self.mark(messageID: messageID, item: item, send: send)
        }
    }

    /// Отметка пункта: оптимистично в ленту, затем на сервер.
    ///
    /// Возвращает состояние, которым сервер ответил (или, для второго нажатия
    /// по тому же пункту, — уже известное), поэтому виджет рисует ответ, а не
    /// свою догадку. Ошибка пробрасывается как есть: текст отказа и возврат
    /// пункта в прежнее состояние делает `ChecklistMessageSync`.
    @discardableResult
    func mark(
        messageID: String,
        item: ChecklistItemState,
        send: (ChecklistItemState) async throws -> [ChecklistItemState]
    ) async throws -> [ChecklistItemState] {
        let slot = Self.slot(item.widgetKey, item.itemKey)
        let key = messageID + Self.separator + slot
        guard !inFlight.contains(key) else {
            // Второе нажатие по тому же пункту, пока первый запрос в пути:
            // второго запроса нет, отдаём то, что уже показываем.
            return seed(for: messageID)
        }
        inFlight.insert(key)
        defer { inFlight.remove(key) }
        setOverlay(messageID, [slot: item])
        do {
            let states = try await send(item)
            applyServerState(messageID, states)
            return states
        } catch {
            // Отметки не случилось: показываем то, что знаем без неё.
            var marks = overlay[messageID] ?? [:]
            marks[slot] = nil
            overlay[messageID] = marks.isEmpty ? nil : marks
            throw error
        }
    }

    /// Ответ сервера несёт состояние всего сообщения — оно важнее и истории,
    /// и оптимистичной догадки. Снимается, когда история его подтвердит.
    private func applyServerState(_ messageID: String, _ states: [ChecklistItemState]) {
        guard !states.isEmpty else { return }
        overlay[messageID] = Dictionary(uniqueKeysWithValues: states.map {
            (Self.slot($0.widgetKey, $0.itemKey), $0)
        })
    }

    private func setOverlay(_ messageID: String, _ marks: [String: ChecklistItemState]) {
        var current = overlay[messageID] ?? [:]
        current.merge(marks) { _, new in new }
        overlay[messageID] = current
    }

    private static func slot(_ widgetKey: String, _ itemKey: String) -> String {
        widgetKey + separator + itemKey
    }
}
