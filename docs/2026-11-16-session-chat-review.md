# Ревью чата новой сессии — 16.11.2026

Статус: ревью завершено, исправления не выполнялись. Основание: владелец уточнил
«В новой сессии», затем «Review / Ревью кода». Проверен текущий main `a333b37a`;
файлы `Sources/Features/Sessions/` на момент проверки без локальных изменений.
Комната роли, задачи и порядок делегирования вне границы ревью.

## Результат

Три воспроизводимых дефекта в пути новой сессии. Они объясняют классы жалоб
«не вижу, что отвечает» и «текст пропадает». Связь с конкретным последним
случаем на телефоне не установлена: время/идентификатор случая не предоставлены.
Это ревью кода и логики, не визуальная приёмка и не проверка живой модели.

### 1. P1 — после возврата из дочерней сессии сокет остаётся отключённым

Места: `Sources/Features/Sessions/OwnerSessionScreen.swift:313`,
`Sources/Features/Sessions/Engine/SessionViewModel.swift:456`, `:468`.

Экран отключает realtime в `onDisappear`, в частности при переходе в дочернюю
сессию через `navigationDestination`. Родительская модель хранится в `@State`.
При возвращении повторный `open` загружает снимок, но `hasStarted` уже true,
поэтому `realtime.connect` больше не вызывается. `disconnect` этот флаг не сбрасывает.
REST-отправка при этом остаётся доступной: сообщение можно отправить, а живой
ответ и признаки работы по сокету не поступают.

Воспроизведение: извлечены без изменения тела настоящие методы `open` и
`disconnect`, выполнены в Swift на Mac с минимальными API/realtime-фикстурами:
`open(parent)` → `disconnect()` → `open(parent)`.
Результат: `connected=false`, `connect calls=1`; ожидается восстановленная связь.
Сам переход SwiftUI на устройстве не выполнялся.

Исправлять жизненный цикл подключения отдельно от одноразовой инициализации.
Проверить повторный вход и возврат из дочерней сессии; восстановить пропущенные
события, а не только открыть новый сокет.

### 2. P1 — при следующем ответе исчезает предыдущий сохранённый ответ

Место: `Sources/Features/Sessions/Engine/SessionViewModel.swift:122-130`.

`displayRows` при наличии любого живого хода обрезает историю после последнего
пользователя именно в снимке. Новый вопрос приходит событиями и находится в
`liveFeedRows`, а снимок ещё заканчивается предыдущим ответом. Начинается новый
живой ответ — обрезка удаляет предыдущий ответ, хотя он относится к другому ходу.
На экране остаются два вопроса и новый живой ответ. Содержимое сервера не удаляется.

Воспроизведение настоящего getter `displayRows` на Swift-фикстурах:
- `feedRows = [user(u1), reply(a1)]`;
- `liveFeedRows = [user(u2)]`;
- `liveTurnPresent = true` для ответа на u2;
- `pendingOutgoing = nil`.

Результат: в `displayRows` нет a1 (`previous saved answer visible=false`).
Сценарий достижим: `send` не обновляет снимок, новое сообщение приходит событиями,
а обновление снимка назначается на завершение хода.

Убирать дубли только по принадлежности к конкретному живому ходу/сообщениям.
Не обрезать всю историю по последнему пользователю устаревшего снимка.

### 3. P1 — хвост ранней текстовой части не восстанавливается на message_end

Клиент: `Sources/Features/Sessions/SessionLiveTurn.swift:213-266`.
Сервер на .110: `server/src/runtime/ownerSessionEvents.ts:238-244`, `:267-278`.

Сервер выдаёт подготовленный накопленный текст примерно раз в 300 мс; промежуточные
дельты без `text` клиент намеренно не дописывает. Это согласуется с тонким клиентом.
Но при `message_end` сервер готовит полный текст только последней текстовой части
сообщения; клиент восстанавливает только её. Если у сообщения несколько текстовых
частей, хвост ранней части остаётся обрезанным. В `payload.message.content` полный
исходный текст есть, но отдельная серверная разметка для каждой завершённой части
в этом контракте отсутствует.

