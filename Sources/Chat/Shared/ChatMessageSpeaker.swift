import AVFoundation
import SwiftUI

/// Озвучка ответов ролей системным синтезатором речи (владелец 02.12.2026:
/// «прикрути ещё озвучку, раз текст всё равно есть»).
///
/// Один проигрыватель на приложение, а не по экземпляру на строку: второй
/// ответ останавливает первый, иначе две роли читали бы вслух одновременно.
///
/// Звук идёт мимо переключателя «Без звука» (категория `.playback`): владелец
/// просит слушать ответы, а не искать боковой переключатель. `.duckOthers`
/// приглушает музыку, `notifyOthersOnDeactivation` возвращает её после конца.
///
/// Своего разбора Markdown у синтезатора нет: текст готовит `ChatSpeechText`,
/// иначе вслух звучало бы «звёздочка звёздочка жирный».
@MainActor
final class ChatMessageSpeaker: NSObject, ObservableObject {
    static let shared = ChatMessageSpeaker()

    /// Выбор владельца для озвучки: идентификатор системного голоса
    /// (`AVSpeechSynthesisVoice.identifier`) и скорость чтения. Пусто —
    /// русский голос по умолчанию и обычная скорость.
    static let voiceStorageKey = "chat.speech.voiceID"
    static let rateStorageKey = "chat.speech.rate"
    /// Провайдер озвучки: `system` — синтез на устройстве, иначе id облачного
    /// провайдера из каталога сервера.
    static let providerStorageKey = "chat.speech.provider"
    /// Голос облачного провайдера (имя из каталога сервера).
    static let cloudVoiceKey = "chat.speech.cloudVoice"

    private var storedVoiceID: String? {
        guard let value = UserDefaults.standard.string(forKey: Self.voiceStorageKey),
              !value.isEmpty else { return nil }
        return value
    }

    private var storedRate: Float {
        let value = UserDefaults.standard.double(forKey: Self.rateStorageKey)
        return value > 0 ? Float(value) : AVSpeechUtteranceDefaultSpeechRate
    }

    /// Что можно выбрать: русские голоса первыми, затем остальные системные.
    static func selectableVoices() -> [AVSpeechSynthesisVoice] {
        let all = AVSpeechSynthesisVoice.speechVoices()
        let russian = all.filter { $0.language.hasPrefix("ru") }
        let others = all.filter { !$0.language.hasPrefix("ru") }
        return russian + others
    }

    /// Какую строку читаем сейчас. `nil` — тишина. По этому id строка рисует
    /// «стоп» вместо динамика.
    @Published private(set) var speakingID: String?

    private let synthesizer = AVSpeechSynthesizer()
    /// Клиент для облачного синтеза (ключи остаются на сервере).
    private let api = APIClient()
    /// Файл облачного синтеза (`audio/mp4` с сервера).
    private var audioPlayer: AVAudioPlayer?

    private override init() {
        super.init()
        synthesizer.delegate = self
    }

    func isSpeaking(_ id: String) -> Bool {
        speakingID == id
    }

    /// Тап по динамику: эту же строку — стоп, другую — читать с начала.
    func toggle(id: String, text: String) {
        if speakingID == id {
            stop()
            return
        }
        let provider = UserDefaults.standard.string(forKey: Self.providerStorageKey) ?? "system"
        if provider == "system" {
            speak(id: id, text: text)
        } else {
            readCloud(id: id, text: text, provider: provider)
        }
    }

    /// Чтение ответа облачным провайдером: текст уходит на 110, обратно — m4a
    /// (`POST /api/speech/tts`); ключи провайдера в телефон не попадают.
    private func readCloud(id: String, text: String, provider: String) {
        let prepared = ChatSpeechText.prepare(text)
        guard !prepared.isEmpty else { return }
        stop()
        speakingID = id
        Task { @MainActor [weak self] in
            do {
                let stored = UserDefaults.standard.string(forKey: Self.cloudVoiceKey) ?? ""
                let data = try await api.speechAudio(
                    text: prepared,
                    provider: provider,
                    voice: stored.isEmpty ? nil : stored
                )
                self?.play(data: data, id: id)
            } catch {
                self?.finish()
            }
        }
    }

