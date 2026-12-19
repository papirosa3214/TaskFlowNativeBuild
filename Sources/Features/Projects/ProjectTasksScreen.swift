import SwiftUI
import UIKit
import os

// «Задачи проекта» — spec/SCREENS-2.md §8, `/projects/:id`. Сверено построчно
// с живым `src/screens/ProjectTasksScreen.tsx` 31.08.2026.
//
// ⚠️ КОНТРАКТНАЯ ДЫРА (не мой файл чинить, в отчёте оркестратору): «+» в
// шапке в вебе ведёт на `/task/new?project=id` — с предзаполненным проектом.
// `AppRoute.taskCreate` пока не несёт `projectID`, поля
// «проект» там нет — веду на пустую форму без предзаполнения, пользователь
// выберет проект вручную.
//
// Кнопка «Документация» (`ProjectNotesSection`) раньше вела на голый `.notes`
// без параметра — так же, как в вебе, но там это не мешало (веб-код умеет
// подсветить нужную папку иначе). На native это выглядело как переход в
// произвольный несвязанный корень Дневника — просьба владельца 03.09.2026
// («переносит не туда, куда надо»). Заведён `AppRoute.noteFolder(folderID:)`
// сверх контракта (`.notes` без параметра не тронут) — `NotesScreen` теперь
// умеет открыться сразу на нужной папке.
struct ProjectTasksScreen: View {
    /// `nil` — общий список всех задач, включая задачи без проекта.
    let projectID: String?
    @Environment(ProjectStore.self) private var projectStore
    @Environment(TaskStore.self) private var taskStore
    @Environment(SessionStore.self) private var session
    @State private var relationshipTasks: [ApiTask] = []
    @State private var showFiles = false
    /// Карточки плана по id карточки: один пакет `GET /api/coordination/executors?ids=…`
    /// на экран, не по запросу на строку (спецификация
    /// `note://2b6bbb9a-4dc3-428c-af46-af4b445f2401`, контракт батча —
    /// `server/src/routes/coordination.ts:733`). Черновик плана тут тоже есть:
    /// команда видна до утверждения (владелец 19.11.2026).
    @State private var planCards: [String: TaskPlanCardData] = [:]
    @State private var workflowPreview: TaskPreviewWorkflow?
    @State private var descriptionTask: ApiTask?
    @State private var graphTask: ApiTask?

    private let apiClient = APIClient()
    private let logger = Logger(subsystem: "com.taskflow.apiclient", category: "project-tasks")

    @State private var pendingDetail: String?
    /// Раскрытые родительские задачи (шеврон слева у строки). Дочерние берутся
    /// из `relationshipTasks` — там лежит весь список с потомками.
    @State private var expandedIDs: Set<String> = []
    /// Фильтр списка; помнится по проекту.
    @State private var filter: ProjectTaskFilter = .open
    @AppStorage("tasks.directory.presentation") private var presentation: TaskDirectoryPresentation = .list
    private var showsAllProjects: Bool { projectID == nil }
    private var usesKanban: Bool { showsAllProjects && presentation == .kanban }
    private var isStatusFilter: Bool { showsAllProjects && ProjectTaskFilter.kanbanColumns.contains(filter) }
    private var taskSource: [ApiTask] { relationshipTasks.isEmpty ? taskStore.tasks : relationshipTasks }

    private var boardColumns: [ProjectTaskFilter] {
        isStatusFilter ? [filter] : ProjectTaskFilter.kanbanColumns
    }

    private func boardTasks(in column: ProjectTaskFilter) -> [ApiTask] {
        let matching = taskSource.filter(column.matches)
        return matching.filter { $0.pinned } + matching.filter { !$0.pinned }
    }
    private var availableFilters: [ProjectTaskFilter] {
        // Пункта «Выполненные» и «Все, включая выполненные» больше нет:
        // закрытые карточки живут в архиве (владелец 01.11.2026).
        showsAllProjects
            ? ProjectTaskFilter.allTasksCases
            : ProjectTaskFilter.allCases.filter { $0 != .waiting && $0 != .blocked && $0 != .all && $0 != .agentLost }
    }
    private var filterKey: String {
        showsAllProjects ? "all-projects.filter" : "project.filter.\(projectID ?? "all")"
    }

    @State private var showNewTask = false

    /// На проектах владелец — создатель проекта (он же владелец трекера).
    /// В этой роли доступны контекстные свайпы. Постоянное true, пока
    /// авторизация владельца не появится отдельным состоянием.
    private var isTaskOwner: Bool { true }

