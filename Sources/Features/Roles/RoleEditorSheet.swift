import SwiftUI

/// Лист создания / правки роли в экране «Команда» — LOCK-205.
///
/// Постоянные инструкции редактируются только из профиля роли.
struct RoleEditorSheet: View {
    enum Mode: Identifiable {
        case create
        case edit(RoleProfile)

        var id: String {
            switch self {
            case .create: return "create"
            case .edit(let profile): return "edit-\(profile.role)"
            }
        }

        var isEdit: Bool {
            if case .edit = self { return true }
            return false
        }

        var profile: RoleProfile? {
            if case .edit(let profile) = self { return profile }
            return nil
        }
    }

    @Bindable var viewModel: AgentsViewModel
    let mode: Mode

    @Environment(\.dismiss) private var dismiss

    @State private var key: String = ""
    @State private var title: String = ""
    @State private var summary: String = ""
    @State private var isSaving = false
    @State private var isTogglingEnabled = false
    @State private var errorText: String?
    /// Владельцу карточка профили была недостижима: тап по строке роли
    /// открывает только этот лист правки (LOCK-183 отдал `agentProfile`
    /// только тем, кто не владелец), а именно в профиле живёт раздел
    /// «Инструменты». Отдельный вход отсюда — без смены привычного тапа.
    @State private var showsProfile = false

    init(mode: Mode, viewModel: AgentsViewModel) {
        self.mode = mode
        self.viewModel = viewModel
        if case .edit(let profile) = mode {
            // В режиме правки заполняем поля начальными значениями. После
            // этого они живут в `@State`, и любая правка идёт через них.
            _title = State(initialValue: profile.title)
            _summary = State(initialValue: profile.summary ?? "")
        }
    }

