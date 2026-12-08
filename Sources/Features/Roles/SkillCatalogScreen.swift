import SwiftUI

/// LOCK-clawhub-skills-20261115. Каталог навыков ClawHub для одной роли.
///
/// Владелец 15.11.2026: «делаем серверные эндпоинты и экран в iOS» — навык
/// выбирается в приложении, а не руками в папке на сервере. Телефон остаётся
/// окошком: поиск и установка уходят на сервер (`/api/skills/clawhub`,
/// `/api/roles/:role/skills/install`), локальной предметной логики нет.
///
/// Карточка перед установкой — обязательный шаг: чужой навык это инструкции,
/// которые роль исполняет, поэтому сначала текст `SKILL.md`, потом кнопка.
struct SkillCatalogScreen: View {
    let role: String
    let roleTitle: String

    @State private var query = ""
    @State private var sort = "downloads"
    @State private var items: [ClawhubSkill] = []
    @State private var installed: [InstalledRoleSkill] = []
    @State private var isLoading = false
    @State private var errorText: String?
    @State private var card: ClawhubSkillCard?
    @State private var cardLoadingRef: String?
    @State private var installingRef: String?
    @State private var notice: String?
    @Environment(\.dismiss) private var dismiss

    /// Запрос неблокирующий: пока идёт поиск, старый список остаётся на экране.
    @State private var searchTask: Task<Void, Never>?

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: TFSpacing.lg) {
                TFErrorBanner(errorText)
                    .padding(.horizontal, TFSpacing.screenHorizontal)

                if let notice {
                    Text(notice)
                        .tfText(.meta)
                        .foregroundStyle(Color.tfSub)
                        .padding(.horizontal, TFSpacing.screenHorizontal)
                }

                sortPicker

                if isLoading && items.isEmpty {
                    TFLoading(.block).frame(maxWidth: .infinity)
                } else if items.isEmpty {
                    TFEmptyState(
                        icon: "graduationcap",
                        text: query.isEmpty
                            ? "Каталог пуст\nСервер не вернул ни одного навыка."
                            : "Ничего не нашлось\nПопробуйте другие слова."
                    )
                    .padding(.top, TFSpacing.xl)
                } else {
                    catalogList
                }

                if !installed.isEmpty { installedSection }
            }
            .padding(.vertical, TFSpacing.lg)
        }
        .tfScreenBackground()
        .tfNativeHeader("Навыки \(roleTitle)", displayMode: .inline)
        .searchable(
            text: $query,
            placement: .navigationBarDrawer(displayMode: .always),
            prompt: "Поиск навыка в ClawHub"
        )
        .onChange(of: query) { _, _ in scheduleSearch() }
        .onChange(of: sort) { _, _ in scheduleSearch(immediately: true) }
        .task { await loadAll() }
        .refreshable { await loadAll() }
        .tfSheet(item: $card) { card in
            SkillCardSheet(
                card: card,
                isInstalled: isInstalled(card.item),
                isInstalling: installingRef == card.item?.ref,
                onInstall: { Task { await install(card.item) } }
            )
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Готово") { dismiss() }
            }
        }
    }

    // MARK: - Части

    private var sortPicker: some View {
        Picker("Сортировка", selection: $sort) {
            Text("Популярные").tag("downloads")
            Text("В тренде").tag("trending")
            Text("Рекомендуемые").tag("recommended")
        }
        .pickerStyle(.segmented)
        .padding(.horizontal, TFSpacing.screenHorizontal)
        .accessibilityIdentifier("skill-catalog-sort")
    }

    private var catalogList: some View {
        VStack(alignment: .leading, spacing: TFSpacing.sm) {
            TFSectionHeader("Каталог ClawHub", style: .caps)
            TFCard(padding: 0) {
                VStack(spacing: 0) {
                    ForEach(items) { item in
                        skillRow(item)
                        if item.id != items.last?.id {
                            TFDivider(inset: TFSpacing.lg + 32 + TFSpacing.md)
                                .padding(.trailing, TFSpacing.lg + 32 + TFSpacing.md)
                        }
                    }
                }
            }
        }
        .padding(.horizontal, TFSpacing.screenHorizontal)
    }

    private func skillRow(_ item: ClawhubSkill) -> some View {
        TFListRow(
            icon: isInstalled(item) ? "checkmark.circle.fill" : "shippingbox",
            iconTint: isInstalled(item) ? .tfRed : .tfSub,
            iconStyle: .plain,
            title: item.name,
            subtitle: subtitle(item),
            subtitleStyle: .meta,
            trailing: cardLoadingRef == item.ref ? AnyView(TFLoading(.inline)) : nil,
            minHeight: 56
        ) {
            openCard(item)
        }
        .accessibilityIdentifier("skill-row-\(item.ref)")
    }

    private var installedSection: some View {
        VStack(alignment: .leading, spacing: TFSpacing.sm) {
            TFSectionHeader("Уже у роли", style: .caps)
            TFCard(padding: 0) {
                VStack(spacing: 0) {
                    ForEach(installed) { skill in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(skill.name)
                                .tfText(.body)
                                .foregroundStyle(Color.tfText)
                            if let description = skill.description, !description.isEmpty {
                                Text(description)
                                    .tfText(.meta)
                                    .foregroundStyle(Color.tfDim)
                                    .lineLimit(2)
                            }
                        }
                        .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                        .padding(.horizontal, TFSpacing.lg)
                        .padding(.vertical, TFSpacing.sm)
                    }
                }
            }
        }
        .padding(.horizontal, TFSpacing.screenHorizontal)
    }

    // MARK: - Текст строк

    private func subtitle(_ item: ClawhubSkill) -> String {
        var parts: [String] = [item.owner]
        if let downloads = item.downloadsText { parts.append(downloads) }
        if isInstalled(item) { parts.append("установлен") }
        if !item.summary.isEmpty { parts.append(item.summary) }
        return parts.joined(separator: " · ")
    }

    private func isInstalled(_ item: ClawhubSkill?) -> Bool {
        guard let item else { return false }
        return item.isInstalled(in: installed)
    }

    // MARK: - Данные

    private func loadAll() async {
        isLoading = true
        defer { isLoading = false }
        await loadInstalled()
        await search()
    }

    private func loadInstalled() async {
        installed = (try? await APIClient().installedRoleSkills(role: role)) ?? installed
    }

    private func scheduleSearch(immediately: Bool = false) {
        searchTask?.cancel()
        searchTask = Task {
            if !immediately {
                try? await Task.sleep(nanoseconds: 350_000_000)
                if Task.isCancelled { return }
            }
            await search()
        }
    }

    private func search() async {
        isLoading = true
        defer { isLoading = false }
        do {
            let catalog = try await APIClient().clawhubSkills(query: query, sort: sort)
            if Task.isCancelled { return }
            items = catalog.items
            errorText = nil
        } catch {
            if Task.isCancelled { return }
            errorText = "Каталог ClawHub недоступен: \(error.localizedDescription)"
        }
    }

    private func openCard(_ item: ClawhubSkill) {
        cardLoadingRef = item.ref
        Task {
            defer { cardLoadingRef = nil }
            do {
                card = try await APIClient().clawhubSkillCard(ref: item.ref)
            } catch {
                errorText = "Не удалось открыть навык: \(error.localizedDescription)"
            }
        }
    }

    private func install(_ item: ClawhubSkill?) async {
        guard let item else { return }
        installingRef = item.ref
        defer { installingRef = nil }
        do {
            let result = try await APIClient().installClawhubSkill(role: role, ref: item.ref)
            notice = result.summaryText
            card = nil
            await loadInstalled()
            await search()
        } catch {
            errorText = "Не удалось установить: \(error.localizedDescription)"
        }
    }
}

