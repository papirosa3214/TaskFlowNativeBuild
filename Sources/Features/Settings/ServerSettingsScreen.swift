import SwiftUI
import Observation

@MainActor @Observable
final class ServerSettingsViewModel {
    var snapshot: ServerSettingsSnapshot?
    var loading = false
    var error: String?
    var log: [ServerSettingLog] = []
    var logLoading = false
    private let api = APIClient()

    func load() async {
        #if DEBUG
        if ProcessInfo.processInfo.environment["TASKFLOW_DIAGNOSTICS_PREVIEW"] == "1" {
            snapshot = ServerSettingsSnapshot(settings: [], values: [:], updatedAt: [:])
            return
        }
        #endif
        guard !loading else { return }
        loading = true
        defer { loading = false }
        do { snapshot = try await api.serverSettings(); error = nil }
        catch {
            if case APIError.server(let status, _) = error, status == 404 {
                self.error = "Параметры пока недоступны на основном сервере. Попробуйте обновить позже."
            } else { self.error = error.localizedDescription }
        }
    }
    func loadLog() async {
        guard !logLoading else { return }
        logLoading = true
        defer { logLoading = false }
        do { log = try await api.serverSettingsLog(); error = nil }
        catch { self.error = error.localizedDescription }
    }
}

struct ServerSettingsScreen: View {
    @State private var model = ServerSettingsViewModel()
    @State private var editing: ServerSetting?
    @State private var showsLog = false

    var body: some View {
        List {
            if let error = model.error {
                Section {
                    Text(error).foregroundStyle(Color.tfSub)
                        .accessibilityIdentifier("server-settings-error")
                    Button("Обновить") { Task { await model.load() } }
                }
            }
            if model.loading && model.snapshot == nil { TFLoading(.inline) }
            if let snapshot = model.snapshot {
                ForEach(snapshot.groups, id: \.self) { group in
                    Section {
                        ForEach(snapshot.settings.filter { $0.group == group }) { setting in
                            Button { editing = setting } label: {
                                TFListRow(
                                    title: setting.label,
                                    trailing: AnyView(
                                        Text(setting.displayText(snapshot.values[setting.key] ?? setting.defaultValue))
                                            .tfText(.body)
                                            .foregroundStyle(Color.tfSub)
                                    ),
                                    titleStyle: .body,
                                    horizontalPadding: 0,
                                    chevron: .shown
                                )
                            }
                            .buttonStyle(.plain)
                            .tfSettingsListRow()
                            .accessibilityIdentifier("server-setting-" + setting.key)
                            .hintAnchor("server.setting." + setting.key)
                        }
                    } header: {
                        HStack(spacing: TFSpacing.xs) {
                            Text(groupTitle(group))
                                .tfText(.action)
                                .foregroundStyle(Color.tfSub)
                                .accessibilityAddTraits(.isHeader)
                            if let help = groupHelp(group) {
                                TFInfoHint(help)
                                    .accessibilityLabel("Что значит «" + groupTitle(group) + "»")
                                    .accessibilityIdentifier("server-settings-help-" + group)
                            }
                        }
                        .textCase(nil)
                    }
                }
                Section {
                    Button("История изменений") {
                        showsLog = true
                        Task { await model.loadLog() }
                    }
                    .tfText(.body)
                    .foregroundStyle(Color.tfText)
                    .tfSettingsListRow()
                }
            }
            Section {
                NavigationLink {
                    AppDiagnosticsScreen()
                } label: {
                    Label("Диагностика", systemImage: "waveform.path.ecg")
                        .tfText(.body)
                        .foregroundStyle(Color.tfText)
                }
                .tfSettingsListRow()
                .accessibilityIdentifier("server-settings-diagnostics")
            }
        }
        .tfSettingsListChrome()
        .tfScreenBackground()
        .tfNativeHeader("Параметры сервера")
        .tint(Color.tfText)
        .accessibilityIdentifier("server-settings-screen")
        .task { await model.load() }
        .refreshable { await model.load() }
        .tfSheet(item: $editing) { setting in
            ServerSettingEditor(setting: setting,
                value: model.snapshot?.values[setting.key] ?? setting.defaultValue) {
                    await model.load()
                }
        }
        .tfSheet(isPresented: $showsLog) {
            NavigationStack {
                List {
                    if model.logLoading { TFLoading(.inline) }
                    if let error = model.error { Text(error) }
                    if !model.logLoading && model.error == nil && model.log.isEmpty {
                        Text("Параметры ещё не меняли").foregroundStyle(Color.tfSub)
                    }
                    ForEach(model.log) { entry in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(model.snapshot?.settings.first { $0.key == entry.key }?.label ?? entry.key)
                            Text("\(readableLogValue(entry.oldValue, key: entry.key)) → \(readableLogValue(entry.newValue, key: entry.key))")
                                .foregroundStyle(Color.tfSub)
                            if let reason = entry.reason, !reason.isEmpty { Text(reason).tfText(.meta) }
                            Text(entry.createdAt).tfText(.meta).foregroundStyle(Color.tfSub)
                        }
                    }
                }
                .navigationTitle("История изменений")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Готово") { showsLog = false } } }
            }
        }
    }
    private func readableLogValue(_ raw: String?, key: String) -> String {
        guard let raw else { return "По умолчанию" }
        guard let data = raw.data(using: .utf8),
              let value = try? JSONDecoder().decode(JSONValue.self, from: data) else { return raw }
        return model.snapshot?.settings.first { $0.key == key }?.displayText(value) ?? value.serverSettingText
    }
    private func groupHelp(_ group: String) -> String? {
        switch group {
        case "тишина":
            "Когда сервер считает, что рабочий шаг завис, и как часто проверяет связь с провайдерами моделей. Это не ограничение длительности разговора."
        case "перезапуски":
            "Сколько раз сервер может перезапустить зависший шаг и сколько ждать итог перед его остановкой. Настройки не перезапускают сам сервер."
        case "расписания":
            "Как часто сервер ищет запланированные запуски, через сколько пробует снова после сбоя и когда прекращает повторы."
        case "снимки":
            "Что сохраняется о ходе рабочего шага, как часто и сколько версий хранится. Это не резервные копии базы."
        case "автоимпорт":
            "Входящий поток: как TaskFlow забирает подходящие задачи из подключённых проектов Linear. Отправка статусов назад в Linear здесь не настраивается."
        case "linear":
            "Исходящий поток: отправка статусов и служебных комментариев в Linear по связанным задачам. Не создаёт копии входящих задач."
        case "таймауты":
            "Сколько сервер ждёт конкретную операцию. Сейчас здесь ожидание модели, которая сравнивает тексты по смыслу, а не таймер ответа в чате."
        case "лимиты":
            "Предельные размеры контекста и вывода инструментов, бюджет действий и число запусков из серверной очереди. У каждого правила своя область действия."
        case "режим_приёма":
            "Как новые задачи поступают в работу и начинать ли приём с проверки рецензентом."
        case "память":
            "Наблюдатель сохраняет отдельные уроки и факты. Журнал смыслов выписывает тезисы и решения из чата. Сжатие истории для продолжения сессии настраивается отдельно, в «Лимитах»."
        case "чаты":
            "Что делать с сообщениями, пока роль отвечает, и нужно ли сохранять очередь на случай перезапуска."
        case "интеграция":
            "Автослияние рабочих веток, время на его тесты и совместимость со старым набором инструментов Pi."
        default:
            nil
        }
    }

    private func groupTitle(_ group: String) -> String {
        switch group {
        case "linear": "Синхронизация Linear"
        case "режим_приёма": "Приём задач"
        case "автоимпорт": "Автоимпорт"
        case "память": "Память"
        case "чаты": "Чаты"
        default: group.capitalized
        }
    }
}

