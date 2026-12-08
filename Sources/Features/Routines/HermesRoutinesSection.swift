import SwiftUI

// Рутины Гермеса в «Задачах по расписанию» (владелец 08.12.2026): второй
// источник расписаний рядом с карточками-рутинами TaskFlow.
//
// Рутины Гермеса не карточки: они живут в его журнале на .110 и в базу
// TaskFlow не попадают. Секция показывает только то, что отдаёт сервер
// (`GET /hermes/routines`), и не рисует ничего, если журнала рутин нет.
struct HermesRoutinesSection: View {
    /// Стор живёт в списке задач: секция может не отрисоваться (журнала рутин
    /// нет), а загрузку надо запускать всегда — `.task` на пустой секции не
    /// сработает.
    let store: HermesRoutinesStore
    /// Выбор рутины живёт в списке задач: у секции он сбрасывался при
    /// перерисовке (лист открывался и тут же закрывался — владелец 08.12.2026).
    @Binding var selection: ApiHermesRoutine?

    var body: some View {
        Group {
            if store.available && !store.routines.isEmpty {
                Section {
                    if let error = store.errorMessage {
                        Text(error)
                            .tfText(.meta)
                            .foregroundStyle(Color.tfRed)
                            .padding(.horizontal, TFSpacing.md)
                            .accessibilityIdentifier("hermes.routines.error")
                    }
                    ForEach(store.routines) { routine in
                        row(routine)
                    }
                } header: {
                    TFSectionHeader("Гермес · \(store.routines.count)")
                        .padding(.horizontal, TFSpacing.md)
                        .padding(.top, TFSpacing.sm)
                        .accessibilityIdentifier("hermes.routines.header")
                }
            }
        }
    }

    private func row(_ routine: ApiHermesRoutine) -> some View {
        Button {
            selection = routine
        } label: {
            HStack(alignment: .center, spacing: TFSpacing.sm) {
                Image(systemName: routine.paused ? "pause.circle" : "play.circle")
                    .foregroundStyle(Color.tfSub)
                    .frame(width: 24)
                VStack(alignment: .leading, spacing: 2) {
                    Text(routine.name.isEmpty ? "Без названия" : routine.name)
                        .tfText(.row)
                        .foregroundStyle(Color.tfText)
                        .lineLimit(1)
                    Text(subtitle(routine))
                        .tfText(.meta)
                        .foregroundStyle(Color.tfMutedText(darkOpacity: 0.7))
                        .lineLimit(1)
                }
                Spacer(minLength: TFSpacing.xs)
                VStack(alignment: .trailing, spacing: 2) {
                    if routine.running == true {
                        // Идёт прогон: то же живое пульсирование, что у строк
                        // работ в карточке задачи.
                        HStack(spacing: TFSpacing.xs) {
                            Image(systemName: "bolt.circle.fill")
                                .tfText(.meta)
                                .foregroundStyle(Color.tfSub)
                                .symbolEffect(.pulse, options: .repeating)
                            Text("выполняется")
                                .tfText(.meta)
                                .foregroundStyle(Color.tfSub)
                        }
                        .accessibilityIdentifier("hermes.routine.running.\(routine.id)")
                    } else {
                        Text(routine.paused ? "пауза" : "активна")
                            .tfText(.meta)
                            .foregroundStyle(Color.tfSub)
                    }
                    if routine.paused, let reason = routine.lastError ?? routine.pausedReason {
                        Text(reason)
                            .tfText(.micro)
                            .foregroundStyle(Color.tfMutedText(darkOpacity: 0.7))
                            .lineLimit(1)
                    }
                }
            }
            .padding(.vertical, TFSpacing.xs)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("hermes.routine.\(routine.id)")
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            if routine.paused {
                Button("Возобновить") {
                    Task { await store.act("resume", on: routine) }
                }
            } else {
                Button("Пауза") {
                    Task { await store.act("pause", on: routine) }
                }
            }
            Button("Запустить") {
                Task { await store.act("run", on: routine) }
            }
        }
    }

