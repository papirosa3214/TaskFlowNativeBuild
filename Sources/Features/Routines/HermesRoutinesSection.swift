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
    @State private var selected: ApiHermesRoutine?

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
        .tfSheet(item: $selected) { routine in
            HermesRoutineSheet(routine: routine, store: store)
        }
    }

    private func row(_ routine: ApiHermesRoutine) -> some View {
        Button {
            selected = routine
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
                    Text(routine.paused ? "пауза" : "активна")
                        .tfText(.meta)
                        .foregroundStyle(Color.tfSub)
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
struct HermesRoutineSheet: View {
    let routine: ApiHermesRoutine
    let store: HermesRoutinesStore

    @Environment(\.dismiss) private var dismiss
    @State private var runs: [ApiHermesRoutineRun] = []
    @State private var runsLoaded = false

    private var current: ApiHermesRoutine {
        store.routines.first { $0.id == routine.id } ?? routine
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    label("Расписание", HermesScheduleText.describe(current))
                    label("Ближайший запуск", nextRunText)
                    label("Последний запуск", lastRunText)
                    label("Состояние", current.paused ? "на паузе" : "активна")
                    if let model = current.model {
                        label("Модель", model)
                    }
                    if let error = current.lastError {
                        label("Последняя ошибка", error)
                    }
                }

                Section {
                    actions
                }

                Section {
                    if runs.isEmpty {
                        Text(runsLoaded ? "Прогонов ещё не было" : "Загружаю историю…")
                            .tfText(.meta)
                            .foregroundStyle(Color.tfSub)
                    } else {
                        ForEach(runs) { run in
                            runRow(run)
                        }
                    }
                } header: {
                    TFSectionHeader("История прогонов")
                        .padding(.horizontal, TFSpacing.md)
                }
            }
            .navigationTitle(current.name.isEmpty ? "Рутина Гермеса" : current.name)
            .navigationBarTitleDisplayMode(.inline)
            // Владелец 08.12.2026: шторка была светлой и «прибледняла» цвета —
            // гасим системный фон списка и верхнюю полосу, кладём фон приложения
            // на всю площадь шторки (обычный `tfScreenBackground` внутри
            // `tfSheet` прозрачен специально, поэтому здесь фон задан явно).
            .scrollContentBackground(.hidden)
            .background(Color.tfBackground.ignoresSafeArea())
            .toolbarBackground(Color.tfBackground, for: .navigationBar)
            .toolbarBackgroundVisibility(.visible, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Закрыть") { dismiss() }
                }
            }
            .task { await loadRuns() }
        }
    }

    private var nextRunText: String { nextRunText(for: current) }

    private var lastRunText: String {
        guard let label = RoutineFormat.lastRunLabel(
            lastRunAt: current.lastRunAt,
            timezone: current.timezone ?? RoutineFormat.defaultTimezone
        ) else { return "—" }
        return current.lastStatus.map { "\(label) · \($0)" } ?? label
    }

    private func nextRunText(for routine: ApiHermesRoutine) -> String {
        RoutineFormat.nextRunLabel(
            nextRunAt: routine.nextRunAt,
            timezone: routine.timezone ?? RoutineFormat.defaultTimezone
        ) ?? "—"
    }

    private func label(_ title: String, _ value: String) -> some View {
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
            TFButton("Запустить сейчас", icon: "bolt", variant: .secondary) {
                Task {
                    await store.act("run", on: current)
                    await loadRuns()
                }
            }
        }
        .padding(.vertical, TFSpacing.xs)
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
        .padding(.vertical, TFSpacing.xs)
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
