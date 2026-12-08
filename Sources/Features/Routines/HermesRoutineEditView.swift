import SwiftUI

// Правка рутины Гермеса: имя, расписание и промпт.
//
// Пишет через сервер TaskFlow (`PATCH /hermes/routines/:id`), сервер — через
// `hermes cron edit` на своём хосте. Промпт тянется отдельно, по одной рутине:
// в списке он не нужен и раздувал бы ответ.
struct HermesRoutineEditView: View {
    let routine: ApiHermesRoutine
    let store: HermesRoutinesStore

    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var schedule: String
    @State private var prompt = ""
    @State private var isLoaded = false
    @State private var isSaving = false

    init(routine: ApiHermesRoutine, store: HermesRoutinesStore) {
        self.routine = routine
        self.store = store
        _name = State(initialValue: routine.name)
        _schedule = State(initialValue: routine.scheduleDisplay.isEmpty ? routine.schedule : routine.scheduleDisplay)
    }

    private var canSave: Bool {
        isLoaded && !isSaving
            && !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !schedule.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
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
                        TFTextField("Название рутины", text: $name, surface: .dark)
                            .accessibilityIdentifier("hermes.routine.edit.name")

                        Text("Расписание")
                            .tfText(.meta)
                            .foregroundStyle(Color.tfSub)
                            .padding(.top, TFSpacing.xs)
                        TFTextField("30m, every 2h или 0 8 * * 1-5", text: $schedule, surface: .dark)
                            .accessibilityIdentifier("hermes.routine.edit.schedule")
                        Text("Интервал («30m»), «every 2h» или cron из пяти полей.")
                            .tfText(.micro)
                            .foregroundStyle(Color.tfMutedText(darkOpacity: 0.7))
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
            "schedule": .string(schedule.trimmingCharacters(in: .whitespacesAndNewlines)),
            "prompt": .string(prompt.trimmingCharacters(in: .whitespacesAndNewlines)),
        ]
        // Не отправляем то, что не менялось: правка — только реальные поля.
        if fields["name"] == .string(routine.name) { fields.removeValue(forKey: "name") }
        let currentSchedule = routine.scheduleDisplay.isEmpty ? routine.schedule : routine.scheduleDisplay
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
                TFLoading(.block)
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
