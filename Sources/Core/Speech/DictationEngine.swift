import AVFoundation
import FluidAudio
import Observation

// ═══════════ DictationEngine — распознавание речи на устройстве ═══════════
//
// Просьба владельца 03.09.2026: «подключи уже искусственный интеллект, то
// есть распознавание речи». До этого коммита `micKeyboardBar` в
// `NoteEditorScreen`/`TaskFormScreen` был чистой декорацией (`Button {}` —
// см. их комментарии) — «в проекте нигде нет живого ASR-провода на native»
// (было честно задокументировано, не мой недосмотр).
//
// Локально: прежний Parakeet TDT или Nemotron Unified (RU/FP16/560 мс).
// GigaAM работает на сервере. Nemotron и GigaAM используют одну потоковую
// сессию на фразу; стоп дополняет подтверждённый префикс, не переписывая его.
@MainActor
@Observable
public final class DictationEngine {
    public static let shared = DictationEngine()

    public enum ModelState: Equatable {
        case unknown
        case notDownloaded
        case downloading(Double)
        case ready
        case failed(String)
    }

    public enum RecordingState: Equatable {
        case idle
        case recording
        case transcribing
        case failed(String)
    }

    /// Какую версию Parakeet держим на телефоне. Владелец 20.09.2026:
    /// «пусть будет лёгкая и тяжёлая — двух моделей достаточно». Английскую
    /// v2 не показываем вовсе: русский она не понимает.
    public enum ModelChoice: String, CaseIterable, Identifiable, Sendable {
        case tdtCtc110m
        case v3
        case nemotronUnified

        public var id: String { rawValue }

        var version: AsrModelVersion? {
            switch self {
            case .v3: .v3
            case .tdtCtc110m: .tdtCtc110m
            case .nemotronUnified: nil
            }
        }

        public var displayName: String {
            switch self {
            case .v3: "Parakeet TDT v3"
            case .tdtCtc110m: "Parakeet 110M"
            case .nemotronUnified: "Nemotron Unified 0.6B"
            }
        }

        public var note: String {
            switch self {
            case .v3: "тяжёлая, понимает русский"
            case .tdtCtc110m: "лёгкая и быстрая"
            case .nemotronUnified: "русский, потоковая FP16 · 560 мс контекст"
            }
        }
    }

    /// Где распознаём запись (просьба владельца 09.11.2026: «прокинуть этот
    /// виспер мне на телефон… галочку поставь локальный, либо сервера виспер
    /// использовать чтобы я попробовал протестил»). Телефон — Parakeet на ANE,
    /// офлайн и без сети. Сервер — whisper large-v3-turbo на видеокарте `.110`
    /// через `POST /api/audio/transcribe`: аудио уходит на сервер, текст
    /// возвращается готовым (тонкий клиент, ни разбора, ни нормализации тут).
    public enum Source: String, CaseIterable, Identifiable, Sendable {
        case onDevice
        case server

        public var id: String { rawValue }

        public var displayName: String {
            switch self {
            case .onDevice: "Телефон"
            case .server: "Сервер"
            }
        }

        public var note: String {
            switch self {
            case .onDevice: "Локальная модель, работает офлайн"
            case .server: "GigaAM на .110, нужна сеть"
            }
        }

        /// Развёрнутое описание для развёрнутой строки настроек.
        public var detail: String {
            switch self {
            case .onDevice:
                "Распознаёт выбранную локальную модель на телефоне. Интернет не нужен, аудио с устройства не уходит."
            case .server:
                "Аудио уходит на сервер и распознаётся GigaAM-v4. Нужна связь с сервером. Слова и знаки препинания появляются по ходу речи; при остановке дописывается только остаток фразы."
            }
        }
    }

    private static let selectedModelKey = "dictation.selectedModel"
    private static let enabledKey = "dictation.isEnabled"
    private static let sourceKey = "dictation.source"
    private static let livePreviewKey = "dictation.livePreview"

    /// Выбранная модель переживает перезапуск: выбор владельца не должен
    /// сбрасываться к v3 при каждом входе в настройки.
    public private(set) var selectedModel: ModelChoice
    /// Диктовка на устройстве вкл/выкл. Выключена — микрофон не пишет вовсе,
    /// приложение не трогает модель (и не докачивает её втихую).
    public private(set) var isEnabled: Bool
    /// Источник распознавания переживает перезапуск — выбор владельца не
    /// должен сбрасываться к телефону при каждом входе в настройки.
    public private(set) var source: Source
    /// Общая настройка живого текста. Холм запрашивает его для своей записи отдельно.
    public private(set) var isLivePreviewEnabled: Bool
    private var liveTextRequestedByRecording = false
    private var usesLiveText: Bool { isLivePreviewEnabled || liveTextRequestedByRecording }

    public private(set) var modelState: ModelState = .unknown
    public private(set) var recordingState: RecordingState = .idle
    /// Уведомляет композер один раз: пора сохранить принятый отрезок.
    public private(set) var recordingTimeLimitReached = false
    private var recordingGeneration = 0
    private var startGeneration = 0
    private var isStartingRecording = false

    /// Живой уровень громкости записи (0…1) — для анимации амплитуды у
    /// микрофона (LOCK-254, владелец 30.09.2026: «посмотри, как в чате
    /// работает голосовое, вырежи оттуда кусок, вставь сюда»). Тот же
    /// `VoiceWaveform.recordingLevel` с тем же асимметричным сглаживанием,
    /// что и запись голосового сообщения в чате — просто источник децибел
    /// другой (сырые PCM-сэмплы tap-колбэка вместо `AVAudioRecorder.meters`,
    /// у `DictationEngine` иной способ захвата микрофона).
    public private(set) var currentLevel: Double = 0

