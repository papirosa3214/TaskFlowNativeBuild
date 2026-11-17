import NewChatCore
import SwiftUI

/// Обёртка устойчивой строки ленты: `message` и `author` читаются здесь,
/// в `body` строки, а не в родительском `ForEach` экрана
/// (`ARCHITECTURE-v1.md` §4.5). Иначе экран подписался бы на содержимое
/// каждой реплики и дельта одной будила бы всю ленту.
struct ChatV1ProjectedMessageRow: View {
    let row: ChatV1FeedRowState
    var checklist: ChecklistSyncContext? = nil
    var currentUserID: String? = nil

    let feed: ChatV1FeedProjection
    var isReadOnly = false
    var isSending = false
    var onReply: (ChatOwnerReply.Target) -> Void
    var onQuickReply: (String) -> Void
    var onRetry: (ChatV1Outgoing) -> Void
    /// Владелец может ответить на вопрос роли: роль берётся с экрана
    /// (`SessionStore.currentUser?.role == .owner`). Строка решает только,
    /// есть ли у неё открытый вопрос и не read-only ли это.
    var canAnswerQuestions = false
    /// Перечитка истории после ответа. Своего сетевого вызова карточка не
    /// держит: она использует существующий `APIClient` (§4.9).
    var onQuestionAnswered: () async -> Void = {}

    var body: some View {
        let author = row.author
        let outgoing = row.outgoing
        let question = visibleQuestion
        VStack(alignment: .leading, spacing: TFSpacing.xs) {
            if isSessionMarkerRow {
                // Метка «Новая сессия» — прежняя плашка вместо пузыря.
                ChatV1SessionMarkerView()
            } else {
                ChatV1MessageRow(
                    message: row.message,
                    attachments: row.attachments,
                    // Расшифровка голосового — тот же сырой текст сохранённой
                    // строки, что уже идёт в копирование и выделение.
                    transcript: row.composerMessage?.text ?? "",
                    checklist: checklist,
                    isOwnMessage: author?.isOwn(currentUserID: currentUserID) ?? false,
                    authorName: author?.name,
                    // Открытый вопрос сервер пишет ещё и текстом — запасной
                    // путь для Telegram и старых клиентов. Пока карточка
                    // действительно показана, этот дубль не рисуется (§4.9).
                    hidesQuestionText: question != nil
                )
                .equatable()
                .opacity(outgoing.map { $0.failed ? 1 : 0.6 } ?? 1)
                // Меню сохранённого сообщения: «Ответить», «Скопировать текст»,
                // «Выделить текст». Своё состояние и шторка — в
                // `ChatV1MessageTextActions`, экран о них не знает.
                .chatV1MessageTextActions(
                    text: savedText,
                    reply: savedReply,
                    onReply: onReply
                )
                if let question {
                    // Прежняя карточка как есть, без своей раскладки. Только
                    // владельцу, только сохранённой строке и только открытому
                    // вопросу — у остальных остаётся имеющийся текст.
                    ChatV1QuestionCardView(
                        chatID: row.message.conversationID,
                        question: question,
                        onAnswered: onQuestionAnswered
                    )
                }
                if let outgoing, outgoing.failed {
                    HStack(spacing: TFSpacing.sm) {
                        Label("Не отправлено", systemImage: "exclamationmark.circle")
                            .foregroundStyle(Color.tfRed)
                        Button("Повторить") { onRetry(outgoing) }.disabled(isSending)
                    }
                    .tfText(.meta)
                    .frame(maxWidth: .infinity, alignment: .trailing)
                }
                if !isReadOnly, let metadata = row.composerMessage,
                   let replies = ChatQuickReplyPolicy.replies(
                    for: metadata, in: feed.rows.compactMap(\.composerMessage), ownerID: currentUserID) {
                    quickReplyRow(replies)
                }
            }
        }
    }

