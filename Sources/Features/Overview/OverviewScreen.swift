import SwiftUI

// «Обзор» — spec/SCREENS-1.md §5.3, `/overview`, стартовый экран. Числа и
// цвета сняты с живого `src/screens/OverviewScreen.tsx` (спека сама не
// расписывает точные цвета/иконки сетки 2×2 — только состав).
//
// Состояний загрузки/ошибки НАРОЧНО нет (спека прямо это оговаривает):
// счётчики читаются из уже прогретого `TaskStore.tasks`, пока кэш пуст —
// молча показывают 0.
struct OverviewScreen: View {
    @Environment(AttentionInboxStore.self) private var inboxStore
    /// Переход в чат делает оболочка: она переключает стек на чат и убирает
    /// «Обзор» (см. RootShellView, `belongsToChatRoot`).
    @Environment(\.openRoute) private var openRoute
    @State private var depth: CGFloat = 0
    @State private var dragOrigin: CGFloat?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var openIncidents: Int?
    @State private var busyRoles: Int?
    /// Сколько рутин активны — значение справа в строке «Мои рутины».
    @State private var routinesActive: Int?
    /// Сколько чатов ждут ответа: строка «Чаты» (владелец 06.12.2026).
    @State private var unreadChats: Int?

    var body: some View {
        // Владелец 12.10.2026: разделы «прилипали» к карте — отступ 24 вместо 12.
        VStack(spacing: TFSpacing.xl) {
            CompletionHeatmap(depth: reduceMotion ? 0 : depth)
            navigationSection
        }
        .padding(.horizontal, TFSpacing.screenHorizontal)
        .padding(.top, TFSpacing.xs)
        .padding(.bottom, TFSpacing.sm)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .clipped()
        .contentShape(Rectangle())
        .highPriorityGesture(
            DragGesture(minimumDistance: 4)
                .onChanged { value in
                    guard abs(value.translation.height) > abs(value.translation.width) else { return }
                    if dragOrigin == nil { dragOrigin = depth }
                    depth = min(1, max(0, (dragOrigin ?? depth) + value.translation.height / 130))
                }
                .onEnded { value in
                    guard dragOrigin != nil else { return }
                    let projected = (dragOrigin ?? depth) + value.predictedEndTranslation.height / 130
                    dragOrigin = nil
                    withAnimation(.spring(duration: 0.26, bounce: 0)) {
                        depth = projected >= 0.5 ? 1 : 0
                    }
                }
        )
        .task { await loadRowValues() }
        .task {
            // Входящие читаются из общего стора: тем же числом живёт бейдж
            // на строке «Обзор».
            await inboxStore.load()
        }
        .tfScreenBackground()
        // Штатная SwiftUI-шапка. Кнопка поиска переехала из
        // самодельного TFScreenHeader в `.toolbar { .topBarTrailing }` —
        // дубль заголовка «Обзор» (системный + наш поверх) ушёл.
        //
        // ⚠️ Раньше здесь ещё стояли `.toolbarBackground(.ultraThinMaterial,
        // for: .navigationBar)` + `.toolbarBackgroundVisibility(.automatic,
        // for:)` — этот экран пропустили при чистке остальных (см.
        // `TFNativeHeader.swift`), и это была ручная имитация того, что
        // iOS 26 и так рисует сама («scroll edge effect»): именно из-за неё
        // при скролле вверх на «Обзоре» дёргался серый фон в шапке (жалоба
        // владельца 03.09.2026 — «когда наверх закидываю, меняется фон» —
        // тот же баг, что чинили в самом начале на «Проектах»). `tfNativeHeader`
        // без ручного `toolbarBackground` — тот же приём, что и везде.
        // Заголовок главных экранов не пишется (владелец 05.12.2026): «Обзор» —
        // один из двух корней, его имя в шапке не нужно.
        .toolbar(.hidden, for: .navigationBar)
    }

