import Foundation

/// `status` — spec/API.md §3.4, CHECK-constraint в БД, закрытый список.
public enum TaskStatus: String, Codable, Sendable, Hashable {
    case active, completed
}

/// `agent_state` — НЕЗАВИСИМОЕ от `status` поле (spec §7): пока агент работает
/// над задачей, `status` весь срок остаётся `active`. Матрица допустимых
/// переходов — на сервере (`canTransition()`), клиент её не дублирует.
public enum AgentState: String, Codable, Sendable, Hashable {
    case inProgress = "in_progress"
    case blocked
    case review
    /// Ставит только `scheduler.py` (.110, systemd-таймер) — напрямую в БД,
    /// в обход `POST /api/tasks/:id/state`: `blocked`→`todo` после истечения
    /// ретрай-задержки или успешного переподбора роли. Значит «в очереди,
    /// дальше подхватит диспетчер сам». Клиент это значение никогда не
    /// выставляет — только показывает (27.09.2026, декодинг без него валил
    /// весь `/api/tasks` разом).
    case todo
}

/// `ApiTask` — spec/API.md §3.4. Приоритет — обычный `Int` 1...4 (сервер не
/// именует уровни текстом, меньше = важнее); сопоставление в цвет/подпись —
/// дело UI-слоя (`TaskPriority` в `DesignSystem`), Core от него не зависит.
/// Предок задачи в цепочке `ancestors`: нужен экрану карточки, чтобы
/// показать родителя и его название без дополнительных запросов.
public struct ApiTaskAncestor: Codable, Identifiable, Sendable, Hashable {
    public let id: String
    public let title: String
    public let parentId: String?

    enum CodingKeys: String, CodingKey {
        case id, title
        case parentId = "parent_id"
    }

    public init(id: String, title: String, parentId: String? = nil) {
        self.id = id
        self.title = title
        self.parentId = parentId
    }
}