    /// Приватный проект скрыт от агентов; переключает только владелец (сервер иначе даст 403).
    private func setPrivate(_ value: Bool, for project: ApiProject) async {
        do {
            _ = try await apiClient.patchProject(id: project.id, fields: ["is_private": .bool(value)])
            await projectStore.load()
        } catch {
            logger.error("is_private: \(error.localizedDescription)")
        }
    }

    private var project: ApiProject? {
        guard let projectID else { return nil }
        return projectStore.projects.first { $0.id == projectID }
    }

    /// Закреплённые — единым блоком сверху, порядок внутри каждой группы не
    /// трогаем (два `filter`, НЕ `sorted(by:)` — `Array.sort` в Swift не
    /// гарантированно стабилен, а спека и веб-код требуют стабильность).
    private var tasks: [ApiTask] {
        let source = taskSource
        // Корни дерева: задача без родителя — и задача, чьего родителя нет в
        // этом наборе. Иначе её негде раскрыть и она пропадает из списка
        // целиком (владелец 08.11.2026: «я вижу только четыре задачи»).
        let rootIDs = TaskTreeVisibility.visibleRootIDs(source.map { ($0.id, $0.parentId) })
        // Самостоятельные списки не зависят от проектной привязки карточки.
        let inScope: (ApiTask) -> Bool = { showsAllProjects || $0.projectId == projectID }
        if isStatusFilter {
            // Каждая карточка попадает ровно в один статус. Родителя с другим
            // состоянием не добавляем как контекст: это нарушило бы исключительность.
            let matched = source.filter(filter.matches)
            return matched.filter { $0.pinned } + matched.filter { !$0.pinned }
        }
        if filter != .open {
            // Фильтр по состоянию: корень остаётся, если подходит он сам или кто-то из потомков.
            let byParent = Dictionary(grouping: source, by: \.parentId)
            func hit(_ t: ApiTask) -> Bool {
                filter.matchesInProject(t) || (byParent[t.id] ?? []).contains(where: hit)
            }
            let scoped = source.filter { inScope($0) && rootIDs.contains($0.id) && hit($0) }
            return scoped.filter { $0.pinned } + scoped.filter { !$0.pinned }
        }
        // Закрытая карточка уходит из списка целиком, даже если у неё остались
        // неотмеченные шаги: сервер закрывает карточку сам, шаги при этом не
        // отмечает, и она торчала в проекте зачёркнутой (владелец 12.10.2026).
        var openTreeIDs = Set(source.lazy.filter { $0.status == .active }.map(\.id))

        // Поднимаем признак открытой работы по всей цепочке родителей. В
        // проектном списке остаются только корневые задачи, а потомки живут в
        // разделе «Связанные задачи» — без дублирования на одном уровне.
        var didAddParent = true
        while didAddParent {
            didAddParent = false
            for task in source where openTreeIDs.contains(task.id) {
                if let parentID = task.parentId, openTreeIDs.insert(parentID).inserted {
                    didAddParent = true
                }
            }
        }

        let scoped = source.filter { task in
            inScope(task) && rootIDs.contains(task.id) && openTreeIDs.contains(task.id)
        }
        return scoped.filter { $0.pinned } + scoped.filter { !$0.pinned }
    }

    private var notFound: Bool {
        projectID != nil && !projectStore.isLoading && projectStore.errorMessage == nil && project == nil
    }

    /// Заголовок шапки. «Задачи» — режим обхода проектов, там названия
    /// проекта нет по определению.
    private var screenTitle: String {
        if showsAllProjects { return "Задачи" }
        return project?.name ?? "Проект"
    }

    private var emptyText: String {
        if filter != .open && filter != .all { return "Нет задач с выбранным статусом" }
        if showsAllProjects { return "Задач нет" }
        return "В проекте пока нет задач"
    }

