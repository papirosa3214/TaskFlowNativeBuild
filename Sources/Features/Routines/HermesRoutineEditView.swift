import SwiftUI

// Правка рутины Гермеса: имя, расписание и промпт.
//
// Пишет через сервер TaskFlow (`PATCH /hermes/routines/:id`), сервер — через
// `hermes cron edit` на своём хосте. Промпт тянется отдельно, по одной рутине:
// в списке он не нужен и раздувал бы ответ.
//
// Расписание выбирается барабанами и собирается в ту самую строку, которую
// понимает Гермес (`30m`, `every 2h`, cron из пяти полей) — правило перевода
// в `HermesScheduleDraft`, проверяется стендом без симулятора.
struct HermesRoutineEditView: View {
    let routine: ApiHermesRoutine
    let store: HermesRoutinesStore

    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var draft: HermesScheduleDraft
    @State private var prompt = ""
    @State private var isLoaded = false
    @State private var isSaving = false

    private var currentSchedule: String {
        routine.scheduleDisplay.isEmpty ? routine.schedule : routine.scheduleDisplay
    }

    init(routine: ApiHermesRoutine, store: HermesRoutinesStore) {
        self.routine = routine
        self.store = store
        _name = State(initialValue: routine.name)
        _draft = State(initialValue: HermesScheduleDraft(schedule: routine.scheduleDisplay.isEmpty ? routine.schedule : routine.scheduleDisplay))
    }