    var body: some View {
        // Урок 2026-09-25 (чёрные треугольники в углах системной клавиатуры,
        // iOS 26): фон одним слоем на самом верху тела экрана, `ZStack` +
        // `.ignoresSafeArea()` без ограничения edges.
        ZStack {
            TFScreenFill()
            ScrollView {
              VStack(alignment: .leading, spacing: TFSpacing.lg) {
                Text(mode.isEdit ? "Настройки агента" : "Новая роль")
                    .tfText(.title)
                    .foregroundStyle(Color.tfText)
                fields
                connections
                if let errorText {
                    Text(errorText)
                        .tfText(.meta)
                        .foregroundStyle(Color.tfRed)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
              }
            .padding(.horizontal, TFSpacing.lg)
            .padding(.vertical, TFSpacing.lg)
            .frame(maxWidth: .infinity, alignment: .leading)
              }
        }
        .safeAreaInset(edge: .bottom) { actions }
        .tfSheet(isPresented: $showsProfile) {
            if let profile = mode.profile {
                NavigationStack {
                    AgentProfileScreen(roleID: profile.role)
                }
                .presentationDetents([.large])
                .presentationDragIndicator(.hidden)
            }
        }
    }

    private var fields: some View {
        VStack(alignment: .leading, spacing: TFSpacing.md) {
            if !mode.isEdit {
                VStack(alignment: .leading, spacing: TFSpacing.xs) {
                    Text("Ключ")
                        .tfText(.meta)
                        .foregroundStyle(Color.tfSub)
                    TFTextField("латиница, цифры, _", text: $key, icon: "number")
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .onChange(of: key) { _, _ in errorText = nil }
                    if let keyError {
                        Text(keyError)
                            .tfText(.caption)
                            .foregroundStyle(Color.tfRed)
                    }
                }
            }
            VStack(alignment: .leading, spacing: TFSpacing.xs) {
                Text("Название")
                    .tfText(.meta)
                    .foregroundStyle(Color.tfSub)
                TFTextField("например, Исследователь", text: $title, icon: "textformat")
                    .onChange(of: title) { _, _ in errorText = nil }
            }
            VStack(alignment: .leading, spacing: TFSpacing.xs) {
                Text("Чем занимается")
                    .tfText(.meta)
                    .foregroundStyle(Color.tfSub)
                TFTextField("коротко, одна строка", text: $summary, icon: "text.alignleft")
            }
        }
    }

    @ViewBuilder
    private var connections: some View {
        if mode.isEdit, let profile = mode.profile {
            TFCard(padding: 0, surface: .grouped) {
                VStack(spacing: 0) {
                    TFListRow(icon: "person.text.rectangle", iconStyle: .plain,
                              title: profile.role == "hermes" ? "Профиль Гермеса" : "Профиль и инструкции",
                              action: { showsProfile = true })
                        .accessibilityHint("Открывает карточку роли: модель, навыки и полный список инструментов с описаниями")
                        .accessibilityIdentifier("role.openProfile")
                    TFDivider(inset: TFSpacing.lg)
                    TFListRow(icon: profile.isEnabled ? "archivebox" : "tray.and.arrow.up", iconStyle: .plain,
                              title: profile.isEnabled ? "Отключить роль" : "Включить роль",
                              action: { Task { await toggleEnabled(profile: profile) } })
                        .disabled(isSaving || isTogglingEnabled)
                }
            }
        }
    }

    private var actions: some View {
        // Одна кнопка (владелец 06.11.2026): закрыть без сохранения — смахиванием.
        HStack(spacing: TFSpacing.md) {
            TFButton(saveButtonTitle, icon: "checkmark", variant: .secondary,
                     isEnabled: canSave && !isSaving && !isTogglingEnabled) {
                Task { await save() }
            }
        }
        .padding(.horizontal, TFSpacing.lg)
        .padding(.vertical, TFSpacing.md)
        .tfScreenBackground()
    }

    private var saveButtonTitle: String {
        mode.isEdit ? "Сохранить" : "Создать"
    }

    /// Кнопка «Сохранить» доступна, если:
    /// - создаём и ключ + название валидны, непустые;
    /// - правим и хотя бы одно из трёх полей реально изменилось.
    private var canSave: Bool {
        guard !title.trimmingCharacters(in: .whitespaces).isEmpty else { return false }
        if !mode.isEdit {
            return keyError == nil && !key.isEmpty
        }
        return titleChanged || summaryChanged
    }

    private var titleChanged: Bool {
        guard let profile = mode.profile else { return false }
        return title.trimmingCharacters(in: .whitespaces) != profile.title
    }

    private var summaryChanged: Bool {
        guard let profile = mode.profile else { return false }
        let original = profile.summary ?? ""
        return summary != original
    }

    private var keyError: String? {
        // Серверная регулярка: `^[a-z][a-z0-9_]{1,31}$`. На клиенте
        // проверяем только когда пользователь что-то ввёл — пустое поле
        // не должно ругаться, чтобы не моргало красным при первом открытии.
        guard !key.isEmpty else { return nil }
        if key.count < 2 || key.count > 32 { return "Ключ должен быть от 2 до 32 знаков" }
        // Только ASCII (LOCK-207): `isLetter`/`isNumber` пропускали кириллицу
        // и нелатинские цифры, которые сервер всё равно отвергает.
        let latin: ClosedRange<Character> = "a"..."z"
        let digits: ClosedRange<Character> = "0"..."9"
        guard let first = key.first else { return nil }
        if !latin.contains(first) { return "Ключ начинается со строчной латинской буквы" }
        if !key.allSatisfy({ latin.contains($0) || digits.contains($0) || $0 == "_" }) {
            return "Только строчная латиница, цифры и _"
        }
        // Служебные учётки: сервер не даёт роли такой ключ (New-Todoist
        // `server/src/routes/roles.ts`, `RESERVED_ROLE_KEYS`).
        if Self.reservedKeys.contains(key) { return "Этот ключ занят системой — выберите другой" }
        return nil
    }

    private static let reservedKeys: Set<String> = ["owner", "agent", "viewer", "orchestrator", "service"]

    // MARK: - Действия

    private func save() async {
        isSaving = true
        errorText = nil
        defer { isSaving = false }
        let trimmedKey = key.trimmingCharacters(in: .whitespaces)
        let trimmedTitle = title.trimmingCharacters(in: .whitespaces)
        let trimmedSummary = summary.trimmingCharacters(in: .whitespaces)
        let success: Bool
        switch mode {
        case .create:
            success = await viewModel.createRole(
                key: trimmedKey,
                title: trimmedTitle,
                summary: trimmedSummary.isEmpty ? nil : trimmedSummary,
                prompt: nil
            )
        case .edit(let profile):
            success = await viewModel.patchRole(
                role: profile.role,
                title: titleChanged ? trimmedTitle : nil,
                summary: summaryChanged ? trimmedSummary : nil,
                prompt: .keep
            )
        }
        if success {
            dismiss()
        } else if let message = viewModel.listErrorMessage {
            errorText = message
        } else {
            errorText = "Не удалось сохранить роль"
        }
    }

    private func toggleEnabled(profile: RoleProfile) async {
        isTogglingEnabled = true
        errorText = nil
        defer { isTogglingEnabled = false }
        let success = await viewModel.setRoleEnabled(role: profile.role, enabled: !profile.isEnabled)
        if success {
            dismiss()
        } else if let message = viewModel.listErrorMessage {
            errorText = message
        } else {
            errorText = "Не удалось изменить роль"
        }
    }

}