    private var taskList: some View {
        List {
            Group {
                TFErrorBanner(projectStore.errorMessage, variant: .inline)
                TFErrorBanner(taskStore.errorMessage, variant: .inline)

                if projectStore.isLoading || taskStore.isLoading { TFLoading(.block) }

                if notFound {
                    notFoundView
                } else if projectID == nil || project != nil {
                    if tasks.isEmpty && !projectStore.isLoading && !taskStore.isLoading {
                        TFEmptyState(
                            icon: "tray",
                            text: emptyText
                        )
                        .padding(.horizontal, TFSpacing.xs)
                    } else {
                        Group {
                            ForEach(ordinaryTasks, id: \.id) { task in
                                treeRow(task, depth: 0)
                            }
                            // Карточки работ — задачи, заведённые системой под
                            // инцидент. Раньше они жили в «Состоянии системы»
                            // отдельной дверью; владелец 08.11.2026: искать работу
                            // в другом отделе он не должен, хватит подзаголовка.
                            if !workCardTasks.isEmpty {
                                // Раздел списка: в простом (plain) списке его
                                // заголовок залипает при прокрутке (владелец
                                // 13.11.2026: «как у проектов»).
                                Section {
                                    ForEach(workCardTasks, id: \.id) { task in
                                        treeRow(task, depth: 0)
                                    }
                                } header: {
                                    // Название — «Состояние системы» (владелец 13.11.2026).
                                    TFSectionHeader("Состояние системы")
                                        .padding(.horizontal, TFSpacing.md)
                                        .padding(.top, TFSpacing.sm)
                                        .accessibilityIdentifier("tasks.workCards.header")
                                        .hintAnchor(HintAnchorID.tasksWorkCards)
                                }
                            }
                        }
                    }

                    if let project {
                        ProjectNotesSection(project: project, onProjectPatched: { _ in
                            Task { await projectStore.load() }
                        })
                    }
                }

            }
            .listRowInsets(EdgeInsets())

        }
        .listStyle(.plain)
        .refreshable {
            await taskStore.load(silent: true)
            await refreshRelationshipTasks()
        }
    }

