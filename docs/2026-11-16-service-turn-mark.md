# Метка служебного ответа в чате (16.11.2026)

Владелец 16.11.2026: «только метка служебных».

## Что было

Сторожа рантайма (`StatusRhythmGuard`, `MemoryConsultationGuard`, `ThrashGuard`, `PlanHintGuard`) вмешиваются в ход через `session.steer(text)`. Для модели это обычное входящее сообщение, поэтому поднимается отдельный прогон и рождается ответ. В ленте такой ответ неотличим от реплики роли — видно «как будто владелец заговорил», хотя владелец ничего не писал.

## Что сделано

Сервер (`New-Todoist`, коммит `ee2aee0e`):

- миграция `224_chat_message_service_turn` — колонка `chat_messages.service_turn`;
- `server/src/runtime/PiRuntimeAdapter.ts` — `serviceNudge` ставится, когда `session.steer` зовёт сторож или подсказка плана, и сбрасывается на `tool_execution_start`: если после подсказки роль начала работу, ответ уже не служебный;
- `StartChatRunResult.serviceTurn` — признак доезжает до маршрута;
- `server/src/routes/chats.ts` — метка `'watchdog'` пишется в `service_turn` при сохранении ответа;
- `server/src/lib/chatMessages.ts` — поле `service_turn` уходит клиенту.

Клиент (`TaskFlowNativeBuild`, коммит `d687865`):

- `Sources/Core/Models/RoleChat.swift` — поле `serviceTurn` (`service_turn`);
- `Sources/Features/Roles/RoleChatRoomScreen.swift` — `serviceTurnRow`: тихая строка «Служебный ответ» без пузыря, имени и расхода токенов.

## Проверки

- `npx tsc --noEmit` — чисто.
- `npx vitest run test/chatMessageServiceTurn.test.ts` — 2/2.
- `python3 Tools/design-system-guard.py --diff HEAD` — чисто.
- `Tests/ServiceTurnMessageTests.swift` не прогонялся: сборка под симулятор и тесты клиента — только по отдельному поручению владельца.

## Ограничения

- Нужен перезапуск сервера: миграция и рантайм вступят в силу после него.
- Метка появляется только у новых ответов; старые сообщения остаются без неё.
- Признак не различает, какой именно сторож сработал: все пишут `'watchdog'`.
- Внешний CLI/ACP-рантайм (`cliAgentSession`, `acpAgentSession`) метку не ставит — там сторожей этого вида нет, но и своего признака тоже.

## Материалы

- Сервер: `server/src/runtime/PiRuntimeAdapter.ts`, `server/src/routes/chats.ts`, `server/src/lib/chatMessages.ts`, `server/src/migrations.ts`, `server/test/chatMessageServiceTurn.test.ts`.
- Клиент: `Sources/Core/Models/RoleChat.swift`, `Sources/Features/Roles/RoleChatRoomScreen.swift`, `Tests/ServiceTurnMessageTests.swift`.
