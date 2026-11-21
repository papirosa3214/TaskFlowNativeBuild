# План: живые размышления в чате v1 отдельным блоком

Спецификация: `docs/superpowers/specs/2026-11-21-v1-thinking-block-design.md`.
Поведение берётся из старого хода `chatLiveTurn.ts`: `thinking_start` открывает
элемент, `thinking_delta` наращивает текст, `thinking_end` закрывает, перевод
потом заменяет текст. Ничего нового на телефоне не рисуем: блок `thinking`,
`MessageBlockAppendingV1`, `ChatV1ActivityBlockView` и старые строки уже есть.

## Затронутые файлы

Сервер (`.110`, `/home/maksim/Проекты/New-Todoist/server`):

- `src/lib/chatV1/blockTypes.ts`
- `src/lib/chatV1/validateMessage.ts`
- `src/lib/chatV1/TextMessageStreamV1.ts`
- `src/runtime/chatV1Live.ts`
- `src/runtime/chatLiveTurn.ts`
- `test/chatV1.thinkingBlock.test.ts` (новый)
- `test/chatV1.liveThinking.test.ts` (новый)
- `AGENT-WORK-SCOPES/2026-11.md`, `docs/2026-11-21-v1-thinking-block.md`

Телефон (`/Users/max/Проекты/TaskFlowNativeBuild`):

- `ARCHITECTURE-v1.md` — строка о живом блоке `thinking` в контракте
- `docs/superpowers/specs/...`, `docs/superpowers/plans/...` (уже созданы)
- `AGENT-WORK-SCOPES/2026-11.md`, `docs/2026-11-21-v1-thinking-block.md`
- Продуктовый Swift-код не меняется: блок уже декодируется и рисуется.

## Шаг 1. Контракт и поток (RED → GREEN)

1. В `blockTypes.ts` добавить `ThinkingBlockV1`:
   `{ block_id, type: "thinking", revision, status, content: string, collapsed: boolean }`;
   включить его в `BlockV1`. `collapsed` всегда `false` в живом блоке:
   тогда текст виден сразу, а не только после раскрытия.
2. В `validateMessage.ts` добавить `checkThinkingBlock` (content — строка,
   collapsed — булево; пустой content допустим) и ветки в `checkBlocks` и
   `buildMessage`, по образцу `checkStepBlock`.
3. В `TextMessageStreamV1` добавить публичные методы:
   - `startThinking(blockId): MessageEventV1[]` — `block.start`, streaming,
     revision 1, content ""; повтор того же id — пустой массив;
   - `appendThinking(blockId, delta): MessageEventV1[]` — `block.delta` с
     `append_text`, без `text_blocks`/`text_tail`; revision+1; только для
     streaming-блока `thinking`;
   - `completeThinking(blockId, finalContent?): MessageEventV1[]` —
     `block.complete` с revision+1 и полным текстом (по умолчанию накопленным);
   - `replaceThinking(blockId, content): MessageEventV1[]` — `block.complete`
     с revision+1 даже для уже закрытого блока: так перевод заменяет текст,
     а reducer телефона по `revision >` принимает замену.
4. Новый `test/chatV1.thinkingBlock.test.ts`: сначала RED на отсутствующие
   методы, затем GREEN — последовательность `block.start → block.delta →
   block.complete`, ревизии, замена текстом перевода, отказ дописывать в
   закрытый block и в text-блок.
5. Прогнать только этот файл:
   `cd server && npx vitest run test/chatV1.thinkingBlock.test.ts --maxWorkers=4`.
6. Отдельный коммит только файлов контракта/потока и теста.

## Шаг 2. Провод хода (RED → GREEN)

1. В `ChatV1LivePublisher` добавить `startThinking`, `appendThinking`,
   `completeThinking`, `replaceThinking` с guard'ами по `terminal`, дублям
   start/complete; метод `emit` уже рассылает конверт. Состояние текста
   хранится в `LiveTurn`, а не здесь.
2. В `LiveTurn`:
   - карта `v1Thinking: Map<itemId, { blockId, sent }>`;
   - `startThinking()` после создания элемента открывает v1-блок с `item.id`;
   - `endThinking()` закрывает v1-блок очищенным текстом;
   - `thinking_delta`: нарастить `item.text`, посчитать `safe = redactSecrets(item.text)`,
     если `safe` начинается с уже отправленного — отослать только хвост через
     `appendThinking`; иначе закрыть текущий блок полным текстом и открыть
     новый с id `item.id + "-r" + n`, сразу дописав полный `safe`;
   - `translateThinking().then` после замены `item.text` на русский вызывает
     `replaceThinking(blockId, redactSecrets(ru))`; сбой перевода ничего не шлёт;
   - лимит `THINKING_TEXT_MAX` и старые `chats:live*` не меняются.
3. Новый `test/chatV1.liveThinking.test.ts` по образцу `liveStep`: мок `ws`,
   настоящие `LiveTurn` и publisher; проверить, что `block.start` типа thinking
   приходит до `thinking_end`, дельта содержит очищенный текст без секрета,
   `thinking_end` закрывает тот же блок, а после мока перевода приходит
   `block.complete` с увеличенной ревизией и русским текстом.
4. Прогнать только этот файл с `--maxWorkers=4`. Существующий
   `chatV1.liveStep.test.ts` не перезапускать.
5. Отдельный коммит только файлов провода и нового теста.

## Шаг 3. Телефон и публикация

1. В `ARCHITECTURE-v1.md` одной строкой зафиксировать: v1 получает живой блок
   `thinking` дельтами, рендер — существующий `ChatV1ActivityBlockView`,
   новых видов нет. diff `--check`.
2. Никаких новых Swift-тестов: декодирование и reducer `thinking` уже
   покрыты `NewChatCoreTests`; симулятор, сборка и установка — только по слову.
3. Обновить реестры работ обоих репозиториев (IN_PROGRESS → REVIEW),
   отчёты `docs/2026-11-21-v1-thinking-block.md`, список дел в Obsidian.
4. Отдельные коммиты только своих файлов; push: сервер → `github main`,
   iOS → `origin main` (зеркало `github` на маке не обновлять — его нет).
5. В отчёте: SHA обоих main, что проверено точечно, что осталось на приёмку
   (выкладка сервера и вид на телефоне).

## Что не делаем

- Не меняем подписи шагов `mcpToolTitle`, не показываем сырые toolName.
- Не добавляем ярлыки скиллов/памяти в живой ход.
- Не трогаем старую комнату роли и поток сессий.
- Не запускаем полные тесты, общий typecheck, симулятор, UI-тесты, установку.