    /// Вопрос, который рисуется карточкой. Только доступному владельцу
    /// (`canAnswerQuestions`), не в read-only, не у исходящей строки
    /// (`outgoing == nil`) и только у открытого вопроса с пригодной
    /// структурой (есть `id` и вопросы). У всех остальных — обычный текст.
    private var visibleQuestion: ChatQuestion? {
        guard canAnswerQuestions, !isReadOnly, row.outgoing == nil,
              let question = row.question,
              ChatV1MessageQuestionMetadata(question: question).isOpenAnswerable else {
            return nil
        }
        return question
    }

    /// Строка метки «Новая сессия»: только серверный флаг
    /// (`is_session_marker` в `ChatV1ComposerMessage.isSessionMarker`), текст не
    /// разбирается (`ARCHITECTURE-v1.md` §4.8). У черновика серверного флага
    /// быть не может.
    private var isSessionMarkerRow: Bool {
        row.outgoing == nil && row.composerMessage?.isSessionMarker == true
    }

    /// Сырой текст сохранённой строки для копирования и выделения:
    /// `composerMessage.text` как есть, без разбора и очистки. У черновика
    /// (pending/failed) сохранённых метаданных нет — действий текста нет: он
    /// не выдаётся за сохранённое сообщение.
    private var savedText: String? {
        guard row.outgoing == nil else { return nil }
        return row.composerMessage?.text
    }

    /// Прежнее «Ответить»: та же цель `ChatOwnerReply.target`, только у
    /// сохранённой строки и не в read-only личном чате. Копирование и
    /// выделение от read-only не зависят — это чтение.
    private var savedReply: ChatOwnerReply.Target? {
        guard row.outgoing == nil, !isReadOnly, let metadata = row.composerMessage else { return nil }
        return ChatOwnerReply.target(id: metadata.id, text: metadata.text ?? "",
                                     isSessionMarker: metadata.isSessionMarker ?? false)
    }

    /// Копия прежних плашек: тот же FlowLayout, кнопки и оформление.
    private func quickReplyRow(_ replies: [String]) -> some View {
        FlowLayout(spacing: TFSpacing.sm) {
            ForEach(replies, id: \.self) { reply in
                Button { onQuickReply(reply) } label: { // design-system-guard: ignore — прежняя quickReplyRow, вид скопирован без изменений
                    Text(reply)
                        .font(.body) // design-system-guard: ignore — копия quickReplyPillStyle старой комнаты, без смены вида
                        .foregroundStyle(Color.tfText)
                        .padding(.horizontal, TFSpacing.md)
                        .padding(.vertical, TFSpacing.sm)
                        .background(Color.tfRed.opacity(0.18), in: Capsule())
                        .overlay { Capsule().strokeBorder(Color.tfButtonEdge, lineWidth: TFBorder.width) }
                }
                .buttonStyle(.plain)
                .disabled(isSending)
            }
        }
        .padding(.vertical, TFSpacing.xs)
    }
}