    /// Короткое сообщение о результате действия («Модель актуальна»,
    /// «Модель удалена»). Нужно потому, что кнопка без отклика выглядит
    /// мёртвой (замечание владельца 20.09.2026: «нажимаю, ничего не
    /// происходит, и мне непонятно, работает кнопка или нет»). Гаснет само.
    public private(set) var feedback: String?
    private var feedbackTask: Task<Void, Never>?

    private var asrManager: AsrManager?
    private var modelGeneration = 0
    private var nemotron: StreamingUnifiedAsrManager?
    private var nemotronTask: Task<String?, Never>?
    private var nemotronCleanupTask: Task<Void, Never>?
    private var stablePreview = StableDictationText()
    public private(set) var lastFinalizationError: String?
    public var preservesLivePrefix: Bool { source == .server || selectedModel == .nemotronUnified }
    private static let nemotronConfig = UnifiedConfig(leftFrames: 70, chunkFrames: 2, rightFrames: 5, family: .nemotronMultilingual(.ru))
    private static var nemotronCacheBase: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("TaskFlowNemotron560", isDirectory: true)
    }
    private static var nemotronCacheReady: Bool {
        let family = nemotronConfig.family
        let required = [family.streamingEncoderFile(precision: .fp16, contextSuffix: nemotronConfig.contextSuffix), family.decoderFile, family.jointDecisionFile, family.vocab]
        // The SDK chooses the repository folder; only advertise a complete local bundle.
        guard let dirs = try? FileManager.default.contentsOfDirectory(at: nemotronCacheBase, includingPropertiesForKeys: nil) else { return false }
        return dirs.contains { dir in required.allSatisfy { FileManager.default.fileExists(atPath: dir.appendingPathComponent($0).path) } }
    }
    private var selectedFilesExist: Bool {
        guard let version = selectedModel.version else { return Self.nemotronCacheReady }
        return AsrModels.modelsExist(at: AsrModels.defaultCacheDirectory(for: version), version: version)
    }
    /// Те же веса, что держит `asrManager`, — их переиспользует превью:
    /// второй загрузки на диск и второго комплекта моделей нет.
    private var loadedModels: AsrModels?
    private var decoderState: TdtDecoderState?
    private let recorder = MicRecorder()

    // MARK: - Живое превью (псевдо-стриминг)

    /// Что Parakeet «слышит» прямо сейчас. Пусто, пока не началось превью.
    ///
    /// Владелец 04.12.2026: промежуточные слова выходили кривыми и потом сами
    /// исправлялись. Причина была в устройстве превью, а не в модели: каждый
    /// проход перечитывал накопленный кусок с НУЛЯ и со свежим декодером, а
    /// последнее слово прихода приходило обрезанным. Теперь превью идёт через
    /// `SlidingWindowAsrManager` из FluidAudio — псевдо-стриминг на тех же
    /// весах TDT v3 (никаких новых загрузок): одно окно скользит по звуку,
    /// уже выданные токены всех окон накапливаются для показа.
    /// Финальный текст по-прежнему даёт батч-проход ниже — превью его не
    /// подменяет.
    public private(set) var partialText: String = ""

    /// Накопитель уже выданных библиотекой частей токенов всех окон.
    private var previewText = DictationPreviewText()
    /// Куски звука от микрофона к менеджеру превью. Живёт в отдельном
    /// классе: `feedPreview` приходит с аудио-потока, а движок — `@MainActor`.
    private nonisolated let previewPipe = DictationPreviewPipe()
    /// Задачи превью: подача звука и чтение обновлений.
    private var previewTasks: [Task<Void, Never>] = []
    /// Менеджер скользящего окна текущей диктовки — нужен, чтобы погасить
    /// его при сбросе, а не оставлять висеть до конца жизни приложения.
    private var previewManager: SlidingWindowAsrManager?
    /// Поток превью на серверный GigaAM. Живёт вместо `previewManager`, когда
    /// источник распознавания — сервер: на телефоне тогда нет ни весов, ни
    /// скользящего окна, только мост звука по WebSocket.
    private var serverPreview: ServerPreviewStream?
    /// Серверный поток, у которого ещё надо забрать финальный текст.
    /// `stopPreview` его не гасит: `flush` должен уйти по живому сокету.
    private var serverStreamToFinish: ServerPreviewStream?
    /// Номер сессии превью. Растёт на каждом сбросе; обновление, пришедшее
    /// после сброса, по этому номеру понимает, что его текст уже не нужен.
    private var previewGeneration = 0

    private init() {
        let raw = UserDefaults.standard.string(forKey: Self.selectedModelKey) ?? ""
        selectedModel = ModelChoice(rawValue: raw) ?? .v3
        isEnabled = UserDefaults.standard.object(forKey: Self.enabledKey) as? Bool ?? true
        let storedSource = UserDefaults.standard.string(forKey: Self.sourceKey) ?? ""
        source = Source(rawValue: storedSource) ?? .onDevice
        isLivePreviewEnabled = UserDefaults.standard.object(forKey: Self.livePreviewKey) as? Bool ?? false
        refreshModelState()
    }

    private func showFeedback(_ text: String) {
        feedback = text
        feedbackTask?.cancel()
        feedbackTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(4))
            if !Task.isCancelled { feedback = nil }
        }
    }

    // MARK: - Настройки модели

    public func setEnabled(_ enabled: Bool) {
        guard enabled != isEnabled else { return }
        isEnabled = enabled
        UserDefaults.standard.set(enabled, forKey: Self.enabledKey)
        if !enabled { cancelRecording() }
    }

    /// Переключатель «слова расшифровываются сразу».
    ///
    /// Включён — во время записи идут повторные проходы ASR и `partialText`
    /// обновляется каждые ~0.4 с. Выключен — проходов нет вовсе (работает
    /// батч-диктовка), а экран и буфер очищаются: иначе после выключения
    /// осталась бы полуфраза от последнего прохода и звук в памяти.
    public func setLivePreviewEnabled(_ enabled: Bool) {
        guard enabled != isLivePreviewEnabled else { return }
        isLivePreviewEnabled = enabled
        UserDefaults.standard.set(enabled, forKey: Self.livePreviewKey)
        if recordingState == .recording, source == .server || selectedModel == .nemotronUnified { return }
        if !usesLiveText {
            partialText = ""
            previewReset()
        }
        // Запись уже идёт: включили — начинаем кормить превью с этого места,
        // выключили — перестаём копировать куски звука на аудио-потоке.
        if recordingState == .recording { installPreviewFeed() }
    }

    /// Переключение источника распознавания. Запись, начатая на одном
    /// источнике, не переносится на другой: смена во время записи её отменяет.
    public func selectSource(_ newSource: Source) {
        guard newSource != source else { return }
        cancelRecording()
        source = newSource
        UserDefaults.standard.set(newSource.rawValue, forKey: Self.sourceKey)
        showFeedback("Распознавание: \(newSource.displayName.lowercased())")
    }

    /// Замена модели: сохраняем выбор, снимаем старые веса из памяти (они не
    /// подходят новому движку) и сразу качаем, если выбранной версии нет.
    public func selectModel(_ choice: ModelChoice) async {
        guard choice != selectedModel else { return }
        cancelRecording()
        modelGeneration &+= 1
        nemotron = nil
        loadedModels = nil
        selectedModel = choice
        modelState = .unknown
        UserDefaults.standard.set(choice.rawValue, forKey: Self.selectedModelKey)
        asrManager = nil
        decoderState = nil
        refreshModelState()
        if case .notDownloaded = modelState {
            await downloadModelIfNeeded()
        }
        if case .ready = modelState {
            showFeedback("Выбрана \(choice.displayName)")
        }
    }

    /// «Проверить и обновить». FluidAudio обновления сам не сверяет, поэтому
    /// честно сообщаем по факту: весов нет — качаем; веса на месте — значит
    /// актуальны. Без сообщения кнопка выглядит нерабочей.
    public func checkModel() async {
        let hadFiles = selectedFilesExist
        await downloadModelIfNeeded()
        switch modelState {
        case .ready: showFeedback(hadFiles ? "Модель актуальна" : "Модель скачана")
        case .failed(let message): showFeedback(message)
        default: break
        }
    }

    /// Удаление весов выбранной версии с диска. Статус пересчитывается по
    /// факту (папка), а не по флагу: прерванная загрузка флаг разъедет.
    public func deleteModel() {
        if case .downloading = modelState { showFeedback("Дождитесь окончания загрузки"); return }
        cancelRecording()
        modelGeneration &+= 1
        loadedModels = nil
        asrManager = nil
        decoderState = nil
        nemotron = nil
        let dir = selectedModel.version.map { AsrModels.defaultCacheDirectory(for: $0) } ?? Self.nemotronCacheBase
        try? FileManager.default.removeItem(at: dir)
        refreshModelState()
        showFeedback("Модель удалена")
    }

    // MARK: - Модель

    /// Дешёвая проверка на диске, без сети — вызывать при открытии
    /// «Модели и голоса» и при старте приложения, чтобы честно показать
    /// «скачана»/«не скачана», не имитируя.
    public func refreshModelState() {
        guard case .downloading = modelState else {
            modelState = selectedFilesExist ? .ready : .notDownloaded
            return
        }
    }

    public func downloadModelIfNeeded() async {
        if case .ready = modelState, (selectedModel == .nemotronUnified ? nemotron != nil : asrManager != nil) { return }
        if case .downloading = modelState { return }
        let choice = selectedModel
        modelGeneration &+= 1
        let generation = modelGeneration
        modelState = .downloading(0)
        if choice == .nemotronUnified {
            do {
                let manager = StreamingUnifiedAsrManager(config: Self.nemotronConfig, encoderPrecision: .fp16)
                try await manager.loadModels(to: Self.nemotronCacheBase, progressHandler: { progress in
                    Task { @MainActor in
                        guard DictationEngine.shared.modelGeneration == generation else { return }
                        if case .downloading = DictationEngine.shared.modelState { DictationEngine.shared.modelState = .downloading(progress.fractionCompleted) }
                    }
                })
                guard selectedModel == choice, modelGeneration == generation else { return }
                nemotron = manager
                modelState = .ready
            } catch { if selectedModel == choice, modelGeneration == generation { modelState = .failed(Self.message(error)) } }
            return
        }
        guard let version = choice.version else { return }
        do {
            let models = try await AsrModels.downloadAndLoad(
                version: version,
                progressHandler: { progress in
                    Task { @MainActor in
                        guard DictationEngine.shared.modelGeneration == generation else { return }
                        if case .downloading = DictationEngine.shared.modelState {
                            DictationEngine.shared.modelState = .downloading(progress.fractionCompleted)
                        }
                    }
                }
            )
            let manager = AsrManager(config: .default)
            try await manager.loadModels(models)
            guard selectedModel == choice, modelGeneration == generation else { return }
            asrManager = manager
            loadedModels = models
            decoderState = try TdtDecoderState()
            modelState = .ready
        } catch {
            if selectedModel == choice, modelGeneration == generation { modelState = .failed(Self.message(error)) }
        }
    }

    // MARK: - Запись + распознавание

    /// Пуш-ту-токовый режим: жмём — пишем, ещё раз жмём (или зовём
    /// `stopRecordingAndTranscribe`) — получаем текст. Дозагружает модель
    /// сама, если она ещё не скачана (первая диктовка в жизни установки).
    /// Уже открытый захват нельзя прерывать началом голосового звонка.
    var hasOngoingCapture: Bool { isStartingRecording || recordingState == .recording }

    public func startRecording(alwaysShowLiveText: Bool = false) async {
        guard !SecretaryVoiceAudioLifetime.shared.isOwned else {
            recordingState = .failed("Завершите голосовой разговор перед диктовкой")
            return
        }
        // После ошибки состояние остаётся .failed, а следующая диктовка
        // молча выходила по guard ниже: кнопка «мертва» до перезапуска
        // приложения (владелец 08.12.2026). Новая попытка снимает ошибку.
        guard !isStartingRecording else { return }
        if case .failed = recordingState { recordingState = .idle }
        guard recordingState == .idle else { return }
        isStartingRecording = true
        startGeneration &+= 1
        let startID = startGeneration
        defer { isStartingRecording = false }
        // Выключено в настройках — не пишем и не докачиваем модель втихую.
        guard isEnabled else {
            recordingState = .failed("Диктовка на устройстве выключена в настройках")
            return
        }
        let granted = await AVAudioApplication.requestRecordPermission()
        guard !Task.isCancelled, startGeneration == startID else { return }
        guard granted else {
            recordingState = .failed("Нет доступа к микрофону — разрешите в Настройках iOS")
            return
        }
        // Серверный источник модель в телефоне не трогает: ни качает, ни греет.
        // Иначе первая же серверная диктовка тянула бы веса Parakeet впустую.
        if source == .onDevice, (selectedModel == .nemotronUnified ? nemotron == nil : asrManager == nil) {
            await downloadModelIfNeeded()
            guard !Task.isCancelled, startGeneration == startID else { return }
            guard selectedModel == .nemotronUnified ? nemotron != nil : asrManager != nil else { return }
        }
        if source == .onDevice, selectedModel == .nemotronUnified, let manager = nemotron {
            await nemotronCleanupTask?.value
            guard !Task.isCancelled, startGeneration == startID else { return }
            do { try await manager.reset() } catch { recordingState = .failed(Self.message(error)); return }
        }
        lastFinalizationError = nil
        // Пока ждали разрешение или локальную модель, состояние могло измениться.
        guard recordingState == .idle else { return }
        liveTextRequestedByRecording = alwaysShowLiveText
        do {
            currentLevel = 0
            recorder.onLevel = { [weak self] averageDecibels, peakDecibels in
                Task { @MainActor in
                    guard let self, self.recordingState == .recording else { return }
                    self.currentLevel = VoiceWaveform.recordingLevel(
                        previous: self.currentLevel,
                        averageDecibels: averageDecibels,
                        peakDecibels: peakDecibels
                    )
                }
            }
            recordingTimeLimitReached = false
            recordingGeneration &+= 1
            let generation = recordingGeneration
            recorder.onLimitReached = { [weak self] in
                Task { @MainActor in
                    guard let self, self.recordingState == .recording,
                          self.recordingGeneration == generation else { return }
                    self.recordingTimeLimitReached = true
                }
            }
            partialText = ""
            previewReset()
            try await recorder.start {
                try Task.checkCancellation()
                guard self.startGeneration == startID, self.isEnabled else { throw CancellationError() }
            }
            // Отмена могла прийти между возвратом async-захвата и этим продолжением.
            guard !Task.isCancelled, startGeneration == startID, isEnabled else {
                _ = recorder.stop()
                return
            }
            recordingState = .recording
            installPreviewFeed()
        } catch {
            guard !Task.isCancelled, startGeneration == startID, !(error is CancellationError) else { return }
            let reason = Self.message(error)
            // Причина видна владельцу сразу и в журнале телефона на сервере:
            // без этого отказ записи был молчаливым и разбирать было нечем.
            ClientLog.shared.add("dictation:start-fail \(reason)")
            recordingState = .failed(reason)
        }
    }

    /// Возвращает распознанный текст (без начальных/конечных пробелов) или
    /// `nil`, если запись была пустой/слишком короткой/распознавание упало —
    /// вызывающий код просто ничего не вставляет, без модалок с ошибкой:
    /// микрофон — необязательный ускоритель ввода, а не критичный путь.
    @discardableResult
    public func stopRecordingAndTranscribe() async -> String? {
        guard recordingState == .recording else { return nil }
        recorder.onChunk = nil
        // Превью гасим ДО батч-прохода и дожидаемся: два распознавания на
        // одном наборе весов одновременно дают рваный текст.
        let localStream = nemotronTask
        nemotronTask = nil
        let accepted = partialText
        let recordingSource = source
        let preview = stopPreview()
        let serverStream = serverStreamToFinish
        serverStreamToFinish = nil
        previewGeneration &+= 1
        previewText = DictationPreviewText()
        let buffer = recorder.stop()
        currentLevel = 0
        partialText = ""
        await preview?.cancel()
        if let localStream {
            recordingState = .transcribing
            defer { recordingState = .idle }
            let final = await withTaskCancellationHandler { await localStream.value } onCancel: { localStream.cancel() }
            if final == nil || !StableDictationText.canExtend(accepted: accepted, candidate: final ?? "") { lastFinalizationError = "Локальная расшифровка не подтвердила продолжение; сохранён прежний текст" }
            let result = StableDictationText.finalText(accepted: accepted, candidate: final)
            if !result.isEmpty { DictationLog.addEntry(engine: "nemotron-unified", raw: result, normalized: result) }
            return result
        }
        guard let buffer, buffer.frameLength > 0 else {
            serverStream?.cancel()
            recordingState = .idle
            return accepted.isEmpty ? nil : accepted
        }
        if recordingSource == .server {
            recordingState = .transcribing
            defer { recordingState = .idle }
            // Живой поток уже выполнил распознавание: только flush, без
            // повторной отправки записи. Для записи без живого потока — один POST.
            if let stream = serverStream {
                let text = await withTaskCancellationHandler { await stream.finish() } onCancel: { stream.cancel() }
                if text == nil {
                    lastFinalizationError = "Сервер не подтвердил финал; сохранён распознанный текст"
                    return accepted.isEmpty ? nil : accepted
                }
                if !StableDictationText.canExtend(accepted: accepted, candidate: text ?? "") { lastFinalizationError = "Сервер изменил уже показанный текст; сохранён прежний префикс" }
                let result = StableDictationText.finalText(accepted: accepted, candidate: text)
                DictationLog.addEntry(engine: "server", raw: result, normalized: result)
                return result
            }
            let fallback = await transcribeOnServer(buffer)
            if fallback == nil { lastFinalizationError = "Сервер не вернул расшифровку" }
            if let fallback {
                DictationLog.addEntry(engine: "server", raw: fallback, normalized: fallback)
            }
            return fallback
        }
        guard let asrManager, decoderState != nil else {
            recordingState = .idle
            return nil
        }
        recordingState = .transcribing
        defer { recordingState = .idle }
        do {
            var state = decoderState!
            let result = try await asrManager.transcribe(buffer, decoderState: &state, language: .russian)
            decoderState = state
            let text = result.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { return nil }
            DictationLog.addEntry(engine: "parakeet", raw: text, normalized: text)
            return text
        } catch {
            recordingState = .failed(Self.message(error))
            return nil
        }
    }

    // MARK: - Распознавание на сервере

    private struct ServerTranscript: Decodable { let text: String }

    /// Запись уходит на сервер сырыми байтами WAV и возвращается текстом.
    /// Разбора текста и нормализации здесь нет намеренно: по правилу тонкого
    /// клиента это делает сервер (см. `server/src/routes/transcribe.ts`).
    private func transcribeOnServer(_ buffer: AVAudioPCMBuffer) async -> String? {
        guard let wav = Self.wavData(from: buffer) else {
            recordingState = .failed("Не удалось подготовить запись")
            return nil
        }
        do {
            let response: ServerTranscript = try await APIClient().uploadRaw(
                path: "/audio/transcribe",
                query: [],
                data: wav,
                mime: "audio/wav"
            )
            let text = response.text.trimmingCharacters(in: .whitespacesAndNewlines)
            return text.isEmpty ? nil : text
        } catch {
            recordingState = .failed(Self.message(error))
            return nil
        }
    }

    /// PCM из буфера записи в контейнер WAV (16 бит, моно): серверный ASR
    /// принимает сырые байты и разбирает их ffmpeg — без контейнера он не
    /// поймёт, что это за звук. Частота не пересчитывается: 48 кГц с микрофона
    /// ffmpeg приводит к 16 кГц сам, дублировать ресемплинг здесь незачем.
    static func wavData(from buffer: AVAudioPCMBuffer) -> Data? {
        guard let channels = buffer.floatChannelData else { return nil }
        let frames = Int(buffer.frameLength)
        guard frames > 0 else { return nil }
        let sampleRate = UInt32(buffer.format.sampleRate)
        let sampleCount = frames
        let byteCount = sampleCount * 2

        var data = Data(capacity: 44 + byteCount)
        func append(_ value: UInt32) {
            var little = value.littleEndian
            withUnsafeBytes(of: &little) { data.append(contentsOf: $0) }
        }
        func append(_ value: UInt16) {
            var little = value.littleEndian
            withUnsafeBytes(of: &little) { data.append(contentsOf: $0) }
        }
        data.append(contentsOf: Array("RIFF".utf8))
        append(UInt32(36 + byteCount))
        data.append(contentsOf: Array("WAVE".utf8))
        data.append(contentsOf: Array("fmt ".utf8))
        append(UInt32(16))            // размер блока fmt
        append(UInt16(1))             // PCM
        append(UInt16(1))             // моно
        append(sampleRate)
        append(sampleRate * 2)        // байт в секунду
        append(UInt16(2))             // байт на кадр
        append(UInt16(16))            // бит на сэмпл
        data.append(contentsOf: Array("data".utf8))
        append(UInt32(byteCount))

        let samples = channels[0]
        var pcm = [Int16](repeating: 0, count: sampleCount)
        for index in 0..<sampleCount {
            let clamped = max(-1, min(1, samples[index]))
            pcm[index] = Int16((clamped * 32767).rounded())
        }
        pcm.withUnsafeBytes { data.append(contentsOf: $0) }
        return data
    }

    public func cancelRecording() {
        startGeneration &+= 1
        // Чистим экран и превью ДО проверки состояния: после ошибки записи
        // состояние `.failed`, а полуфраза от превью на экране осталась бы.
        partialText = ""
        previewReset()
        if case .failed = recordingState { recordingState = .idle; return }
        guard recordingState == .recording else { return }
        recorder.onChunk = nil
        _ = recorder.stop()
        currentLevel = 0
        recordingState = .idle
    }

    // MARK: - Превью: скользящее окно

    /// Приходит с аудио-потока.
    private nonisolated func feedPreview(_ chunk: AVAudioPCMBuffer) {
        previewPipe.push(chunk)
    }

    /// Кормить ли превью кусками звука. Выключенный флаг означает «ни окна,
    /// ни копии буфера»: копировать звук на аудио-потоке даром не нужно.
    private func installPreviewFeed() {
        if source == .onDevice, selectedModel == .nemotronUnified, recordingState == .recording {
            guard nemotronTask == nil, let manager = nemotron else { return }
            let generation = previewGeneration
            let chunks = previewPipe.open()
            recorder.onChunk = { [weak self] chunk in self?.feedPreview(chunk) }
            nemotronTask = Task { [weak self, manager] in
                do {
                    for await chunk in chunks {
                        try Task.checkCancellation()
                        try await manager.appendAudio(chunk)
                        try await manager.processBufferedAudio()
                        let text = await manager.getPartialTranscript()
                        // Unified's greedy RNNT commits native token pieces to its
                        // transcript cache. Do not buffer until the next word.
                        if self?.usesLiveText == true { self?.applyServerPreview(generation: generation, text: text) }
                    }
                    try Task.checkCancellation()
                    return try await manager.finish()
                } catch { return nil }
            }
            return
        }
        guard usesLiveText, recordingState == .recording else {
            recorder.onChunk = nil
            discardPreview()
            return
        }
        recorder.onChunk = { [weak self] chunk in
            self?.feedPreview(chunk)
        }
        switch source {
        case .server: startServerPreview()
        case .onDevice: startPreview()
        }
    }

    /// Превью через потоковый GigaAM на сервере.
    ///
    /// Ничего не грузит и не греет на телефоне: звук уходит на `.110`, текст
    /// приходит целой фразой с начала (`partialText`), а не токенами —
    /// поэтому склейки кусков здесь нет, в отличие от скользящего окна.
    private func startServerPreview() {
        guard source == .server, usesLiveText, recordingState == .recording else { return }
        previewGeneration &+= 1
        let generation = previewGeneration
        let stream = ServerPreviewStream()
        serverPreview = stream
        let chunks = previewPipe.open()
        stream.start(chunks: chunks) { [weak self] text in
            Task { @MainActor in
                self?.applyServerPreview(generation: generation, text: text)
            }
        }
    }

    /// Серверное E2E-превью и подтверждённые части токенов Nemotron приходят
    /// кумулятивно: принимаем только продолжение неизменяемого префикса.
    private func applyServerPreview(generation: Int, text: String) {
        guard previewGeneration == generation, recordingState == .recording else { return }
        guard stablePreview.accept(text) else { return }
        partialText = stablePreview.text
    }

    /// Поднять сессию превью: менеджер скользящего окна на уже загруженных
    /// весах TDT v3 и чтение его обновлений.
    ///
    /// Отдельная сессия на каждую диктовку: `SlidingWindowAsrManager` держит
    /// накопленные токены и подтверждённый текст, переносить их в следующую
    /// запись нельзя. Веса при этом не перезагружаются — берём тот же
    /// `AsrModels`, что уже держит батч-проход.
    private func startPreview() {
        guard source == .onDevice, usesLiveText, recordingState == .recording,
              let models = loadedModels
        else { return }
        previewGeneration &+= 1
        let generation = previewGeneration
        previewText = DictationPreviewText()
        // Окно подобрано под диктовку фразы: первый текст — уже после chunk +
        // right (1,0 + 0,5 = 1,5 с речи), дальше окно каждую секунду. Слева
        // держим 5 с контекста: без него окно давало неверные слова, которые
        // жили на экране до финального прохода
        // (владелец 06.12.2026). Сумма 6,8 с обязана влезать в 15 с модели,
        // сейчас 6,5 с; иначе `validate()` бросит `invalidConfiguration`
        // (SlidingWindowAsrManager.swift:814-826).
        let config = SlidingWindowAsrConfig(
            chunkSeconds: 1.0,
            hypothesisChunkSeconds: 0.5,
            leftContextSeconds: 5.0,
            rightContextSeconds: 0.5,
            minContextForConfirmation: 2.0,
            confirmationThreshold: 0.8,
            language: .russian
        )
        let manager = SlidingWindowAsrManager(config: config)
        let chunks = previewPipe.open()
        previewManager = manager
        // Читатель подписывается ДО старта движка: подписка на `AsyncStream`
        // создаёт канал обновлений, и окна, отправленные до неё, потерялись бы.
        previewTasks.append(Task { [weak self, manager] in
            for await update in await manager.transcriptionUpdates {
                await MainActor.run {
                    self?.applyPreview(generation: generation, tokens: update.tokens)
                }
            }
        })
        previewTasks.append(Task { [weak self, manager] in
            // Даём читателю подписаться: звук за это время копится в канале и
            // не теряется, а первое окно уже будет кому отдать.
            try? await Task.sleep(for: .milliseconds(80))
            do {
                try await manager.loadModels(models)
                try await manager.startStreaming(source: .microphone)
            } catch {
                await MainActor.run { self?.previewFailed(generation) }
                return
            }
            for await chunk in chunks {
                await manager.streamAudio(chunk)
            }
            _ = try? await manager.finish()
        })
    }

    /// update.tokens — новые нормализованные части после библиотечного
    /// удаления перекрытия. Не заменяем ими прежнее окно и не добавляем
    /// пробелы: токен следующего окна может быть продолжением слова.
    private func applyPreview(generation: Int, tokens: [String]) {
        guard previewGeneration == generation, recordingState == .recording else { return }
        previewText.append(tokens: tokens)
        let shown = previewText.display
        guard !shown.isEmpty, shown != partialText else { return }
        partialText = shown
    }

    /// Превью сломалось: гасим его до конца диктовки, но запись не трогаем —
    /// микрофон необязательный ускоритель, финальный текст даст батч-проход.
    private func previewFailed(_ generation: Int) {
        guard previewGeneration == generation else { return }
        partialText = ""
        previewReset()
    }

    /// Погасить сессию превью и вернуть менеджер вызывающему.
    ///
    /// Менеджер возвращается, а не гасится тут же: перед батч-проходом его
    /// надо ДОЖДАТЬСЯ (`await manager.cancel()`), иначе два распознавания на
    /// одном CoreML-наборе пойдут одновременно и дадут рваный текст.
    @discardableResult
    private func stopPreview() -> SlidingWindowAsrManager? {
        previewPipe.close()
        for task in previewTasks { task.cancel() }
        previewTasks.removeAll()
        // Серверный поток здесь не гасим: `stopRecordingAndTranscribe` сначала
        // вытянет из него финал (`flush` → `final`), а не оборвёт на полуслове.
        if let stream = serverPreview {
            serverStreamToFinish = stream
        }
        serverPreview = nil
        let manager = previewManager
        previewManager = nil
        return manager
    }

    /// Погасить превью, не дожидаясь менеджера. Годится там, где сразу после
    /// него нет батч-прохода: отмена записи, выключение флага, ошибка превью.
    private func discardPreview() {
        if let task = nemotronTask {
            task.cancel()
            nemotronTask = nil
            nemotronCleanupTask = Task { _ = await task.value }
        }
        serverPreview?.cancel()
        serverPreview = nil
        if let manager = stopPreview() {
            Task { await manager.cancel() }
        }
        if let stream = serverStreamToFinish {
            serverStreamToFinish = nil
            stream.cancel()
        }
    }

    private func previewReset() {
        // Новая сессия: инкремент номера делает результат любого летящего
        // обновления недействительным.
        previewGeneration &+= 1
        discardPreview()
        stablePreview = StableDictationText()
        previewText = DictationPreviewText()
    }

    private static func message(_ error: Error) -> String {
        (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
    }
}