    /// Подпись строки: расписание по-русски, затем ближайший запуск.
    private func subtitle(_ routine: ApiHermesRoutine) -> String {
        var parts = [HermesScheduleText.describe(routine)]
        if let next = RoutineFormat.nextRunLabel(
            nextRunAt: routine.nextRunAt,
            timezone: routine.timezone ?? RoutineFormat.defaultTimezone
        ) {
            parts.append("следующий: \(next)")
        } else if let last = RoutineFormat.lastRunLabel(
            lastRunAt: routine.lastRunAt,
            timezone: routine.timezone ?? RoutineFormat.defaultTimezone
        ) {
            parts.append("последний: \(last)")
        }
        return parts.joined(separator: " · ")
    }
}

/// Лист рутины: поля, действия и история прогонов.
///
/// Собран из карточек дизайн-системы (`TFCard`), а не из системного `List`:
/// подложка списка не берёт цвет из «Настройки → Цвет карточек», а `TFCard`
/// берёт — поэтому и ползунок начинает работать на этом экране (владелец
/// 08.12.2026). Фон листа не закрашиваем: его даёт система (материал шторки).
struct HermesRoutineSheet: View {
    let routine: ApiHermesRoutine
    let store: HermesRoutinesStore

    /// `false` — рутина открыта из календаря, где `NavigationStack` уже есть.
    var embedsNavigation = true

    @State private var runs: [ApiHermesRoutineRun] = []
    @State private var runsLoaded = false
    @State private var isEditing = false

    private var current: ApiHermesRoutine {
        store.routines.first { $0.id == routine.id } ?? routine
    }

    var body: some View {
        if embedsNavigation {
            NavigationStack { detail }
        } else {
            detail
        }
    }