    var body: some View {
        Group {
            if usesKanban { kanbanBoard }
            else { taskList }
        }
        .tfScreenBackground()
        // Штатная шапка (просьба владельца 03.09.2026 — «нативные кнопки
        // везде одним элементом»). Была `DirectoryCompactHeader` (свой
        // ZStack) ради цветного кружка проекта перед заголовком —
        // `tfNativeHeader` такого слота не даёт (только `String`), но у
        // toolbar есть штатное место как раз под это: `.principal` меняет
        // содержимое заголовка на произвольное вью, сам разруливая место с
        // соседним «+» (тот самый наезд текста на кнопку, LOCK-060/061,
        // здесь в принципе невозможен на системном toolbar).
        .tfNativeHeader(screenTitle, caps: showsAllProjects)
        // Системное мягкое затухание под шапкой (владелец 18.12.2026): opaque
        // toolbarBackground его снимал — вернуть как было изначально.
        // Отмена решения владельца: непрозрачная шапка канбана — вернуть
        // системное затухание (слова владельца 18.12.2026).
        .tfSoftTopScrollEdge()
        .toolbar {
            if !showsAllProjects {
                ToolbarItem(placement: .principal) {
                    HStack(spacing: 6) {
                        if let project {
                            Circle().fill(Color(hex: project.color ?? TFHexDefault.unassigned)).frame(width: 10, height: 10)
                        }
                        Text(screenTitle)
                            .tfText(.title)
                            .foregroundStyle(Color.tfText)
                            .lineLimit(1)
                    }
                }
            }
            if project != nil || showsAllProjects {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    if showsAllProjects {
                        Button {
                            presentation = usesKanban ? .list : .kanban
                        } label: {
                            Image(systemName: usesKanban ? "rectangle.split.3x1" : "list.bullet")
                        }
                        .accessibilityLabel(usesKanban ? "Канбан" : "Список")
                        .accessibilityHint(usesKanban ? "Переключить на список" : "Переключить на канбан")
                        .accessibilityIdentifier("tasks.presentation")
                    }
                    Menu {
                        ForEach(availableFilters) { f in
                            Button {
                                filter = f
                                UserDefaults.standard.set(f.rawValue, forKey: filterKey)
                            } label: {
                                if filter == f {
                                    Label(f.title, systemImage: "checkmark")
                                } else {
                                    Label(f.title, systemImage: f.icon)
                                }
                            }
                        }
                        Divider()
                        Button { showNewTask = true } label: {
                            Label("Добавить задачу", systemImage: "plus")
                        }
                        if let project {
                            Button { showFiles = true } label: {
                                Label("Файлы проекта", systemImage: "folder")
                            }
                            Button { Task { await setPrivate(!project.isPrivate, for: project) } } label: {
                                Label(project.isPrivate ? "Сделать проект обычным" : "Сделать проект приватным",
                                      systemImage: project.isPrivate ? "eye" : "eye.slash")
                            }
                        }
                    } label: {
                        Image(systemName: "ellipsis")
                    }
                    .accessibilityLabel("Фильтр и действия")
                    .hintAnchor(showsAllProjects ? HintAnchorID.allTasksFilter : "project.tasks.filter")
                }
            }
        }
        .onAppear {
            if let raw = UserDefaults.standard.string(forKey: filterKey), let f = ProjectTaskFilter(rawValue: raw), availableFilters.contains(f) { filter = f }
        }
        .task {
            if projectStore.projects.isEmpty { await projectStore.load() }
            if taskStore.tasks.isEmpty { await taskStore.load() }
        }
        .task(id: "\(taskStore.tasksRevision):\(usesKanban)") {
            // Смена состояния шага приходит через TaskStore. Один отменяемый
            // batch после серии событий; секундный таймер Ганта сеть не трогает.
            do { try await Task.sleep(for: .milliseconds(250)) } catch { return }
            guard !Task.isCancelled else { return }
            await refreshRelationshipTasks()
        }
        .taskCardSheet(taskID: $pendingDetail)
        .task { await loadWorkflowPreview() }
        .tfSheet(item: $descriptionTask, detents: [.medium, .large]) { task in
            TaskDescriptionSheet(task: task) { _ in
                Task {
                    await taskStore.load(silent: true)
                    await refreshRelationshipTasks()
                }
            }
        }
        .fullScreenCover(item: $graphTask) { task in
            TaskWorkflowFullScreen(taskID: task.id)
        }
        .navigationDestination(isPresented: $showFiles) {
            if let project { ProjectFilesScreen(projectID: project.id, path: "", title: project.name) }
        }
        .onChange(of: pendingDetail) { previous, current in
            if previous != nil, current == nil {
                Task { await refreshRelationshipTasks() }
            }
        }
        .taskCreateFlow(isPresented: $showNewTask)
    }

    private var kanbanBoard: some View {
        VStack(spacing: 0) {
            TFErrorBanner(taskStore.errorMessage, variant: .inline)
            if taskStore.isLoading && taskSource.isEmpty {
                TFLoading(.block)
            } else {
                GeometryReader { proxy in
                    let width = min(320, max(224, proxy.size.width - TFSpacing.lg * 3))
                    ScrollView(.horizontal) {
                        LazyHStack(alignment: .top, spacing: TFSpacing.sm) {
                            ForEach(boardColumns) { column in
                                kanbanColumn(column, width: width, height: proxy.size.height)
                            }
                        }
                        .scrollTargetLayout()
                        .padding(.horizontal, TFSpacing.sm)
                        .background(alignment: .topLeading) {
                            KanbanScrollBounds(axis: .horizontal)
                                .frame(width: 0, height: 0)
                        }
                    }
                    .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
                    .kanbanHideNestedTopEdge()
                    .scrollTargetBehavior(.viewAligned(limitBehavior: .alwaysByOne))
                    .accessibilityIdentifier("tasks.kanban")
                }
            }
        }
    }

    private func kanbanColumn(_ column: ProjectTaskFilter, width: CGFloat, height: CGFloat) -> some View {
        let contents = boardTasks(in: column)
        return ScrollView(.vertical) {
            LazyVStack(alignment: .leading, spacing: TFSpacing.xs, pinnedViews: [.sectionHeaders]) {
                Section {
                    if contents.isEmpty {
                        Text("Нет задач")
                            .tfText(.meta)
                            .foregroundStyle(Color.tfSub)
                            .padding(.horizontal, TFSpacing.lg)
                            .padding(.vertical, TFSpacing.sm)
                    }
                    ForEach(contents, id: \.id) { task in
                        Button { descriptionTask = task } label: {
                            TaskPlanCardBody(
                                task: task,
                                categoryName: nil,
                                card: planCards[task.id],
                                workflowPreview: workflowPreview(for: task),
                                onOpenGraph: { graphTask = task }
                            )
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("tasks.kanban.card.\(task.id)")
                    }
                } header: {
                    kanbanColumnHeader(column, count: contents.count)
                }
            }
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .background(alignment: .topLeading) {
                KanbanScrollBounds(axis: .vertical)
                    .frame(width: 0, height: 0)
            }
        }
        .scrollBounceBehavior(.basedOnSize, axes: .vertical)
        // Затухание у верхней кромки колонки: родительский soft-edge на
        // горизонтальный ScrollView не распространяется на вложенную
        // вертикальную прокрутку (владелец 18.12.2026 — вернуть затухание).
        .tfSoftTopScrollEdge()
        .frame(width: width, height: height, alignment: .topLeading)
    }

    private func kanbanColumnHeader(_ column: ProjectTaskFilter, count: Int) -> some View {
        // Фон на всю ширину колонки, тот же `tfBackground`, что у навбара
        // (владелец 18.12.2026): иначе `fillsBackground` внутри TFSectionHeader
        // + внешний horizontal padding оставляли серую «плашку» уже шапки.
        TFSectionHeader(column.title, style: .inbox, leading: AnyView(
            Image(systemName: column.icon)
                .imageScale(.large)
                .foregroundStyle(column == .agentLost ? Color.tfCoral : Color.tfSub)
                .accessibilityHidden(true)
        ), fillsBackground: false, trailing: {
            AnyView(Text("\(count)")
                .tfText(.meta)
                .foregroundStyle(Color.tfSub))
        })
        .padding(.horizontal, TFSpacing.lg)
        .frame(maxWidth: .infinity, alignment: .leading)
        .tfScreenBackground()
        .accessibilityElement(children: .combine)
    }

    /// Обычные задачи и карточки работ (задачи под инцидент) одним списком,
    /// но разными группами. Разделённые группы есть только в общем списке:
    /// внутри проекта порядок прежний, без подзаголовков.
    private var splitTasks: (ordinary: [ApiTask], work: [ApiTask]) {
        guard showsAllProjects else { return (tasks, []) }
        return TaskWorkCards.split(tasks, incidentKey: { $0.incidentKey })
    }

    private var ordinaryTasks: [ApiTask] { splitTasks.ordinary }

    private var workCardTasks: [ApiTask] { splitTasks.work }

    /// Прямые потомки задачи; незакрытые впереди, порядок внутри групп стабильный.
    private func children(of task: ApiTask) -> [ApiTask] {
        if isStatusFilter { return [] }
        let byParent = Dictionary(grouping: relationshipTasks, by: \.parentId)
        func hit(_ t: ApiTask) -> Bool {
            filter.matchesInProject(t) || (byParent[t.id] ?? []).contains(where: hit)
        }
        let all = (byParent[task.id] ?? []).filter(hit)
        return all.filter { $0.status != .completed } + all.filter { $0.status == .completed }
    }

    /// Строка задачи + (если раскрыта) её дочерние. Ни шеврона, ни сдвига:
    /// раскрывается тапом по аватару родителя (владелец 06.10.2026), дочерние
    /// идут подряд без разделителей, разделители — между группами.
    private func treeRow(_ task: ApiTask, depth: Int) -> AnyView {
        let shortId = String(task.id.prefix(8))
        let swipeAction = ProjectTaskSwipeAction.action(
            for: task, isOwner: isTaskOwner, currentUserID: session.currentUser?.id
        )
        let kids = children(of: task)
        let isOpen = expandedIDs.contains(task.id) || (filter != .open && filter != .all && !kids.isEmpty)
        return AnyView(
            Group {
                DirectoryTaskRow(
                    index: shortId,
                    task: task,
                    isOwner: isTaskOwner,
                    onOpen: { descriptionTask = task },
                    onDelete: { Task { await deleteTask(task) } },
                    swipeAction: swipeAction,
                    onSwipeAction: { Task { await performSwipe(task: task, action: swipeAction) } },
                    onAvatarTap: kids.isEmpty ? nil : {
                        withAnimation(.snappy) {
                            if isOpen { expandedIDs.remove(task.id) } else { expandedIDs.insert(task.id) }
                        }
                    },
                    // Карточка плана передаётся любой строке — как в 4dcf2fab.
                    // Набор строк списка при этом не менялся (владелец 19.11.2026:
                    // фильтр не трогать, решение за владельцем).
                    planCard: planCards[task.id] ?? TaskPlanCardData(
                        planStatus: nil, steps: [], doneCount: 0, totalCount: 0, totalMinutes: nil
                    ),
                    workflowPreview: workflowPreview(for: task),
                    onOpenGraph: { graphTask = task },
                    categoryName: projectName(for: task),
                    isExpanded: isOpen
                )
                if isOpen {
                    ForEach(kids, id: \.id) { kid in
                        treeRow(kid, depth: depth + 1)
                    }
                }
            }
        )
    }

    /// Удаление строки из проектного списка. `TaskStore.delete` чистит только
    /// `taskStore.tasks`, а строки этого экрана рисуются из
    /// `relationshipTasks` (`tasks(includeChildren: true)`) — из-за этого
    /// удалённая задача оставалась на месте до ручного pull-to-refresh
    /// (владелец 19.09.2026: «после действия не исчезают, сам должен
    /// обновлять»). Гасим строку в обоих источниках и подтягиваем свежий
    /// список, чтобы пересчиталось дерево.
    private func deleteTask(_ task: ApiTask) async {
        _ = await taskStore.delete(taskId: task.id)
        relationshipTasks.removeAll { $0.id == task.id }
        await refreshRelationshipTasks()
    }

    /// Свайп-действие по строке проекта. «Запустить» — сервер поднимает флаг.
    /// Принять ревью — снять блокировку и закрыть задачу (как в TaskDetailViewModel).
    private func performSwipe(task: ApiTask, action: ProjectTaskSwipeAction?) async {
        guard let action else { return }
        do {
            switch action {
            case .complete:
                // complete покрывает «принять задачу» — и ревью, и просто
                // завершить. Если был ревью — сначала снимаем блокировку.
                if task.agentState == .review {
                    try await apiClient.approveCurrentTaskVersion(taskID: task.id)
                    _ = try await apiClient.setTaskAgentState(id: task.id, state: nil, comment: nil)
                }
                _ = try await apiClient.patchTask(id: task.id, fields: ["status": .string("completed")])
            case .restore:
                // Восстановление из архива — экран «Архив», здесь действие
                // невозможно: `action(for:)` для живых задач его не выдаёт.
                break
            }
            await taskStore.load(silent: true)
            await refreshRelationshipTasks()
        } catch {
            // Тихая ошибка: визуально строка просто не изменится. Подробный
            // тост для свайпа не показывается — это быстрый жест, и отдельная
            // обработка ошибок выглядит лишней (как в существующих свайпах).
        }
    }

    /// Превью рабочего процесса для карточек списка и канбана: один
    /// опубликованный шаблон на экран (как его выбирает карточка задачи).
    private func loadWorkflowPreview() async {
        guard workflowPreview == nil else { return }
        do {
            let templates = try await apiClient.factoryTemplates().filter { $0.status == "published" }
            guard let first = templates.first else { return }
            let template = try await apiClient.factoryTemplate(slug: first.slug)
            workflowPreview = TaskPreviewWorkflow(
                templateName: template.name,
                nodes: template.nodes.map { TaskPreviewNode(id: $0.key, title: $0.title, kind: $0.kind) },
                edges: (template.edges ?? []).map { TaskPreviewEdge(from: $0.from, to: $0.to) },
                doneCount: 0
            )
        } catch {
            // Превью графа в карточке — необязательное украшение списка.
        }
    }

    private func workflowPreview(for task: ApiTask) -> TaskPreviewWorkflow? {
        guard let workflowPreview else { return nil }
        return TaskPreviewWorkflow(
            templateName: workflowPreview.templateName,
            nodes: workflowPreview.nodes,
            edges: workflowPreview.edges,
            doneCount: planCards[task.id]?.doneCount ?? 0
        )
    }

    private func refreshRelationshipTasks() async {
        // В «Все задачи» — и служебные задачи под поломку: они встают под
        // подзаголовок «Состояние системы» (владелец 13.11.2026).
        // Выборка service включает и повторяющиеся карточки TaskFlow.
        // Они остаются здесь вместе с обычными и отложенными задачами.
        let fresh = try? await apiClient.tasks(
            includeChildren: true,
            service: showsAllProjects
        )
        guard !Task.isCancelled else { return }
        relationshipTasks = fresh ?? []
        await loadPlanSteps()
    }

    /// Полосы плана на все активные карточки экрана разом. Больше 50 карточек
    /// сервер не примет — идём пачками по 50. Ошибка сети не ломает список:
    /// просто нет плана, карточка остаётся шапкой.
    private func loadPlanSteps() async {
        // Спрашиваем все живые карточки, а не только с утверждённым планом:
        // черновой план команду тоже показывает (владелец 19.11.2026).
        let visibleTasks = usesKanban ? taskSource.filter(TaskVisibility.isLive) : tasks
        let ids = visibleTasks
            .filter { $0.status == .active }
            .map(\.id)
        guard !ids.isEmpty else {
            if !planCards.isEmpty { planCards = [:] }
            return
        }
        var fresh: [String: TaskPlanCardData] = [:]
        for chunk in stride(from: 0, to: ids.count, by: 50).map({ Array(ids[$0..<min($0 + 50, ids.count)]) }) {
            guard let batch = try? await apiClient.executorIntervals(taskIds: chunk) else { continue }
            guard !Task.isCancelled else { return }
            for card in batch {
                fresh[card.taskId] = TaskPlanCardData(
                    planStatus: card.planStatus,
                    // «На проверке» в полосах не бывает (владелец 19.11.2026).
                    steps: card.steps.filter { $0.state != "review" }.map { step in
                        TaskPlanStepLine(
                            id: step.subtaskId ?? step.planNodeKey ?? "\(card.taskId)-\(step.role ?? "step")",
                            roleKey: step.role,
                            roleTitle: step.roleTitle,
                            state: step.state,
                            done: step.done,
                            skipped: step.skipped,
                            startedAt: step.startedAt,
                            endedAt: step.endedAt,
                            position: step.position,
                            progress: step.progress,
                            waitingFor: step.waitingFor,
                            blockReason: step.blockReason,
                            reworkCount: step.reworkCount ?? 0,
                            isRework: step.isRework,
                            spans: (step.intervals ?? []).map {
                                TFPlanStepSpan(startedAt: $0.startedAt, endedAt: $0.endedAt)
                            }
                        )
                    },
                    doneCount: card.doneCount ?? 0,
                    totalCount: card.totalCount ?? card.steps.count,
                    totalMinutes: card.totalMinutes
                )
            }
        }
        guard !Task.isCancelled else { return }
        planCards = fresh
    }

    /// Проектная плашка остаётся только при прямом открытии проекта.
    private func projectName(for task: ApiTask) -> String? {
        guard projectID != nil, let projectID = task.projectId else { return nil }
        return projectStore.projects.first { $0.id == projectID }?.name
    }

    private var notFoundView: some View {
        VStack(spacing: TFSpacing.md) {
            Text("Проект не найден — возможно, он удалён.")
                .tfText(.action)
                .foregroundStyle(Color.tfSub)
            // Ссылки на список проектов больше нет: раздел «Проекты» убран из
            // клиента (владелец 05.12.2026), группировка — в самих задачах.
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, TFSpacing.xl)
    }
}