Два XCTest на настоящем `SessionLiveTurn` дали RED:
1. Показано «Первая», затем пришла дельта « часть полностью» без подготовленного
   текста; начинается вторая часть; `message_end` содержит обе целиком.
   Фактически: `[«Первая», «Вторая часть полностью»]`.
   Ожидалось: `[«Первая часть полностью», «Вторая часть полностью»]`.
2. При пропуске подготовленной порции первой части (например, при неполном replay)
   финальное событие с двумя частями оставляет только вторую. В тесте моделируется
   вход такого окна; сам сетевой обрыв не воспроизводился.

`installSnapshot` (`SessionViewModel.swift:899-907`) сохраняет уже показанный ход,
если `liveTurnHasGaps` не установлен. Обычное ограничение частоты разметки не
устанавливает этот флаг. Поэтому последующий снимок сам по себе дефект не исправляет.

Исправлять контракт окончания сообщения: сервер досылает все завершённые части с
их идентификаторами и готовыми блоками; клиент обновляет соответствующие пункты,
сохраняя порядок. Не вводить разбор ответа на телефоне и не склеивать всё в конец.

## Проверки и ограничения

- `python3 Tools/test_session_live_turn.py`: 31 XCTest PASS на текущем коде.
- Два дополнительных временных XCTest: 2/2 FAIL на текущем коде, сборка успешна.
  Стенд тот же, исходники настоящие; заменён только входной файл тестов в памяти.
- Методы жизненного цикла и getter ленты извлечены из текущего исходника;
  API, realtime и строки ленты — минимальные фикстуры. Оба дефекта воспроизведены.
- Полные тестовые прогоны, Xcode build, симулятор, UI-тесты, установка и перезапуск
  сервера не выполнялись. Исходники приложения и сервера не изменялись.
- Прохождение штатных тестов не покрывает обнаруженные сценарии.

## Порядок исправления после ревью

1. Восстановление соединения при повторном появлении экрана.
2. Стабильность уже сохранённой истории при следующем ответе.
3. Полнота всех частей сообщения на границе server → SessionLiveTurn.

Для каждого — отдельный целевой RED → GREEN. После логики остаётся проверка
владельцем на телефоне; она не заменяется результатами этого ревью.

## Временный XCTest для проверки полноты частей

Для воспроизведения сохранить следующий блок в `/tmp/taskflow-session-review-tests.swift`.
Запустить существующий стенд, заменив только источник тестов в памяти:

```python
from pathlib import Path
runner = Path('Tools/test_session_live_turn.py').resolve()
code = runner.read_text().replace(
    'source_text(str(tests.relative_to(root)))',
    'Path("/tmp/taskflow-session-review-tests.swift").read_text()'
)
exec(compile(code, str(runner), 'exec'),
     {'__name__': '__main__', '__file__': str(runner)})
```

```swift
import XCTest
final class SessionLiveTurnTests: XCTestCase {
    private func object(_ v: [String: SessionJSON]) -> SessionJSON { .object(v) }
    private func texts(_ turn: SessionLiveTurn) -> [String] {
        turn.items.compactMap { if case .text(let text) = $0 { return text }; return nil }
    }
    @objc func testMessageEndRestoresEveryTextPart() {
        var turn = SessionLiveTurn()
        turn.apply(type: "agent_start", payload: [:], sessionID: "review")
        turn.apply(type: "assistant_text_delta", payload: ["delta": .string("Первая"), "text": .string("Первая"), "contentIndex": .number(0)], sessionID: "review")
        // Throttled delta: no prepared full text until the next 300 ms window.
        turn.apply(type: "assistant_text_delta", payload: ["delta": .string(" часть полностью"), "contentIndex": .number(0)], sessionID: "review")
        turn.apply(type: "assistant_text_delta", payload: ["delta": .string("Вторая"), "text": .string("Вторая"), "contentIndex": .number(2)], sessionID: "review")
        turn.apply(type: "message_end", payload: [
            "text": .string("Вторая часть полностью"),
            "message": object(["role": .string("assistant"), "content": .array([
                object(["type": .string("text"), "text": .string("Первая часть полностью")]),
                object(["type": .string("thinking"), "thinking": .string("Мысль")]),
                object(["type": .string("text"), "text": .string("Вторая часть полностью")])
            ])])
        ], sessionID: "review")
        XCTAssertEqual(texts(turn), ["Первая часть полностью", "Вторая часть полностью"])
    }
    @objc func testWholeEarlierPartIsNotLostWhenAllItsDeltasAreThrottled() {
        var turn = SessionLiveTurn()
        turn.apply(type: "agent_start", payload: [:], sessionID: "review")
        turn.apply(type: "assistant_text_delta", payload: ["delta": .string("Первая часть"), "contentIndex": .number(0)], sessionID: "review")
        turn.apply(type: "assistant_text_delta", payload: ["delta": .string("Вторая часть"), "text": .string("Вторая часть"), "contentIndex": .number(2)], sessionID: "review")
        turn.apply(type: "message_end", payload: ["text": .string("Вторая часть"), "message": object([
            "role": .string("assistant"), "content": .array([
                object(["type": .string("text"), "text": .string("Первая часть")]),
                object(["type": .string("thinking"), "thinking": .string("Мысль")]),
                object(["type": .string("text"), "text": .string("Вторая часть")])
            ])])], sessionID: "review")
        XCTAssertEqual(texts(turn), ["Первая часть", "Вторая часть"])
    }
}

```