    /// Проиграть готовый файл сервера: образец голоса или озвучку ответа.
    func play(data: Data, id: String) {
        stop()
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .spokenAudio, options: [.duckOthers])
            try session.setActive(true)
            let player = try AVAudioPlayer(data: data)
            player.delegate = self
            audioPlayer = player
            speakingID = id
            player.play()
        } catch {
            finish()
        }
    }

    func speak(id: String, text: String) {
        let prepared = ChatSpeechText.prepare(text)
        guard !prepared.isEmpty else { return }
        stop()

        // Категория и активность сессии — до `speak`: иначе первый слог
        // съедался, пока сессия поднималась.
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .spokenAudio, options: [.duckOthers])
            try session.setActive(true)
        } catch {
            // Сессия не поднялась — читаем как есть, без своего звука.
        }

        let utterance = AVSpeechUtterance(string: prepared)
        // Голос и скорость — выбор владельца (Настройки → «Голос озвучки»).
        utterance.voice = storedVoiceID.flatMap { AVSpeechSynthesisVoice(identifier: $0) }
            ?? AVSpeechSynthesisVoice(language: "ru-RU")
        utterance.rate = storedRate
        utterance.preUtteranceDelay = 0

        speakingID = id
        synthesizer.speak(utterance)
    }

    func stop() {
        if synthesizer.isSpeaking || synthesizer.isPaused {
            synthesizer.stopSpeaking(at: .immediate)
        }
        audioPlayer?.stop()
        audioPlayer = nil
        finish()
    }

    /// Конец чтения: снять подсветку, отдать звук обратно системе.
    fileprivate func finish() {
        guard speakingID != nil else { return }
        speakingID = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
}

extension ChatMessageSpeaker: AVSpeechSynthesizerDelegate {
    // Делегат приходит не с главного актора: обработку пересаживаем сюда.
    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor [weak self] in
            self?.finish()
        }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        Task { @MainActor [weak self] in
            self?.finish()
        }
    }
}

/// Текст ответа в том виде, в каком его можно читать вслух: без разметки,
/// оград кода, картинок и служебных символов таблиц.
enum ChatSpeechText {
    static func prepare(_ raw: String) -> String {
        var text = raw

        // Ограды кода выкидываем целиком: читать вслух листинг — не озвучка,
        // а пытка. Ограда виджета попадает сюда же.
        text = removingFencedBlocks(text)

        // Картинки — только подпись, ссылки — только их текст.
        text = replacing(text, pattern: #"!\[([^\]]*)\]\([^)]*\)"#, template: "$1")
        text = replacing(text, pattern: #"\[([^\]]+)\]\([^)]*\)"#, template: "$1")

        // Инлайн-код: содержимое оставляем, кавычки-тики убираем.
        text = text.replacingOccurrences(of: "`", with: "")

        // Жирный/курсив/зачёркнутый Markdown.
        text = text.replacingOccurrences(of: "**", with: "")
        text = text.replacingOccurrences(of: "__", with: "")
        text = text.replacingOccurrences(of: "~~", with: "")

        // HTML-теги (в ответах встречаются) и табличные разделители.
        text = replacing(text, pattern: #"<[^>]+>"#, template: " ")
        text = text.replacingOccurrences(of: "|", with: ", ")

        // Строка за строкой: убираем заголовки, цитаты, маркеры списков.
        let cleaned = text
            .split(separator: "\n", omittingEmptySubsequences: false)
            .map { line -> String in
                var value = String(line).trimmingCharacters(in: .whitespaces)
                while let first = value.first, ["#", ">", "-", "*"].contains(first) {
                    value.removeFirst()
                    value = value.trimmingCharacters(in: .whitespaces)
                }
                if let dot = value.firstIndex(of: "."),
                   !value[value.startIndex..<dot].isEmpty,
                   value[value.startIndex..<dot].allSatisfy(\.isNumber) {
                    value = String(value[value.index(after: dot)...]).trimmingCharacters(in: .whitespaces)
                }
                return value
            }
            .filter { !$0.isEmpty }
            .joined(separator: ". ")

        return removingEmoji(cleaned)
            .replacingOccurrences(of: "  ", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func removingFencedBlocks(_ text: String) -> String {
        guard text.contains("```") else { return text }
        var result = ""
        var insideFence = false
        for line in text.split(separator: "\n", omittingEmptySubsequences: false) {
            if line.trimmingCharacters(in: .whitespaces).hasPrefix("```") {
                insideFence.toggle()
                continue
            }
            if !insideFence { result += line + "\n" }
        }
        return result
    }

    private static func replacing(_ text: String, pattern: String, template: String) -> String {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return text }
        let range = NSRange(text.startIndex..., in: text)
        return regex.stringByReplacingMatches(in: text, range: range, withTemplate: template)
    }

    /// Эмодзи синтезатор читает словами («улыбающееся лицо») — выкидываем.
    private static func removingEmoji(_ text: String) -> String {
        var scalars = String.UnicodeScalarView()
        for scalar in text.unicodeScalars {
            if scalar.properties.isEmojiPresentation || scalar.properties.isEmojiModifier { continue }
            scalars.append(scalar)
        }
        return String(scalars)
    }
}

extension ChatMessageSpeaker: AVAudioPlayerDelegate {
    // Как и у синтезатора: конец файла снимает подсветку и отдаёт звук системе.
    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor [weak self] in
            self?.audioPlayer = nil
            self?.finish()
        }
    }
}