public struct ApiTask: Codable, Identifiable, Sendable, Hashable {
    public let id: String
    public let title: String
    public let description: String?
    /// Желаемый результат: чем должен кончиться процесс карточки.
    public let expectedResult: String?
    public var titleDocument: JSONValue? = nil
    public var descriptionDocument: JSONValue? = nil
    public var descriptionRenderBlocks: JSONValue? = nil
    /// `'YYYY-MM-DD' | nil` — календарная дата, см. `DateFormats.calendarDate`.
    public let dueDate: String?
    public let projectId: String?
    public let priority: Int
    public let assigneeId: String?
    public let creatorId: String?
    public let status: TaskStatus
    public let artifactFolderId: Int?
    public let createdAt: String?
    public let updatedAt: String?
    public let completedAt: String?
    /// Архив независим от завершения и принадлежности проекту.
    public let archivedAt: String?
    public var isArchived: Bool { archivedAt != nil }
    public let agentState: AgentState?
    /// Состояние ветки по дочерним карточкам (сервер, `branch_agent_state`):
    /// родитель ждёт, пока работают дочерние, но в списках он тоже «в работе»
    /// — как в шапке карточки (владелец 20.10.2026).
    public var branchAgentState: AgentState? = nil
    /// Что показывать подписью в строках списков: своё состояние, а если его
    /// нет — состояние ветки.
    public var listAgentState: AgentState? { agentState ?? branchAgentState }
    public let agentHeartbeatAt: String?
    public let position: Int?
    public let agentSessionId: String?
    /// `'HH:MM'` локальное, nil = задача без времени в календаре.
    public let startTime: String?
    public let durationMin: Int?
    public let pinned: Bool
    /// Есть только в живой БД, НЕ создаётся системой миграций (spec §12 п.6) —
    /// на свежесозданной с нуля базе может отсутствовать вовсе.
    public let parentId: String?
    /// Ключ инцидента, под который система завела карточку починки.
    /// Пусто — обычная задача. По нему «Все задачи» уводит такие карточки в
    /// подзаголовок «Карточки работ» (владелец 08.11.2026).
    public let incidentKey: String?
    /// Готовность к самозахвату (миграция 026, карточки d598de9f/dc669154/04426aeb).
    /// Поднимает только владелец трекера; пока false — claim отклоняется.
    public let readyForPickup: Bool
    /// Когда подняли (`SQLite UTC`).
    public let readySetAt: String?
    /// id учётки, кто поднял.
    public let readySetBy: String?
    /// Новая карточка по умолчанию проходит Reviewer; старые — direct owner-flow.
    public let requiresReviewerReview: Bool
    /// «Нужно глубокое исследование» (миграция 052, сервер New-Todoist) —
    /// галочка владельца, по ней запускается серверный конвейер исследования.
    /// Старые ответы поля не содержат — `decodeIntBool` даёт false.
    public let needsResearch: Bool
    /// Повтор карточки: none|daily|weekdays|weekly|monthly.
    public let runRepeat: String?
    /// До какой даты повторять (ISO-дата); nil — постоянно.
    public let repeatUntil: String?
    /// Сколько дочерних задач у этой (`parent_id = t.id`), независимо от их
    /// статуса — для ярлыка «есть дочерние» в строке списка (владелец
    /// 28.09.2026). Дешёвый коррелированный подзапрос на сервере
    /// (TASK_COLUMNS), не отдельный вызов.
    public let childrenCount: Int
    /// Вид задачи (владелец 16.11.2026): название рутины, которая создала
    /// карточку. `nil` — обычная карточка. Сервер считает это поле в выдаче
    /// (`routine_title`), клиент только показывает ярлык «рутина»: рутина —
    /// запланированная автоматика, а не карточка, которую завёл автомат.
    public let routineTitle: String?
    /// Расписание живёт в карточке (владелец 05.12.2026): тип правила,
    /// выражение и время приходят с сервера, клиент только подписывает.
    public let routineRuleKind: String?
    public let routineRuleExpr: String?
    public let routineTimeLocal: String?
    /// Есть ли у задачи УТВЕРЖДЁННЫЙ collaboration plan (LOCK-246/247) —
    /// для ярлыка «есть план» в строке списка. Тот же приём, что и
    /// childrenCount.
    public let hasCollaborationPlan: Bool
    /// Один ответственный по плану (id учётки роли): кто сейчас в работе, иначе
    /// ближайший несданный шаг, иначе последний. Считает сервер (TASK_COLUMNS).
    public let planResponsibleId: String?
    /// Вся бригада плана (id учёток ролей по порядку шагов) — только когда все шаги сданы.
    public let planTeam: [String]
    public let planResponsibleAvatarUrl: String?
    public let planTeamAvatarUrls: [String]
    /// `ai` / `human` — портрет-круг рисуем только агентам.
    public let assigneeType: String?
    /// 1 — серия повтора уже завершена (следующее вхождение не создавать),
    /// 0 — ещё идёт. Признак воркера, владельцу виден для «Продлить на год».
    public let recurrenceSpawned: Int?

    // MARK: Derived (hydrateTask()/withAgentStale())