## Итог исправлений и фактическая доставка

После ревью владелец поручил исправления трём Pi-исполнителям
(`opencode-go/deepseek-v4.1-flash`), затем выполнена авторская проверка Codex.

- iOS main: `9cf49180627a4a7820e5cc962147838a39ceb383`, опубликован в origin и
  зеркале github. Коммит `18252f20` восстанавливает каждую часть сообщения,
  `9cf49180` возвращает соединение и сохраняет историю.
- Серверный main: `15b991b1e362abad8ba89d9ea929af7547730afe`, опубликован в
  GitHub. Совместимое расширение `message_end.text_parts`.
- Клиент: 39/39 `SessionLiveTurnTests` и 11/11 `SessionConnectionHistoryTests`.
  Сервер: 33/33 `ownerSessionEvents.test.ts` с `--maxWorkers=4` (прогон Pi,
  diff проверен родителем). Целевые RED подтверждены до исправлений.
- Авторская проверка поймала ещё два регресса: финал второго сообщения без
  отображаемых дельт заменял первое; после обновления снимка ответ мог
  дублироваться из истории и сохранённого живого хода. Для обоих получен
  RED → GREEN. См. отдельные отчёты `2026-11-16-session-message-parts.md` и
  `2026-11-16-session-connection-history.md`.
- Swift parse и сторож дизайн-системы чисто. `xcodegen generate` выполнен для
  добавленного host-теста; Xcode build/симулятор/UI-тесты не выполнялись.

**Выкладка сервера заблокирована внешним состоянием.** Пока Pi выполнял задачи,
основное дерево .110 было переключено другим участником с main на
`roles/executors-batch` (`86acb700`) и содержит чужие незакоммиченные серверные
изменения. Штатный `server/scripts/deploy-when-idle.py` явно пропускает дерево
не на main, а затем проверяет чистоту server/. Переключать/очищать дерево или
выкладывать чужое вместе со своим нельзя.

Поэтому серверный коммит опубликован через временный worktree существующего
main. После публикации удалён только этот свой чистый worktree; из основного
дерева сняты только наши опубликованные изменения, чужая работа сохранена.
Ветки не создавались, чужая ветка не переключалась. Во время git fetch/commit
автоматический git gc сообщил Permission denied на чужих role refs; это не
помешало коммиту и push. Права и настройки Git не менялись.

Проверенный маркер выкладки: `423f809cdd2f0f48e7e6defcff44318c4b8638bc`.
`taskflow-server` active, `/api/health` вернул `ok:true`. Это здоровье старой
выкладки, **не** подтверждение доставки `15b991b1`. Сборка, backup и restart
не начинались, поскольку исходное условие штатной доставки не выполнено.
После завершения чужой работы необходим обычный цикл main → свободная очередь
→ backup БД → сборка/выкладка → health и затронутый API.

**На iPhone не установлено.** Отдельного поручения на установку не было;
видимый эффект и визуальная приёмка остаются непроверенными.
