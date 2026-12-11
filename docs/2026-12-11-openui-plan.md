# OpenUI native — план реализации

**Цель:** реализовать согласованный docs/2026-12-11-openui-native.md.
**Архитектура:** прежний widget-конверт, сервер вычисляет OpenUI; SwiftUI отображает готовое дерево. Одна таблица chat_openui_state разрешена владельцем 11.12.2026.
**Исполнение:** последовательно текущим агентом, без новых веток/сервисов, без симулятора и установки. Единственная итоговая инкрементальная Release-сборка jobs=4. Только целевые тесты, сервер maxWorkers=4.

## Проверки риска

- Незакрытый/битый OpenUI не исполняется и не скрывает соседний текст.
- Обновление дерева сохраняет идентичность экземпляров, различает две ссылки на декларацию.
- Устаревший/повторный UI event не применяет действие дважды; чужое сообщение недоступно.
- Запоздавший ответ не затирает более новый черновик ввода.
- Неизвестный компонент или отсутствующий Query/provider даёт явную ошибку, а не имитацию успеха.

## Задачи

- [ ] 1. Серверный каталог и компилятор. RED тесты в server/test/openUINative.test.ts → схемы, отдельные библиотеки, сериализация props/slots/bindings/actions → GREEN. Исходный openUI.ts сохраняет старый режим.
- [ ] 2. Серверное состояние. RED в server/test/openUIState.test.ts → миграция, CAS/idempotency, проверка принадлежности, history overlay и /openui events → GREEN. Живая БД меняется только при выкладке после backup.
- [ ] 3. Swift модели и транспорт. RED Tests/OpenUIComponentTests.swift (host runner Tools/test_openui_component.py) → дерево, JSONValue, серверные snapshots; один OpenUIWidgetState отправляет события последовательно → GREEN.
- [ ] 4. SwiftUI renderer. Layout/text/input/media/chart/drawing/dashboard/demo представления внутри ChatWidgetView, стабильные ключи и системные контролы. Каждому компоненту — fixture и отражение в матрице.
- [ ] 5. Галерея, вход из настроек, темы, reset, состояния, подсказка. Никаких моделей и реальных внешних действий. Серверный UI evaluator для выражений.
- [ ] 6. Целевые проверки streaming/history, design-system guard, Xcode. Независимое ревью свежего diff, исправления, свои коммиты и main push в оба репозитория; сервер idle/backup/build/health/API.

## Журнал

- Исходная сборка PASS 162.3 с; host-мост 19/20, устаревшее ожидание 17 типов при действующих 24. Продуктовый код до согласования не менялся.
- Владелец утвердил проект и chat_openui_state. Повторных согласований исполнения не требуется.

### Промежуточный журнал, 09:07 МСК

- Сервер: 7 каталогов (intelligent=53 включая Map/MapMarker/SearchImage, dashboard=45, appless=33, f1=26 пока без заимствованных Stack/Card/CardHeader/Series/BarChart/LineChart, trip=29, trip-chat=32, hntimes=32). JSON-схемы получены из pinned upstream schemas, не установкой пакета. 59 функций перенесены из MIT upstream с импортом lang-core вместо react-lang.
- server/test/openUINative.test.ts: 11 PASS после RED (первая версия отсутствовала, затем RED для unbound inputs + required form). server/test/openUIState.test.ts: 5 PASS после RED; routes: 8 PASS после RED. Streaming: 4 PASS (каждый незакрытый префикс, порядок, ошибочный блок перед валидным, immutable history overlay).
- В общем целевом прогоне 58/60; два падения разобраны: streaming fixture не создавала FK parent (исправлено, 4 PASS); старый openUI.test.ts ждёт прежние слова промпта. Этот stale test ещё не поправлен; нельзя менять продуктовый промпт ради него.
- Миграция 262_chat_openui_state добавлена в код, но живая БД НЕ менялась. index регистрирует routes, chatMessages накладывает persisted state, history recognizes openui fences. До выкладки сервер не перезапускался.
- Решение реализации: advanced source сохраняется в исходной ограде openui с первой строкой // @library NAME. Это сохраняет программу только на сервере для повторной оценки; wire props не содержат AST/source. Статический legacy OpenUI нормализуется прежним образом. В таблице block_id = строка серверного widget_index: history и live имеют разные block_id, но одинаковый widget_index. Иначе state потерялось бы после reload.
- Идемпотентность: повтор возвращает текущий подтверждённый снимок + receipt исходной resulting_revision/effects; повторно Set не выполняется. request_id/hash сохраняются до 4096 событий на блок, затем явный limit. Важное отличие от формулировки «тот же снимок»: актуальный снимок может быть новее исходной receipt.
- iOS: OpenUIComponent.swift и очередь черновиков — 4 host PASS после RED. OpenUIVectorPath.swift (MIT upstream) — 4 host PASS после RED, относительные пути/arc/невалидный path/Lucide. Bundle catalog Lucide добавлен в Resources/OpenUI/lucide.json и project.yml.
- Написаны, но ещё НЕ скомпилированы представления ComponentView, Layout, Text/Map/Table, Input/Timer, Charts и Drawing. ChatWidgetView ещё не подключён к openui, Dashboard/Demo/Gallery ещё не написаны. Итоговая сборка не запускалась.
- SwiftUI numeric Input пока нуждается в локальном raw draft (иначе дробная точка пропадает). OpenUIWidgetState требует восстановления после 409 и снятия validation failure при исправлении поля; пока это TODO, не считать готовым.
- Серверу ещё нужны готовые chart_points/display props, native prompt discovery, связки @Each, ресурс NOTICE/licenses, расширение schema validation, fixtures по компонентам и визуальные специализированные представления. Внешние Query/providers явно unsupported.
- Все команды и тестовые процессы выполнялись последовательно. Живых сборок нет. Не коммитили и не пушили, пока реализация не закончена.
