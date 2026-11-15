# Команда с кнопкой «Запустить» — теперь и на маке (15.11.2026)

## Задача

Владелец: блок `command` в чате всегда уходил на сервер .110, хотя у нас есть
шлюз хостов и мак. Надо, чтобы команда могла исполняться на маке.

## Где было ограничение

`/api/owner-command/run` (`server/src/routes/owner-commands.ts`) исполнял любую
команду через `spawn` на сервере. Поля «куда» не было вообще — ни в запросе, ни
в контракте блока `command`. Мак при этом уже был доступен: шлюз
`runOperation(machineId, "bash", args)` (`server/src/host/gateway.ts`) и список
машин `listMachines()` (`server/src/host/machines.ts`) — тот же путь, которым
ходит `taskflow_inspect`.

## Что изменено

**Сервер** (коммит `4fb85c04`):
- тело запроса `/api/owner-command/run` принимает `target: "server" | "mac"` и
  `machine`; закрытый список — неизвестный `target` даёт 400, а не тихий запуск
  на сервере;
- `target=mac` не исполняет ничего сам: команда уходит в
  `runOperation(machineId, "bash", { command })` с тайм-аутом действия; ошибка
  хоста возвращается как `outcome: "error"`;
- `target=server` (и отсутствие поля) — прежний `spawn`;
- машина выбирается как у `taskflow_inspect`: одна онлайн — она, несколько —
  просим `machine`, ни одной — понятная ошибка.

**Контракт** (коммит `00eb4ba4`):
- `command` получил необязательное `machine` (`mac` | `server`) с проверкой
  значения — в `src/lib/roleContractV1.ts` и `src/sessions/sessionRoleContractV1.ts`;
- канон `scripts/role-system-prompt.md`: когда ставить `machine: "mac"` и что
  по умолчанию .110 (прежний текст «команды для Mac не выдавай» убран).

**Клиент** (коммит `1651838`):
- `StructuredOutputBlock` разбирает `machine`, `BashCommandBlock` рисует кнопку
  «Запустить на маке» и подтверждение «Команда на маке»;
- `APIClient.runOwnerCommand(_:machine:)` передаёт `target`;
- вывод прошлого запуска ключуется парой «машина + команда» — один и тот же
  текст на .110 и на маке больше не подменяет чужой результат.

## Проверки

| Что | Результат |
| --- | --- |
| `npx vitest run test/ownerCommandTarget.test.ts test/ownerCommands.test.ts` | 19/19 passed |
| `npx vitest run test/roleContractV1.test.ts test/promptModes.test.ts` | 62/62 passed |
| `python3 Tools/design-system-guard.py --diff HEAD~2` | чисто |
| Unit-тесты клиента (`Tests/OwnerCommandTests.swift`) | не запускались |

## Ограничения

- Тесты и сборку клиента не прогонял: по правилам нативного цикла на это нужно
  отдельное поручение. Новый кейс `testMacMachineSendsTargetAndKeepsServerDefault`
  написан, но не исполнялся.
- На сервере .110 ничего не перезапускал — нужен штатный перезапуск сервера,
  иначе новая маршрутизация не заработает в живом приложении.
- iPhone через блок `command` по-прежнему не адресуется (нет такого хоста), в
  каноне это сказано прямо.

## Материалы

- Сервер: `4fb85c04`, `00eb4ba4` — https://github.com/papirosa3214/New-Todoist
- Клиент: `1651838` — https://github.com/papirosa3214/TaskFlowNativeBuild
- Тесты: `server/test/ownerCommandTarget.test.ts`, `Tests/OwnerCommandTests.swift`
- Реестр: `AGENT-WORK-SCOPES/2026-11.md`, `LOCK-command-machine-20261115`
