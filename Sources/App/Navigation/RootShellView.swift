import SwiftUI

/// Корневая оболочка после входа: 3 вкладки (Обзор/Планирование/Чат).
/// + центральная кнопка создания, поверх — свой `NavigationStack` (своя
/// история) на каждую вкладку — spec/SCREENS-1.md §1.1, §2.1.
/// `/inbox` не входит в состав — маршрут убран из веба (INTEGRATION.md).
///
/// Панель и меню создания — готовые компоненты `DesignSystem`
/// (`TFTabBar`/`TFCreateMenu`, `Sources/DesignSystem/Navigation/TFTabBar.swift`,
/// появились 31.08.2026 уже по ходу этой задачи) — здесь только их подключение:
/// состояние вкладки/меню, переходы, бейдж «Сегодня». Само оформление панели
/// этот файл не трогает (правило `ARCHITECTURE.md`: DesignSystem — только читать).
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

        var label: String {
            switch self {
            case .overview: "Обзор"
            case .chat: "Чат"
            }
        }

        /// Имена локальных SVG-ассетов. Все нарисованы на одном 24×24 поле со
        /// stroke 1.75, поэтому их видимый размер не пляшет между вкладками.
        /// У «Сегодня» число накладывает `TFTodayDateIcon`.
        var icon: String {
            switch self {
            case .overview: "TabIconHome"
            case .chat: "TabIconChat"
            }
        }
    }

    @Environment(TaskStore.self) private var taskStore
    /// «Входящие» — общий стор: и экран, и красное число на вкладке.
    @Environment(AttentionInboxStore.self) private var inboxStore
    @Environment(SessionStore.self) private var session
    @State private var voiceSession = SecretaryVoiceViewModel()
    /// Итог «Возобновить зависшие шаги» из меню «+» (только владелец).
    @State private var resumeStuckMessage: String?

    // spec/SCREENS-1.md §1.1: стартовый экран — «Обзор» (было «Сегодня» —
    // расходилось со спекой и заодно ломало бейдж «Сегодня» ниже: initial-
    // срабатывание onChange помечало бы его просмотренным при каждом запуске).
    /// Главный экран — чат (владелец 05.12.2026). «Обзор» открывается свайпом
    /// слева направо в любом месте экрана, а не вкладкой: нижнего таббара больше
    /// нет, проектов в клиенте тоже — группировка задач живёт в самих задачах.
    /// Палец сейчас ведёт горизонтальный свайп — списки не принимают нажатий.
    @State private var isSwipeTracking = false
    @State private var isOverviewShown = false
    /// Насколько «Обзор» вытянут из-под чата: 0 — чат, 1 — «Обзор».
    @State private var overviewProgress: CGFloat = 0
    /// Ширина экрана для расчёта хода свайпа (заполняется из разметки).
    @State private var shellWidth: CGFloat = 390
    @State private var selectedTab: Tab = .chat
    @State private var isCreateMenuOpen = false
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
    /// Зеркало `taskflow_today_badge_seen_date` из веба (spec §2.1) —
    /// `UserDefaults` вместо `localStorage`, тот же принцип: бейдж гаснет
    /// после первого захода на «Сегодня» в текущий календарный день и не
    /// появляется заново до полуночи, даже если список задач изменился.
    @AppStorage("taskflow_today_badge_seen_date") private var todayBadgeSeenDate: String = ""
    @Environment(\.scenePhase) private var scenePhase
    /// Нижняя панель «пилюлей» (LOCK-TABBAR-PILL-20261018) или нынешний таббар.
    /// Тумблер «Таббар-пилюля» в настройках; по умолчанию пилюля — этого просил
    /// владелец 18.10.2026. Ключ общий с `SettingsViewModel`.
    @AppStorage(SettingsViewModel.pillTabBarKey) private var isPillTabBarEnabled = true
    /// Красный «+» и мелкая форма создания. По умолчанию выкл. — четыре
    /// вкладки на всю полосу; код QuickAdd не удаляем (владелец 03.11.2026).
    @AppStorage(SettingsViewModel.quickCreateKey) private var isQuickCreateEnabled = false
    #if DEBUG || TASKFLOW_DEV_ROUTES
    /// Debug-роут `tasksheet:<id>` открывает ту же единую карточку, что и приложение.
    @State private var debugTaskSheetID: String?
    #endif

    @ViewBuilder
    private var mainTabContent: some View {
        // «Обзор» лежит под чатом, как экран возврата в `NavigationStack`:
        // свайп вправо с корня чата вытягивает его из-под чата, и по мере
        // сдвига блюр слабеет (владелец 07.12.2026). Один жест — без
        // промежуточного шага «сначала корень, потом обзор».
        GeometryReader { proxy in
            let progress = min(max(overviewProgress, 0), 1)
            ZStack {
            // Пока открыт «Обзор», чат под ним не принимает касания: иначе
            // палец, которым свайпаешь обратно в чат, «донажимал» строку чата
            // под слоем и открывал конкретную переписку (владелец 05.12.2026).
                // Пока свайпа нет и «Обзор» закрыт, его нет и в иерархии — слои
                // не плодятся, пока экран не понадобился.
                if isOverviewShown || progress > 0 {
                    navigationStack(for: .overview)
                        .allowsHitTesting(isOverviewShown && !isSwipeTracking)
                        // Сначала «Обзор» мутный, к концу свайпа — обычный вид.
                        .blur(radius: (1 - progress) * 10)
                }
                navigationStack(for: .chat)
                    .offset(x: proxy.size.width * progress)
                    .allowsHitTesting(!isOverviewShown && !isSwipeTracking)
                    .overlay {
                        // Чат уезжает и темнеет — видно, что под ним лежит экран.
                        Color.black
                            .opacity(0.35 * progress)
                            .ignoresSafeArea()
                            .allowsHitTesting(false)
                    }
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
            .onAppear { shellWidth = proxy.size.width }
            .onChange(of: proxy.size.width) { _, width in shellWidth = width }
        }
        // Свайп — распознаватель на окне, а не SwiftUI-жест: прежний вариант
        // конкурировал с вертикальной лентой (владелец 05.12.2026). Он
        // включается только на явно горизонтальном движении, поэтому прокрутка
        // ленты остаётся нетронутой.
        .background(
            HorizontalSwipeBridge(
                onSwipe: { translation, phase in
                    updateOverviewSwipe(translation: translation, phase: phase)
                },
                // Системный возврат от левого края работает, когда у стека на
                // экране непустой путь: «Обзор» поверх — его стек, иначе — чат.
                onTracking: { tracking in
                    // Пока палец ведёт свайп, список чатов не принимает нажатий:
                    // иначе возврат в «Обзор» попутно открывал переписку
                    // (владелец 06.12.2026).
                    isSwipeTracking = tracking
                },
                systemBackAvailable: {
                    isOverviewShown
                        ? !(paths[.overview]?.isEmpty ?? true)
                        : !(paths[.chat]?.isEmpty ?? true)
                })
        )
        .animation(.easeOut(duration: 0.22), value: isOverviewShown)
    }

    /// Свайп вправо с корня чата вытягивает «Обзор» из-под чата, свайп влево
    /// с открытого «Обзора» возвращает чат. Переход идёт за пальцем, а после
    /// отпускания решается по порогу — как у системного возврата назад
    /// (владелец 07.12.2026).
    private func updateOverviewSwipe(translation: CGFloat, phase: HorizontalSwipePhase) {
        switch phase {
        case .changed:
            guard let progress = SwipeNavigation.progress(
                translation: translation,
                width: shellWidth,
                isOverviewShown: isOverviewShown,
                chatPathIsEmpty: (paths[.chat]?.isEmpty ?? true)
            ) else { return }
            overviewProgress = progress
        case .ended:
            // Куда дотянул жест: больше половины пути — переход состоялся.
            let show = SwipeNavigation.settlesOpen(progress: overviewProgress)
            isOverviewShown = show
            withAnimation(.easeOut(duration: 0.22)) {
                overviewProgress = show ? 1 : 0
            }
        case .cancelled:
            // Жест сорван системой: возвращаемся к тому, что было.
            withAnimation(.easeOut(duration: 0.22)) {
                overviewProgress = isOverviewShown ? 1 : 0
            }
        }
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
            // Отступ под TFTabBar — теперь в самой `routeDestination` (см.
            // RouteDestinationView.swift): `.safeAreaInset`, повешенный
            // ЗДЕСЬ, снаружи `NavigationStack`, до запушенных экранов не
            // доходил вообще (`.navigationDestination` строит их отдельным
            // вызовом `routeDestination`, вне зоны действия этого модификатора
            // — проверено кадром симулятора 03.09.2026, баг было видно
            // «живьём»). Инсет только на корневых вкладках без единого пуша
            // был бы бесполезен: почти весь список экранов в приложении —
            // как раз запушенные.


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
                selectedTab = .chat
                paths[.chat] = NavigationPath()
                if kind == "room" { paths[.chat, default: NavigationPath()].append(AppRoute.roleChat(id: id)) }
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
        .onChange(of: selectedTab, initial: true) { previous, current in
            rememberTodayTabSeen(isOnTodayTab: previous == .chat && false)
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                Task { await inboxStore.load() }
            }
        }
        .task {
            ChatLiveActivityService.restore()
            // Число на вкладке должно жить без открытых «Входящих».
            while !Task.isCancelled {
                await inboxStore.load()
                do { try await Task.sleep(for: .seconds(60)) } catch { break }
            }
        }
        .onChange(of: session.currentUser?.id) { _, _ in
            Task { await voiceSession.stop() }
        }
        .environment(\.chatBackAction, {
            isCreateMenuOpen = false
            paths[.chat] = NavigationPath()
            isOverviewShown = true
            overviewProgress = 1
        })
        .environment(\.openRoute, { route in
            // Маршруты чата уходят в стек чата и закрывают «Обзор» (владелец
            // 06.12.2026): иначе комната открывалась бы поверх обзора, свайп
            // и стрелка «назад» вели бы не туда. Корень чата (.chat) — это
            // очистка стека чата, туда ничего не пушим.
            if route.belongsToChatRoot {
                isCreateMenuOpen = false
                isOverviewShown = false
                overviewProgress = 0
                selectedTab = .chat
                paths[.chat] = NavigationPath()
                if route != .chat {
                    paths[.chat, default: NavigationPath()].append(route)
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
        .animation(.easeOut(duration: TFAnimation.createMenu), value: isCreateMenuOpen)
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
        .alert("Зависшие шаги", isPresented: Binding(
            get: { resumeStuckMessage != nil },
            set: { if !$0 { resumeStuckMessage = nil } }
        )) {
            Button("Понятно", role: .cancel) { resumeStuckMessage = nil }
        } message: {
            Text(resumeStuckMessage ?? "")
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
            case "create":
                isCreateMenuOpen = true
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
            // Экран «Задачи по расписанию» — тоже маршрут (06.12.2026):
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
                isOverviewShown = true
                overviewProgress = 1
                paths[.overview, default: NavigationPath()].append(AppRoute.upcoming)
            case "chat": selectedTab = .chat
            case "rolechat" where parts.count == 2:
                selectedTab = .chat
                paths[.chat, default: NavigationPath()].append(AppRoute.roleChat(id: parts[1]))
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
        selectedTab = .chat
        paths[.chat] = NavigationPath()
        paths[.chat, default: NavigationPath()].append(AppRoute.roleChat(id: chatID))
    }

    /// Меню создания прежней панели (`TFTabBar`, тумблер «Таббар-пилюля»
    /// выключен): «+» пилюли меню больше не показывает и сразу открывает
    /// короткое окно создания задачи (владелец 18.10.2026).
    /// Каждый пункт открывает форму сразу, а не соответствующий раздел.
    private var createMenuItems: [TFCreateMenuItem] {
        var items: [TFCreateMenuItem] = [
            TFCreateMenuItem(icon: "checkmark", title: "Задача") {
                // Задача заводится компактной панелью над клавиатурой, а не
                // полноэкранным бланком: владелец так и просил — нажал «плюс»,
                // написал название, сохранил. Полная форма остаётся за кнопкой
                // «развернуть» внутри самой панели.
                openQuickAddTask()
            },
            TFCreateMenuItem(icon: "book", title: "Заметка") {
                openCreateMenuTarget(.noteCreate)
            },
        ]
        // Только владельцу: остальным сервер всё равно ответил бы 403.
        if session.currentUser?.role == .owner {
            items.append(TFCreateMenuItem(icon: "arrow.clockwise", title: "Возобновить шаги") {
                isCreateMenuOpen = false
                Task { await resumeStuckSteps() }
            })
        }
        return items
    }

    /// «+» открывает короткое окно создания задачи сразу, без меню создания
    /// (владелец 18.10.2026: «убрать уже вот эту панельку… а исключительно одно
    /// действие сразу же открывается короткое окно создания задачи»).
    /// Пока тумблер «Кнопка создания задачи» выкл. — no-op: код формы
    /// остаётся, вход с таббара закрыт (владелец 03.11.2026).
    private func openQuickAddTask() {
        guard isQuickCreateEnabled else { return }
        isCreateMenuOpen = false
        quickAddDraft = QuickAddDraft(viewModel: TaskFormViewModel(taskID: nil))
    }

    private func resumeStuckSteps() async {
        do {
            let result = try await APIClient().resumeStuckSteps()
            resumeStuckMessage = result.found == 0
                ? "Зависших шагов нет."
                : "Возобновлено: \(result.resumed) из \(result.found)."
        } catch {
            resumeStuckMessage = "Не удалось: нет связи с сервером или нет прав."
        }
    }

    /// Активные задачи со сроком «сегодня» — то же условие, что у веба
    /// (`due_date === todayStr() && status === "active"`, spec §2.1).
    /// Красное число на «Входящих»: сколько обращений ещё не нажато. Пока
    /// новых нет — то же, что раньше: сколько задач со сроком «сегодня»
    /// (владелец 15.11.2026: «чтобы красненький кружочек с цифркой был —
    /// сигнал, что-то новенькое пришло»).
    private var inboxBadgeCount: Int? {
        let unread = inboxStore.unreadCount
        if unread > 0 { return unread }
        return todayBadgeCount > 0 ? todayBadgeCount : nil
    }

    private var todayBadgeCount: Int {
        UnreadBadgePolicy.todayTabCount(
            dueToday: taskStore.tasks.count { $0.status == .active && $0.isDueToday },
            seenDate: todayBadgeSeenDate,
            today: TaskDay.todayString(),
            isOnTodayTab: false
        )
    }

    private func rememberTodayTabSeen(isOnTodayTab: Bool) {
        todayBadgeSeenDate = UnreadBadgePolicy.todaySeenDate(
            current: todayBadgeSeenDate,
            today: TaskDay.todayString(),
            isOnTodayTab: isOnTodayTab
        )
    }

    /// Root-owned controls participate in UIKit's interactive navigation transition.
    /// Pushed destinations cover them instead of recreating them after the pop.
    @ViewBuilder
    private var rootTabControls: some View {
        // Нижней панели нет (владелец 05.12.2026): главный экран — чат,
        // «Обзор» открывается свайпом. Здесь остаётся только защита: пока
        // открыта панель быстрого создания, под формой ничего не рисуется.
        if quickAddDraft != nil {
            EmptyView()
        } else {
            EmptyView()
        }
    }

    private func navigationStack(for tab: Tab) -> some View {
        NavigationStack(path: pathBinding(for: tab)) {
            GeometryReader { viewport in
                routeDestination(tab.route, reservesTabBarSpace: false)
                    .frame(width: viewport.size.width, height: viewport.size.height, alignment: .top)
                    .overlay(alignment: .bottom) { rootTabControls }
            }
            .navigationDestination(for: AppRoute.self) { routeDestination($0, reservesTabBarSpace: false) }
        }
        // Системный таббар скрыт везде, где панели быть не должно: на пуше,
        // при открытой форме создания и внутри раздела «Чат». Раньше условие
        // начиналось с `isPillTabBarEnabled`, и при выключенной пилюле он
        // оставался поверх панели ввода в чате (владелец 12.11.2026).
        .toolbar(.hidden, for: .tabBar)
    }

    private func pathBinding(for tab: Tab) -> Binding<NavigationPath> {
        Binding(
            get: { paths[tab] ?? NavigationPath() },
            set: { paths[tab] = $0 }
        )
    }

    private func openCreateMenuTarget(_ route: AppRoute) {
        isCreateMenuOpen = false
        paths[selectedTab, default: NavigationPath()].append(route)
    }
}