    /// `agent_heartbeat_at` старше 15 минут при непустом `agent_state`
    /// («агент пропал») — ОТДЕЛЬНОЕ число от аренды `LEASE_MINUTES=5`, не путать.
    public let agentStale: Bool?
    /// Критик проверил и одобрил текущую сдачу (сервер считает сам, только для
    /// «На проверке») — рядом с подписью состояния рисуется `TFCriticApprovedMark`.
    public let criticApproved: Bool?
    /// Почему карточка заблокирована — словами сервера; nil — причины нет.
    public let blockedReason: String?
    public let agentStartedAt: String?
    /// ТОЛЬКО в `GET /api/tasks` (список), завязано на текущую сессию.
    public let mine: Bool?
    public let assigneeName: String?
    public let assigneeColor: String?
    public let assigneeAvatarUrl: String?
    public let assigneeInitials: String?
    /// Кто завёл карточку. Владелец 14.09.2026: «почему я не вижу в
    /// карточке, кто создаёт карточки». Раньше приходил только
    /// `creator_id`, по которому на экране ничего не покажешь. Нужно это с
    /// тех пор, как карточки заводит не только владелец: их создают роли и
    /// разбор надиктовки.
    public let creatorName: String?
    public let creatorColor: String?
    public let creatorAvatarUrl: String?
    public let creatorInitials: String?
    public let projectName: String?
    public let projectColor: String?
    public let labels: [ApiLabel]
    public let subtasks: [ApiSubtask]
    /// Сколько шагов у задачи и сколько из них сделано — приходит вместо
    /// самих подзадач в лёгкой проекции списка (29.10.2026, «телефон — чисто
    /// окошко»). Подзадачи были 1,85 МБ из 2,9 МБ ответа списка, а строка
    /// рисует только чип «2/5 шагов».
    ///
    /// На старом сервере этих полей нет, и тогда шаги считаются по
    /// `subtasks` — так клиент работает и со старым, и с новым сервером.
    public let subtaskTotal: Int?
    /// Сколько шагов сделано (см. `subtaskTotal`).
    public let subtaskDone: Int?
    /// Только `GET /api/tasks/:id` — дочерние задачи (`parent_id` = этот id).
    public let children: [ApiTask]?
    /// Только `GET /api/tasks/:id` — вся цепочка предков от корня к
    /// непосредственному родителю. Приходит одним запросом: раньше клиент
    /// поднимался по дереву и запрашивал задачу на каждого предка по очереди,
    /// из-за чего карточка открывалась долго (владелец 17.10.2026).
    public let ancestors: [ApiTaskAncestor]?
    /// Только `GET /api/tasks/:id`.
    public let comments: [ApiComment]?
    /// Только `GET /api/tasks/:id`.
    public let events: [ApiTaskEvent]?
    /// Только `GET /api/tasks/:id` — чаты, привязанные к этой задаче. Нужны
    /// карточке для перехода «Чат по задаче»; сам чат в карточке не рисуется
    /// (владелец 21.09.2026, LOCK-195).
    public let chats: [ApiTaskChat]?
    /// Только `GET /api/tasks/:id` — файлы самой задачи (`kind='task'`).
    public let attachments: [ApiAttachment]?
    /// Спек 1.2, 1.2.10 — лесенка модели. Только `GET /api/tasks/:id`. На
    /// старых задачах (созданных до спек 1.2) поле отсутствует в ответе —
    /// UI просто не рисует индикатор. Тип и история в `AttemptLadder.swift`.
    public let attemptLadder: ApiAttemptLadder?
    /// Логическая роль задачи: `dispatched_role`, иначе `owner_selected_role`,
    /// иначе пусто (LOCK-178). Сервер отдаёт её строкой в `GET /api/tasks/:id`,
    /// чтобы клиент не гадал по двум колонкам. Пусто — роль ещё не выбрана.
    public let role: String?
    /// Выбор владельца (кто из ролей должен исполнять) и зафиксированная
    /// диспетчером роль — сырыми колонками. Читаем их отдельно: на живом
    /// сервере вычисленное `role` может оказаться пустым, хотя
    /// `owner_selected_role` записан, и тогда пикер исполнителя показывал бы
    /// «Автоматически» вместо выбранной роли.
    public let ownerSelectedRole: String?
    public let dispatchedRole: String?
    /// Роль, подобранная при постановке (Помощником владельца) или диспетчером, до
    /// раздачи. Отдельно от `effectiveRole`: её показывает только карточка
    /// черновика в чате — там исполнитель виден ещё до запуска.
    public let machineSelectedRole: String?
    /// «Ждёт ответа владельца» (владелец 19.11.2026, сервер `bc01e176`): роль
    /// задала вопрос комментарием и стоит. Отдельный статус, НЕ `blocked`:
    /// работа не сломалась. Списки отдают его числом `0|1`, карточка —
    /// булевым; старые ответы поля не содержат (`decodeIntBool` → false).
    public let awaitingOwner: Bool
    /// Статус слияния как у pull request (владелец 20.11.2026, сервер `36d9ace1`):
    /// `merging` — сливается, `merged` — влито в main на GitHub, `problem` —
    /// слияние не прошло. Нет поля или `nil` — слияния нет.
    public let mergeStatus: String?
    /// Текст вопроса владельцу рядом со статусом (только карточка).
    public let clarificationQuestion: String?

