import Foundation
import NewChatCore

/// Ключ widget-блока в сообщении v1 — тот же счёт, каким его ведёт сервер
/// (`server/src/lib/chatChecklist.ts:69-94`): номер блока-забора ```widget по
/// порядку в тексте, а не по порядку отрисованных строк.
///
/// Считать по блокам, а не по строкам ленты, обязательно: виджет вне белого
/// списка строки не даёт (`ChatMessageV1RenderBridge`), но занимает номер у
/// сервера. Если бы считали нарисованные, отметка после такого виджета ушла бы
/// соседнему пункту.
///
/// Сам ключ решает существующий `ChecklistKey.widget(_:position:)`: `id`/`key`/
/// `widget_id` из JSON виджета, и только когда их нет — этот номер строкой.
/// Ровно тот же порядок выбора у сервера, поэтому здесь он не повторяется.
enum ChatV1ChecklistKey {
    /// Номер виджета в сообщении — число виджетов перед `index`.
    static func widgetKey(in blocks: [MessageBlockV1], at index: Int) -> String? {
        guard blocks.indices.contains(index), isWidget(blocks[index].kind) else { return nil }
        return String(blocks[..<index].reduce(0) { isWidget($1.kind) ? $0 + 1 : $0 })
    }

    /// То же по `block_id` — так строку ленты связывают с её блоком.
    static func widgetKey(in blocks: [MessageBlockV1], blockID: String) -> String? {
        guard let index = blocks.firstIndex(where: { $0.blockID == blockID }) else { return nil }
        return widgetKey(in: blocks, at: index)
    }

    private static func isWidget(_ kind: MessageBlockKindV1) -> Bool {
        if case .widget = kind { return true }
        return false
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