    private var canSave: Bool {
        isLoaded && !isSaving
            && !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && draft.isValid
            && !prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: TFSpacing.md) {
                TFCard(surface: .grouped) {
                    VStack(alignment: .leading, spacing: TFSpacing.sm) {
                        Text("Название")
                            .tfText(.meta)
                            .foregroundStyle(Color.tfSub)
                        TFTextField("Название рутины", text: $name, surface: .tile)
                            .accessibilityIdentifier("hermes.routine.edit.name")
                    }
                }

                TFCard(surface: .grouped) {
                    VStack(alignment: .leading, spacing: TFSpacing.sm) {
                        Text("Расписание")
                            .tfText(.meta)
                            .foregroundStyle(Color.tfSub)
                        // Своё меню вместо системного `Picker`: у того подпись
                        // красится системным синим и не идёт за шрифтом
                        // приложения (владелец 08.12.2026).
                        Menu {
                            ForEach(HermesScheduleDraft.Mode.allCases, id: \.self) { mode in
                                Button {
                                    draft.mode = mode
                                } label: {
                                    if draft.mode == mode {
                                        Label(mode.title, systemImage: "checkmark")
                                    } else {
                                        Text(mode.title)
                                    }
                                }
                            }
                        } label: {
                            HStack(spacing: TFSpacing.sm) {
                                // Та же ступень, что у названия и промпта
                                // (`.input`): иначе подпись расписания
                                // выглядит мельче соседних полей.
                                Text(draft.mode.title)
                                    .tfText(.input)
                                    .foregroundStyle(Color.tfText)
                                Spacer(minLength: TFSpacing.xs)
                                Image(systemName: "chevron.up.chevron.down")
                                    .tfText(.meta)
                                    .foregroundStyle(Color.tfSub)
                            }
                            .padding(.horizontal, TFSpacing.md)
                            .frame(maxWidth: .infinity, minHeight: TFHitTarget.min)
                            .background(
                                Color.tfFieldDark,
                                in: RoundedRectangle(cornerRadius: TFRadius.lg, style: .continuous)
                            )
                        }
                        .tint(Color.tfText)
                        .accessibilityIdentifier("hermes.routine.edit.mode")

                        switch draft.mode {
                        case .minutes:
                            wheelRow(selection: $draft.amount, values: Array(1...59), suffix: "мин")
                        case .hours:
                            wheelRow(selection: $draft.amount, values: Array(1...23), suffix: "ч")
                        case .daily, .weekdays:
                            clockWheels
                        case .days:
                            clockWheels
                            weekdayChips
                        case .custom:
                            TFTextField("например */15 * * * *", text: $draft.raw, surface: .dark)
                                .accessibilityIdentifier("hermes.routine.edit.custom")
                        }
                    }
                }

                TFCard(surface: .grouped) {
                    VStack(alignment: .leading, spacing: TFSpacing.sm) {
                        Text("Промпт")
                            .tfText(.meta)
                            .foregroundStyle(Color.tfSub)
                        ZStack(alignment: .topLeading) {
                            if prompt.isEmpty {
                                Text(isLoaded ? "" : "Загружаю промпт…")
                                    .tfText(.input)
                                    .foregroundStyle(Color.tfDim)
                                    .padding(.horizontal, TFSpacing.sm)
                                    .padding(.vertical, TFSpacing.sm)
                                    .allowsHitTesting(false)
                            }
                            TextEditor(text: $prompt)
                                .scrollContentBackground(.hidden)
                                .background(Color.clear)
                                .tfText(.input)
                                .foregroundStyle(Color.tfText)
                                .frame(minHeight: 180)
                                .padding(.horizontal, TFSpacing.xs)
                                .padding(.vertical, TFSpacing.xs)
                                .accessibilityIdentifier("hermes.routine.edit.prompt")
                        }
                        .background(Color.tfFieldDark, in: RoundedRectangle(cornerRadius: TFRadius.lg, style: .continuous))
                    }
                }

                if let error = store.errorMessage {
                    Text(error)
                        .tfText(.meta)
                        .foregroundStyle(Color.tfRed)
                }

                TFButton("Сохранить", icon: "checkmark", isEnabled: canSave) {
                    Task { await save() }
                }
                .accessibilityIdentifier("hermes.routine.edit.save")
            }
            .padding(.horizontal, TFSpacing.screenHorizontal)
            .padding(.vertical, TFSpacing.md)
        }
        .background(Color.tfBackground.ignoresSafeArea())
        .navigationTitle("Правка рутины")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(Color.tfBackground, for: .navigationBar)
        .toolbarBackgroundVisibility(.visible, for: .navigationBar)
        .task { await loadPrompt() }
    }

    // MARK: - Барабаны

    private func wheelRow(selection: Binding<Int>, values: [Int], suffix: String) -> some View {
        HStack(spacing: TFSpacing.sm) {
            Picker("Количество", selection: selection) {
                ForEach(values, id: \.self) { value in
                    Text("\(value)").tag(value)
                }
            }
            .pickerStyle(.wheel)
            .tfText(.body)
            .frame(maxWidth: .infinity)
            Text(suffix)
                .tfText(.body)
                .foregroundStyle(Color.tfSub)
                .frame(width: 44, alignment: .leading)
        }
        .frame(height: 120)
    }

    private var clockWheels: some View {
        HStack(spacing: TFSpacing.xs) {
            Picker("Часы", selection: $draft.hour) {
                ForEach(0...23, id: \.self) { value in
                    Text(String(format: "%02d", value)).tag(value)
                }
            }
            .pickerStyle(.wheel)
            .tfText(.body)
            Text(":")
                .tfText(.title)
                .foregroundStyle(Color.tfSub)
            Picker("Минуты", selection: $draft.minute) {
                ForEach(Array(stride(from: 0, to: 60, by: 5)), id: \.self) { value in
                    Text(String(format: "%02d", value)).tag(value)
                }
            }
            .pickerStyle(.wheel)
            .tfText(.body)
        }
        .frame(height: 120)
        .accessibilityIdentifier("hermes.routine.edit.time")
    }

    private var weekdayChips: some View {
        HStack(spacing: TFSpacing.xs) {
            ForEach(HermesScheduleDraft.weekdayOrder, id: \.self) { day in
                let selected = draft.days.contains(day)
                Button {
                    if selected { draft.days.remove(day) } else { _ = draft.days.insert(day) }
                } label: {
                    Text(HermesScheduleDraft.weekdayTitles[day])
                        .tfText(.meta)
                        .foregroundStyle(selected ? Color.tfText : Color.tfSub)
                        .frame(maxWidth: .infinity, minHeight: TFHitTarget.min)
                        .background(
                            selected ? Color.tfRed.opacity(0.18) : Color.tfFixedNeutral,
                            in: RoundedRectangle(cornerRadius: TFRadius.lg, style: .continuous)
                        )
                }
                .buttonStyle(.plain)
                .accessibilityLabel(HermesScheduleDraft.weekdayTitles[day])
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
    }

    // MARK: - Данные

    private func loadPrompt() async {
        if let detail = try? await APIClient().hermesRoutine(id: routine.id) {
            prompt = detail.prompt
            if !detail.routine.name.isEmpty { name = detail.routine.name }
        }
        isLoaded = true
    }

    private func save() async {
        isSaving = true
        defer { isSaving = false }
        var fields: [String: JSONValue] = [
            "name": .string(name.trimmingCharacters(in: .whitespacesAndNewlines)),
            "schedule": .string(draft.schedule),
            "prompt": .string(prompt.trimmingCharacters(in: .whitespacesAndNewlines)),
        ]
        // Не отправляем то, что не менялось: правка — только реальные поля.
        if fields["name"] == .string(routine.name) { fields.removeValue(forKey: "name") }
        if fields["schedule"] == .string(currentSchedule) { fields.removeValue(forKey: "schedule") }
        if fields.isEmpty { dismiss(); return }
        if await store.update(routine, fields: fields) {
            dismiss()
        }
    }
}

// Рутина, открытая из календаря: календарь знает только идентификатор рутины
// (`hermes:<job_id>`), саму рутину и историю подтягиваем здесь.
struct HermesOccurrenceRoutineView: View {
    let jobId: String
    @State private var store = HermesRoutinesStore()
    @State private var routine: ApiHermesRoutine?
    @State private var failed = false

    var body: some View {
        Group {
            if let routine {
                HermesRoutineSheet(routine: routine, store: store, embedsNavigation: false)
            } else if failed {
                Text("Рутина не найдена")
                    .tfText(.body)
                    .foregroundStyle(Color.tfSub)
            } else {
                // Тихая загрузка: никаких индикаторов в шторке — там статичные
                // данные, и «солнышко» только мешает (владелец 08.12.2026).
                Color.clear
                    .task { await load() }
            }
        }
    }

    private func load() async {
        do {
            routine = try await APIClient().hermesRoutine(id: jobId).routine
            await store.load()
        } catch {
            failed = true
        }
    }
}
