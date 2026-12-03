import SwiftUI
import UIKit

/// Действия текста сохранённого сообщения v1: прежние «Ответить»,
/// «Скопировать текст» и «Выделить текст» (`ARCHITECTURE-v1.md` §4.7).
///
/// Меню и шторка выделения живут здесь, а не в экране: `ChatV1ChatScreen`
/// остаётся прежним, строка ленты подключает модификатор одним вызовом.
///
/// Своего разбора текста нет. Источник — сырой `composerMessage.text` строки
/// ленты: в буфер он уходит дословно, а шторка показывает его же. Строка без
/// сохранённых метаданных (живой ответ) и черновик (pending/failed, `outgoing`)
/// вызова не получают: исходящее не выдаётся за сохранённое сообщение.
///
/// «Ответить» остаётся прежним пунктом и не дублируется: он приходит готовой
/// целью `ChatOwnerReply.Target` и только когда ответ разрешён (не read-only).
/// Копирование и выделение в read-only личном чате разрешены — это чтение.
struct ChatV1MessageTextActions: ViewModifier {
    /// Сырой текст сохранённого сообщения (`ChatV1FeedRowState.composerMessage.text`).
    /// `nil` — сохранённых метаданных нет, действий текста нет. Пустой текст
    /// действий не даёт; иначе текст не режется и не очищается.
    let text: String?
    /// Цель прежнего «Ответить». `nil` — ответить нельзя (read-only, черновик,
    /// строка без цели), пункт не показывается.
    var reply: ChatOwnerReply.Target? = nil
    /// id сохранённой строки — ключ озвучки: у каждой строки свой пункт
    /// «Озвучить/Остановить». `nil` — пункта нет.
    var messageID: String? = nil
    var onReply: (ChatOwnerReply.Target) -> Void = { _ in }

    /// Ветка от сохранённого сообщения: обработчик из окружения, строка про
    /// сеть не знает.
    @Environment(\.chatForkAction) private var forkAction

    /// Один общий проигрыватель на приложение (`ChatMessageSpeaker`): две роли
    /// вслух одновременно не читаются.
    @ObservedObject private var speaker = ChatMessageSpeaker.shared

    /// Сообщение, открытое в шторке «Выделить текст». Состояние живёт в строке:
    /// экран о нём не знает.
    @State private var selectingText: SelectableMessageText?

    func body(content: Content) -> some View {
        content
            .contextMenu {
                if let reply {
                    Button { onReply(reply) } label: {
                        Label("Ответить", systemImage: "arrowshape.turn.up.left")
                    }
                    .accessibilityIdentifier("chat.replyAction")
                }
                if let messageID, let forkAction, let text, !text.isEmpty {
                    Button { forkAction(messageID) } label: {
                        Label("Ветка от сообщения", systemImage: "arrow.triangle.branch")
                    }
                    .accessibilityIdentifier("chat.forkAction")
                }
                if let messageID, let text, !text.isEmpty {
                    // Озвучка ответа (владелец 02.12.2026): та же кнопка, что
                    // динамик в подписи роли, — для тех, кто держит строку
                    // пальцем, а не целится в мелкую иконку.
                    Button { speaker.toggle(id: messageID, text: text) } label: {
                        Label(
                            speaker.isSpeaking(messageID) ? "Остановить озвучку" : "Озвучить",
                            systemImage: speaker.isSpeaking(messageID) ? "stop.circle" : "speaker.wave.2"
                        )
                    }
                    .accessibilityIdentifier("chat.speakAction")
                }
                if let text, !text.isEmpty {
                    Button { UIPasteboard.general.string = text } label: {
                        Label("Скопировать текст", systemImage: "doc.on.doc")
                    }
                    .accessibilityIdentifier("chat.copyAction")
                    Button { selectingText = SelectableMessageText(text: text) } label: {
                        Label("Выделить текст", systemImage: "text.cursor")
                    }
                    .accessibilityIdentifier("chat.selectTextAction")
                }
            }
            .tfSheet(item: $selectingText) { item in
                // Шторки без «Готово» (владелец): закрывается свайпом.
                SelectableTextSheet(text: item.text, showsDoneButton: false)
            }
    }
}

extension View {
    /// Подключение меню текста сохранённой строки v1.
    func chatV1MessageTextActions(
        text: String?,
        reply: ChatOwnerReply.Target?,
        messageID: String? = nil,
        onReply: @escaping (ChatOwnerReply.Target) -> Void
    ) -> some View {
        modifier(ChatV1MessageTextActions(
            text: text,
            reply: reply,
            messageID: messageID,
            onReply: onReply
        ))
    }
}
