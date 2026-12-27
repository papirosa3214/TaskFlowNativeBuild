# Карта приложения TaskFlow Native

Справочник по экранам iPhone-клиента TaskFlow: что это за приложение, из каких
страниц оно состоит и где каждая страница живёт в коде.

Карта собрана по живому коду репозитория (`Sources/`). Ссылки вида
`Sources/Features/…swift:42` указывают на конкретное место.

## Оглавление

| № | Раздел | Что внутри | Главный файл |
| --- | --- | --- | --- |
| 1 | [Запуск и вход](#1-запуск-и-вход) | экран загрузки, четыре способа войти, что поднимается после авторизации | `Sources/App/TaskFlowApp.swift` |
| 2 | [Обзор](#2-обзор) | стартовый корень: сетка выполненных и девять строк переходов | `Sources/Features/Overview/OverviewScreen.swift` |
| 3 | [Чаты](#3-чаты) | второй корень: домашние страницы, разделы чатов, роли, поиск | `Sources/Features/ChatV1/RoleChatsScreen.swift` |
| 4 | [Комната чата](#4-комната-чата) | лента, живой ход, блоки ответа, композер | `Sources/Features/ChatV1/ChatV1ChatScreen.swift` |
| 5 | [Карточка задачи](#5-карточка-задачи) | восемь секций карточки, форма, подготовка | `Sources/Features/Tasks/TaskCardContent.swift` |
| 6 | [База знаний и заметки](#6-база-знаний-и-заметки) | коллекции, дневник, материалы задач, редактор | `Sources/Features/Knowledge/NotesScreen.swift` |
| 7 | [Рутины и календарь](#7-рутины-и-календарь) | рутины Гермеса, календарь недели и месяца | `Sources/Features/Routines/RoutinesScreen.swift` |
| 8 | [Входящие](#8-входящие) | обращения агентов, ответ агенту, письмо | `Sources/Features/Inbox/AttentionScreen.swift` |
| 9 | [Состояние системы](#9-состояние-системы) | сводка сервера, сбои, переходы к другим экранам | `Sources/Features/ServiceNotifications/NotificationsScreen.swift` |
| 10 | [Статистика и активность](#10-статистика-и-активность) | выполненные задачи, расход ИИ, наблюдаемость | `Sources/Features/Activity/AIUsageScreen.swift` |
| 11 | [Фабрики и координация](#11-фабрики-и-координация) | список фабрик, полотно графа, окно исполнителя | `Sources/Features/Coordination/FactoriesScreen.swift` |
| 12 | [Команда и роли](#12-команда-и-роли) | состав команды, профиль роли, память, загрузка ролей | `Sources/Features/Roles/AgentsScreen.swift` |
| 13 | [Настройки](#13-настройки) | три секции и вложенные экраны | `Sources/Features/Settings/SettingsScreen.swift` |
| 14 | [Помощник (голос)](#14-помощник-голос) | плавающий контрол, полный экран, черновик | `Sources/Features/Secretary/SecretaryVoiceScreen.swift` |
| 15 | [Служебные и диагностические экраны](#15-служебные-и-диагностические-экраны) | диагностика, сервер, секреты, вебхуки, импорт | `Sources/Features/Settings/AppDiagnosticsScreen.swift` |
| — | [Что не вошло в основное описание](#что-не-вошло-в-основное-описание) | поверхности приложения вне экранов | — |

---

## 1. Запуск и вход

### Назначение

Первая страница, которую видит человек после запуска приложения. Приложение
одно: оно работает с сервером TaskFlow (сервер живёт отдельно, в репозитории
`New-Todoist` на `.110`). Экран входа — не отдельный продукт, а способ
получить токен.

### Разделы экрана

**Загрузка.** Пока сессия поднимается — пустой фон и блочный индикатор
(`Sources/App/TaskFlowApp.swift:236`, `TFLoading(.block)`). Экран загрузки
показывается, пока `session.isBootstrapping` истинно
(`Sources/App/TaskFlowApp.swift:163`).

**Вход** (`Sources/App/Auth/LoginView.swift:9`). Четыре способа, сверху вниз:

1. **Face ID** — кнопка «Войти по Face ID» появляется, только если в Keychain
   лежат сохранённые учётные данные (`SessionStore.canUseBiometricLogin`,
   `Sources/Core/Session/SessionStore.swift:92`). Идентификатор для тестов:
   `login-biometric`.
2. **QR-код** — открывает шторку привязки (`LoginView.swift:66`), идентификатор
   `login-device-pairing`. Код выдаёт сервер; телефон меняет его на долгоживущий
   токен устройства (`APIClient+Auth.swift:42`, `pairDevice`).
3. **Логин и пароль** — ниже разделителя «или логин и пароль»: поле «Логин или
   почта» (`TFTextField`) и отдельный `SecurePasswordField` (`LoginView.swift:98`).
   Поле пароля написано прямо в этом файле, а не взято из дизайн-системы.
4. **Ошибка** — `TFErrorBanner(session.errorMessage, variant: .block)`
   (`LoginView.swift:101`).

**Восстановление доступа.** Пара кнопка «Войти по QR-коду» идёт и в забытом
пароле: `RootView` ловит ссылку `taskflow://pair?…` и показывает
`DevicePairingSheet` поверх развилки (`TaskFlowApp.swift:182`).

### Где в коде

| Что | Где |
| --- | --- |
| Точка входа `@main` | `Sources/App/TaskFlowApp.swift:9` |
| Развилка «загрузка / вход / оболочка» | `Sources/App/TaskFlowApp.swift:144` (`RootView`) |
| Экран загрузки | `Sources/App/TaskFlowApp.swift:236` (`launchScreen`) |
| Экран входа | `Sources/App/Auth/LoginView.swift:9` (`LoginView`) |
| Шторка привязки по QR | `Sources/Features/Settings/DevicePairingSheet.swift` |
| Разбор ссылки привязки | `Sources/Core/Session/PairingLink.swift` |
| Хранение токена | `Sources/Core/Session/KeychainService.swift` |

### Данные и API

`SessionStore.bootstrap()` (`Sources/Core/Session/SessionStore.swift:51`) — один
раз при старте:

1. Токена в Keychain нет → попытка входа без пароля (`tryLanLogin`, `SessionStore.swift:153`) →
   `POST /auth/lan` (`APIClient+Auth.swift:29`). В домашней сети сервер пускает
   без пароля; снаружи отвечает 404, и остаётся форма входа.
2. Токен есть → `GET /auth/me` (`APIClient+Auth.swift:62`). Ответ 401 чистит
   Keychain внутри `APIClient`; на прочие ошибки (сервер недоступен) токен
   намеренно не трогается, чтобы не разлогинивать из-за сети.
3. В обоих случаях, если пользователя так и нет, — попытка биометрии
   (`tryBiometricOnLaunch`).
4. Отладочный путь: переменная окружения `TASKFLOW_DEBUG_TOKEN` подставляет
   токен напрямую (`SessionStore.swift:56`) — только в `DEBUG`.

Прочие вызовы: `login(email:password:)` (`APIClient+Auth.swift:20`),
`lanLogin()` (`APIClient+Auth.swift:29`), `pairDevice(code:installId:deviceName:)` (`APIClient+Auth.swift:42`),
`me()` (`APIClient+Auth.swift:62`).

### Состояния

- Загрузка — `TFLoading(.block)` на фоне `Color.tfBackground`.
- Не авторизован — форма входа.
- Ошибка сети при входе — баннер под полями.
- Авторизован — оболочка приложения.

### После авторизации

`startSessionServices()` (`Sources/App/TaskFlowApp.swift:246`) поднимает всё
живое один раз: реалтайм-канал (`RealtimeClient.connect`), канал команд
`device_op` (`DeviceOpsChannel`), Live Activity, параллельная загрузка задач,
проектов, меток, уведомлений и аватарок, затем фоновая синхронизация
(`SyncEngine.shared.syncAll()`). При разрыве связи — догон по курсору журнала
(`EntitySyncCatchUp`).

---

## 2. Обзор

### Назначение

Стартовый корень приложения: после входа человек попадает сюда. Собственных
списков задач у экрана нет — это только карточки-переходы и статистика.

### Разделы экрана

**Сетка выполненных** (`Sources/Features/Overview/CompletionHeatmap.swift:4`).
182 дня тепловой карты: цвет ячейки — число обращений за день
(`HeatmapShade.shade`), край — правый и передний оттенки того же цвета. В
ячейке хранятся счётчики обращений, ответов и чатов; подпись для VoiceOver
собирается в `accessibilityLabel`. Пока данные не пришли, рисуется скелет из
`CompletionCalendar.initialDays` (`CompletionHeatmap.swift:38`). Вся сетка
реагирует на вертикальный свайп: глубина `depth` растёт от 0 до 1
(`OverviewScreen.swift:40`), при `accessibilityReduceMotion` анимация
выключается.

**Девять строк переходов** (`OverviewScreen.swift:78`). Каждая строка — подпись
слева, живое значение справа, стрелка при отсутствии значения
(`navigationRowBody`, `OverviewScreen.swift:129`):

| Строка | Куда ведёт | Живое значение справа |
| --- | --- | --- |
| Входящие | `.upcoming` → `AttentionScreen` | «ждут: N» / «пусто», красным при непрочитанных |
| Загрузка ролей | `.roleLoad` → `RoleLoadScreen` | «работает: N» / «свободны» |
| Чаты | `.chat` → `RoleChatsScreen` | «не прочитано: N» / «нет новых» |
| База знаний | `.knowledge` → `NotesScreen` | — |
| Состояние системы | `.notifications` → `NotificationsScreen` | «не починено: N» / «в порядке», красным |
| Статистика | `.activity` → `AIUsageScreen` | — |
| Фабрики | `.allTasks` → `FactoriesScreen` | — |
| Рутины | `.routines` → `RoutinesScreen` | — |
| Настройки | `.settings` → `SettingsScreen` | — |

Две особенности. Строка «Чаты» — не `NavigationLink`, а `Button` с
`openRoute?(.chat)` (`OverviewScreen.swift:103`): маршрут чата должен уйти в
стек чата, а не в стек «Обзора», иначе возврат вёл бы не туда. Все остальные
строки — обычные `NavigationLink(value:)`. Идентификаторы доступности:
`overview.inbox`, `overview.role-load`, `overview.chats`.

### Где в коде

| Что | Где |
| --- | --- |
| Экран | `Sources/Features/Overview/OverviewScreen.swift:10` (`OverviewScreen`) |
| Сетка выполненных | `Sources/Features/Overview/CompletionHeatmap.swift:4` |
| Список переходов | `Sources/Features/Overview/OverviewScreen.swift:78` (`navigationSection`) |
| Строка списка | `Sources/Features/Overview/OverviewScreen.swift:129` (`navigationRowBody`) |
| Загрузка живых значений | `Sources/Features/Overview/OverviewScreen.swift:148` (`loadRowValues`) |
| Счётчик «Входящих» | `Sources/Features/Inbox/AttentionInboxStore.swift` |

### Данные и API

Три независимых запроса в `loadRowValues()`:

- `GET /api/system-state` (`APIClient.systemState`) — число незакрытых сбоев.
- `GET /coordination/role-load?window=24h` — число занятых ролей.
- `GET /api/roles/chats` (`APIClient.roleChats`) — число чатов с непрочитанными.

Каждый запрос падает независимо: ошибка одного оставляет у этой строки
стрелку вместо значения.

### Состояния

Экрана загрузки и ошибки нет намеренно: счётчики читаются из уже прогретого
`TaskStore`, пока кэш пуст — молча показывают 0. `AttentionInboxStore` общий
на всё приложение: то же число, что и на строке «Входящие», плюс красный
бейдж.

### Связанные экраны

`RootShellView` (`Sources/App/Navigation/RootShellView.swift:3`) — оболочка с
единственным стеком навигации (`navigationStack(for: .overview)`, `RootShellView.swift:218`).
Вкладок в интерфейсе нет: `Tab` (`RootShellView.swift:4`) — служебный enum,
таб-бар скрыт (`.toolbar(.hidden, for: .tabBar)`, `RootShellView.swift:226`).

---

## 3. Чаты

### Назначение

Второй корень приложения: каталог переписок. Открывается из «Обзора» пушем в
тот же стек (не отдельной вкладкой), поэтому возврат — обычный системный свайп
и стрелка «назад».

### Разделы экрана

**Домашняя страница чатов** (`Sources/Features/ChatV1/RoleChatsScreen.swift:765`,
`chatsHome`). Что показывается, зависит от трёх вещей: кто смотрит, какой раздел
выбран и есть ли непрочитанные.

- **Владелец + раздел «Непрочитанные»** — список непрочитанных
  (`unreadSessions`, `RoleChatsScreen.swift:776`). Пусто — текст «Нет непрочитанных чатов».
- **Выбран раздел чатов** — сессии этого раздела (`sectionSessions`).
- **Иначе** — домашняя страница ролей (`rolesHome`, `RoleChatsScreen.swift:806`).

**Домашняя страница ролей** (`RoleChatsScreen.swift:806`). Порядок блоков: «Закреплённые» (только
чаты без привязки к задаче и не постоянные комнаты), затем «Закреплённые» в
заголовке `homeHeader`, затем остальные разговоры списком (`sessionList`).

**Разделы чатов** (`ChatSection`). Раздел — это вкладка внутри каталога. Через
меню (`RoleChatsScreen.swift:360`) создаются новые разделы, переименовываются и
скрываются; скрытые собираются в отдельный блок меню. Управляется через
`ChatSectionVisibility` (`RoleChatsScreen.swift::122`): у каждого раздела есть флаг «скрыт», и у роли
может быть свой флаг «прятать чаты из разделов»
(`chats.rolesHidingSectionChats`). Редактор раздела — отдельный экран
(`Sources/Features/Roles/ChatSectionsView.swift`).

**Роли** (`rolePage`, `RoleChatsScreen.swift:167`). Страница одной роли: её личная комната, сессии
роли и настройки видимости.

**Коллеги и личные комнаты** (`colleaguesSection`, `RoleChatsScreen.swift:195`). Раздел «Коллеги» с
личными комнатами (`ChatRoomsSnapshot.DirectRoom`, `selectedRoleDMs`, `RoleChatsScreen.swift:250`).

**Группы** (`groupSections`, `RoleChatsScreen.swift:244`) — групповые чаты, сгруппированные по ролям.

**Сторис** (`stories`, `RoleChatsScreen.swift:646`) — верхняя лента аватарок; порядок настраивается
отдельно (`Sources/Features/Roles/ChatStoriesOrderSheet.swift`).

**Поиск** (`isSearchMode`, `RoleChatsScreen.swift:716`). Непустой запрос переводит экран в режим
поиска по каталогу; отменяется очисткой запроса.

**Архив чатов** (`Sources/Features/ChatV1/ChatArchiveScreen.swift:9`) — убранные
переписки. Возврат и удаление навсегда; удаление подтверждается диалогом
«Удалить чат навсегда?» (`Sources/Features/ChatV1/ChatArchiveScreen.swift::43`).

### Где в коде

| Что | Где |
| --- | --- |
| Экран каталога | `Sources/Features/ChatV1/RoleChatsScreen.swift:22` (`RoleChatsScreen`) |
| Домашняя страница | `Sources/Features/ChatV1/RoleChatsScreen.swift:765` (`chatsHome`) |
| Непрочитанные | `Sources/Features/ChatV1/RoleChatsScreen.swift:776` (`unreadSessions`) |
| Домашняя страница ролей | `Sources/Features/ChatV1/RoleChatsScreen.swift:806` (`rolesHome`) |
| Страница роли | `Sources/Features/ChatV1/RoleChatsScreen.swift:167` (`rolePage`) |
| Коллеги | `Sources/Features/ChatV1/RoleChatsScreen.swift:195` (`colleaguesSection`) |
| Группы | `Sources/Features/ChatV1/RoleChatsScreen.swift:244` (`groupSections`) |
| Сторис | `Sources/Features/ChatV1/RoleChatsScreen.swift:646` (`stories`) |
| Разделы и их видимость | `Sources/Features/ChatV1/RoleChatsScreen.swift:122` (`sectionVisibility`) |
| Редактор раздела | `Sources/Features/Roles/ChatSectionsView.swift` |
| Архив чатов | `Sources/Features/ChatV1/ChatArchiveScreen.swift:9` |
| Комната по маршруту | `Sources/Features/ChatV1/ChatV1RoomLoader.swift` |

### Данные и API

Каталог — `APIClient.roleChats()`; комнаты и личные переписки — снимок
`ChatRoomsSnapshot` (`Sources/Core/Models/ChatRooms.swift`); разделы — из
`ChatSection`. Хранилище выбора — `@AppStorage`: `chats.section`,
`chats.hiddenSections`, `chats.rolesHidingSectionChats` (`RoleChatsScreen.swift:91-94`).

### Состояния

- Загрузка — `TFLoading(.block)` (`RoleChatsScreen.swift:782`).
- Пусто — текстовые заглушки («Нет непрочитанных чатов»).
- Ошибка — баннер с кнопкой «Повторить».
- Обновление — по событию `chatSectionsChanged` из реалтайма (`RoleChatsScreen.swift:469`).

---

## 4. Комната чата

### Назначение

Страница одной переписки: то, что роль пишет сейчас, и то, что она писала
раньше. Одна комната — один экран; «роль» и «сессия» тут не разные страницы.

### Разделы экрана

**Лента** (`feed`, `Sources/Features/ChatV1/ChatV1ChatScreen.swift:401`).
Скроллится, следит за хвостом (`ChatV1ScrollFollower`,
`Sources/Chat/Feed/ChatV1ScrollFollower.swift`), при прокрутке вверх хвост
отпускается (`isNearBottom`, `ChatV1ChatScreen.swift:638`).

**Сохранённые строки и живой ход.** Различаются по источнику: сохранённая
строка лежит в локальной базе (`ChatV1HistoryLoading`,
`Sources/Features/ChatV1/ChatV1HistoryLoading.swift`), живой ответ приходит
событиями и лежит в `ChatV1LiveStore`
(`Sources/Features/ChatV1/ChatV1LiveStore.swift`). Разметку ответа готовит
сервер — телефон только раскладывает пришедшие `text_blocks`
(`Sources/Core/Models/ChatMessageV1RenderBridge.swift`).

**Блоки ответа** (`Sources/Core/Models/ChatServerBlock.swift:12`): `doc`,
`table`, `widget`, `structuredJSON`, `structuredJSONStreaming`, `html`,
`pending`, `unknown`. Тип строки переключается в
`ChatV1MessageRow.swift:603` — текст, виджет, html. Таблица рисуется отдельным
представлением (`Sources/Features/ChatV1/ChatV1TableBlockView.swift`).

**Остановка хода** (`stopTurn`, `ChatV1ChatScreen.swift:1911`) — кнопка в интерфейсе хода; останавливает
текущий ответ роли, не начиная новую сессию.

**Цель хода** (`reloadChatGoal`, `ChatV1ChatScreen.swift:1934`) — цель, заданная для разговора;
замена и отзыв цели (`prepareGoalReplacement`, `ChatV1ChatScreen.swift:2026`).

**Композер** (`composer`, `ChatV1ChatScreen.swift:922`) и его хром (`composerChrome`, `ChatV1ChatScreen.swift:696`).
Аксессуары (`composerAccessories`, `ChatV1ChatScreen.swift:816`): выбор модели, выбор рабочего
пространства, голосовой ввод, вложения, действия роли. Вопрос композера
(`composerQuestion`, `ChatV1ChatScreen.swift:720`) — серверный вопрос, ждущий ответа; ответ идёт
кнопками быстрых ответов (`composerQuickReplies`, `ChatV1ChatScreen.swift:772`).

**Упоминания** (`mentionSuggestions`, `ChatV1ChatScreen.swift:1154`) — подсказки по ролям и участникам
комнаты; кандидаты из `roleMemberIDs` (`ChatV1ChatScreen.swift:209`).

**Библиотека промптов** (`promptLibraryRoles`, `ChatV1ChatScreen.swift:1104`) — заготовки и навыки
роли; открывается шторкой `ChatPromptLibrarySheet`.

**Меню треда** (`chatV1ThreadMenu`, `ChatV1ChatScreen.swift:279`) — переименование, «Новая сессия»,
«Сжать сессию», команды и промпты, голосовой звонок.

**Звонок Помощнику** (`canStartVoiceCall`, `ChatV1ChatScreen.swift:915`) — голосовой разговор
(`SecretaryVoiceViewModel`, `Sources/Features/Secretary/SecretaryVoiceScreen.swift:23`).

**Файлы из ответа** — тап по чипу пути открывает экран файла
(`Sources/Features/Projects/ChatFileScreen.swift:8`, маршрут `.fileReader`).

**Контекст** (`ChatV1ContextSheet`, `Sources/Features/ChatV1/ChatV1ContextPanel.swift:201`)
— круг контекста: замер, действия сессии, модель.

### Где в коде

| Что | Где |
| --- | --- |
| Экран комнаты | `Sources/Features/ChatV1/ChatV1ChatScreen.swift:18` |
| Лента | `Sources/Features/ChatV1/ChatV1ChatScreen.swift:401` (`feed`) |
| Композер | `Sources/Features/ChatV1/ChatV1ChatScreen.swift:922` (`composer`) |
| Строка сообщения | `Sources/Features/ChatV1/ChatV1MessageRow.swift` |
| Типы серверных блоков | `Sources/Core/Models/ChatServerBlock.swift:12` |
| Мост разметки | `Sources/Core/Models/ChatMessageV1RenderBridge.swift` |
| Живой ход | `Sources/Features/ChatV1/ChatV1LiveStore.swift` |
| История | `Sources/Features/ChatV1/ChatV1HistoryLoading.swift` |
| Меню треда | `Sources/Features/ChatV1/ChatV1ThreadMenu.swift` |
| Общие части ответа | `Sources/Chat/Output/` (`RoleReplyMarkdown`, `ChatWidgetView`, `ChatStructuredOutputView` и др.) |

### Данные и API

Транспорт — реалтайм-сокет (`Sources/Core/Realtime/RealtimeClient.swift`), живой
ответ приходит событием `chats:v1:event`. История и лента читаются из локальной
базы (`Sources/Core/Store/LocalStore.swift`), догон — по курзору
(`loadOlderPage`, `ChatV1ChatScreen.swift:1307`). Ответ на вопрос роли —
`APIClient.answerChatQuestion` (`Sources/Core/Networking/APIClient+RoleChats.swift`).
Файлы — `APIClient+ChatFiles.swift`.

### Состояния

- Загрузка истории — постраничная подгрузка старых строк (`APIClient+ChatFiles.swift::1202`), при
  неудаче — подвал с ошибкой (`snapshotFailureFooter`, `ChatV1ChatScreen.swift:681`).
- Разрыв связи — восстановление снимков (`recoverSnapshots`, `ChatV1ChatScreen.swift:1595`).
- Ошибка API в строке — пометка в строке (`ChatV1MessageRow.swift:235`).
- Комната только для чтения — личные комнаты (`isReadOnlyDirectRoom`, `ChatV1ChatScreen.swift:1133`).

---

## 5. Карточка задачи

### Назначение

Карточка — «закинул и забыл»: здесь видно состояние задачи, план работы ролей,
итог и лента событий. Связи с чатом у карточки нет — вся переписка по ней
только в ленте комментариев карточки.

### Разделы экрана

**Шапка** (`headerSection`, `Sources/Features/Tasks/TaskCardContent.swift:676`) —
название, статус, агент, дата, повторение (`routineToggle`, `TaskCardContent.swift:908`).

**«Контекст»** (`collapsibleSection(.description, title: "Контекст")`, `Sources/Features/Tasks/TaskCardContent.swift::952`) —
описание задачи. Тот же редактор и тот же рендер, что в заметках: правка идёт
через редактор блоков, чтение — рендером чата, чтобы таблицы и виджеты
выглядели одинаково везде.

**«Рабочий процесс»** (`TaskCardContent.swift:1004`) — граф плана: фабричный полотно узлов
(`Sources/Features/Coordination/WorkflowCanvas.swift`) с ролями и шагами.
Дочерняя ветка показывает свой граф, со ссылкой на родителя (`Sources/Features/Coordination/WorkflowCanvas.swift::1000`).

**«Итог»** (`outcomeSection`, `TaskCardContent.swift:1022`) — вердикт, что сдала каждая роль:
документы, код. Секция есть и без отчёта, если есть строка автослияния.

**«Связанные задачи»** (`Sources/Features/Coordination/WorkflowCanvas.swift::1058`) — привязки в обе стороны; быстрое создание
связанной задачи прямо из секции (`linkedTaskQuickAddPresented`, `TaskCardContent.swift:1397`).

**«Лента активности»** (`TaskCardContent.swift:1073`) — комментарии и события по задаче, с полем
ввода.

**«Вложения»** (`TaskCardContent.swift:1079`) — файлы задачи; загрузка
(`Sources/Features/Tasks/Support/TaskAttachmentUpload.swift`).

**«Отчёты»** (`Sources/Features/Tasks/Support/TaskAttachmentUpload.swift::1122`) — «зеркало» документов из папки проекта: название,
автор, время; тап открывает сам файл.

**Подготовка** (`Sources/Features/Tasks/Support/TaskAttachmentUpload.swift::527`) — нижний лист «Подготовка».

**«Почему карточка заблокирована»** (`Sources/Features/Tasks/Support/TaskAttachmentUpload.swift::535`) — нижний лист с причиной
блокировки.

**Отправка в архив** (`TaskCardContent.swift:468`) — подтверждение «Отправить задачу в архив?».

**Форма задачи** (`fullFormBody`, `TaskCardContent.swift:319`) — тот же экран в режиме правки:
название, описание, срок, шаги, вложения, метки. Отдельная обёртка формы
(`formNavigationBody`, `TaskCardContent.swift:352`) и вариант показа в шторке (`formPresentationBody`,
`TaskCardContent.swift:395`.

### Где в коде

| Что | Где |
| --- | --- |
| Экран карточки | `Sources/Features/Tasks/TaskCardContent.swift` |
| Шапка | `Sources/Features/Tasks/TaskCardContent.swift:676` (`headerSection`) |
| Верхние секции | `Sources/Features/Tasks/TaskCardContent.swift:937` (`cardTopSections`) |
| Нижние секции | `Sources/Features/Tasks/TaskCardContent.swift:1054` (`cardBottomSections`) |
| Форма | `Sources/Features/Tasks/TaskFormScreen.swift:5` |
| Модель формы | `Sources/Features/Tasks/TaskFormViewModel.swift` |
| Поля формы | `Sources/Features/Tasks/Fields/`, `Sources/Features/Tasks/Support/` |
| Лента событий | `Sources/Features/Tasks/Detail/TaskActivityFeed.swift` |
| Подготовка | `Sources/Features/Tasks/Detail/TaskPreparationView.swift` |
| Живой ход роли в карточке | `Sources/Features/Tasks/Detail/TaskLiveActivityView.swift` |
| Изменения кода | `Sources/Features/Tasks/Detail/TaskCodeChangesViews.swift:214` (`CodeChangesScreen`) |

### Данные и API

Карточка — `APIClient.task(id:)` (`APIClient+Tasks.swift:134`), список —
`tasks(includeChildren:archived:)` (`APIClient+Tasks.swift::52`), изменения — `taskChanges(since:)`
(`APIClient+Tasks.swift::95`). Правка — `patchTask` (`APIClient+Tasks.swift::236`), архив — `archiveTask` (`APIClient+Tasks.swift::241`), запуск —
`runTask(id:mode:)` (`APIClient+Tasks.swift::269`). Комментарии — `APIClient+Comment`/`+TaskOutcome`.
Живой ход приходит событиями реалтайма и хранится локально.

### Состояния

- Загрузка — `TFLoading`; ошибка — баннер с «Повторить».
- Нет данных — пустое состояние.
- Блокировка — лист с причиной.
- Карточка в архиве — восстановление (`restoreTask`, `APIClient+Tasks.swift:246`).

### Связанные экраны

`TaskFormScreen` (форма), `ChatFileScreen` (файл из ответа),
`Sources/Features/Coordination/PlanWindow.swift:570` (рабочий процесс),
`Sources/Features/Coordination/ExecutorWindow.swift` (окно исполнителя).

---

## 6. База знаний и заметки

### Назначение

Документы приложения: коллекции, дневник заметок и папок, материалы задач.
Здесь же — редактор документа и поиск по базе.

### Разделы экрана

Три страницы переключаются выбором (`KnowledgeArea`,
`Sources/Features/Knowledge/NotesScreen.swift:28`):

- **«Коллекции документов»** (`collectionsPage`, `NotesScreen.swift:160`) — наборы документов
  (`ApiKnowledgeDataset`); экран набора — `KnowledgeDatasetScreen.swift`.
- **«Заметки и папки»** (`notesPage`, `NotesScreen.swift:388`) — дерево папок и заметок
  (`NotesTreeRow`); папки — «Дневник» на сервере.
- **«Материалы задач»** (`materialsPage`, `NotesScreen.swift:439`) — корневые папки, помеченные
  сервером как `is_task_artifact`, вместе со своими поддеревьями.

**Поиск по базе** (`knowledgeSearchContent`, `NotesScreen.swift:266`) — непустой запрос переводит
экран в режим поиска; результаты — `ApiKnowledgeChunk` из
`knowledgeChunks` (`NotesScreen.swift:31`).

**Меню** — три отдельных меню (`collectionsMenu`, `NotesScreen.swift:225`, `notesMenu`, `NotesScreen.swift:475`,
`selectionMenu`, `NotesScreen.swift:510`): создание папки (`createFolderRow`, `NotesScreen.swift:556`),
перемещение, удаление.

**Редактор заметки** (`Sources/Features/Knowledge/NoteEditorScreen.swift:16`) —
тот же редактор блоков, что и описание задачи; раздел «AI» (`Sources/Features/Knowledge/NoteEditorScreen.swift::225`) — запрос к
базе из открытой заметки.

**«Спросить базу»** (`Sources/Features/Knowledge/KnowledgeAskSheet.swift:37`) —
шторка с вопросом к базе (`KnowledgeAskViewModel`).

**Извлечённые задачи** — задачи, найденные в документе, выносятся в отдельный
лист (`Sources/Features/Knowledge/NoteExtractedTasksSheet.swift`).

### Где в коде

| Что | Где |
| --- | --- |
| Экран | `Sources/Features/Knowledge/NotesScreen.swift:13` (`NotesScreen`) |
| Страницы | `Sources/Features/Knowledge/NotesScreen.swift:28` (`KnowledgeArea`) |
| Коллекции | `Sources/Features/Knowledge/NotesScreen.swift:160` (`collectionsPage`) |
| Заметки и папки | `Sources/Features/Knowledge/NotesScreen.swift:388` (`notesPage`) |
| Материалы задач | `Sources/Features/Knowledge/NotesScreen.swift:439` (`materialsPage`) |
| Поиск | `Sources/Features/Knowledge/NotesScreen.swift:266` |
| Редактор | `Sources/Features/Knowledge/NoteEditorScreen.swift:16` |
| Модель экрана | `Sources/Features/Knowledge/NotesViewModel.swift` |
| Набор документов | `Sources/Features/Knowledge/KnowledgeBaseScreen.swift` |
| Спросить базу | `Sources/Features/Knowledge/KnowledgeAskSheet.swift:37` |
| Редактор блоков | `Sources/Features/Markdown/BlockDocumentEditor.swift` |

### Данные и API

Папки и заметки — `APIClient+Notes.swift`: `journalFolders()` (`APIClient+Notes.swift:50`),
`note(id:format:)` (`APIClient+Notes.swift:13`), `createNote(folderId:content:)` (`APIClient+Notes.swift:27`),
`patchNote(id:fields:)` (`APIClient+Notes.swift:37`), `createJournalFolder` (`APIClient+Notes.swift:60`),
`deleteJournalFolder` (`APIClient+Notes.swift:71`). Поиск и ответы по базе —
`Sources/Core/Networking/APIClient+Knowledge.swift`: `knowledgeAsk`,
`knowledgeDocumentBody`, `updateKnowledgeDocument`.

### Состояния

Ошибки — `notesErrors` (`NotesScreen.swift:455`); пустая база — текстовая заглушка; поиск —
`TFLoading` и `knowledgeSearchError` (`NotesScreen.swift:33`).

---

## 7. Рутины и календарь

### Назначение

Расписания Гермеса: список рутин и календарь их запусков. Задачи TaskFlow
здесь не создаются.

### Разделы экрана

**«Мои рутины»** (`Sources/Features/Routines/RoutinesScreen.swift:4`). Один
список; в нём секция Гермеса («Гермес · N»,
`Sources/Features/Routines/HermesRoutinesSection.swift:32`) и «История прогонов»
(`RoutinesScreen.swift::231`). Кнопка в шапке — календарь (`RoutinesScreen.swift:31`,
идентификатор `routines.calendar`).

**Правка рутины** (`Sources/Features/Routines/HermesRoutineEditView.swift:157`) —
отдельный экран; правится расписание текстом (`HermesScheduleText.swift`,
`HermesScheduleDraft.swift`).

**Календарь** (`Sources/Features/Planner/PlannerScreen.swift:13`, `UpcomingScreen`) —
открывается шторкой поверх «Рутин» (`RoutinesScreen.swift:40`, с
`hermesOnly: true`). Два вида, переключаются кнопкой в шапке
(`PlannerScreen.swift:25`, `ViewMode`):

- **«Неделя»** — `Sources/Features/Planner/PlannerWeekView.swift`.
- **«Месяц»** — `Sources/Features/Planner/PlannerMonthView.swift`.

**День** (`Sources/Features/Planner/PlannerDaySheet.swift`) — нижний лист с
запусками выбранного дня.

### Где в коде

| Что | Где |
| --- | --- |
| Экран рутин | `Sources/Features/Routines/RoutinesScreen.swift:4` |
| Список и история | `Sources/Features/Routines/HermesRoutinesSection.swift:32` |
| Правка рутины | `Sources/Features/Routines/HermesRoutineEditView.swift:157` |
| Календарь | `Sources/Features/Planner/PlannerScreen.swift:13` (`UpcomingScreen`) |
| Неделя | `Sources/Features/Planner/PlannerWeekView.swift` |
| Месяц | `Sources/Features/Planner/PlannerMonthView.swift` |
| День | `Sources/Features/Planner/PlannerDaySheet.swift` |
| Проекция расписания | `Sources/Features/Routines/RoutineScheduleProjection.swift` |
| Модель данных | `Sources/Core/Stores/HermesRoutinesStore.swift` |

### Данные и API

Расписания — `APIClient+Schedules.swift`: `schedules()` (`APIClient+Schedules.swift:9`),
`scheduleRuns(id:)` (`APIClient+Schedules.swift:15`), `createSchedule` (`APIClient+Schedules.swift:22`), `patchSchedule` (`APIClient+Schedules.swift:29`),
`deleteSchedule` (`APIClient+Schedules.swift:35`), `runScheduleNow(id:)` (`APIClient+Schedules.swift:41`),
`schedulePreview(...)` (`APIClient+Schedules.swift:47`). Модель рутины — `ApiHermesRoutine`
(`Sources/Core/Models/HermesRoutine.swift`).

### Состояния

- Пусто — `TFEmptyState(icon: "clock", text: "У Гермеса пока нет рутин")`
  (`RoutinesScreen.swift:13`).
- Ошибка — `TFErrorBanner(error, variant: .inline)` (`AIUsageScreen.swift:28`).
- Загрузка — `TFLoading(.block)` (`RoleChatsScreen.swift:782`).

---

## 8. Входящие

### Назначение

Обращения, которые ждут решения владельца. Тикет открывается — ответ на него
всё равно нужно дать отдельным действием.

### Разделы экрана

**Группировка обращений** (`AttentionTicketSection.grouping`,
`Sources/Features/Inbox/AttentionScreen.swift:38`). Заголовок секции — с иконкой
(`TFSectionHeader(style: .inbox)`, `AttentionScreen.swift:48`) и цветом по первой заявке
(`ticketAccent`, `AttentionScreen.swift:141`). Сами тикеты — `ApiAttentionTicket`.

**Ответ агенту** (`AttentionScreen.swift:74`) — нижний лист с вопросом роли
(`RoleQuestionCard`). Ответ уходит либо в чат (`answerChatQuestion`), либо по
номеру вопроса (`answerQuestion`) — зависит от того, есть ли у тикета `chat_id`
(`AttentionScreen.swift::98`).

**Правила ответа** (`AttentionScreen.swift:126`) — нижний лист с текстом,
показанным по кнопке «i» у вопроса.

**Plannotator** — иконка справа в шапке открывает оригинальный Inbox, даже без
ожидающих писем. Строка письма открывает исходный тред по его полной ссылке;
промежуточный экран и дублирующий редактор удалены (`AttentionScreen.openPlannotator`).

**Пусто** — `TFEmptyState(icon: "tray", text: "Нет обращений")` (`AttentionScreen.swift:32`).

### Где в коде

| Что | Где |
| --- | --- |
| Экран | `Sources/Features/Inbox/AttentionScreen.swift:16` (`AttentionScreen`) |
| Секции тикетов | `Sources/Features/Inbox/AttentionScreen.swift:38` |
| Ответ агенту | `Sources/Features/Inbox/AttentionScreen.swift:74` |
| Правила ответа | `Sources/Features/Inbox/AttentionScreen.swift:126` |
| Plannotator | `Sources/Features/Inbox/AttentionScreen.swift` (`openPlannotator`) |
| Общий стор | `Sources/Features/Inbox/AttentionInboxStore.swift` |

### Данные и API

Один стор на всё приложение (`AttentionInboxStore`): запрос списка, применение
событий реалтайма, `markAllSeen()` при уходе с экрана
(`AttentionScreen.swift:74`). Ответ на вопрос — `APIClient.answerChatQuestion`
и `answerQuestion` (`Sources/Core/Networking/APIClient+RoleChats.swift`).

### Состояния

- Загрузка — `TFLoading(.block)` (`RoleChatsScreen.swift:782`).
- Ошибка — баннер и кнопка «Повторить» (`Sources/Core/Networking/APIClient+RoleChats.swift::25`).
- Пусто — «Нет обращений» (`Sources/Core/Networking/APIClient+RoleChats.swift::36`).
- Уход с экрана гасит красное число — `markAllSeen()` (`AttentionScreen.swift:70`).

---

## 9. Состояние системы

### Назначение

Сводка о сервере: что работает, что сломалось, и быстрые переходы к остальным
служебным экранам.

### Разделы экрана

**Сервер TaskFlow** (`TFSectionHeader("Сервер TaskFlow", style: .inbox)`,
`Sources/Features/ServiceNotifications/NotificationsScreen.swift:48`) — сводка
состояния (`summaryItems`, `NotificationsScreen.swift:113`, тип `SystemSummaryItem` в
`Sources/Features/ServiceNotifications/SystemSummaryRows.swift`).

**«Удалённые машины»** (`Sources/Features/ServiceNotifications/SystemSummaryRows.swift::60`) — переход на экран
`Sources/Features/Settings/RemoteMachinesScreen.swift`.

**«Сбой TaskFlow»** (`Sources/Features/Settings/RemoteMachinesScreen.swift::67`) — переход на историю сбоев; на этом же экране
отдельная секция «Сбои TaskFlow» (`tfNativeHeader("Сбои TaskFlow")`, `Sources/Features/Settings/RemoteMachinesScreen.swift::109`)
с историей инцидентов (`incidentHistory`, `NotificationsScreen.swift:92`).

**Уведомления** (`visibleNotifications`, `NotificationsScreen.swift:222`) — лента уведомлений, фильтр
«прочитанные/все» (`allRead`, `NotificationsScreen.swift:197`).

### Где в коде

| Что | Где |
| --- | --- |
| Экран | `Sources/Features/ServiceNotifications/NotificationsScreen.swift:13` |
| Сводка | `Sources/Features/ServiceNotifications/NotificationsScreen.swift:113` |
| История сбоев | `Sources/Features/ServiceNotifications/NotificationsScreen.swift:92` |
| Строки сводки | `Sources/Features/ServiceNotifications/SystemSummaryRows.swift` |
| Стор уведомлений | `Sources/Core/Stores/NotificationStore.swift` |
| Модель состояния | `Sources/Core/Models/SystemState.swift` |

### Данные и API

`APIClient+Notifications.swift`: `notifications(unreadOnly:)` (`APIClient+Notifications.swift:8`),
`deleteNotification(id:)` (`APIClient+Notifications.swift:14`). Состояние системы — `APIClient.systemState`
(используется и в «Обзоре»).

### Состояния

Пусто, загрузка и ошибка — стандартные `TFLoading` / `TFErrorBanner` /
`TFEmptyState`.

---

## 10. Статистика и активность

### Назначение

Сколько роли израсходовали и что было выполнено. Считается по сохранённым
ответам моделей — не по списанию с подписки провайдера.

### Разделы экрана

**Период** (`Sources/Features/Activity/AIUsageScreen.swift:21`) — сегмент «Сегодня
/ 7 дней / 30 дней», идентификатор `ai-usage.period`.

**График** (`chartSection`) — столбцы по дням; тап по столбцу выбирает день
(`pickedLabel`, `AIUsageScreen.swift:10`), после чего в числах видно данные за этот день.

**Числа** (`numbersSection`) — сводные значения за период.

**Модели** (`modelsSection`, раскрывающийся список) — расход по моделям.

**Расход JEV** (`JevUsageSection`,
`Sources/Features/Activity/JevUsageSection.swift`) и **расход OpenCode**
(`OpenCodeUsageSection`,
`Sources/Features/Activity/OpenCodeUsageSection.swift`).

**Наблюдаемость контекста** (`ContextObservabilitySection`,
`Sources/Features/Activity/ContextObservabilitySection.swift`).

**Выполненные задачи** (`Sources/Features/Activity/ActivityScreen.swift:9`) —
отдельный экран: секция «По дням» (`Sources/Features/Activity/ActivityScreen.swift::32`) с графиком выполнения и списком
закрытых задач.

**Оговорки об учёте** — прямо на экране: «Учтены сохранённые ответы моделей
ролям TaskFlow. Это не расход всего аккаунта провайдера…» (`AIUsageScreen.swift:40`).

### Где в коде

| Что | Где |
| --- | --- |
| Экран статистики | `Sources/Features/Activity/AIUsageScreen.swift:4` |
| График | `Sources/Features/Activity/ActivityChart.swift` |
| Модель расхода | `Sources/Core/Models/AIUsage.swift` |
| Выполненные задачи | `Sources/Features/Activity/ActivityScreen.swift:9` |
| Расход OpenCode | `Sources/Core/Models/OpenCodeUsage.swift` |
| Наблюдаемость | `Sources/Core/Models/ContextObservability.swift` |

### Данные и API

`APIClient+Activity.swift`; модель ответа — `AIUsage`. Период — параметр
запроса, перезагрузка при смене (`task(id: window)`, `AIUsageScreen.swift:59`).

### Состояния

- Пусто — `TFEmptyState(icon: "chart.bar", text: "За этот период нет сохранённого расхода ролей.")`
  (`AIUsageScreen.swift:34`).
- Ошибка — `TFErrorBanner(error, variant: .inline)` (`AIUsageScreen.swift:28`).
- Без данных о цене — счётчик вызовов без цены (`AIUsageScreen.swift::47`).

---

## 11. Фабрики и координация

### Назначение

Фабрики — шаблоны графов: как раскладывается работа на узлы с ролями, шагами и
инструментами. Отсюда же открывается координация уже идущей работы.

### Разделы экрана

**Список фабрик** (`Sources/Features/Coordination/FactoriesScreen.swift:3`) —
карточки графов (`ApiFactoryTemplateSummary`: имя, описание). Кнопка «Создать
граф» в шапке (`Sources/Features/Coordination/FactoriesScreen.swift::53`). Заголовок экрана — «Фабрики» (`Sources/Features/Coordination/FactoriesScreen.swift::55`).

**Полотно графа** (`Sources/Features/Coordination/WorkflowCanvas.swift`) — узлы
на холсте, связи между ними, зум и панорама. На узле — секции «Что делает»
(`Sources/Features/Coordination/WorkflowCanvas.swift::1535`) и «Выполнение» (`Sources/Features/Coordination/WorkflowCanvas.swift::1573`); отдельно — импорт схемы (`Sources/Features/Coordination/WorkflowCanvas.swift::1912`) и выбор
навыка (`Sources/Features/Coordination/WorkflowCanvas.swift::1993`).

**Создание и правка узла** — тот же холст в режиме правки: «Новый узел»
(`Sources/Features/Coordination/WorkflowCanvas.swift::1771`), «Узел какого вида?».

**Шаблоны графов** (`Sources/Features/Coordination/FactoryWorkflowView.swift:556`)
— готовые шаблоны.

**Рабочий процесс** (`Sources/Features/Coordination/PlanWindow.swift:570`) — план
по задаче: граф, отбор шага (`Sources/Features/Coordination/PlanWindow.swift::607` — секция «Шаблон»), кнопки «Одобрить» и
«Отклонить» (`Sources/Features/Coordination/PlanWindow.swift::481`, `Sources/Features/Coordination/PlanWindow.swift::486`).

**Окно исполнителя** (`Sources/Features/Coordination/ExecutorWindow.swift`) — по
тапу по узлу: «Этап» (`Sources/Features/Coordination/ExecutorWindow.swift::168`), «Исполнитель» (`Sources/Features/Coordination/ExecutorWindow.swift::190`), «Ждёт вашего ответа»
(`Sources/Features/Coordination/ExecutorWindow.swift::209`), «Переписка по этапу» (`Sources/Features/Coordination/ExecutorWindow.swift::267`), «Написать исполнителю» (`Sources/Features/Coordination/ExecutorWindow.swift::281`).

**Доска координации** (`Sources/Features/Coordination/CoordinationBoard.swift`) —
сводка по работающим задачам.

### Где в коде

| Что | Где |
| --- | --- |
| Список фабрик | `Sources/Features/Coordination/FactoriesScreen.swift:3` |
| Полотно графа | `Sources/Features/Coordination/WorkflowCanvas.swift` |
| Поля узла | `Sources/Features/Coordination/WorkflowConfigInput.swift` |
| Геометрия портов | `Sources/Features/Coordination/WorkflowPortGeometry.swift` |
| Рабочий процесс | `Sources/Features/Coordination/PlanWindow.swift:570` |
| Окно исполнителя | `Sources/Features/Coordination/ExecutorWindow.swift` |
| Доска | `Sources/Features/Coordination/CoordinationBoard.swift` |
| Состояние | `Sources/Features/Coordination/CoordinationState.swift` |
| Причины | `Sources/Features/Coordination/CoordinationCause.swift` |

### Данные и API

`APIClient+Factory.swift`: `factoryTemplates()` (`APIClient+Factory.swift:16`), `factorySkills()` (`APIClient+Factory.swift:23`),
`factoryTemplate(slug:version:)` (`APIClient+Factory.swift:29`), `createFactoryTemplate(json:)` (`APIClient+Factory.swift:36`),
`applyFactoryOps(slug:baseVersion:ops:publish:)` (`APIClient+Factory.swift:46`),
`publishFactoryTemplate` (`APIClient+Factory.swift:52`), `startFactoryRun` (`APIClient+Factory.swift:58`),
`standaloneFactoryRuns(slug:)` (`APIClient+Factory.swift:70`). Сводка исполнителей —
`APIClient+Executors.swift`, `taskExecutorSummary`. События по работе ролей —
реалтайм.

### Состояния

- Загрузка — `TFLoading(.block)` (`FactoriesScreen.swift:17`).
- Ошибка загрузки списка — кнопка «Не удалось загрузить графы. Повторить» (`FactoriesScreen.swift::29`).
- Пусто — «Графов пока нет» (`FactoriesScreen.swift::33`).

---

## 12. Команда и роли

### Назначение

Кто работает: список ролей, профиль отдельной роли, её память, очередь
запусков и навыки.

### Разделы экрана

**«Команда»** (`Sources/Features/Roles/AgentsScreen.swift:9`) — список ролей в
двух секциях:

- **«В команде»** (`enabledSection`, `AgentsScreen.swift:139`) — включённые роли.
- **«Отключённые»** (`disabledSection`, `AgentsScreen.swift:147`) — выключенные, строки затемнены
  (`teamCard(dimmed:)`, `AgentsScreen.swift:158`).

**«Запуски агентов»** (`runJobsEntry`, `AgentsScreen.swift:100`) — очередь запусков, доступна
только владельцу; сервер остальным отвечает `403`.

**«Память команды»** (`memoryEntry`, `AgentsScreen.swift:120`) — что роли запомнили: файлы,
правка, закрепление; только владельцу.

**Профиль роли** (`Sources/Features/Roles/AgentProfileScreen.swift:14`) — секции:
«Роль» (`Sources/Features/Roles/AgentProfileScreen.swift::135`), «Инструкции» (`Sources/Features/Roles/AgentProfileScreen.swift::189`), «Портрет» (`Sources/Features/Roles/AgentProfileScreen.swift::199`), «Память Гермеса»
(`Sources/Features/Roles/AgentProfileScreen.swift::216`), «Интеграции Гермеса» (`Sources/Features/Roles/AgentProfileScreen.swift::232`), «Интеграции» (`Sources/Features/Roles/AgentProfileScreen.swift::243`), «Возможности»
(`Sources/Features/Roles/AgentProfileScreen.swift::248`). Внутри «Роли» — «Открыть чат Гермеса» (`Sources/Features/Roles/AgentProfileScreen.swift::139`), «Модель Гермеса»
(`Sources/Features/Roles/AgentProfileScreen.swift::154`), «Модель» (`Sources/Features/Roles/AgentProfileScreen.swift::170`), профили документов (`Sources/Features/Roles/AgentProfileScreen.swift::178`). Отдельный экран
навыков роли — `Sources/Features/Roles/SkillCatalogScreen.swift:12`: «Каталог
ClawHub» (`Sources/Features/Roles/SkillCatalogScreen.swift::105`), «Уже у роли» (`Sources/Features/Roles/SkillCatalogScreen.swift::139`).

**«Загрузка ролей»** (`Sources/Features/Roles/RoleLoadScreen.swift:3`) — график
занятости ролей за период; период выбирается меню в шапке (`24h`, `3d`, `week`;
`RoleLoadScreen.swift:57`). Под графиком — секция наблюдаемости контекста
(`RoleLoadScreen.swift::42`).

**«Память команды»** (`Sources/Features/Roles/MemoryScreen.swift:11`) — записи
памяти; секция «Содержимое» (`Sources/Features/Roles/MemoryScreen.swift::354`).

**«Запуски агентов»** (`Sources/Features/Roles/RoleRunJobsScreen.swift:14`) —
очередь и журнал запусков.

### Где в коде

| Что | Где |
| --- | --- |
| Экран команды | `Sources/Features/Roles/AgentsScreen.swift:9` (`AgentsScreen`) |
| Модель экрана | `Sources/Features/Roles/AgentsViewModel.swift` |
| Профиль роли | `Sources/Features/Roles/AgentProfileScreen.swift:14` |
| Загрузка ролей | `Sources/Features/Roles/RoleLoadScreen.swift:3` |
| Очередь запусков | `Sources/Features/Roles/RoleRunJobsScreen.swift:14` |
| Память | `Sources/Features/Roles/MemoryScreen.swift:11` |
| Навыки | `Sources/Features/Roles/SkillCatalogScreen.swift:12` |
| Модель роли | `Sources/Core/Models/RoleProfile.swift` |
| Модель загрузки | `Sources/Core/Models/RoleLoad.swift` |

### Данные и API

`APIClient+Roles.swift`: `roles(all:projection:)` (`APIClient+Roles.swift:32`), `roles()` (`APIClient+Roles.swift:82`),
`role(id:)` (`APIClient+Roles.swift:132`), `roleModels(role:chatID:)` (`APIClient+Roles.swift:205`), `patchRole(...)`
(`APIClient+Roles.swift::214`), `roleInstructionFile` (`APIClient+Roles.swift:71`), `roleRuntimeContext` (`APIClient+Roles.swift:148`),
`roleInstructionHistory` (`APIClient+Roles.swift:152`), `mutateRoleInstruction` (`APIClient+Roles.swift:157`). Загрузка
ролей — `GET /coordination/role-load`. Аватары — `Sources/Core/Models/RoleAvatarAsset.swift`,
`Sources/DesignSystem/Components/RoleAvatarView.swift`.

### Состояния

Пусто, загрузка и ошибка — стандартные. Роль без модели показывает «по
умолчанию» (`AgentProfileScreen.swift:170`).

---

## 13. Настройки

### Назначение

Всё, что настраивается на устройстве: внешний вид, поведение, роли, сервер и
внешние подключения. Экран разбит на три раскрывающиеся секции.

### Разделы экрана

**«Пользовательские настройки»** (`userSettingsSection`,
`Sources/Features/Settings/SettingsScreen.swift:112`):

- «Тема» (`Sources/Features/Settings/SettingsScreen.swift::115`), «Тон карточек» (`CardToneSettingsSection`, `Sources/Features/Settings/SettingsScreen.swift::126`).
- «Шрифт» → маршрут `.fontSettings` (`Sources/Features/Settings/SettingsScreen.swift::129`).
- «Подсказки» (`HintsSettingsSection`, `Sources/Features/Settings/SettingsScreen.swift::132`).
- Вход по биометрии — тумблер (`Sources/Features/Settings/SettingsScreen.swift::135`).
- «Иконка» (`Sources/Features/Settings/SettingsScreen.swift::141`).
- «Напоминания о просрочке» → `.escalationSettings` (`Sources/Features/Settings/SettingsScreen.swift::149`).

**«Искусственный интеллект»** (`aiExpanded`, `SettingsScreen.swift:160`):

- «Команда» → `.agents` (`SettingsScreen.swift:162`).
- «Оценщик JEV» → `.jevSettings` (`SettingsScreen.swift:165`).
- «Энричеры и модели» → `.contextSources` (`SettingsScreen.swift:168`).
- «Агенты (модели и провайдеры)» → `.runtimeProviders` (`SettingsScreen.swift:172`).
- «Приложение (телефон и сервер)» → `.voiceModels` (`SettingsScreen.swift:174`).
- «База знаний: заготовки промптов» (`SettingsScreen.swift:177`).
- «Голос Помощника владельца» → `.secretaryVoicePicker` (`SettingsScreen.swift:184`).

**«Сервер»** (`serverExpanded`, `SettingsScreen.swift:198`):

- «Параметры» → `.serverSettings` (`SettingsScreen.swift:200`).
- «Подсказки и автозапуски» → `.serverInterventions` (`SettingsScreen.swift:202`).
- «Секреты» → `.secrets` (`SettingsScreen.swift:206`).
- «Привязать этот iPhone» (`DevicePairingSheet`, `SettingsScreen.swift:216`).
- «Сервер MCP» → `.serviceAccounts` (`SettingsScreen.swift:228`).
- «Интеграции» → `.integrations` (`SettingsScreen.swift:231`).

**Аккаунт** (`SettingsScreen.swift:74`) — профиль пользователя и выход.

### Где в коде

| Что | Где |
| --- | --- |
| Экран | `Sources/Features/Settings/SettingsScreen.swift:11` (`SettingsScreen`) |
| Секция пользовательских | `Sources/Features/Settings/SettingsScreen.swift:112` |
| Секция ИИ | `Sources/Features/Settings/SettingsScreen.swift:160` |
| Секция сервера | `Sources/Features/Settings/SettingsScreen.swift:198` |
| Модель экрана | `Sources/Features/Settings/SettingsViewModel.swift` |
| Профиль | `Sources/Features/Settings/EditProfileScreen.swift:18` |

### Данные и API

Тема, шрифт, тон карточек и иконка — `@AppStorage` на устройстве. Остальное
загружается с сервера: провайдеры и модели (`APIClient+Runtime.swift`), JEV
(`APIClient+Jev.swift`), настройки сервера (`APIClient+ServerSettings.swift`),
вмешательства (`APIClient+ServerInterventions.swift`), секреты
(`APIClient+Secrets.swift`), сервисные учётки (`APIClient+MCP.swift`).

### Состояния

Секции раскрываются по одной (`section(title:isExpanded:content:)`, `SettingsScreen.swift:259`);
содержимое скрытых секций не грузится заново при каждом открытии.

---

## 14. Помощник (голос)

### Назначение

Голосовой разговор с Помощником. Живёт поверх любого экрана: свёрнуто —
плавающий контрол, развёрнуто — полноэкранный режим.

### Разделы экрана

**Плавающий контрол** (`SecretaryVoiceFloatingControl`) — висит поверх
интерфейса, пока голосовой разговор активен и не развёрнут
(`Sources/App/Navigation/RootShellView.swift:67`).

**Полноэкранный режим** (`Sources/Features/Secretary/SecretaryVoiceScreen.swift:317`)
— `fullScreenCover` в оболочке (`RootShellView.swift:72`). Кнопка «Свернуть
голосовой разговор» (`SecretaryVoiceScreen.swift:325`, идентификатор
`voice.minimize`).

**Черновик** (`Sources/Features/Secretary/SecretaryDraftCard.swift`) — то, что
надиктовано и ещё не отправлено.

**Состояние разговора** (`SecretaryVoicePresentation`,
`Sources/Core/Models/SecretaryVoicePresentation.swift`) — `isActive`,
`isExpanded`, `chatID`; управляется `SecretaryVoiceViewModel`
(`Sources/Features/Secretary/SecretaryVoiceScreen.swift:23`): `start(chatID:)`,
`minimize()`, `expand()`, `stop()`, `interrupt()`.

**Голос Помощника** — выбор голоса отдельным экраном
(`Sources/Features/Settings/SecretaryVoicePickerScreen.swift:6`); модели и
голоса на устройстве — `Sources/Features/Settings/VoiceModelsScreen.swift:26`.

### Где в коде

| Что | Где |
| --- | --- |
| Полный экран | `Sources/Features/Secretary/SecretaryVoiceScreen.swift:317` |
| Вью-модель | `Sources/Features/Secretary/SecretaryVoiceScreen.swift:23` |
| Черновик | `Sources/Features/Secretary/SecretaryDraftCard.swift` |
| Состояние | `Sources/Core/Models/SecretaryVoicePresentation.swift` |
| Мини-плеер | `Sources/DesignSystem/Components/SecretaryVoiceMiniPlayer.swift` |
| Диктовка | `Sources/Core/Speech/DictationEngine.swift` |

### Данные и API

`APIClient+SecretaryVoice.swift` — голосовые сессии; `APIClient+Speech.swift` —
распознавание речи. Диктовка в поле ввода: `Sources/Core/Speech/DictationEngine.swift`,
превью — `DictationPreviewText.swift`, темп — `DictationWordPacer.swift`.

### Состояния

Свёрнуто / развёрнуто / завершено — в `SecretaryVoicePresentation`. Переход в
чат из голосового режима — `openVoiceChat` (`RootShellView.swift:212`): стек
очищается и в него кладётся маршрут чата.

---

## 15. Служебные и диагностические экраны

### Назначение

Экраны, которые нужны не для повседневной работы, а чтобы понять, что
происходит: состояние сервера, ключи, вебхуки, импорт, диагностика. В
повседневной навигации они спрятаны внутри «Настроек», но достижимы.

### Разделы экрана

**Диагностика** (`Sources/Features/Settings/AppDiagnosticsScreen.swift:3`) —
секции «Сейчас работает» (`Sources/Features/Settings/AppDiagnosticsScreen.swift::45`) и «Последние события» (`Sources/Features/Settings/AppDiagnosticsScreen.swift::134`); отдельный
заголовок «Проверка потока» (`Sources/Features/Settings/AppDiagnosticsScreen.swift::310`).

**Параметры сервера** (`Sources/Features/Settings/ServerSettingsScreen.swift:87`) —
список параметров с подробностями и сбросом (`Sources/Features/Settings/ServerSettingsScreen.swift::236`), история изменений
(`Sources/Features/Settings/ServerSettingsScreen.swift::208`) и «Параметр» (`Sources/Features/Settings/ServerSettingsScreen.swift::393`).

**Подсказки и автозапуски** (`Sources/Features/Settings/ServerInterventionsScreen.swift:3`) —
«Что влияет на работу ролей» (`Sources/Features/Settings/ServerInterventionsScreen.swift::30`), «Журнал подсказок» (`Sources/Features/Settings/ServerInterventionsScreen.swift::104`), а внутри
срабатывания — «Контекст» (`Sources/Features/Settings/ServerInterventionsScreen.swift::166`) и «Точный текст» (`Sources/Features/Settings/ServerInterventionsScreen.swift::172`).

**Секреты** (`Sources/Features/Settings/SecretsScreen.swift:34`) — список ключей и
правка; секрет — подробности (`SecretDetailScreen`, `Sources/Features/Settings/SecretsScreen.swift::120`), значение в
секции «Значение» (`Sources/Features/Settings/SecretsScreen.swift::207`).

**Сервер MCP** (`Sources/Features/Settings/ServiceAccountsScreen.swift:159`) —
«Учётки» (`Sources/Features/Settings/ServiceAccountsScreen.swift::411`) и «Что получает подключившийся» (`Sources/Features/Settings/ServiceAccountsScreen.swift::315`): инструкция,
инструменты, полные правила.

**Удалённые машины** (`Sources/Features/Settings/RemoteMachinesScreen.swift:5`) —
список машин-хостов.

**Pi Runtime** (`Sources/Features/Settings/RuntimeStatusScreen.swift:43`) —
версия, провайдеры, модели, когда проверено (`Sources/Features/Settings/RuntimeStatusScreen.swift::60`–`Sources/Features/Settings/RuntimeStatusScreen.swift::75`).

**Модели и провайдеры** (`Sources/Features/Settings/RuntimeProvidersScreen.swift:48`) —
«Провайдеры» (`Sources/Features/Settings/RuntimeProvidersScreen.swift::79`) и «Доступные модели» (`Sources/Features/Settings/RuntimeProvidersScreen.swift::128`); подробности провайдера —
`ProviderDetailScreen.swift:202`: «Авторизация» (`ProviderDetailScreen.swift::246`), «API-ключ» (`ProviderDetailScreen.swift::267`),
«OAuth» (`ProviderDetailScreen.swift::283`), «Подключение» (`ProviderDetailScreen.swift::302`), «Модели» (`ProviderDetailScreen.swift::371`).

**Наблюдатель памяти** (`Sources/Features/Settings/MemoryObserverSettingsScreen.swift:8`) —
«Запись уроков» (`Sources/Features/Settings/MemoryObserverSettingsScreen.swift::92`), «Модель» (`Sources/Features/Settings/MemoryObserverSettingsScreen.swift::117`), «Порог» (`Sources/Features/Settings/MemoryObserverSettingsScreen.swift::149`), «Эмбеддинги»
(`Sources/Features/Settings/MemoryObserverSettingsScreen.swift::172`), «Статистика» (`Sources/Features/Settings/MemoryObserverSettingsScreen.swift::264`).

**Энричеры и модели** (`Sources/Features/Settings/ContextSourcesScreen.swift:5`) —
источники контекста для ролей.

**Оценщик JEV** (`Sources/Features/Settings/JevSettingsScreen.swift:13`) —
«Подключение» (`Sources/Features/Settings/JevSettingsScreen.swift::76`), «Где использовать» (`Sources/Features/Settings/JevSettingsScreen.swift::134`).

**Напоминания о просрочке** (`Sources/Features/Settings/EscalationSettingsScreen.swift:6`) —
правила эскалации; секция «Прогноз и история» (`Sources/Features/Settings/EscalationSettingsScreen.swift::184`); правка шага —
`EscalationStepEditor.swift`.

**Вебхуки** (`Sources/Features/Settings/WebhooksScreen.swift:3`) — «Приёмники»
(`Sources/Features/Settings/WebhooksScreen.swift::33`), добавление и правка (`Sources/Features/Settings/WebhooksScreen.swift::267`).

**Линейный импорт** (`Sources/Features/Settings/LinearImportScreen.swift:89`) —
подключение аккаунта (`Sources/Features/Settings/LinearImportScreen.swift::173`), выбор проектов Linear и TaskFlow (`Sources/Features/Settings/LinearImportScreen.swift::198`,
`Sources/Features/Settings/LinearImportScreen.swift::207`), «Задачи Linear · выбрано N» (`Sources/Features/Settings/LinearImportScreen.swift::213`), «Предварительный просмотр»
(`Sources/Features/Settings/LinearImportScreen.swift::244`).

**Интеграции** (`Sources/Features/Settings/IntegrationsScreen.swift:265`) —
«Вебхуки» (`Sources/Features/Settings/IntegrationsScreen.swift::309`), «Память TaskFlow» (`Sources/Features/Settings/IntegrationsScreen.swift::325`), Linear (`Sources/Features/Settings/IntegrationsScreen.swift::336`), Gmail (`Sources/Features/Settings/IntegrationsScreen.swift::350`),
Wealthfolio (`Sources/Features/Settings/IntegrationsScreen.swift::355`), Changedetection (`Sources/Features/Settings/IntegrationsScreen.swift::368`), каталог Composio (`Sources/Features/Settings/IntegrationsScreen.swift::385`,
`Sources/Features/Settings/IntegrationsScreen.swift::394`), Apple Календарь (`Sources/Features/Settings/IntegrationsScreen.swift::482`), Apple Напоминания (`Sources/Features/Settings/IntegrationsScreen.swift::521`).

**Память TaskFlow** (`Sources/Features/Settings/TaskflowMemoryScreen.swift:8`) —
«Кто обращается» (`Sources/Features/Settings/TaskflowMemoryScreen.swift::37`), «Журнал смыслов» (`Sources/Features/Settings/TaskflowMemoryScreen.swift::61`), «Что лежит» (`Sources/Features/Settings/TaskflowMemoryScreen.swift::124`).

**Шрифт** (`Sources/Features/Settings/FontSettingsScreen.swift:3`) — размер и
тон текста.

**Подсказки** (`Sources/Features/Settings/HintsScreen.swift:9`) — обучающие
подсказки: сценарии (`Sources/Features/Settings/HintsScreen.swift::16`) и тумблер «Показывать подсказки при переходе»
(`Sources/Features/Settings/HintsScreen.swift::35`).

**Модели и голоса** (`Sources/Features/Settings/VoiceModelsScreen.swift:26`) —
«На телефоне» (`Sources/Features/Settings/VoiceModelsScreen.swift::133`), «Диктовка» (`Sources/Features/Settings/VoiceModelsScreen.swift::212`), системный промпт для задач (`Sources/Features/Settings/VoiceModelsScreen.swift::313`).

### Где в коде

| Что | Где |
| --- | --- |
| Диагностика | `Sources/Features/Settings/AppDiagnosticsScreen.swift:3` |
| Параметры сервера | `Sources/Features/Settings/ServerSettingsScreen.swift:87` |
| Вмешательства | `Sources/Features/Settings/ServerInterventionsScreen.swift:3` |
| Секреты | `Sources/Features/Settings/SecretsScreen.swift:34` |
| Сервер MCP | `Sources/Features/Settings/ServiceAccountsScreen.swift:159` |
| Удалённые машины | `Sources/Features/Settings/RemoteMachinesScreen.swift:5` |
| Pi Runtime | `Sources/Features/Settings/RuntimeStatusScreen.swift:43` |
| Провайдеры | `Sources/Features/Settings/RuntimeProvidersScreen.swift:48` |
| Наблюдатель памяти | `Sources/Features/Settings/MemoryObserverSettingsScreen.swift:8` |
| Энричеры | `Sources/Features/Settings/ContextSourcesScreen.swift:5` |
| JEV | `Sources/Features/Settings/JevSettingsScreen.swift:13` |
| Эскалация | `Sources/Features/Settings/EscalationSettingsScreen.swift:6` |
| Вебхуки | `Sources/Features/Settings/WebhooksScreen.swift:3` |
| Импорт Linear | `Sources/Features/Settings/LinearImportScreen.swift:89` |
| Интеграции | `Sources/Features/Settings/IntegrationsScreen.swift:265` |
| Память TaskFlow | `Sources/Features/Settings/TaskflowMemoryScreen.swift:8` |
| Шрифт | `Sources/Features/Settings/FontSettingsScreen.swift:3` |
| Подсказки | `Sources/Features/Settings/HintsScreen.swift:9` |
| Модели и голоса | `Sources/Features/Settings/VoiceModelsScreen.swift:26` |
| Голос Помощника | `Sources/Features/Settings/SecretaryVoicePickerScreen.swift:6` |

### Данные и API

По разделам: `APIClient+ServerSettings.swift`, `APIClient+ServerInterventions.swift`,
`APIClient+Secrets.swift`, `APIClient+MCP.swift`, `APIClient+Runtime.swift`,
`APIClient+Memory.swift` и `APIClient+MemoryBanks.swift`, `APIClient+Jev.swift`,
`APIClient+Escalation.swift`, `APIClient+Webhooks.swift`, `APIClient+LinearImport.swift`,
`APIClient+Composio.swift`, `APIClient+GoogleIntegrations.swift`,
`APIClient+MailIntegration.swift`, `APIClient+ClawhubSkills.swift`.

### Состояния

Стандартные: `TFLoading`, `TFErrorBanner`, `TFEmptyState`; у диагностики —
свои вердикты вместо чисел (`Sources/Core/DiagnosticsReport.swift`).

---

## Что не вошло в основное описание

Здесь — то, что есть в приложении, но не является страницей и потому не
разбиралось по экранам.

### Виджеты и Live Activity

`Widgets/` — отдельная цель сборки: виджет активности задачи
(`TaskActivityWidget.swift`), виджет чата (`ChatActivityWidget.swift`), пакет
виджетов (`TaskFlowWidgetBundle.swift`). Live Activity на стороне приложения —
`Sources/Core/LiveActivityService.swift` (восстановление при старте) и
`Sources/Core/ChatLiveActivityService.swift` (для чатов). Это поверхности
системы, а не страницы приложения: у них нет навигации внутри клиента.

### Лаборатория голосовых сообщений

`VoiceMessageLab/` и `VoiceMessageLabTests/` — отдельная песочница
(`AGENTS.md`: «отдельная песочница по голосовым сообщениям»), к клиенту не
подключена.

### Ядро сообщений чата

`Packages/NewChatCore/` — чистое Swift-ядро сообщений и событий, общий для
клиента и тестов. Используется внутри экрана комнаты, но само по себе
экраном не является.

### Инструменты, сторожа и тесты

`Tools/` — служебные скрипты (сторож дизайн-системы, сторож тонкого клиента,
сводка реестра, хостовые `test_*.py`). `Tests/`, `UITests/`, `SnapshotTests/` —
автоматические проверки. Ни то, ни другое человек в приложении не видит.

### Архив

`Archive/` — вынесенный из сборки прошлый код (например, `Archive/design-system-2026-09-11`,
`Archive/UIComponents/LegacyTasks/`). Живой код приложения его не использует.

### Спеки веб-версии

`spec/` — `API.md`, `INTEGRATION.md`, `SCREENS-1.md`, `SCREENS-2.md`,
`NATIVE-PARTS.md`, `DESIGN-TOKENS.md`. Описания экранов веб-версии, снятые
07.09.2026; соответствия живому коду не имеют, поэтому в карте не цитируются.

### Сервер

Сервер TaskFlow — отдельный репозиторий `New-Todoist` на `.110`. Карта
описывает только клиент; точки соприкосновения названы в разделах «Данные и
API» (эндпоинты вызываются клиентом).

### Отладочные превью и роуты

В `DEBUG`-сборке доступны превью по переменным окружения: галерея состояний
виджетов, превью диктовки, превью диагностики, превью композера, превью
markdown-документа (`Sources/App/TaskFlowApp.swift:56`), панель роли и команда
роли (`Sources/App/Navigation/RootShellView.swift:43`). Переход по
`TASKFLOW_DEBUG_ROUTE` открывает нужный экран сразу
(`RootShellView.swift:165`). Это инструменты разработки, а не страницы
приложения.

### Служебные подсистемы без собственного экрана

`Sources/Core/` — сеть (`APIClient` и 60+ расширений), реалтайм
(`RealtimeClient`), локальная база (`LocalStore`, `SyncEngine`), хранилище
ключей (`KeychainService`), речь (`DictationEngine`), диагностика
(`AppDiagnostics`), Live Activity, удержание фона, канал команд телефону
(`DeviceOpsChannel`). Они обслуживают страницы, но сами страницами не
являются.

### Дизайн-система

`Sources/DesignSystem/` — токены (`Theme/`), компоненты (`Components/`),
подсказки (`Hints/`), граф (`Graph/`). Используется всеми экранами; сама по
себе страницей не является.
