# Вид задачи «рутина» — ярлык в списке и карточке

Дата: 16.11.2026 · LOCK-routine-task-kind-20261116 · Разработчик

## Что просил владелец

«Рутины, которые запускаются, их не надо мне закидывать во входящие, и рутины надо
отдельными задачами показывать… чтобы я не путался… надо, чтобы отображалась прям
понятно и чётко, что это запланированная автоматика».

Значит: рутина остаётся автосозданием (это плановая автоматика, а не самодеятельность
автомата), но карточка обязана говорить сама за себя.

## Сервер (соседний репозиторий, PR papirosa3214/New-Todoist#91)

- Миграция `225_task_routine_origin`: `tasks.schedule_id` → `task_schedules(id)`.
- `runtime/schedules/tick.ts`: созданная рутиной карточка получает `schedule_id`.
- `routes/tasks.ts`: в выдачу добавлено `routine_title` (название рутины).

## Клиент

- `Sources/Core/Models/Task.swift` — `routineTitle` (`routine_title`), пустая строка = поля нет.
- `Sources/DesignSystem/Components/DirectoryTaskRow.swift` — плашка «рутина · <название>» в мета-ряду.
- `Sources/Features/Tasks/TaskFormViewModel.swift` / `TaskCardContent.swift` — чип «рутина · <название>» в «Сведениях».
- `Tests/RoutineTaskBadgeTests.swift` — декодирование, отсутствие поля, пустая строка.

## Проверено

- `python3 Tools/design-system-guard.py --diff HEAD` — чисто.
- Сервер: `test/routine-card-fields.test.ts` (проверяет `schedule_id` и `routine_title`) — passed.

## Не проверено

- Тесты клиента и сборка не прогонялись: нет поручения владельца на сборку/симулятор.
- Вид оценивает владелец.