// MARK: - Повтор аппаратного запуска

enum DictationCaptureStart {
    @MainActor
    static func run<T>(_ start: (_ fallback: Bool) async throws -> T) async throws -> T {
        do {
            return try await start(false)
        } catch {
            let failure = error as NSError
            // Реальный журнал 23.12: после setActive вход ещё пуст; прежний fallback
            // срабатывал только на kAudioUnitErr_FormatNotSupported (-10868).
            let unsupportedFormat = failure.code == -10868 &&
                (failure.domain == "com.apple.coreaudio.avfaudio" || failure.domain == NSOSStatusErrorDomain)
            let missingInput = failure.domain == "DictationEngine" && failure.code == 1
            guard unsupportedFormat || missingInput else { throw error }
            try Task.checkCancellation()
            return try await start(true)
        }
    }

    /// На готовом маршруте стартуем сразу. При переходном пустом входе ждём
    /// максимум 500 мс на активированной сессии, не блокируя UI и не создавая tap.
    @MainActor
    static func waitForInput<T>(
        check: () throws -> Void,
        sleep: (Int) async throws -> Void = { try await Task.sleep(for: .milliseconds($0)) },
        probe: () -> T?
    ) async throws -> T {
        for delay in [0, 50, 100, 150, 200] {
            try check()
            if delay > 0 { try await sleep(delay) }
            try check()
            if let input = probe() { return input }
        }
        throw NSError(domain: "DictationEngine", code: 1,
                      userInfo: [NSLocalizedDescriptionKey: "Микрофон недоступен"])
    }
}

