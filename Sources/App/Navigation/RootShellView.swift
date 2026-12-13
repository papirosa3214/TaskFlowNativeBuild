import SwiftUI

/// Черновик быстрой задачи: `.sheet(item:)` требует `Identifiable`, а
/// `TaskFormViewModel` — общий класс формы и своего `id` не имеет.
private struct QuickAddDraft: Identifiable {
    let id = UUID()
    let viewModel: TaskFormViewModel
}

struct RootShellView: View {
    enum Tab: Int, CaseIterable, Hashable {
        /// Два корня (владелец 05.12.2026): главный экран — чат, «Обзор»
        /// открывается свайпом слева направо. Вкладок больше нет: «Проекты»
        /// убраны как раздел, «Входящие» переехали строкой в «Обзор».
        case overview, chat

        var route: AppRoute {
            switch self {
            case .overview: .overview
            case .chat: .chat
            }
        }
    }

    @Environment(AttentionInboxStore.self) private var inboxStore
    @Environment(RealtimeClient.self) private var inboxRealtime
    @State private var inboxObserver: UUID?
    @Environment(SessionStore.self) private var session
    @State private var voiceSession = SecretaryVoiceViewModel()
    /// Главный экран — «Обзор» (владелец 07.12.2026): обычный корень стека,
    /// «Чаты» открываются пушем, назад — системным свайпом и стрелкой.
    @State private var selectedTab: Tab = .overview
    /// Панель быстрого создания задачи: своя вью-модель живёт здесь, чтобы
    /// пережить переход «развернуть» в полную форму без потери введённого.
    ///
    /// Подаётся `.sheet(item:)`, а НЕ `.sheet(isPresented:)` с `if let` внутри:
    /// при втором варианте содержимое замыкания строится в той же транзакции,
    /// где вью-модель ещё `nil`, и шторка открывается пустой во весь экран
    /// (детент из пустого содержимого тоже не применяется). Проверено кадром
    /// симулятора 31.08.2026 — даже отладочный `Text` внутри `if let` не рисовался.
    @State private var quickAddDraft: QuickAddDraft?
    /// «Развернуть» из панели — полная форма с ТОЙ ЖЕ вью-моделью. Через
    /// `fullScreenCover`, а не пуш маршрута `/task/new`: маршрут строит экран
    /// заново и заводит СВОЮ вью-модель, то есть введённое в панели название,
    /// срок и выбранные файлы пропадали бы (проверено по коду `TaskFormScreen`
    /// 01.09.2026 — у него для этого есть `init(expandingFrom:)`).
    @State private var expandedDraft: QuickAddDraft?
    /// Куда переходим ПОСЛЕ закрытия панели: открыть полную форму в той же
    /// транзакции, где закрывается шторка, iOS не даёт — второе окно просто
    /// не появляется. Поэтому «развернуть» лишь запоминает вью-модель, а
    /// показ идёт из `onDismiss` (тем же приёмом сделан переход внутри
    /// `TaskFormScreen`).
    @State private var pendingExpand: TaskFormViewModel?
    @State private var paths: [Tab: NavigationPath] = [:]
    @Environment(\.scenePhase) private var scenePhase
    #if DEBUG || TASKFLOW_DEV_ROUTES
    /// Debug-роут `tasksheet:<id>` открывает ту же единую карточку, что и приложение.
    @State private var debugTaskSheetID: String?
    #endif

