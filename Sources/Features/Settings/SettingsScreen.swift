import SwiftUI

/// `/settings` — spec/SCREENS-2.md §6. Дерево настроек: профиль, тема/
/// биометрия/иконка/шаблоны/метки, ИИ и команда, сервер с интеграциями, выход.
///
/// Шапка — `SettingsHeaderChrome` (своя композиция, не `TFScreenHeader`):
/// см. комментарий в файле компонента — веб держит здесь `variant="large"`
/// (по умолчанию) СО стрелкой «назад» (правило добавлено в
/// `ScreenHeader.tsx` 27.08.2026), а нативный `TFScreenHeader.large` стрелку
/// не рисует вовсе — гэп, не мой файл чинить.
struct SettingsScreen: View {
    @Environment(\.colorScheme) private var colorScheme
    @AppStorage(AppAppearance.storageKey) private var appearanceRaw = AppAppearance.dark.rawValue
    @AppStorage(ChatV1ActionIndicatorStyle.storageKey) private var actionIndicatorStyle = ChatV1ActionIndicatorStyle.defaultStyle
    @State private var appIconSheetOpen = false
    @State private var appIcon: AppIconOption = .current
    @Environment(SessionStore.self) private var session
    @State private var viewModel = SettingsViewModel()
    @State private var profileOverride: ApiUser?
    @AppStorage("settings.user.expanded") private var userSettingsExpanded = true
    @AppStorage("settings.ai.expanded") private var aiExpanded = true
    @AppStorage("settings.server.expanded") private var serverExpanded = true
    /// Привязка этого телефона по QR-коду (владелец, «Сервер»).
    @State private var showDevicePairing = false
    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: TFSpacing.xl) {
                    accountSection
                    userSettingsSection
                    aiSection
                    serverSection
                    signOutSection
                }
                .padding(.vertical, TFSpacing.lg)
            }
        }
        // Своя шапка уже несёт заголовок и кнопку «назад» — системный навбар
        // поверх неё давал ВТОРУЮ стрелку и лишнюю полосу.
        // Нативная сворачивающаяся шапка по официальным гайдам SwiftUI.
        .tfSheet(isPresented: $showDevicePairing) {
            DevicePairingSheet().presentationDetents([.large])
            .presentationDragIndicator(.hidden)
        }
        .tfNativeHeader("Настройки", caps: true)
        .tfScreenBackground()
        .environment(viewModel)
        .tfBottomSheet(isPresented: $appIconSheetOpen) {
            AppIconPickerSheet(selection: $appIcon) { appIconSheetOpen = false }
        }
    }

    private var displayedUser: ApiUser? { profileOverride ?? session.currentUser }

    @ViewBuilder
    private var accountSection: some View {
        Group {
            if let user = displayedUser {
                // Владелец 20.10.2026: профиль — отдельный экран по шеврону,
                // как остальные пункты, а не шторка.
                NavigationLink {
                    EditProfileScreen(
                        user: user,
                        avatarURLOverride: profileOverride?.avatarUrl,
                        settings: viewModel,
                        onSaved: { updated in profileOverride = updated },
                        onAvatarChanged: { newURL in patchAvatarURL(newURL, baseUser: user) }
                    )
                } label: {
                    ProfileAccountRow(user: user, avatarURLOverride: profileOverride?.avatarUrl)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("settings.profile")
            } else {
                TFListRow(icon: "person", iconStyle: .plain, title: "Аккаунт")
            }
        }
        .padding(.horizontal, TFSpacing.screenHorizontal)
    }

    /// Общий патч локального вида после смены/удаления фото — переиспользуют
    /// и строка профиля (тап по аватарке), и шторка «Изменить» (кнопка
    /// «Убрать фото», просьба владельца 03.09.2026 — см. `EditProfileSheet`).
    /// `SessionStore.currentUser` не обновляем (нет публичного сеттера),
    /// только локальный вид (`profileOverride`).
    private func patchAvatarURL(_ newURL: String?, baseUser: ApiUser) {
        let patched = displayedUser ?? baseUser
        profileOverride = ApiUser(
            id: patched.id, name: patched.name, email: patched.email,
            role: patched.role, type: patched.type, avatarColor: patched.avatarColor,
            initials: patched.initials, status: patched.status, createdAt: patched.createdAt,
            isSystemBot: patched.isSystemBot, createdBy: patched.createdBy,
            avatarUrl: newURL?.isEmpty == false ? newURL : nil,
            avatarUrlWorking: patched.avatarUrlWorking, avatarUrlBlocked: patched.avatarUrlBlocked,
            lastSeenAt: patched.lastSeenAt, activity: patched.activity, online: patched.online,
            lastAction: patched.lastAction, lastActionTitle: patched.lastActionTitle, limits: patched.limits
        )
    }

    private var darkThemeBinding: Binding<Bool> {
        Binding(
            get: {
                let appearance = AppAppearance(rawValue: appearanceRaw) ?? .dark
                return (appearance.colorScheme ?? colorScheme) == .dark
            },
            set: { isDark in
                appearanceRaw = (isDark ? AppAppearance.dark : .light).rawValue
            }
        )
    }

    @ViewBuilder
    private var userSettingsSection: some View {
        section(title: "Пользовательские настройки", isExpanded: $userSettingsExpanded) {
            TFListRow(
                icon: "moon", iconStyle: .plain, title: "Тема",
                trailing: AnyView(
                    TFToggle(isOn: darkThemeBinding)
                        .accessibilityLabel("Тёмная тема")
                        .accessibilityIdentifier("settings.appearance")
                ),
                titleStyle: .body,
                verticalPadding: TFSpacing.xs
            )
            TFDivider(inset: rowDividerInset)
            if darkThemeBinding.wrappedValue {
                CardToneSettingsSection()
                TFDivider(inset: rowDividerInset)
            }
            actionIndicatorSettingsRow
            TFDivider(inset: rowDividerInset)
            navRow(icon: "textformat", title: "Шрифт", route: .fontSettings)
                .accessibilityIdentifier("settings-font")
            TFDivider(inset: rowDividerInset)
            HintsSettingsSection()
            if viewModel.isBiometryAvailable {
                TFDivider(inset: rowDividerInset)
                toggleRow(icon: viewModel.biometryKind == .faceID ? "faceid" : "touchid", title: viewModel.biometryLabel, isOn: $viewModel.isBiometryEnabled)
            }
            TFDivider(inset: rowDividerInset)
            Button {
                appIconSheetOpen = true
            } label: {
                TFListRow(icon: "photo", iconStyle: .plain, title: "Иконка",
                          trailing: AnyView(editAction), titleStyle: .body,
                          verticalPadding: TFSpacing.xs)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("settings.app-icon")
            if session.currentUser?.role == .owner {
                TFDivider(inset: rowDividerInset)
                navRow(icon: "bell.badge", title: "Напоминания о просрочке", route: .escalationSettings)
                    .accessibilityIdentifier("settings-escalation")
            }
        }
    }

    /// Меняется только вид живого индикатора «Действия» в чате v1.
    private var actionIndicatorSettingsRow: some View {
        Menu {
            Picker("Анимация действий", selection: $actionIndicatorStyle) {
                ForEach(ChatV1ActionIndicatorStyle.allCases) { style in
                    Text(style.title).tag(style)
                }
            }
        } label: {
            TFListRow(
                leading: AnyView(
                    ChatV1DotsGlyph(isAnimating: false, size: 22)
                        .frame(width: 40, height: 40)
                ),
                title: "Анимация действий",
                subtitle: actionIndicatorStyle.title,
                trailing: AnyView(
                    Image(systemName: "chevron.up.chevron.down")
                        .tfTypeFont(size: TFIconSize.xs, weight: .semibold)
                        .foregroundStyle(Color.tfDim)
                ),
                titleStyle: .body,
                verticalPadding: TFSpacing.xs
            )
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Анимация действий")
        .accessibilityValue(actionIndicatorStyle.title)
        .accessibilityIdentifier("settings.action-indicator-style")
        .hintAnchor(HintAnchorID.chatActionIndicator)
    }

    @ViewBuilder
    /// LOCK-179: ИИ разделён на СЕРВЕРНЫЙ (провайдеры и модели Pi) и
    /// ЛОКАЛЬНЫЙ («На устройстве»). Раньше единственная строка вела в
    /// `VoiceModelsScreen` — локальные модели; теперь это разные пункты.
    private var aiSection: some View {
        section(title: "Искусственный интеллект", isExpanded: $aiExpanded) {
            // Владелец 20.10.2026: «Команда» — из «Общих» сюда.
            navRow(icon: "person.3.fill", title: "Команда", route: .agents)
            TFDivider(inset: rowDividerInset)
            if session.currentUser?.role == .owner {
                navRow(icon: "checkmark.shield", title: "Оценщик JEV", route: .jevSettings)
                    .accessibilityIdentifier("settings-jev")
                TFDivider(inset: rowDividerInset)
                navRow(icon: "square.stack.3d.up", title: "Энричеры и модели", route: .contextSources)
                    .accessibilityIdentifier("settings-context-sources")
                TFDivider(inset: rowDividerInset)
            }
            navRow(icon: "cpu", title: "Агенты (модели и провайдеры)", route: .runtimeProviders)
            TFDivider(inset: rowDividerInset)
            navRow(icon: "iphone", title: "Приложение (телефон и сервер)", route: .voiceModels)
            TFDivider(inset: rowDividerInset)
            NavigationLink { PromptLibrarySettingsScreen() } label: {
                TFListRow(icon: "book", iconStyle: .plain, title: "База знаний: заготовки промптов",
                          titleStyle: .body, verticalPadding: TFSpacing.xs, chevron: .shown)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("settings.promptLibrary")
            TFDivider(inset: rowDividerInset)
            NavigationLink(value: AppRoute.secretaryVoicePicker) {
                TFListRow(icon: "waveform", iconStyle: .plain, title: "Голос Помощника владельца",
                          titleStyle: .body, verticalPadding: TFSpacing.xs,
                          chevron: .shown)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("settings.secretary-voice")
        }
    }

    @ViewBuilder
    /// LOCK-180/181: к серверным строкам добавлены «Pi Runtime» (статус
    /// рантайма) и «Service Accounts» (переехавшая из «Команды» механика
    /// ApiUser/токена).
    private var serverSection: some View {
        section(title: "Сервер", isExpanded: $serverExpanded) {
            if session.currentUser?.role == .owner {
                navRow(icon: "slider.horizontal.3", title: "Параметры", route: .serverSettings)
                TFDivider(inset: rowDividerInset)
                navRow(icon: "text.bubble", title: "Подсказки и автозапуски", route: .serverInterventions)
                    .hintAnchor(HintAnchorID.serverInterventions)
                    .accessibilityIdentifier("settings-server-parameters")
                TFDivider(inset: rowDividerInset)
                navRow(icon: "key", title: "Секреты", route: .secrets)
                    .accessibilityIdentifier("settings-server-secrets")
                TFDivider(inset: rowDividerInset)
                // 08.11.2026: домашний вход без пароля выключен, и если токен
                // на телефоне пропал — сессию возвращает код привязки с
                // сервера, а не пароль. Строка открывает ту же шторку, что и
                // экран входа.
                TFListRow(
                    icon: "qrcode.viewfinder",
                    iconStyle: .plain,
                    title: "Привязать этот iPhone",
                    titleStyle: .body,
                    verticalPadding: TFSpacing.xs,
                    action: { showDevicePairing = true }
                )
                .accessibilityIdentifier("settings-device-pairing")
                TFDivider(inset: rowDividerInset)
                SystemControlSection()
                TFDivider(inset: rowDividerInset)
            }
            RuntimeStatusRow()
            TFDivider(inset: rowDividerInset)
            navRow(icon: "person.badge.key", title: "Сервер MCP", route: .serviceAccounts)
            TFDivider(inset: rowDividerInset)
            // Владелец 20.10.2026: «Интеграции» — из «Общих» сюда.
            NavigationLink(value: AppRoute.integrations) {
                TFListRow(icon: "link", iconStyle: .asset("IntegrationsLink"), title: "Интеграции", titleStyle: .body, verticalPadding: TFSpacing.xs, chevron: .shown)
            }
            .buttonStyle(.plain)
        }
    }

    @ViewBuilder
    private var signOutSection: some View {
        Button(role: .destructive) {
            session.logout()
        } label: {
            // Владелец 20.10.2026: шрифт и отступ подзаголовков разделов,
            // цвет обычный — не красный.
            HStack {
                Text("Выйти")
                    .tfSectionDisplay(style: .taskTitle)
                Spacer()
            }
            .padding(.horizontal, TFSpacing.screenHorizontal)
            .frame(minHeight: TFHitTarget.min)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: - Общие строители строк

    private func section<Content: View>(title: String, isExpanded: Binding<Bool>, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: TFSpacing.sm) {
            Button { isExpanded.wrappedValue.toggle() } label: {
                // Владелец 20.10.2026: подзаголовки — крупным шрифтом
                // разделов «Обзора» (`tfSectionDisplay(style: .taskTitle)`).
                Text(title)
                    .tfSectionDisplay(style: .taskTitle)
                    .padding(.horizontal, TFSpacing.screenHorizontal)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityValue(isExpanded.wrappedValue ? "Развернут" : "Свернут")
            if isExpanded.wrappedValue {
                TFCard(padding: 0, bordered: true) { VStack(spacing: 0) { content() } }
                    .padding(.horizontal, TFSpacing.screenHorizontal)
            }
        }
    }

    /// Шеврон рисует сам канон `TFListRow` (`chevron: .shown`), а не `action`:
    /// тап-зону и переход уже даёт обёртывающий `NavigationLink`, вложенный
    /// `Button` внутри него задвоил бы жест (см. INTEGRATION.md — переходы
    /// только `NavigationLink(value:)`).
    private func navRow(icon: String, title: String, route: AppRoute) -> some View {
        NavigationLink(value: route) {
            TFListRow(icon: icon, iconStyle: .plain, title: title, titleStyle: .body, verticalPadding: TFSpacing.xs, chevron: .shown)
        }
        .buttonStyle(.plain)
    }

    private func toggleRow(icon: String, title: String, isOn: Binding<Bool>) -> some View {
        TFListRow(
            icon: icon, iconStyle: .plain, title: title,
            trailing: AnyView(TFToggle(isOn: isOn)),
            titleStyle: .body,
            verticalPadding: TFSpacing.xs
        )
    }

    /// Капсула «Изменить» рядом с пунктом меню. Была светло-серой
    /// (`tfCard2` + `tfStroke`) — владелец 15.11.2026: «красные кнопки вместо
    /// светло-серых оттенков». Теперь тот же вид, что у `TFButton`: красная
    /// полупрозрачная заливка и тонкая тёмно-красная кромка `tfButtonEdge`.
    private var editAction: some View {
        Text("Изменить")
            .tfText(.action)
            .foregroundStyle(Color.tfText)
            .padding(.horizontal, TFSpacing.sm)
            .padding(.vertical, TFSpacing.xs)
            .background(Color.tfRed.opacity(0.18), in: Capsule())
            .overlay {
                Capsule().strokeBorder(Color.tfButtonEdge, lineWidth: TFBorder.width)
            }
    }

    private var rowDividerInset: CGFloat { TFSpacing.lg + 40 + TFSpacing.md }
}