// MARK: - Захват микрофона в один накопительный буфер

/// Не стриминговый — копит всю диктовку в предвыделенный `AVAudioPCMBuffer`
/// на родном формате входа (без ручного ресемплинга: `AsrManager.transcribe
/// (_ audioBuffer: AVAudioPCMBuffer, ...)` сам ресемплит в 16кГц внутри —
/// свой конвертер тут был бы дублированием чужой работы).
private final class MicRecorder {
    private var engine: AVAudioEngine?
    private var buffer: AVAudioPCMBuffer?
    private var writeOffset: AVAudioFrameCount = 0
    /// (averageDecibels, peakDecibels) по последнему tap-колбэку — вызывается
    /// на аудио-потоке, не на MainActor (см. `append` ниже).
    var onLevel: ((Float, Float) -> Void)?
    /// Копия каждого куска записи — для живого превью. Именно копия: движок
    /// переиспользует свой буфер, как только колбэк вернётся.
    var onChunk: ((AVAudioPCMBuffer) -> Void)?

    /// Последний отрезок ещё помещается в двухминутное окно серверного ASR.
    private static let maxDuration: Double = 119
    var onLimitReached: (() -> Void)?
    private var limitReported = false

    @MainActor
    func start(check: @MainActor () throws -> Void) async throws {
        engine = try await DictationCaptureStart.run { fallback in
            try check()
            return try await startCapture(fallback: fallback, check: check)
        }
    }