private struct ServerSettingEditor: View {
    let setting: ServerSetting
    let value: JSONValue
    let onSaved: () async -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var number = ""
    @State private var enabled = false
    @State private var option = ""
    @State private var saving = false
    @State private var error: String?
    @State private var confirmsReset = false
    private let api = APIClient()

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    if setting.kind == "bool" {
                        HStack {
                            Text(setting.label)
                            Spacer()
                            TFToggle(isOn: $enabled)
                        }
                    } else if setting.kind == "enum" {
                        Picker(setting.label, selection: $option) {
                            ForEach(setting.options ?? [], id: \.self) { item in
                                Text(JSONValue.string(item).serverSettingText).tag(item)
                            }
                        }
                    } else if setting.kind == "string" {
                        TextField("Значение", text: $option)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .accessibilityIdentifier("server-setting-value")
                    } else {
                        TextField("Значение", text: $number)
                            .keyboardType(.numbersAndPunctuation)
                            .accessibilityIdentifier("server-setting-value")
                        if !setting.unit.isEmpty { Text("Единица: " + setting.unit).foregroundStyle(Color.tfSub) }
                        if let min = setting.min, let max = setting.max {
                            Text("От \(setting.displayNumber(min)) до \(setting.displayNumber(max))").foregroundStyle(Color.tfSub)
                        }
                    }
                } header: { Text(setting.label) }
                footer: {
                    Text("По умолчанию: " + setting.displayText(setting.defaultValue))
                }
                if let error { Section { Text(error).foregroundStyle(Color.tfCoral) } }
                Section {
                    Button("Сбросить к значению по умолчанию") { confirmsReset = true }
                        .accessibilityIdentifier("server-setting-reset")
                } footer: {
                    if let explanation = setting.explanation, !explanation.isEmpty {
                        Text(explanation)
                            .tfText(.action)
                            .foregroundStyle(Color.tfSub)
                            .fixedSize(horizontal: false, vertical: true)
                            .textCase(nil)
                            .accessibilityIdentifier("server-setting-explanation")
                    }
                }
            }
            .disabled(saving)
            .navigationTitle("Параметр")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Отмена") { dismiss() }.disabled(saving) }
                ToolbarItem(placement: .confirmationAction) {
                    if saving { TFLoading(.inline) }
                    else { Button("Сохранить") { Task { await save() } }.accessibilityIdentifier("server-setting-save") }
                }
            }
            .confirmationDialog("Сбросить параметр?", isPresented: $confirmsReset, titleVisibility: .visible) {
                Button("Сбросить") { Task { await reset() } }
            }
            .onAppear {
                if case .number(let v) = value { number = setting.displayNumber(v) }
                if case .bool(let v) = value { enabled = v }
                if case .string(let v) = value { option = v }
            }
        }
    }
    private func save() async {
        saving = true
        defer { saving = false }
        do {
            let next: JSONValue
            if setting.kind == "bool" { next = .bool(enabled) }
            else if setting.kind == "enum" {
                guard (setting.options ?? []).contains(option) else { throw SettingValidationError(message: "Выберите значение") }
                next = .string(option)
            } else if setting.kind == "string" {
                let text = option.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !text.isEmpty else { throw SettingValidationError(message: "Введите значение") }
                next = .string(text)
            } else { next = try setting.validatedNumber(number) }
            try await api.updateServerSetting(key: setting.key, value: next)
            await onSaved()
            dismiss()
        } catch { self.error = error.localizedDescription }
    }
    private func reset() async {
        saving = true
        defer { saving = false }
        do {
            try await api.resetServerSetting(key: setting.key)
            await onSaved()
            dismiss()
        } catch { self.error = error.localizedDescription }
    }
}