/// Карточка навыка до установки: описание, ссылка и текст `SKILL.md`.
struct SkillCardSheet: View {
    let card: ClawhubSkillCard
    let isInstalled: Bool
    let isInstalling: Bool
    let onInstall: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: TFSpacing.md) {
                Text(card.item?.name ?? "Навык")
                    .tfText(.title)
                    .foregroundStyle(Color.tfText)
                if let item = card.item, !item.summary.isEmpty {
                    Text(item.summary)
                        .tfText(.body)
                        .foregroundStyle(Color.tfSub)
                }
                if let item = card.item {
                    Text(item.url)
                        .tfText(.meta)
                        .foregroundStyle(Color.tfDim)
                        .textSelection(.enabled)
                }
                if !card.skillMd.isEmpty {
                    Text(card.skillMd)
                        .tfText(.meta)
                        .foregroundStyle(Color.tfText)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                if isInstalled {
                    Text("Навык уже установлен этой роли. Повторная установка перезапишет папку.")
                        .tfText(.meta)
                        .foregroundStyle(Color.tfDim)
                }
                TFButton(isInstalled ? "Переустановить" : "Установить",
                         icon: "arrow.down.circle",
                         isEnabled: !isInstalling) {
                    onInstall()
                }
                TFButton("Закрыть", variant: .secondary) { dismiss() }
                if isInstalling { TFLoading(.inline) }
            }
            .padding(TFSpacing.screenHorizontal)
        }
        .tfScreenBackground()
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.hidden)
    }
}