    @MainActor
    private func startCapture(fallback: Bool, check: @MainActor () throws -> Void) async throws -> AVAudioEngine {
        let session = AVAudioSession.sharedInstance()
        let mode: AVAudioSession.Mode = fallback ? .default : .measurement
        var stage = "category"
        var activated = false
        var capture: AVAudioEngine?
        var tappedInput: AVAudioInputNode?
        do {
            try session.setCategory(.record, mode: mode, options: .duckOthers)
            stage = "activate"
            try session.setActive(true)
            activated = true

            // Новый граф после активации: прежний мог удержать формат старого входа.
            stage = "input-format"
            let freshEngine: AVAudioEngine = try await DictationCaptureStart.waitForInput(check: check) {
                guard session.isInputAvailable, !session.currentRoute.inputs.isEmpty else { return nil }
                let candidate = AVAudioEngine()
                let input = candidate.inputNode
                let hardware = input.inputFormat(forBus: 0)
                let output = input.outputFormat(forBus: 0)
                guard hardware.sampleRate > 0, hardware.channelCount > 0,
                      output.sampleRate > 0, output.channelCount > 0 else { return nil }
                return candidate
            }
            capture = freshEngine
            try check()
            let input = freshEngine.inputNode
            clearCaptureBuffer()

            // Не навязываем формат шине: при смене маршрута это может привести к SIGABRT.
            stage = "tap"
            input.installTap(onBus: 0, bufferSize: 4096, format: nil) { [weak self] tapBuffer, _ in
                self?.append(tapBuffer)
            }
            tappedInput = input

            stage = "engine-start"
            freshEngine.prepare()
            try freshEngine.start()
            if fallback {
                ClientLog.shared.add("dictation:capture-recovered mode=default")
            }
            ClientLog.shared.add("dictation:capture-ready mode=\(mode.rawValue)")
            return freshEngine
        } catch {
            let failure = error as NSError
            let inputs = session.currentRoute.inputs.map { $0.portType.rawValue }.joined(separator: ",")
            ClientLog.shared.add(
                "dictation:capture-fail stage=\(stage) mode=\(mode.rawValue) " +
                "code=\(failure.code) domain=\(failure.domain) rate=\(session.sampleRate) inputs=\(inputs)"
            )
            capture?.stop()
            tappedInput?.removeTap(onBus: 0)
            if activated {
                try? session.setActive(false, options: .notifyOthersOnDeactivation)
            }
            clearCaptureBuffer()
            throw error
        }
    }