    // Владелец 12.10.2026: без общей подложки — строки лежат на фоне, между
    // ними линия. Справа живое значение; где значения нет — стрелка.
    private var navigationSection: some View {
        VStack(spacing: 0) {
            // Входящие переехали из отдельной вкладки в «Обзор» (владелец
            // 05.12.2026): раньше у них была своя кнопка в нижней панели.
            NavigationLink(value: AppRoute.upcoming) {
                navigationRowBody(
                    title: "Входящие",
                    value: inboxStore.tickets.isEmpty ? "пусто" : "ждут: \(inboxStore.tickets.count)",
                    tint: inboxStore.unreadCount > 0 ? .tfRed : nil
                )
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("overview.inbox")
            TFDivider()
            // Через маршрут, как соседние строки: непустой путь стека
            // скрывает таб-бар (RootShellView).
            NavigationLink(value: AppRoute.roleLoad) {
                navigationRowBody(title: "Загрузка ролей", value: busyRoles.map { $0 > 0 ? "работает: \($0)" : "свободны" })
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("overview.role-load")
            TFDivider()
            // Чаты живут отдельным корнем, но вход к ним — из «Обзора»
            // (владелец 06.12.2026). Строка не `NavigationLink`, а кнопка:
            // маршрут чата должен уйти в стек чата, а не «Обзора».
            Button { openRoute?(.chat) } label: {
                navigationRowBody(
                    title: "Чаты",
                    value: unreadChats.map { $0 > 0 ? "не прочитано: \($0)" : "нет новых" },
                    tint: (unreadChats ?? 0) > 0 ? .tfRed : nil
                )
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("overview.chats")
            TFDivider()
            navigationRow(route: .knowledge, title: "База знаний")
            TFDivider()
            navigationRow(route: .notifications, title: "Состояние системы",
                          value: openIncidents.map { $0 > 0 ? "не починено: \($0)" : "в порядке" },
                          tint: (openIncidents ?? 0) > 0 ? .tfRed : nil)
            TFDivider()
            navigationRow(route: .activity, title: "Статистика")
            TFDivider()
            // «Задачи по расписанию» (владелец 05.12.2026): прежние «Мои
            // рутины» — тот же экран, но расписание теперь живёт в карточке.
            navigationRow(route: .routines, title: "Задачи по расписанию", value: routinesActiveText)
            TFDivider()
            navigationRow(route: .settings, title: "Настройки")
        }
    }

    private func navigationRowBody(title: String, value: String? = nil, tint: Color? = nil) -> some View {
        TFListRow(
            content: AnyView(
                Text(title)
                    .tfSectionDisplay(style: .taskTitle)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            ),
            trailing: value.map { AnyView(
                Text($0).tfText(.action).foregroundStyle(tint ?? Color.tfSub).lineLimit(1)
            ) },
            verticalPadding: TFSpacing.md,
            horizontalPadding: 0,
            minHeight: 44,
            chevron: value == nil ? .shown : .hidden
        )
    }

    /// Значения справа — по возможности: сбой запроса оставляет стрелку.
    private func loadRowValues() async {
        let client = APIClient()
        if let state = try? await client.systemState(from: Calendar.current.startOfDay(for: Date())) {
            openIncidents = state.counts.open
        }
        if let load: RoleLoad = try? await client.request(.get, "/coordination/role-load",
                                                         query: [URLQueryItem(name: "window", value: "24h")]) {
            busyRoles = Set(load.active_now.compactMap(\.role_key)).count
        }
        if let chats = try? await client.roleChats() {
            // «Ждут ответа» — чаты, где есть непрочитанные у меня.
            unreadChats = chats.filter { $0.unread > 0 }.count
        }
        if let list: ApiSchedulesResponse = try? await client.request(.get, "/schedules") {
            // Считаем все карточки с расписанием: пауза не прячет их из
            // списка, и владелец должен видеть общее число (06.12.2026).
            routinesActive = list.schedules.count
        }
    }

    /// Значение справа у строки «Мои рутины»: сколько рутин активны сейчас.
    private var routinesActiveText: String? {
        guard let routinesActive else { return nil }
        return routinesActive > 0 ? "\(routinesActive)" : "нет"
    }

    private func navigationRow(route: AppRoute, title: String, value: String? = nil, tint: Color? = nil) -> some View {
        NavigationLink(value: route) {
            navigationRowBody(title: title, value: value, tint: tint)
        }
        .buttonStyle(.plain)
    }
}
