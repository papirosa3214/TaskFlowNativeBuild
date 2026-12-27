import Foundation

/// Маршруты приложения — 1:1 таблице «Имена корневых вью» из
/// `spec/INTEGRATION.md`. Каждый case и его параметры совпадают буквально с
/// тем, что описано в контракте (`taskID`, `noteID`, `projectID`, `labelID`) —
/// это то, что писатели экранов ждут от навигации по правилу контракта
/// «переход на другой экран — через маршрут из таблицы».
///
/// `/inbox` сознательно отсутствует — маршрут убран из веба 26.08.2026,
/// нативного аналога нет (см. INTEGRATION.md).
public enum AppRoute: Hashable {
    case overview
    case upcoming
    case chat
    case taskDetail(taskID: String)
    case notes
    /// Прямое создание из центрального «+»: сначала открывается база, затем
    /// создаётся документ и сразу показывается его редактор.
    case noteCreate
    case noteEditor(noteID: String)
    /// Прямое создание из центрального «+»: открывает «Проекты» сразу с
    /// существующей формой создания, а не просто список проектов.
    /// Смысловой поиск по документации всех проектов (открывает `NotesScreen`).
    case knowledge
    case projectTasks(projectID: String)
    /// Старый маршрут сохранён для ссылок; теперь открывает раздел «Фабрики».
    case allTasks
    case taskArchive
    case activity
    /// Рутины (крон-задачи) — экран «Мои рутины».
    case routines
    case notifications
    case agents
    /// Экран «Загрузка ролей» — маршрут, чтобы его можно было открыть
    /// отладочным переходом без рук (тапы в симуляторе из командной строки
    /// невозможны).
    case roleLoad
    /// Очередь запусков ролей (LOCK-208) — только для владельца.
    case roleRunJobs
    /// Память ролей (02.10.2026) — что команда знает; владелец видит и правит.
    case memory
    /// Память TaskFlow как интеграция (08.11.2026): кто в неё обращается и окно
    /// поиска по тому, что лежит в банках AgentMemory.
    case taskflowMemory
    case settings
    /// «Настройки → Подсказки»: отдельная страница обучения, как и остальные
    /// настройки, а не развёрнутая портянка внутри «Настроек» (08.11.2026).
    case hints
    case integrations
    case fontSettings
    case voiceModels
    /// LOCK-218: Настройки → ИИ → выбор голоса Помощника владельца с прослушиванием.
    case secretaryVoicePicker
    /// LOCK-179: серверный AI — провайдеры и модели Pi (`/api/runtime/*`).
    /// Локальные модели остаются на `.voiceModels` («На устройстве»).
    case runtimeProviders
    case jevSettings
    /// Наблюдатель памяти слота: модель и порог (03.11.2026).
    case memoryObserverSettings
    /// Энричеры и модели: как собирается контекст ролей.
    case contextSources
    case providerDetail(providerID: String)
    /// LOCK-180: статус Pi Runtime из «Настройки → Сервер».
    case serverSettings
    case serverInterventions
    /// Хранилище секретов (Agent Secret Broker), 28.10.2026.
    case secrets
    /// Напоминания о просрочке — правила сервера escalation, 13.10.2026.
    case escalationSettings
    case runtimeStatus
    /// LOCK-181: сервисные учётки (`ApiUser` + API-токен), переехали из «Команды».
    case serviceAccounts
    /// Удалённые машины-хосты (план taskflow-mac-host), 16.10.2026: собственный
    /// экран вместо блока прямо в потоке «Сервера». Ошибка загрузки и «Повторить»
    /// относятся к этому экрану, а не к списку настроек.
    case remoteMachines
    /// LOCK-183: профиль роли из плоского списка «Команды» (`id` — role).
    case agentProfile(id: String)
    /// LOCK-195: чат с ролями открывается маршрутом, а не передачей значения.
    /// Маршрут — единственная форма пуша, которая кладёт элемент в
    /// `NavigationPath`; по нему `RootShellView` понимает, что на вкладке есть
    /// пуш, и прячет панель вкладок. С формой `NavigationLink { }` панель
    /// оставалась и накрывала панель ввода чата (найдено 21.09.2026).
    case roleChat(id: String)
    /// Архив чатов: убранные сессии с возвратом и удалением насовсем
    /// (владелец 08.11.2026, «как в GPT»).
    case chatArchive
    /// Комнаты одной роли одним экраном — переходом, а не переключением
    /// состояния: панель вкладок прячется, возврат — системный свайп,
    /// «шаг назад», как во всём приложении (владелец 08.11.2026).
    case chatRole(id: String)
    /// External T3 environment identity, independent of TaskFlow threads.
    case t3Agent(driver: String, legacyRoleIDs: [String])
    case t3NewThread(driver: String)
    case t3Thread(hostID: String, threadID: String)
    /// Экран «Диагностика приложения» — отдельный маршрут, чтобы его можно
    /// было открыть без рук (отладочный маршрут `TASKFLOW_DEBUG_ROUTE=diagnostics`).
    case diagnostics
    /// Файл из ответа роли: тап по чипу пути открывает экран файла
    /// (владелец 01.12.2026). `chatID` — подсказка для относительного пути,
    /// `line` — строка из чипа (`a.ts:23`).
    case fileReader(path: String, chatID: String? = nil, line: Int? = nil)

    /// Маршрут принадлежит стеку чата, а не тому экрану, откуда его открыли.
    /// Нужен строке «Чаты» в «Обзоре» (владелец 06.12.2026): иначе комната
    /// открывалась бы поверх «Обзора», и выход вёл бы назад в обзор, а не в чат.
    public var belongsToChatRoot: Bool {
        switch self {
        case .chat, .roleChat, .chatRole, .chatArchive, .agentProfile, .t3Agent, .t3NewThread, .t3Thread:
            return true
        default:
            return false
        }
    }
}