    private func clearCaptureBuffer() {
        lock.lock()
        defer { lock.unlock() }
        buffer = nil
        writeOffset = 0
        limitReported = false
    }

    /// Вызывается на аудио-потоке движка (не главном) — обычный `NSLock`
    /// вместо изоляции актором, чтобы не гонять копирование через хоп на
    /// MainActor на каждый tap-колбэк (несколько раз в секунду).
    private let lock = NSLock()

    private func append(_ tapBuffer: AVAudioPCMBuffer) {
        lock.lock()
        defer { lock.unlock() }
        if buffer == nil {
            let capacity = AVAudioFrameCount(tapBuffer.format.sampleRate * Self.maxDuration)
            guard let fresh = AVAudioPCMBuffer(pcmFormat: tapBuffer.format, frameCapacity: capacity) else { return }
            buffer = fresh
            writeOffset = 0
        }
        guard let buffer, let src = tapBuffer.floatChannelData, let dst = buffer.floatChannelData else { return }
        let remaining = buffer.frameCapacity - writeOffset
        let toCopy = min(remaining, tapBuffer.frameLength)
        guard toCopy > 0 else { return }
        for channel in 0..<Int(min(buffer.format.channelCount, tapBuffer.format.channelCount)) {
            (dst[channel] + Int(writeOffset)).update(from: src[channel], count: Int(toCopy))
        }
        writeOffset += toCopy
        reportLevel(src[0], frameCount: Int(toCopy))

        if let onChunk,
           let copy = AVAudioPCMBuffer(pcmFormat: tapBuffer.format, frameCapacity: toCopy),
           let copyData = copy.floatChannelData {
            copy.frameLength = toCopy
            for channel in 0..<Int(tapBuffer.format.channelCount) {
                copyData[channel].update(from: src[channel], count: Int(toCopy))
            }
            onChunk(copy)
        }
        if writeOffset == buffer.frameCapacity, !limitReported {
            limitReported = true
            onLimitReached?()
        }
    }