/// Одна реплика чата на ядре v1: блоки сообщения как есть, по порядку.
///
/// Своей разметки вид не добавляет — ни фона, ни рамки, ни оттенка, ни
/// масштаба: текст рисует существующий `RoleReplyMarkdown`, шаг и
/// размышление — прежние виды через `ChatV1ActivityBlockView`. Текст приходит
/// одним Markdown-полем `content`, готовой раскладки в сообщении нет, поэтому
/// путь отрисовки текста один. Блок, которого клиент не знает, строки не даёт
/// и места в ленте не занимает.
///
/// Отличается только сторона строки: сохранённое сообщение владельца — прежним
/// видом справа, с подписью и подложкой (`isOwnMessage` из автора самой строки).
/// Блоки в обоих случаях рисуют одни и те же рендереры.
struct ChatV1MessageRow: View, Equatable {
    /// Совпадение — по сообщению и метаданным вида (своё/имя): подложка и
    /// сторона строки зависят от них. Контекст отметок в сравнение не входит:
    /// его собирает экран на каждую перерисовку, а состояние самих отметок
    /// живёт в `ChatV1ChecklistStore` и в виджете, не в строке ленты.
    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.message == rhs.message
            && lhs.attachments == rhs.attachments
            && lhs.transcript == rhs.transcript
            && lhs.hidesQuestionText == rhs.hidesQuestionText
            && lhs.isOwnMessage == rhs.isOwnMessage
            && lhs.authorName == rhs.authorName
    }

    let message: ChatMessageV1
    /// Вложения сохранённой строки в порядке сервера — метаданные вида
    /// (`ARCHITECTURE-v1.md` §4.6), а не часть сообщения. Пусто у строки без
    /// вложений и у черновика. В сравнение строки входят: смена вложений
    /// перерисовывает только свой пузырь.
    var attachments: [ApiChatAttachment] = []
    /// Сырой текст сохранённой строки — расшифровка голосового.
    /// Голосовой пузырь берёт её отсюда как есть, второго разбора нет.
    /// Пусто у строки без сохранённых метаданных. В сравнение строки входит:
    /// приход текста к голосовому обновляет только свой пузырь.
    var transcript: String = ""
    /// Карточка вопроса действительно показана под этой строкой (§4.9):
    /// серверный текст вопроса — запасной дубль и не рисуется. Скроются
    /// только `.text` блоки; виджет, таблица, HTML, голос и шаг остаются.
    /// В сравнение входит: появление/исчезновение карточки перерисовывает
    /// свою строку.
    var hidesQuestionText: Bool = false
    /// Отметки чек-листа этого сообщения. `nil` — строка их не получала
    /// (нет чата или сообщение без чек-листа).
    var checklist: ChecklistSyncContext? = nil
    /// Своя сохранённая строка владельца — вид прежнего чата: справа, с
    /// подписью и подложкой. Признак приходит с экрана из автора самой строки
    /// (`ChatV1MessageAuthor`), а не выводится из роли v1: `.user` в группе
    /// бывает и у другого человека.
    var isOwnMessage: Bool = false
    /// Имя отправителя из той же сохранённой строки. `nil` — подписи нет.
    var authorName: String? = nil

    var body: some View {
        if isOwnMessage {
            // Своё — справа: слева только отступ, пузырь не растягивается.
            HStack(alignment: .top, spacing: TFSpacing.sm) {
                Spacer(minLength: 48)
                content
                    // У голосового подложка и отступ — в самом пузыре
                    // (`RoleChatRemoteVoiceBubble`), как в прежней комнате:
                    // второго фона и рамки вокруг него нет.
                    .padding(hasAudio ? 0 : TFSpacing.md)
                    .background {
                        if !hasAudio {
                            // Подложка прежнего чата: `tfFieldDark`, без рамки.
                            RoundedRectangle(cornerRadius: TFRadius.lg, style: .continuous)
                                .fill(Color.tfFieldDark)
                        }
                    }
            }
        } else {
            // Чужая реплика — прежний вид ленты v1: слева, без своей рамки.
            content
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    /// Блоки сообщения как есть, по порядку. Своей разметки этот вид не
    /// добавляет: текст, виджет, HTML и шаг рисуют те же рендереры, что и
    /// раньше, — меняется только внешняя рамка строки.
    private var content: some View {
        VStack(alignment: .leading, spacing: TFSpacing.sm) {
            if isOwnMessage, let authorName, !authorName.isEmpty, !hasAudio {
                // Подпись прежнего чата: имя и больше ничего. У голосового
                // имя уходит ВНУТРЬ пузыря (header), как в старой комнате.
                Text(authorName)
                    .tfText(.meta)
                    .foregroundStyle(Color.tfSub)
            }
            ForEach(renderRows, id: \.id) { row in
                ChatV1BlockView(row: row, message: message, checklist: checklist)
            }
            if !attachments.isEmpty {
                // Голос — прежним пузырём, в порядке серверной строки; обычные
                // фото и файлы — существующим видом. Голос не становится
                // файлом и не рисуется дважды. Остальные блоки (виджет,
                // таблица, HTML, шаг) не скрываются.
                ChatV1VoiceAttachmentsView(
                    attachments: attachments,
                    transcript: transcript,
                    isOwn: isOwnMessage,
                    authorName: authorName
                )
                ChatV1MessageAttachmentsView(attachments: attachments)
            }
            if let interruption = interruption {
                // Тот же вид, что и у прежнего пути: своего оттенка, фона и
                // кегля строка не заводит.
                ChatInterruptionBadge(
                    interruption: interruption,
                    isPartial: message.partial
                )
            }
        }
    }

    /// Признак голосового вложения — существующий `isVoiceRecording`.
    private var hasAudio: Bool {
        attachments.contains { $0.isVoiceRecording }
    }

    /// Блоки строки без повторения расшифровки и без дубля вопроса: у
    /// голосового текст уже стоит внутри пузыря, у открытого вопроса — в
    /// карточке под строкой. Остальные блоки (виджет, таблица, HTML, шаг и
    /// размышление) остаются в обоих случаях.
    private var renderRows: [ChatMessageV1RenderRow] {
        let rows = ChatMessageV1RenderBridge.rows(for: message)
        guard hasAudio || hidesQuestionText else { return rows }
        return rows.filter {
            if case .text(_, _) = $0.payload { return false }
            return true
        }
    }

    /// Признак прерывания берётся из статуса серверной строки: `cancelled` —
    /// ход остановлен, `error` — ответ прерван ошибкой. Причина остановки в
    /// контракт сообщения v1 не входит, поэтому вид — общий «Ответ прерван»,
    /// а не догадка об авторе остановки.
    private var interruption: ChatMessageInterruption? {
        switch message.status {
        case .cancelled: return .unknown
        case .error: return .failed
        case .streaming, .complete: return nil
        }
    }
}

/// Один блок сообщения: тип решает, каким небольшим видом его показать.
private struct ChatV1BlockView: View {
    let row: ChatMessageV1RenderRow
    let message: ChatMessageV1
    let checklist: ChecklistSyncContext?

    var body: some View {
        switch row.payload {
        case let .text(content, isStreaming):
            if content.isEmpty, isStreaming {
                // Живой ответ начался, текст ещё не пришёл: пустая строка
                // ничего не рисует, приход дельты сам обновит список.
                EmptyView()
            } else {
                ChatV1TextBlockView(
                    content: content,
                    isStreaming: isStreaming,
                    checklist: checklist
                )
            }
        case let .widget(propsJSON):
            // Вид виджета не свой: тот же `ChatWidgetView`, что и в прежнем
            // пути, и с тем же JSON. Своего оттенка, фона и рамки у него
            // тоже нет — вид системный.
            //
            // `widgetKey` — номер забора ```widget в тексте сообщения: по нему сервер
            // находит виджет, когда у него нет `id`/`key` в JSON
            // (`server/src/lib/chatChecklist.ts:56`). Номер считается по сырому
            // тексту, а не по блокам и не по нарисованным строкам: битый JSON
            // и ограда без `type` тоже занимают номер, а виджет вне белого
            // списка номера не теряет.
            ChatWidgetView(
                json: propsJSON,
                widgetKey: ChatV1ChecklistKey.widgetKey(in: message, blockID: row.id.blockID),
                checklist: checklist
            )
        case let .html(html):
            // Та же песочница, что и на прежнем пути, без своих настроек.
            ChatHTMLView(html: html)
        case .step, .thinking:
            // Прежние виды шага и размышления, без своего рендерера.
            ChatV1ActivityBlockView(row: row)
        case let .table(header, align, rows):
            // Таблицу рисует прежний `ChatTableView`: новое здесь только
            // приведение канонических строк к уже существующей модели
            // `ChatTable`, без второго рендерера и без правки ячеек.
            ChatV1TableBlockView(header: header, align: align, rows: rows)
        }
    }
}

/// Текстовый блок: Markdown сервера, разложенный единственным рендерером.
private struct ChatV1TextBlockView: View {
    let content: String
    let isStreaming: Bool
    /// Контекст чек-листа сообщения. Сейчас в тексте виджетов нет: текст v1
    /// приходит одним Markdown-полем и раскладывается `MarkdownParser`, а
    /// виджеты приходят отдельными блоками. Передаётся на случай, когда текст
    /// и виджет окажутся в одном блоке, — второго пути отрисовки он не заводит.
    let checklist: ChecklistSyncContext?

    var body: some View {
        RoleReplyMarkdown(text: content, isStreaming: isStreaming, checklist: checklist)
    }
}
