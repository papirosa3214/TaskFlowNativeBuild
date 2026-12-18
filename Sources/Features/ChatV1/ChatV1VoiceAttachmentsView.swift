import SwiftUI

/// Голосовые вложения сохранённой строки чата v1 (`ARCHITECTURE-v1.md` §4.6).
///
/// Это не второй рендерер и не новый плеер: пузырь рисует прежний
/// `RoleChatRemoteVoiceBubble`, признак голосового — существующий
/// `ApiChatAttachment.isVoiceRecording` (`audio/*` или `.m4a`). Скачивание,
/// длительность, расшифровка и стили остаются прежними.
///
/// Своего фона, рамки и внешнего отступа вид не добавляет: свой пузырь
/// голосового рисует сам `VoiceMessageBubble` (подложка и обводка стороны),
/// как в прежней комнате роли.
///
/// Плеер один на комнату: экран кладёт `VoicePlayer` в окружение
/// (`ChatV1ChatScreen`), этот вид только читает его и передаёт пузырю.
/// Второго проигрывателя и второй расшифровки нет.
struct ChatV1VoiceAttachmentsView: View {
    /// Вложения в порядке серверной строки; голосовые отбираются прежним
    /// признаком, порядок сохраняется.
    let attachments: [ApiChatAttachment]
    /// Сырой текст сохранённой строки — расшифровка голосового. Тот же
    /// источник, что у копирования и выделения, без второго разбора.
    let transcript: String
    /// Своё ли сообщение: сторону пузыря задаёт строка, а не вложение.
    let isOwn: Bool
    /// Имя отправителя из той же сохранённой строки. `nil` — прежнее
    /// «Участник», как у старой комнаты.
    let authorName: String?

    @Environment(VoicePlayer.self) private var player
    private let api = APIClient()

    private var voices: [ApiChatAttachment] {
        attachments.filter { $0.isVoiceRecording }
    }

    var body: some View {
        ForEach(voices) { attachment in
            RoleChatRemoteVoiceBubble(
                attachment: attachment,
                transcript: transcript,
                player: player,
                api: api,
                isOwn: isOwn,
                header: AnyView(header)
            )
        }
    }

    /// Строка отправителя ВНУТРИ пузыря — прежняя композиция старой комнаты
    /// (имя, `tfText(.meta)`). Иконка и время сюда не добавляются: их полей
    /// в метаданных вида v1 нет, а новых данных этот вид не заводит.
    private var header: some View {
        Text(authorName ?? "Участник")
            .tfText(.meta)
            .foregroundStyle(isOwn ? Color.tfSub : Color.tfPaper.opacity(0.85))
    }
}