    /// Децибелы из сырых сэмплов — тот же смысл, что `AVAudioRecorder`
    /// отдаёт готовым через `averagePower`/`peakPower`, но у `AVAudioEngine`
    /// tap такого нет, считаем сами: RMS → средняя громкость, максимум
    /// модуля сэмпла → пиковая.
    private func reportLevel(_ samples: UnsafeMutablePointer<Float>, frameCount: Int) {
        guard frameCount > 0, let onLevel else { return }
        var sumSquares: Float = 0
        var peakAmplitude: Float = 0
        for i in 0..<frameCount {
            let sample = samples[i]
            sumSquares += sample * sample
            peakAmplitude = max(peakAmplitude, abs(sample))
        }
        let rms = sqrt(sumSquares / Float(frameCount))
        let averageDecibels = 20 * log10(max(rms, 1e-7))
        let peakDecibels = 20 * log10(max(peakAmplitude, 1e-7))
        onLevel(averageDecibels, peakDecibels)
    }

    func stop() -> AVAudioPCMBuffer? {
        guard let engine else { return nil }
        engine.stop()
        engine.inputNode.removeTap(onBus: 0)
        self.engine = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)

        lock.lock()
        defer { lock.unlock() }
        buffer?.frameLength = writeOffset
        let result = buffer
        buffer = nil
        writeOffset = 0
        return result
    }
}