    /// Роль для показа/выбора: зафиксированная диспетчером важнее выбора
    /// владельца, но если обе пусты — `nil`. Падать на вычисленное `role` не
    /// полагаемся.
    public var effectiveRole: String? {
        for candidate in [dispatchedRole, ownerSelectedRole, role] {
            if let candidate, !candidate.isEmpty { return candidate }
        }
        return nil
    }

    enum CodingKeys: String, CodingKey {
        case id, title, description
        case expectedResult = "expected_result"
        case titleDocument = "title_document"
        case descriptionDocument = "description_document"
        case descriptionRenderBlocks = "description_blocks"
        case dueDate = "due_date"
        case projectId = "project_id"
        case priority
        case assigneeId = "assignee_id"
        case creatorId = "creator_id"
        case status
        case artifactFolderId = "artifact_folder_id"
        case createdAt = "created_at"
        case updatedAt = "updated_at"
        case completedAt = "completed_at"
        case archivedAt = "archived_at"
        case agentState = "agent_state"
        case branchAgentState = "branch_agent_state"
        case agentHeartbeatAt = "agent_heartbeat_at"
        case position
        case agentSessionId = "agent_session_id"
        case startTime = "start_time"
        case durationMin = "duration_min"
        case pinned
        case parentId = "parent_id"
        case incidentKey = "incident_key"
        case readyForPickup = "ready_for_pickup"
        case readySetAt = "ready_set_at"
        case readySetBy = "ready_set_by"
        case requiresReviewerReview = "requires_reviewer_review"
        case needsResearch = "needs_research"
        case runRepeat = "run_repeat"
        case repeatUntil = "repeat_until"
        case recurrenceSpawned = "recurrence_spawned"
        case childrenCount = "children_count"
        case hasCollaborationPlan = "has_collaboration_plan"
        case routineTitle = "routine_title"
        case routineRuleKind = "routine_rule_kind"
        case routineRuleExpr = "routine_rule_expr"
        case routineTimeLocal = "routine_time_local"
        case planResponsibleId = "plan_responsible_id"
        case planTeam = "plan_team"
        case planResponsibleAvatarUrl = "plan_responsible_avatar_url"
        case planTeamAvatarUrls = "plan_team_avatar_urls"
        case assigneeType = "assignee_type"
        case agentStale = "agent_stale"
        case criticApproved = "critic_approved"
        case blockedReason = "blocked_reason"
        case agentStartedAt = "agent_started_at"
        case mine
        case assigneeName = "assignee_name"
        case assigneeColor = "assignee_color"
        case assigneeAvatarUrl = "assignee_avatar_url"
        case assigneeInitials = "assignee_initials"
        case creatorName = "creator_name"
        case creatorColor = "creator_color"
        case creatorAvatarUrl = "creator_avatar_url"
        case creatorInitials = "creator_initials"
        case projectName = "project_name"
        case projectColor = "project_color"
        case labels, subtasks, children, ancestors, comments, events, chats, attachments
        case subtaskTotal = "subtask_total"
        case subtaskDone = "subtask_done"
        case attemptLadder = "attempt_ladder"
        case role
        case ownerSelectedRole = "owner_selected_role"
        case dispatchedRole = "dispatched_role"
        case machineSelectedRole = "machine_selected_role"
        case awaitingOwner = "awaiting_owner"
        case mergeStatus = "merge_status"
        case clarificationQuestion = "clarification_question"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        title = try c.decode(String.self, forKey: .title)
        description = try c.decodeIfPresent(String.self, forKey: .description)
        expectedResult = try c.decodeIfPresent(String.self, forKey: .expectedResult)
        titleDocument = try c.decodeIfPresent(JSONValue.self, forKey: .titleDocument)
        descriptionDocument = try c.decodeIfPresent(JSONValue.self, forKey: .descriptionDocument)
        descriptionRenderBlocks = try c.decodeIfPresent(JSONValue.self, forKey: .descriptionRenderBlocks)
        dueDate = try c.decodeIfPresent(String.self, forKey: .dueDate)
        projectId = try c.decodeIfPresent(String.self, forKey: .projectId)
        priority = try c.decodeIfPresent(Int.self, forKey: .priority) ?? 1
        assigneeId = try c.decodeIfPresent(String.self, forKey: .assigneeId)
        creatorId = try c.decodeIfPresent(String.self, forKey: .creatorId)
        status = try c.decode(TaskStatus.self, forKey: .status)
        artifactFolderId = try c.decodeIfPresent(Int.self, forKey: .artifactFolderId)
        createdAt = try c.decodeIfPresent(String.self, forKey: .createdAt)
        updatedAt = try c.decodeIfPresent(String.self, forKey: .updatedAt)
        completedAt = try c.decodeIfPresent(String.self, forKey: .completedAt)
        archivedAt = try c.decodeIfPresent(String.self, forKey: .archivedAt)
        agentState = try c.decodeIfPresent(AgentState.self, forKey: .agentState)
        branchAgentState = try? c.decodeIfPresent(AgentState.self, forKey: .branchAgentState)
        agentHeartbeatAt = try c.decodeIfPresent(String.self, forKey: .agentHeartbeatAt)
        position = try c.decodeIfPresent(Int.self, forKey: .position)
        agentSessionId = try c.decodeIfPresent(String.self, forKey: .agentSessionId)
        startTime = try c.decodeIfPresent(String.self, forKey: .startTime)
        durationMin = try c.decodeIfPresent(Int.self, forKey: .durationMin)
        pinned = try c.decodeIntBool(forKey: .pinned)
        parentId = try c.decodeIfPresent(String.self, forKey: .parentId)
        incidentKey = try c.decodeIfPresent(String.self, forKey: .incidentKey)
        // Сервер отдаёт `ready_for_pickup` как INTEGER (0/1) — не Boolean,
        // чтобы поле дефолтом было 0 в существующих строках после миграции.
        // Используем тот же приём `decodeIntBool`, что и `pinned` выше.
        readyForPickup = try c.decodeIntBool(forKey: .readyForPickup)
        readySetAt = try c.decodeIfPresent(String.self, forKey: .readySetAt)
        readySetBy = try c.decodeIfPresent(String.self, forKey: .readySetBy)
        requiresReviewerReview = try c.decodeIntBool(forKey: .requiresReviewerReview)
        needsResearch = try c.decodeIntBool(forKey: .needsResearch)
        runRepeat = try c.decodeIfPresent(String.self, forKey: .runRepeat)
        repeatUntil = try c.decodeIfPresent(String.self, forKey: .repeatUntil)
        recurrenceSpawned = try c.decodeIfPresent(Int.self, forKey: .recurrenceSpawned)
        childrenCount = try c.decodeIfPresent(Int.self, forKey: .childrenCount) ?? 0
        hasCollaborationPlan = try c.decodeIntBool(forKey: .hasCollaborationPlan)
        let routine = try c.decodeIfPresent(String.self, forKey: .routineTitle)
        routineTitle = (routine?.isEmpty == false) ? routine : nil
        routineRuleKind = try c.decodeIfPresent(String.self, forKey: .routineRuleKind)
        routineRuleExpr = try c.decodeIfPresent(String.self, forKey: .routineRuleExpr)
        routineTimeLocal = try c.decodeIfPresent(String.self, forKey: .routineTimeLocal)
        planResponsibleId = try c.decodeIfPresent(String.self, forKey: .planResponsibleId)
        planTeam = (try c.decodeIfPresent(String.self, forKey: .planTeam))?.split(separator: ",").map(String.init) ?? []
        planResponsibleAvatarUrl = try c.decodeIfPresent(String.self, forKey: .planResponsibleAvatarUrl)
        planTeamAvatarUrls = (try c.decodeIfPresent(String.self, forKey: .planTeamAvatarUrls))?.split(separator: ",", omittingEmptySubsequences: false).map(String.init) ?? []
        assigneeType = try c.decodeIfPresent(String.self, forKey: .assigneeType)
        agentStale = try c.decodeIfPresent(Bool.self, forKey: .agentStale)
        criticApproved = try c.decodeIfPresent(Bool.self, forKey: .criticApproved)
        blockedReason = try c.decodeIfPresent(String.self, forKey: .blockedReason)
        agentStartedAt = try c.decodeIfPresent(String.self, forKey: .agentStartedAt)
        mine = try c.decodeIfPresent(Bool.self, forKey: .mine)
        assigneeName = try c.decodeIfPresent(String.self, forKey: .assigneeName)
        assigneeColor = try c.decodeIfPresent(String.self, forKey: .assigneeColor)
        assigneeAvatarUrl = try c.decodeIfPresent(String.self, forKey: .assigneeAvatarUrl)
        assigneeInitials = try c.decodeIfPresent(String.self, forKey: .assigneeInitials)
        creatorName = try c.decodeIfPresent(String.self, forKey: .creatorName)
        creatorColor = try c.decodeIfPresent(String.self, forKey: .creatorColor)
        creatorAvatarUrl = try c.decodeIfPresent(String.self, forKey: .creatorAvatarUrl)
        creatorInitials = try c.decodeIfPresent(String.self, forKey: .creatorInitials)
        projectName = try c.decodeIfPresent(String.self, forKey: .projectName)
        projectColor = try c.decodeIfPresent(String.self, forKey: .projectColor)
        labels = try c.decodeIfPresent([ApiLabel].self, forKey: .labels) ?? []
        subtasks = try c.decodeIfPresent([ApiSubtask].self, forKey: .subtasks) ?? []
        subtaskTotal = try c.decodeIfPresent(Int.self, forKey: .subtaskTotal)
        subtaskDone = try c.decodeIfPresent(Int.self, forKey: .subtaskDone)
        children = try c.decodeIfPresent([ApiTask].self, forKey: .children)
        ancestors = try c.decodeIfPresent([ApiTaskAncestor].self, forKey: .ancestors)
        comments = try c.decodeIfPresent([ApiComment].self, forKey: .comments)
        events = try c.decodeIfPresent([ApiTaskEvent].self, forKey: .events)
        chats = try c.decodeIfPresent([ApiTaskChat].self, forKey: .chats)
        attachments = try c.decodeIfPresent([ApiAttachment].self, forKey: .attachments)
        attemptLadder = try c.decodeIfPresent(ApiAttemptLadder.self, forKey: .attemptLadder)
        let roleValue = try c.decodeIfPresent(String.self, forKey: .role)
        role = (roleValue?.isEmpty == false) ? roleValue : nil
        let ownerRole = try c.decodeIfPresent(String.self, forKey: .ownerSelectedRole)
        ownerSelectedRole = (ownerRole?.isEmpty == false) ? ownerRole : nil
        let dispatched = try c.decodeIfPresent(String.self, forKey: .dispatchedRole)
        dispatchedRole = (dispatched?.isEmpty == false) ? dispatched : nil
        let machine = try c.decodeIfPresent(String.self, forKey: .machineSelectedRole)
        machineSelectedRole = (machine?.isEmpty == false) ? machine : nil
        awaitingOwner = try c.decodeIntBool(forKey: .awaitingOwner)
        let merge = try c.decodeIfPresent(String.self, forKey: .mergeStatus)
        mergeStatus = (merge?.isEmpty == false) ? merge : nil
        let question = try c.decodeIfPresent(String.self, forKey: .clarificationQuestion)
        clarificationQuestion = (question?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false) ? question : nil
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(title, forKey: .title)
        try c.encodeIfPresent(description, forKey: .description)
        try c.encodeIfPresent(titleDocument, forKey: .titleDocument)
        try c.encodeIfPresent(descriptionDocument, forKey: .descriptionDocument)
        try c.encodeIfPresent(descriptionRenderBlocks, forKey: .descriptionRenderBlocks)
        try c.encodeIfPresent(dueDate, forKey: .dueDate)
        try c.encodeIfPresent(projectId, forKey: .projectId)
        try c.encode(priority, forKey: .priority)
        try c.encodeIfPresent(assigneeId, forKey: .assigneeId)
        try c.encodeIfPresent(creatorId, forKey: .creatorId)
        try c.encode(status, forKey: .status)
        try c.encodeIfPresent(artifactFolderId, forKey: .artifactFolderId)
        try c.encodeIfPresent(createdAt, forKey: .createdAt)
        try c.encodeIfPresent(updatedAt, forKey: .updatedAt)
        try c.encodeIfPresent(completedAt, forKey: .completedAt)
        try c.encodeIfPresent(agentState, forKey: .agentState)
        try c.encodeIfPresent(branchAgentState, forKey: .branchAgentState)
        try c.encodeIfPresent(agentHeartbeatAt, forKey: .agentHeartbeatAt)
        try c.encodeIfPresent(position, forKey: .position)
        try c.encodeIfPresent(agentSessionId, forKey: .agentSessionId)
        try c.encodeIfPresent(startTime, forKey: .startTime)
        try c.encodeIfPresent(durationMin, forKey: .durationMin)
        try c.encode(pinned ? 1 : 0, forKey: .pinned)
        try c.encodeIfPresent(parentId, forKey: .parentId)
        try c.encode(readyForPickup ? 1 : 0, forKey: .readyForPickup)
        try c.encodeIfPresent(readySetAt, forKey: .readySetAt)
        try c.encodeIfPresent(readySetBy, forKey: .readySetBy)
        try c.encode(requiresReviewerReview ? 1 : 0, forKey: .requiresReviewerReview)
        try c.encode(needsResearch ? 1 : 0, forKey: .needsResearch)
        try c.encodeIfPresent(runRepeat, forKey: .runRepeat)
        try c.encodeIfPresent(repeatUntil, forKey: .repeatUntil)
        try c.encodeIfPresent(recurrenceSpawned, forKey: .recurrenceSpawned)
        try c.encode(childrenCount, forKey: .childrenCount)
        try c.encode(hasCollaborationPlan ? 1 : 0, forKey: .hasCollaborationPlan)
        try c.encodeIfPresent(routineTitle, forKey: .routineTitle)
        try c.encodeIfPresent(routineRuleKind, forKey: .routineRuleKind)
        try c.encodeIfPresent(routineRuleExpr, forKey: .routineRuleExpr)
        try c.encodeIfPresent(routineTimeLocal, forKey: .routineTimeLocal)
        try c.encodeIfPresent(planResponsibleId, forKey: .planResponsibleId)
        if !planTeam.isEmpty { try c.encode(planTeam.joined(separator: ","), forKey: .planTeam) }
        try c.encodeIfPresent(planResponsibleAvatarUrl, forKey: .planResponsibleAvatarUrl)
        if !planTeamAvatarUrls.isEmpty { try c.encode(planTeamAvatarUrls.joined(separator: ","), forKey: .planTeamAvatarUrls) }
        try c.encodeIfPresent(assigneeType, forKey: .assigneeType)
        try c.encodeIfPresent(agentStale, forKey: .agentStale)
        try c.encodeIfPresent(criticApproved, forKey: .criticApproved)
        try c.encodeIfPresent(blockedReason, forKey: .blockedReason)
        try c.encodeIfPresent(agentStartedAt, forKey: .agentStartedAt)
        try c.encodeIfPresent(mine, forKey: .mine)
        try c.encodeIfPresent(assigneeName, forKey: .assigneeName)
        try c.encodeIfPresent(assigneeColor, forKey: .assigneeColor)
        try c.encodeIfPresent(assigneeAvatarUrl, forKey: .assigneeAvatarUrl)
        try c.encodeIfPresent(assigneeInitials, forKey: .assigneeInitials)
        try c.encodeIfPresent(creatorName, forKey: .creatorName)
        try c.encodeIfPresent(creatorColor, forKey: .creatorColor)
        try c.encodeIfPresent(creatorAvatarUrl, forKey: .creatorAvatarUrl)
        try c.encodeIfPresent(creatorInitials, forKey: .creatorInitials)
        try c.encodeIfPresent(projectName, forKey: .projectName)
        try c.encodeIfPresent(projectColor, forKey: .projectColor)
        try c.encode(labels, forKey: .labels)
        try c.encode(subtasks, forKey: .subtasks)
        try c.encodeIfPresent(subtaskTotal, forKey: .subtaskTotal)
        try c.encodeIfPresent(subtaskDone, forKey: .subtaskDone)
        try c.encodeIfPresent(children, forKey: .children)
        try c.encodeIfPresent(ancestors, forKey: .ancestors)
        try c.encodeIfPresent(comments, forKey: .comments)
        try c.encodeIfPresent(events, forKey: .events)
        try c.encodeIfPresent(attachments, forKey: .attachments)
        try c.encodeIfPresent(attemptLadder, forKey: .attemptLadder)
        try c.encodeIfPresent(role, forKey: .role)
        try c.encodeIfPresent(ownerSelectedRole, forKey: .ownerSelectedRole)
        try c.encodeIfPresent(dispatchedRole, forKey: .dispatchedRole)
        try c.encodeIfPresent(machineSelectedRole, forKey: .machineSelectedRole)
        try c.encode(awaitingOwner ? 1 : 0, forKey: .awaitingOwner)
        try c.encodeIfPresent(mergeStatus, forKey: .mergeStatus)
        try c.encodeIfPresent(clarificationQuestion, forKey: .clarificationQuestion)
    }