    /// Корень приложения — «Обзор», как обычный экран `NavigationStack`
    /// (владелец 07.12.2026: «обычное поведение, как нажал по менюшке и
    /// назад»). «Чаты» открываются пушем в тот же стек, возврат — системный
    /// свайп от левого края и стрелка назад. Своего распознавателя поверх окна
    /// нет: он и ловил касания списка чатов.
    @ViewBuilder
    private var mainTabContent: some View {
        navigationStack(for: .overview)
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            Group {
                #if DEBUG
                if let html = ProcessInfo.processInfo.environment["TASKFLOW_PANEL_PREVIEW"] {
                    NavigationStack {
                        ScrollView { RoleReplyMarkdown(text: html, allowsCommands: ProcessInfo.processInfo.environment["TASKFLOW_PANEL_DENIED"] != "1", prepared: [.html(html)]).padding() }
                            .navigationTitle("Панель роли")
                    }
                } else if let command = ProcessInfo.processInfo.environment["TASKFLOW_OWNER_COMMAND_PREVIEW"] {
                    NavigationStack {
                        List {
                            RoleReplyMarkdown(text: command, allowsCommands: true, prepared: [.document([NoteBlock(kind: .codeBlock(language: "bash"), runs: [RichRun(text: command)])], chars: command.count)])
                        }
                        .navigationTitle("Команда роли")
                    }
                } else {
                    mainTabContent
                }
                #else
                mainTabContent
                #endif
            }
            #if DEBUG || TASKFLOW_DEV_ROUTES
            // Отдельный узел (не тот, что несёт `.sheet(item: $quickAddDraft)`
            // ниже) — два `.sheet` на одном модификаторе в SwiftUI ненадёжны.
            // Копия шторки задачи из `PlannerSection.swift` (detents/индикатор/
            // радиус/фон) — единственный debug-роут, который реально
            // воспроизводит нативную шторку, а не пуш.
            .tfSheet(isPresented: Binding(
                get: { debugTaskSheetID != nil },
                set: { if !$0 { debugTaskSheetID = nil } }
            )) {
                if let id = debugTaskSheetID {
                    NavigationStack {
                        TaskFormScreen(taskID: id)
                    }
                    .taskCardSheetPresentation()
                }
            }
            #endif
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .environment(voiceSession)
        .overlay(alignment: .bottomTrailing) {
            if voiceSession.presentation.isActive && !voiceSession.presentation.isExpanded {
                SecretaryVoiceFloatingControl(viewModel: voiceSession, onOpenChat: openVoiceChat)
                    .padding(.trailing, TFSpacing.lg)
                    .padding(.bottom, 100)
            }
        }
        .fullScreenCover(isPresented: Binding(
            get: { voiceSession.presentation.isExpanded },
            set: { if !$0 { voiceSession.minimize() } }
        )) {
            SecretaryVoiceScreen(viewModel: voiceSession, onOpenChat: openVoiceChat)
        }
        .onOpenURL { url in
            if url.scheme == "taskflow", url.host == "chat-activity",
               let parts = URLComponents(url: url, resolvingAgainstBaseURL: false),
               let id = parts.queryItems?.first(where: { $0.name == "id" })?.value, !id.isEmpty,
               let kind = parts.queryItems?.first(where: { $0.name == "kind" })?.value {
                paths[.overview] = NavigationPath([AppRoute.chat])
                if kind == "room" { paths[.overview, default: NavigationPath()].append(AppRoute.roleChat(id: id)) }
            }
            if url.scheme == "taskflow", url.host == "voice", voiceSession.presentation.isActive {
                voiceSession.expand()
            }
        }
        // Ссылки `note://id` и `task://id` в тексте ответа роли открывают
        // заметку и карточку внутри приложения; системе такие адреса
        // неизвестны, и нажатие молча пропадало (владелец 11.11.2026).
        .environment(\.openURL, OpenURLAction { url in
            switch ChatMaterialDestination.resolve(url.absoluteString, kind: "link") {
            case .note(let id):
                paths[selectedTab, default: NavigationPath()].append(AppRoute.noteEditor(noteID: id))
                return .handled
            case .task(let id):
                paths[selectedTab, default: NavigationPath()].append(AppRoute.taskDetail(taskID: id))
                return .handled
            case .file(let path, let line):
                // Путь в ответе роли открывает файл внутри приложения, а не
                // системный Safari: сервер уже пометил его ссылкой (01.12.2026).
                paths[selectedTab, default: NavigationPath()].append(AppRoute.fileReader(path: path, line: line))
                return .handled
            case .web, nil:
                return .systemAction
            }
        })
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                Task { await inboxStore.load() }
            }
        }
        .task { ChatLiveActivityService.restore() }
        .onAppear {
            guard inboxObserver == nil else { return }
            inboxObserver = inboxRealtime.addObserver { [inboxStore] event in
                guard AttentionInboxStore.refreshes(for: event) else { return }
                Task { await inboxStore.apply(event) }
            }
        }
        .onDisappear {
            if let inboxObserver {
                inboxRealtime.removeObserver(inboxObserver)
                self.inboxObserver = nil
            }
        }
        .onChange(of: session.currentUser?.id) { _, _ in
            Task { await voiceSession.stop() }
        }
        // Назад из чатов — обычный возврат к корню «Обзора» (владелец
        // 07.12.2026). Действие не nil: от него зависит отступ ряда кружков
        // ролей от кнопки в шапке (RoleChatsScreen, stackInset).
        .environment(\.chatBackAction, { paths[.overview] = NavigationPath() })
        .environment(\.openRoute, { route in
            // Маршруты чата уходят в стек чата и закрывают «Обзор» (владелец
            // 06.12.2026): иначе комната открывалась бы поверх обзора, свайп
            // и стрелка «назад» вели бы не туда. Корень чата (.chat) — это
            // очистка стека чата, туда ничего не пушим.
            if route.belongsToChatRoot {
                // Чат — пуш в тот же стек, что и «Обзор»; вернуться можно
                // системным свайпом (владелец 07.12.2026).
                if paths[.overview, default: NavigationPath()].isEmpty {
                    paths[.overview, default: NavigationPath()].append(AppRoute.chat)
                }
                if route != .chat {
                    paths[.overview, default: NavigationPath()].append(route)
                }
                return
            }
            paths[selectedTab, default: NavigationPath()].append(route)
        })
        // Один живой сеанс системного переводчика на всё приложение (владелец
        // 08.11.2026: «почему так долго осуществляется перевод текста»). Раньше
        // сеанс жил в пузыре хода роли и перезапускался на каждое изменение
        // ленты — отсюда и ожидание. Здесь он один и на всю жизнь приложения:
        // годятся и лента, и история чата, и шторка размышлений (своего сеанса
        // шторке заводить нельзя — 20.10.2026 это роняло приложение).
        .modifier(RoleTranslationHost())
        // Владелец 07.09.2026: панель быстрого создания — надстройка над
        // клавиатурой с замутнённым фоном, а не выезжающая шторка. Отсюда
        // прозрачный `fullScreenCover` вместо `.sheet`: `.sheet` с фокусом в
        // поле резервирует место под клавиатуру и раздувается почти на весь
        // экран, а свой оверлей (фон + карточка у нижней кромки) живёт внутри
        // `QuickAddTaskView`.
        .fullScreenCover(item: $quickAddDraft, onDismiss: {
            if let viewModel = pendingExpand {
                pendingExpand = nil
                expandedDraft = QuickAddDraft(viewModel: viewModel)
            }
        }) { draft in
            QuickAddTaskView(
                viewModel: draft.viewModel,
                onSaved: { quickAddDraft = nil },
                onExpand: {
                    // Развернуть — тот же незаконченный черновик, только
                    // полной формой: вью-модель передаётся как есть,
                    // введённое не теряется.
                    pendingExpand = draft.viewModel
                    quickAddDraft = nil
                }
            )
            .presentationBackground(.clear)
        }
        .tfSheet(item: $expandedDraft) { draft in
            NavigationStack {
                TaskFormScreen(expandingFrom: draft.viewModel)
            }
            .taskCardSheetPresentation()
        }
        #if DEBUG || TASKFLOW_DEV_ROUTES
        // Отладочный автопереход: снять экран в симуляторе иначе нечем —
        // тапать по нему из командной строки нельзя, а показывать владельцу
        // нужно конкретный экран, а не только стартовый. Задаётся переменной
        // окружения при запуске.
        //
        // В Release этот блок собирается тоже: условие `TASKFLOW_DEV_ROUTES`
        // включает его в конфигурации Release (см. project.yml) — с 29.10.2026
        // владелец ставит на телефон оптимизированную сборку, а роутом
        // «открыть нужный экран» он пользуется и там.
        .task {
            guard let raw = ProcessInfo.processInfo.environment["TASKFLOW_DEBUG_ROUTE"],
                  raw.isEmpty == false else { return }
            // Небольшая пауза: сторы должны успеть загрузиться, иначе экран
            // откроется пустым и кадр окажется бесполезным.
            try? await Task.sleep(for: .seconds(2))
            let parts = raw.split(separator: ":", maxSplits: 1).map(String.init)
            switch parts[0] {
            case "quickadd":
                quickAddDraft = QuickAddDraft(viewModel: TaskFormViewModel(taskID: nil))
            case "expand":
                expandedDraft = QuickAddDraft(viewModel: TaskFormViewModel(taskID: nil))
            case "task" where parts.count == 2:
                debugTaskSheetID = parts[1]
            case "tasksheet" where parts.count == 2:
                debugTaskSheetID = parts[1]
            case "notifications": paths[selectedTab, default: NavigationPath()].append(AppRoute.notifications)
            case "alltasks": paths[selectedTab, default: NavigationPath()].append(AppRoute.allTasks)
            case "settings": paths[selectedTab, default: NavigationPath()].append(AppRoute.settings)
            // 16.10.2026, LOCK-UI-DRIFT-GATE: строка «Параметры» в настройках
            // показывается только владельцу, а обход экранов (UIStyleGateUITests)
            // должен снимать её независимо от того, под кем симулятор вошёл.
            // Роут открывает маршрут напрямую — DEBUG, в релиз не попадает.
            case "serversettings": paths[selectedTab, default: NavigationPath()].append(AppRoute.serverSettings)
            // Экран диагностики — тоже маршрут: без него снять кадр этого
            // экрана на устройстве нечем (тапы по нему руками).
            case "diagnostics": paths[selectedTab, default: NavigationPath()].append(AppRoute.diagnostics)
            // Экран «Рутины» — тоже маршрут (06.12.2026):
            // иначе его кадр в симуляторе не снять, а из «Обзора» его
            // открывает свайп.
            case "routines": paths[selectedTab, default: NavigationPath()].append(AppRoute.routines)
            // Экран «Загрузка ролей» — тоже маршрут: снять его кадр в
            // симуляторе иначе нечем (тапы руками из командной строки не идут).
            case "roleload": paths[selectedTab, default: NavigationPath()].append(AppRoute.roleLoad)
            case "notes": paths[selectedTab, default: NavigationPath()].append(AppRoute.notes)
            case "noteeditor" where parts.count == 2:
                paths[selectedTab, default: NavigationPath()].append(AppRoute.noteEditor(noteID: parts[1]))
            case "today", "upcoming":
                paths[.overview, default: NavigationPath()].append(AppRoute.upcoming)
            case "chat":
                if paths[.overview, default: NavigationPath()].isEmpty {
                    paths[.overview, default: NavigationPath()].append(AppRoute.chat)
                }
            case "rolechat" where parts.count == 2:
                if paths[.overview, default: NavigationPath()].isEmpty {
                    paths[.overview, default: NavigationPath()].append(AppRoute.chat)
                }
                paths[.overview, default: NavigationPath()].append(AppRoute.roleChat(id: parts[1]))
            case "agents": paths[selectedTab, default: NavigationPath()].append(AppRoute.agents)
            case "models": paths[selectedTab, default: NavigationPath()].append(AppRoute.runtimeProviders)
            default: break
            }
        }
        #endif
    }

    private func openVoiceChat() {
        guard let chatID = voiceSession.presentation.chatID else { return }
        voiceSession.minimize()
        paths[.overview] = NavigationPath([AppRoute.chat, AppRoute.roleChat(id: chatID)])
    }

    private func navigationStack(for tab: Tab) -> some View {
        NavigationStack(path: pathBinding(for: tab)) {
            GeometryReader { viewport in
                routeDestination(tab.route)
                    .frame(width: viewport.size.width, height: viewport.size.height, alignment: .top)
            }
            .navigationDestination(for: AppRoute.self) { routeDestination($0) }
        }
        .toolbar(.hidden, for: .tabBar)
    }

    private func pathBinding(for tab: Tab) -> Binding<NavigationPath> {
        Binding(
            get: { paths[tab] ?? NavigationPath() },
            set: { paths[tab] = $0 }
        )
    }
}