    @ViewBuilder private var detail: some View {
            // Без `ScrollView`: как в шторке срока карточки задачи — жест
            // в любом месте меняет высоту, а не прокручивает содержимое.
            VStack(alignment: .leading, spacing: TFSpacing.md) {
                    TFCard(surface: .grouped) {
                        VStack(spacing: 0) {
                            field("Расписание", HermesScheduleText.describe(current))
                            separator
                            field("Ближайший запуск", nextRunText)
                            separator
                            field("Последний запуск", lastRunText)
                            separator
                            field(
                                "Состояние",
                                current.running == true ? "выполняется" : (current.paused ? "на паузе" : "активна")
                            )
                            if let model = current.model {
                                separator
                                field("Модель", model)
                            }
                            if let error = current.lastError {
                                separator
                                field("Последняя ошибка", error)
                            }
                        }
                    }

                    VStack(spacing: TFSpacing.sm) {
                        actions
                    }

                    history
                }
                .padding(.horizontal, TFSpacing.screenHorizontal)
                .padding(.vertical, TFSpacing.md)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .navigationTitle(current.name.isEmpty ? "Рутина Гермеса" : current.name)
            .navigationBarTitleDisplayMode(.inline)
            // Владелец 08.12.2026: «Закрыть» не нужна — шторка махом вниз
            // закрывается, а «Изменить» переехала вправо на её место.
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Изменить") { isEditing = true }
                        .accessibilityIdentifier("hermes.routine.edit")
                }
            }
            // Полокна вместо всего экрана: под шторкой видно список, он
            // затемняется, и границы шторки читаются.
            // Системные точки высоты: полэкрана → смахнул вверх → весь экран.
            // Ручку сверху рисует сама система, мы её не рисуем.
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.hidden)
            // Как в шторке «Срок и расписание» карточки задачи: только точки
            // высоты, без своей ручки и без подмены поведения жестов.
            // Тёмное стекло шторки: материал даёт настоящее размытие того, что
            // под ней, а затемнение убирает «серость» материала в тёмной теме.
            .presentationBackground {
                ZStack {
                    Rectangle().fill(.ultraThinMaterial)
                    // Плотно: под шторкой не должно просвечивать ничего —
                    // ни список, ни его индикатор обновления (владелец 08.12.2026).
                    Color.tfBackground.opacity(0.94)
                }
            }
            .navigationDestination(isPresented: $isEditing) {
                HermesRoutineEditView(routine: current, store: store)
            }
            .task { await loadRuns() }
    }

    private var separator: some View {
        Divider().padding(.vertical, TFSpacing.xs)
    }

    private var history: some View {
        VStack(alignment: .leading, spacing: TFSpacing.sm) {
            TFSectionHeader("История прогонов")
            if runs.isEmpty {
                TFCard(surface: .grouped) {
                    Text(runsLoaded ? "Прогонов ещё не было" : "Загружаю историю…")
                        .tfText(.meta)
                        .foregroundStyle(Color.tfSub)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            } else {
                TFCard(surface: .grouped) {
                    VStack(spacing: 0) {
                        ForEach(Array(runs.enumerated()), id: \.element.id) { index, run in
                            if index > 0 { separator }
                            runRow(run)
                        }
                    }
                }
            }
        }
    }

    private var nextRunText: String {
        RoutineFormat.nextRunLabel(
            nextRunAt: current.nextRunAt,
            timezone: current.timezone ?? RoutineFormat.defaultTimezone
        ) ?? "—"
    }

    private var lastRunText: String {
        guard let label = RoutineFormat.lastRunLabel(
            lastRunAt: current.lastRunAt,
            timezone: current.timezone ?? RoutineFormat.defaultTimezone
        ) else { return "—" }
        return current.lastStatus.map { "\(label) · \($0)" } ?? label
    }

    private func field(_ title: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title)
                .tfText(.meta)
                .foregroundStyle(Color.tfSub)
            Spacer(minLength: TFSpacing.sm)
            Text(value)
                .tfText(.body)
                .foregroundStyle(Color.tfText)
                .multilineTextAlignment(.trailing)
        }
    }

    private var actions: some View {
        VStack(spacing: TFSpacing.sm) {
            if current.paused {
                TFButton("Возобновить", icon: "play") {
                    Task { await store.act("resume", on: current) }
                }
            } else {
                TFButton("Пауза", icon: "pause") {
                    Task { await store.act("pause", on: current) }
                }
            }
            TFButton("Запустить сейчас", icon: "bolt") {
                Task {
                    await store.act("run", on: current)
                    // Прогон идёт секунды: сразу после запроса история ещё
                    // пустая, поэтому ждём и обновляем дважды.
                    for delay in [8.0, 12.0] {
                        try? await Task.sleep(for: .seconds(delay))
                        await loadRuns()
                        if !runs.isEmpty { break }
                    }
                }
            }
        }
    }

    private func runRow(_ run: ApiHermesRoutineRun) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(runLabel(run))
                    .tfText(.row)
                    .foregroundStyle(Color.tfText)
                Spacer()
                Text(run.status)
                    .tfText(.meta)
                    .foregroundStyle(run.status == "failed" ? Color.tfRed : Color.tfSub)
            }
            if let error = run.error, !error.isEmpty {
                Text(error)
                    .tfText(.micro)
                    .foregroundStyle(Color.tfMutedText(darkOpacity: 0.7))
                    .lineLimit(2)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func runLabel(_ run: ApiHermesRoutineRun) -> String {
        let raw = run.startedAt ?? run.claimedAt ?? run.scheduledInstant
        guard let date = DateFormats.iso8601(raw) else { return "—" }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "ru_RU")
        formatter.timeZone = TimeZone(identifier: current.timezone ?? RoutineFormat.defaultTimezone) ?? .current
        formatter.dateFormat = "dd.MM, HH:mm"
        return formatter.string(from: date)
    }

    private func loadRuns() async {
        runs = (try? await APIClient().hermesRoutineRuns(id: routine.id)) ?? []
        runsLoaded = true
    }
}