    // MARK: Удобные вычисляемые даты (raw-строки остаются полями — см. DateFormats)

    public var createdAtDate: Date? { DateFormats.sqliteUTC(createdAt) }
    public var updatedAtDate: Date? { DateFormats.sqliteUTC(updatedAt) }
    public var completedAtDate: Date? { DateFormats.sqliteUTC(completedAt) }
    /// Срок задачи — календарный день (spec/API.md §1), поэтому разбирается
    /// в зоне ЗАДАЧИ (Москва), а не в UTC и не в зоне устройства: полночь
    /// московского дня в пикере показывалась на телефонах западнее Москвы
    /// предыдущим числом. Владелец дня — `TaskDay`.
    public var dueDateAsDate: Date? { TaskDay.date(from: dueDate) }
    /// «Сегодня» — по Москве (spec/SCREENS-1.md §4.1), как на сервере.
    public var isDueToday: Bool { dueDate == TaskDay.todayString() }
}

extension ApiTask {
    /// Сколько шагов показать в строке списка.
    ///
    /// В лёгкой проекции списка (29.10.2026) подзадачи не присылаются вовсе —
    /// приходят два числа. На старом сервере чисел нет, и тогда шаги считаются
    /// по `subtasks`. Оба пути дают одно и то же, поэтому строка списка не
    /// знает, с какого сервера пришли данные.
    var listSubtasksTotal: Int? {
        if let subtaskTotal { return subtaskTotal }
        return subtasks.isEmpty ? nil : subtasks.count
    }
    /// Сколько шагов сделано (см. `listSubtasksTotal`).
    var listSubtasksDone: Int? {
        if let subtaskDone { return subtaskDone }
        return subtasks.isEmpty ? nil : subtasks.filter(\.done).count
    }

    /// Кого показывать аватаркой в строке списка: настоящего исполнителя,
    /// а если его нет — одного ответственного по плану (см. `planResponsibleId`).
    /// Картинка аватара с сервера (`avatar_url`): исполнителя, а если его нет — ответственного по плану.
    var rowAvatarURL: String? { assigneeId != nil ? assigneeAvatarUrl : planResponsibleAvatarUrl }
    var rowAvatarTeamURLs: [String] { rowAvatarTeam.isEmpty ? [] : planTeamAvatarUrls }
    /// Агенту — круглый портрет; человеку — фото как раньше (вписанное, скруглённый квадрат).
    var rowAvatarPortrait: Bool { assigneeId == nil || assigneeType == "ai" }
    var rowAvatarID: String? { assigneeId ?? planResponsibleId ?? planTeam.first }
    /// Больше одного — аватар листает бригаду по очереди (все шаги сданы).
    var rowAvatarTeam: [String] { assigneeId == nil && planResponsibleId == nil ? planTeam : [] }
    var rowAvatarInitials: String? {
        if assigneeId != nil { return assigneeInitials }
        return rowAvatarID != nil ? "Р" : nil
    }
}