// MARK: - Канал звука для превью

/// Канал от микрофона к менеджеру скользящего окна.
///
/// Отдельный класс, а не свойства движка: `feedPreview` приходит с
/// аудио-потока (`nonisolated`), а `DictationEngine` — `@MainActor`.
/// Замок внутри, снаружи — открыть поток, положить кусок, закрыть.
private final class DictationPreviewPipe: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: AsyncStream<AVAudioPCMBuffer>.Continuation?

    /// Открыть новый поток кусков. Прошлый, если был, закрывается: две
    /// диктовки не должны делить один канал.
    func open() -> AsyncStream<AVAudioPCMBuffer> {
        lock.lock()
        defer { lock.unlock() }
        continuation?.finish()
        let (stream, continuation) = AsyncStream<AVAudioPCMBuffer>.makeStream()
        self.continuation = continuation
        return stream
    }

    /// Положить кусок с аудио-потока. Кусок уже копия (см. `MicRecorder.append`),
    /// поэтому дальше он живёт сам.
    func push(_ chunk: AVAudioPCMBuffer) {
        lock.lock()
        let continuation = self.continuation
        lock.unlock()
        continuation?.yield(chunk)
    }

    /// Закрыть поток: читающая задача завершится сама.
    func close() {
        lock.lock()
        let continuation = self.continuation
        self.continuation = nil
        lock.unlock()
        continuation?.finish()
    }
}
