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
// Движок — NVIDIA Parakeet TDT v3 (0.6B, мультиязычный, 25 языков + русский)
// через `FluidAudio` (SPM, `argmaxinc`-соседний проект `FluidInference`,
// CoreML-порт, инференс на ANE). Владелец сам назвал эту модель — «маленькая,
// все хвалят, мультиязычная» — и явно попросил НЕ городить пикер из
// нескольких движков/размеров («не надо прям все это туда пикать это лишняя
// информация мне»): один хороший движок вместо трёх помельче нарезанных.
// WhisperKit не взят — Parakeet TDT v3 уже на голову быстрее (ANE, ~150-190x
// realtime) при сравнимом или лучшем качестве, и не тащит отдельной загрузки
// на 200МБ-1.5ГБ под каждый размер.
//
// Батч, не стриминг: жмём микрофон — пишем в буфер, отпускаем — одним
// вызовом `transcribe()` получаем готовый текст. Живых частичных результатов
// по ходу диктовки нет (FluidAudio даёт `SlidingWindowAsrManager` для этого,
// но для диктовки задачи/абзаца в заметке ждать 1-3 секунды после короткой
// фразы — не проблема, а стриминг — отдельный кусок сложности не по цели
// этой правки).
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

        public var id: String { rawValue }

        var version: AsrModelVersion {
            switch self {
            case .v3: .v3
            case .tdtCtc110m: .tdtCtc110m
            }
        }

        public var displayName: String {
            switch self {
            case .v3: "Parakeet TDT v3"
            case .tdtCtc110m: "Parakeet 110M"
            }
        }

        public var note: String {
            switch self {
            case .v3: "тяжёлая, понимает русский"
            case .tdtCtc110m: "лёгкая и быстрая"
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
            case .onDevice: "Parakeet, работает офлайн"
            case .server: "whisper на видеокарте .110, нужна сеть"
            }
        }

        /// Развёрнутое описание для развёрнутой строки настроек.
        public var detail: String {
            switch self {
            case .onDevice:
                "Распознаёт Parakeet TDT v3 на телефоне. Интернет не нужен, аудио с устройства не уходит."
            case .server:
                "Аудио уходит на сервер TaskFlow и распознаётся whisper large-v3-turbo на видеокарте `.110`. Нужна связь с сервером; задержка зависит от сети."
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
    /// «Слова расшифровываются сразу»: печатать частичный текст по мере речи,
    /// а не после остановки. По умолчанию ВЫКЛЮЧЕНО — работает прежняя
    /// батч-диктовка (нажал → сказал → отпустил → текст). Включает композер,
    /// когда владелец включает «Композер с холмом»; выключение гасит и
    /// частичный текст, и накопленный буфер превью.
    public private(set) var isLivePreviewEnabled: Bool

    public private(set) var modelState: ModelState = .unknown
    public private(set) var recordingState: RecordingState = .idle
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
    private var decoderState: TdtDecoderState?
    private let recorder = MicRecorder()

    // MARK: - Живое превью (частичный текст)

    /// Что Parakeet «слышит» прямо сейчас. Пусто, пока не началось превью.
    ///
    /// Настоящего стриминга у TDT в этой сборке нет (`StreamingUnifiedAsrManager`
    /// требует другой набор весов `parakeet_unified_*`, а он не скачан), поэтому
    /// превью — это повторное распознавание уже записанного куска: громоздко по
    /// звуку, зато без второго набора моделей и без сети. Проходы троттлятся
    /// `DictationPartialPolicy`, финальный текст по-прежнему даёт батч-проход
    /// ниже — превью его не подменяет.
    public private(set) var partialText: String = ""

    private var previewPolicy = DictationPartialPolicy()
    /// Куски звука для превью живут в отдельном классе: `feedPreview` приходит
    /// с аудио-потока, а движок — `@MainActor`, и его свойства оттуда
    /// недоступны (сборка: «main actor-isolated property … can not be
    /// referenced from a nonisolated context»).
    private nonisolated let previewStore = DictationPreviewStore()
    private var previewRunning = false
    /// Текущий проход превью. Хранится, чтобы отменить его на стопе/отмене и
    /// дождаться перед финальным распознаванием: два `transcribe` на одном
    /// `AsrManager` одновременно — гонка внутреннего состояния декодера.
    private var previewTask: Task<Void, Never>?
    /// Номер сессии превью. Растёт на каждом сбросе; проход, начатый до
    /// сброса, по этому номеру понимает, что его результат уже не нужен.
    private var previewGeneration = 0
    /// Когда стартовал текущий проход — для сторожа зависаний.
    private var previewStartedAt: TimeInterval = 0
    /// Проход дольше этого считаем зависшим. `defer` снимает флаг на ошибке,
    /// но не на зависшем `transcribe`: без сторожа одно залипание глушит
    /// превью до конца диктовки, и слова снова появляются только после стопа.
    private let previewStallTimeout: TimeInterval = 6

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
        if !enabled {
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
        selectedModel = choice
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
        let hadFiles = AsrModels.modelsExist(
            at: AsrModels.defaultCacheDirectory(for: selectedModel.version),
            version: selectedModel.version
        )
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
        cancelRecording()
        asrManager = nil
        decoderState = nil
        let dir = AsrModels.defaultCacheDirectory(for: selectedModel.version)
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
            let dir = AsrModels.defaultCacheDirectory(for: selectedModel.version)
            modelState = AsrModels.modelsExist(at: dir, version: selectedModel.version) ? .ready : .notDownloaded
            return
        }
    }

    public func downloadModelIfNeeded() async {
        if case .ready = modelState, asrManager != nil { return }
        let version = selectedModel.version
        modelState = .downloading(0)
        do {
            let models = try await AsrModels.downloadAndLoad(
                version: version,
                progressHandler: { progress in
                    Task { @MainActor in
                        if case .downloading = DictationEngine.shared.modelState {
                            DictationEngine.shared.modelState = .downloading(progress.fractionCompleted)
                        }
                    }
                }
            )
            let manager = AsrManager(config: .default)
            try await manager.loadModels(models)
            asrManager = manager
            decoderState = try TdtDecoderState()
            modelState = .ready
        } catch {
            modelState = .failed(Self.message(error))
        }
    }

    // MARK: - Запись + распознавание

    /// Пуш-ту-токовый режим: жмём — пишем, ещё раз жмём (или зовём
    /// `stopRecordingAndTranscribe`) — получаем текст. Дозагружает модель
    /// сама, если она ещё не скачана (первая диктовка в жизни установки).
    public func startRecording() async {
        guard recordingState == .idle else { return }
        // Выключено в настройках — не пишем и не докачиваем модель втихую.
        guard isEnabled else {
            recordingState = .failed("Диктовка на устройстве выключена в настройках")
            return
        }
        let granted = await AVAudioApplication.requestRecordPermission()
        guard !Task.isCancelled else { return }
        guard granted else {
            recordingState = .failed("Нет доступа к микрофону — разрешите в Настройках iOS")
            return
        }
        // Серверный источник модель в телефоне не трогает: ни качает, ни греет.
        // Иначе первая же серверная диктовка тянула бы веса Parakeet впустую.
        if source == .onDevice, asrManager == nil {
            await downloadModelIfNeeded()
            guard !Task.isCancelled else { return }
            guard asrManager != nil else { return }
        }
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
            partialText = ""
            // Порядок важен: reset гасит startedAt, start — заводит. Наоборот
            // (start → reset) окно maximumDuration не включалось никогда.
            previewReset()
            previewPolicy.start(at: ProcessInfo.processInfo.systemUptime)
            try recorder.start()
            recordingState = .recording
            installPreviewFeed()
        } catch {
            recordingState = .failed(Self.message(error))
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
        let pendingPreview = previewTask
        let buffer = recorder.stop()
        currentLevel = 0
        partialText = ""
        previewReset()
        guard let buffer, buffer.frameLength > 0 else {
            recordingState = .idle
            return nil
        }
        if source == .server {
            recordingState = .transcribing
            defer { recordingState = .idle }
            let text = await transcribeOnServer(buffer)
            if let text {
                DictationLog.addEntry(engine: "server", raw: text, normalized: text)
            }
            return text
        }
        // Проход превью отменён выше; дожидаемся его завершения, чтобы финальный
        // батч не делил `AsrManager` с ним: два `transcribe` одновременно
        // гоняют внутреннее состояние декодера и дают рваный текст.
        await pendingPreview?.value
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
        // Чистим экран и превью ДО проверки состояния: после ошибки записи
        // состояние `.failed`, а полуфраза от превью на экране осталась бы.
        partialText = ""
        previewReset()
        guard recordingState == .recording else { return }
        recorder.onChunk = nil
        _ = recorder.stop()
        currentLevel = 0
        recordingState = .idle
    }

    // MARK: - Превью: накопление и повторное распознавание

    /// Приходит с аудио-потока: копируем кусок в свой буфер под замком и
    /// просим главный поток решить, пора ли распознавать.
    private nonisolated func feedPreview(_ chunk: AVAudioPCMBuffer) {
        guard let snapshot = previewStore.append(chunk) else { return }
        Task { @MainActor [weak self] in
            self?.schedulePreview(sampleCount: snapshot.samples, sampleRate: snapshot.sampleRate)
        }
    }

    /// Кормить ли превью кусками звука. Выключенный флаг означает «ни прохода,
    /// ни копии буфера»: копировать звук на аудио-потоке даром не нужно.
    private func installPreviewFeed() {
        guard source == .onDevice, isLivePreviewEnabled, recordingState == .recording else {
            recorder.onChunk = nil
            return
        }
        recorder.onChunk = { [weak self] chunk in
            self?.feedPreview(chunk)
        }
    }

    /// Решает, запускать ли ещё один проход превью. Правило — в
    /// `DictationPartialPolicy` (host-тест `Tools/test_dictation_partial.py`).
    private func schedulePreview(sampleCount: Int, sampleRate: Double) {
        guard isLivePreviewEnabled,
              source == .onDevice,
              recordingState == .recording,
              let asrManager
        else { return }
        let now = ProcessInfo.processInfo.systemUptime
        if previewRunning {
            // Зависший проход не должен глушить превью до конца диктовки:
            // отменяем его, считаем провалом (звук не потрачен) и начинаем
            // новую сессию, чтобы старый результат не перебил новый текст.
            guard now - previewStartedAt > previewStallTimeout else { return }
            previewTask?.cancel()
            previewTask = nil
            previewRunning = false
            previewGeneration &+= 1
            previewPolicy.markFailed(now: now)
        }
        guard previewPolicy.shouldRun(
            now: now,
            sampleCount: sampleCount,
            isRunning: previewRunning,
            sampleRate: sampleRate,
            isEnabled: isLivePreviewEnabled
        ) else { return }
        guard let snapshot = previewSnapshot(frames: AVAudioFrameCount(sampleCount)) else { return }
        previewPolicy.markRan(now: now, sampleCount: sampleCount)
        previewRunning = true
        previewStartedAt = now
        let generation = previewGeneration
        previewTask = Task { [weak self] in
            guard let self else { return }
            // Флаг снимается на ЛЮБОМ выходе — ошибка, отмена, уход из записи.
            // Раньше здесь стоял `defer` после `guard let self`, и это работало,
            // но при сбросе сессии старый проход мог погасить флаг нового:
            // поэтому снимаем только «свой» флаг, по номеру сессии.
            defer {
                if self.previewGeneration == generation { self.previewRunning = false }
            }
            do {
                var state = try TdtDecoderState()
                let result = try await asrManager.transcribe(snapshot, decoderState: &state, language: .russian)
                guard self.previewGeneration == generation,
                      self.recordingState == .recording
                else { return }
                self.previewPolicy.markSucceeded()
                let text = result.text.trimmingCharacters(in: .whitespacesAndNewlines)
                // Пустой ответ не затирает уже показанное: иначе на паузе
                // между словами текст мигал бы в ноль.
                if !text.isEmpty { self.partialText = text }
            } catch {
                guard self.previewGeneration == generation else { return }
                self.previewPolicy.markFailed(now: ProcessInfo.processInfo.systemUptime)
            }
        }
    }

    /// Копия первых `frames` кадров накопленного звука: распознавание не должно
    /// читать буфер, в который прямо сейчас пишет микрофон.
    private func previewSnapshot(frames: AVAudioFrameCount) -> AVAudioPCMBuffer? {
        previewStore.copy(frames: frames)
    }

    private func previewReset() {
        // Новая сессия: инкремент номера делает результат любого летящего
        // прохода недействительным, отмена освобождает `AsrManager` пораньше.
        previewGeneration &+= 1
        previewTask?.cancel()
        previewTask = nil
        previewStore.reset()
        previewPolicy.reset()
        previewRunning = false
    }

    private static func message(_ error: Error) -> String {
        (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
    }
}

// MARK: - Захват микрофона в один накопительный буфер

/// Не стриминговый — копит всю диктовку в предвыделенный `AVAudioPCMBuffer`
/// на родном формате входа (без ручного ресемплинга: `AsrManager.transcribe
/// (_ audioBuffer: AVAudioPCMBuffer, ...)` сам ресемплит в 16кГц внутри —
/// свой конвертер тут был бы дублированием чужой работы).
private final class MicRecorder {
    private let engine = AVAudioEngine()
    private var buffer: AVAudioPCMBuffer?
    private var writeOffset: AVAudioFrameCount = 0
    /// (averageDecibels, peakDecibels) по последнему tap-колбэку — вызывается
    /// на аудио-потоке, не на MainActor (см. `append` ниже).
    var onLevel: ((Float, Float) -> Void)?
    /// Копия каждого куска записи — для живого превью. Именно копия: движок
    /// переиспользует свой буфер, как только колбэк вернётся.
    var onChunk: ((AVAudioPCMBuffer) -> Void)?

    /// 90с с запасом — диктовка задачи или абзаца заметки короче на порядок;
    /// хвост, который не влез, тихо не пишется (не роняем запись целиком).
    private static let maxDuration: Double = 90

    func start() throws {
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.record, mode: .measurement, options: .duckOthers)
        try session.setActive(true, options: .notifyOthersOnDeactivation)

        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else {
            throw NSError(domain: "DictationEngine", code: 1, userInfo: [NSLocalizedDescriptionKey: "Микрофон недоступен"])
        }

        let capacity = AVAudioFrameCount(format.sampleRate * Self.maxDuration)
        guard let preallocated = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: capacity) else {
            throw NSError(domain: "DictationEngine", code: 2, userInfo: [NSLocalizedDescriptionKey: "Не удалось выделить буфер записи"])
        }
        buffer = preallocated
        writeOffset = 0

        input.removeTap(onBus: 0)
        input.installTap(onBus: 0, bufferSize: 4096, format: format) { [weak self] tapBuffer, _ in
            self?.append(tapBuffer)
        }

        engine.prepare()
        try engine.start()
    }

    /// Вызывается на аудио-потоке движка (не главном) — обычный `NSLock`
    /// вместо изоляции актором, чтобы не гонять копирование через хоп на
    /// MainActor на каждый tap-колбэк (несколько раз в секунду).
    private let lock = NSLock()

    private func append(_ tapBuffer: AVAudioPCMBuffer) {
        lock.lock()
        defer { lock.unlock() }
        guard let buffer, let src = tapBuffer.floatChannelData, let dst = buffer.floatChannelData else { return }
        let remaining = buffer.frameCapacity - writeOffset
        let toCopy = min(remaining, tapBuffer.frameLength)
        guard toCopy > 0 else { return }
        for channel in 0..<Int(min(buffer.format.channelCount, tapBuffer.format.channelCount)) {
            (dst[channel] + Int(writeOffset)).update(from: src[channel], count: Int(toCopy))
        }
        writeOffset += toCopy
        reportLevel(src[0], frameCount: Int(tapBuffer.frameLength))

        if let onChunk,
           let copy = AVAudioPCMBuffer(pcmFormat: tapBuffer.format, frameCapacity: tapBuffer.frameLength),
           let copyData = copy.floatChannelData {
            copy.frameLength = tapBuffer.frameLength
            for channel in 0..<Int(tapBuffer.format.channelCount) {
                copyData[channel].update(from: src[channel], count: Int(tapBuffer.frameLength))
            }
            onChunk(copy)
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
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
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


// MARK: - Буфер звука для превью

/// Накопительный буфер для повторных проходов ASR.
///
/// Отдельный класс, а не свойства движка: `feedPreview` приходит с аудио-потока
/// (`nonisolated`), а `DictationEngine` — `@MainActor`, поэтому его состояние
/// оттуда недоступно. Замок внутри, снаружи — только три операции.
private final class DictationPreviewStore: @unchecked Sendable {
    private let lock = NSLock()
    private var buffer: AVAudioPCMBuffer?
    private var offset: AVAudioFrameCount = 0

    /// Дописать кусок с микрофона. Возвращает, сколько сэмплов уже накоплено
    /// и с какой частотой, — по ним решается, пора ли распознавать снова.
    func append(_ chunk: AVAudioPCMBuffer) -> (samples: Int, sampleRate: Double)? {
        lock.lock()
        defer { lock.unlock() }
        if buffer == nil || buffer?.format.sampleRate != chunk.format.sampleRate {
            buffer = AVAudioPCMBuffer(
                pcmFormat: chunk.format,
                frameCapacity: AVAudioFrameCount(chunk.format.sampleRate * 90)
            )
            offset = 0
        }
        guard let buffer,
              let source = chunk.floatChannelData,
              let destination = buffer.floatChannelData
        else { return nil }
        let remaining = buffer.frameCapacity - offset
        let toCopy = min(remaining, chunk.frameLength)
        if toCopy > 0 {
            for channel in 0..<Int(min(buffer.format.channelCount, chunk.format.channelCount)) {
                (destination[channel] + Int(offset)).update(from: source[channel], count: Int(toCopy))
            }
            offset += toCopy
        }
        return (Int(offset), buffer.format.sampleRate)
    }

    /// Копия первых `frames` кадров: распознавание не должно читать буфер,
    /// в который прямо сейчас пишет микрофон.
    func copy(frames: AVAudioFrameCount) -> AVAudioPCMBuffer? {
        lock.lock()
        defer { lock.unlock() }
        guard let buffer, frames > 0, frames <= buffer.frameCapacity,
              let source = buffer.floatChannelData,
              let snapshot = AVAudioPCMBuffer(pcmFormat: buffer.format, frameCapacity: frames),
              let destination = snapshot.floatChannelData
        else { return nil }
        for channel in 0..<Int(buffer.format.channelCount) {
            destination[channel].update(from: source[channel], count: Int(frames))
        }
        snapshot.frameLength = frames
        return snapshot
    }

    func reset() {
        lock.lock()
        buffer = nil
        offset = 0
        lock.unlock()
    }
}