private enum TaskDirectoryPresentation: String, Hashable {
    case list, kanban
}


private extension View {
    /// У вложенных ScrollView канбана гасим свой top scroll-edge, чтобы не
    /// дублировать системное затухание шапки экрана.
    @ViewBuilder func kanbanHideNestedTopEdge() -> some View {
        if #available(iOS 26.0, *) {
            scrollEdgeEffectHidden(true, for: .top)
        } else {
            self
        }
    }
}

/// Маркер живёт в контейнере прокрутки, а не в одной из ленивых строк.
private struct KanbanScrollBounds: UIViewRepresentable {
    let axis: Axis

    func makeUIView(context: Context) -> Marker {
        let marker = Marker()
        marker.isUserInteractionEnabled = false
        marker.axis = axis
        return marker
    }

    func updateUIView(_ marker: Marker, context: Context) {
        marker.axis = axis
        marker.applyBounds()
    }

    final class Marker: UIView {
        var axis: Axis = .vertical

        override func didMoveToSuperview() {
            super.didMoveToSuperview()
            applyBounds()
        }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            guard window != nil else { return }
            applyBounds()
            // SwiftUI может проставить свою конфигурацию в конце подключения.
            DispatchQueue.main.async { [weak self] in self?.applyBounds() }
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            applyBounds()
        }

        func applyBounds() {
            var parent = superview
            while let view = parent {
                if let scroll = view as? UIScrollView {
                    switch axis {
                    case .horizontal:
                        scroll.bouncesHorizontally = false
                        scroll.alwaysBounceHorizontal = false
                        scroll.transfersHorizontalScrollingToParent = false
                    case .vertical:
                        scroll.bouncesVertically = false
                        scroll.alwaysBounceVertical = false
                        scroll.transfersVerticalScrollingToParent = false
                    }
                    scroll.isDirectionalLockEnabled = true
                    return
                }
                parent = view.superview
            }
        }
    }
}
