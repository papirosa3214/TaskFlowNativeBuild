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
    /// Право запускать команды HTML-панелей роли приходит с экрана вместе с
    /// правом отвечать на вопросы: владелец и не чат только для чтения.
    /// Строка сама роль не проверяет и решение сервера не подменяет.
    var allowsCommands = false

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
    /// «Остановить обращение» в карточке роли к роли — тот же API, что у
    /// прежней комнаты (`APIClient.stopRoleCoordination`). Сеть держит экран.
    var onStopCoordination: (String) async throws -> Void = { _ in }
    /// Раскрыта ли карточка обращения этого сообщения. Состояние живёт на
    /// экране (`RoleFeedExpansion`), а не в строке: лента пересобирает строки.
    var isCoordinationExpanded = false
    var onToggleCoordination: () -> Void = {}
    /// Тело шага по id для окна «Действия» — тот же `messageStep`, что у
    /// прежней комнаты.
    var stepDetailLoader: ((String) async -> RoleChatLiveStep?)? = nil
    /// Вставка изменённых файлов в композер из строки расхода хода.
    var onInsertCodeChanges: (String) -> Void = { _ in }
    /// Раскрыт ли список трудностей хода («как шла работа»). Состояние
    /// живёт на экране (`RoleFeedExpansion`): лента пересобирает строки.
    var isTurnReviewExpanded = false
    var onToggleTurnReview: () -> Void = {}
    /// Запись хода как навыка. Сеть держит экран (тот же `APIClient`), а
    /// ошибки — сама строка: 409 показывается тихо как «уже записан».
    var onSaveSkill: (String) async throws -> Void = { _ in }
    /// Состояние запроса навыка у этой строки: покой, запрошен, уже записан.
    /// Имя записанного навыка сюда не дублируется — оно приходит полем
    /// строки (`skill_saved`) после перечитки истории.
    private enum SkillRequest { case idle, requested, alreadySaved }
    @State private var skillRequest: SkillRequest = .idle

    var body: some View {
        rowContent
    }

    /// Вид строки решает сохранённая строка, а не разметка: обращение роли к
    /// роли, обновление памяти, метка сессии, служебный ход — каждый вид
    /// заменяет строку целиком, как в прежней комнате
    /// (`RoleChatRoomScreen.swift:2158`). Всё остальное — прежний пузырь v1.
    @ViewBuilder
    private var rowContent: some View {
        let saved = row.saved
        let author = row.author
        let outgoing = row.outgoing
        let question = visibleQuestion
        if let saved, saved.kind == .coordination, let coordination = saved.coordination {
            // Карточка прежней комнаты как есть, без своей раскладки.
            RoleCoordinationCard(
                coordination: coordination,
                stop: { try await onStopCoordination(row.messageID) },
                isExpanded: isCoordinationExpanded,
                onToggle: onToggleCoordination
            )
            .hintAnchor(HintAnchorID.chatCoordination)
        } else if let saved, saved.kind == .memoryUpdate, let update = saved.memoryUpdate {
            memoryUpdateChip(update)
        } else if isSessionMarkerRow || saved?.kind == .sessionMarker {
            // Метка «Новая сессия» — прежняя плашка вместо пузыря.
            ChatV1SessionMarkerView()
        } else if let saved, saved.kind == .serviceTurn, let service = saved.serviceTurn {
            serviceTurnRow(service)
        } else {
            messageRow(saved: saved, author: author, outgoing: outgoing, question: question)
        }
    }

    /// Обычная реплика: пузырь v1, а под ним — то, что сервер уже положил в
    /// строку: сдача этапа, полоса работы, расход, изменённые файлы, подпись
    /// «кто ответил, сколько думал». Виды прежней комнаты, без копий.
    @ViewBuilder
    private func messageRow(
        saved: ChatV1MessageSavedDetails?,
        author: ChatV1MessageAuthor?,
        outgoing: ChatV1Outgoing?,
        question: ChatQuestion?
    ) -> some View {
        let isOwn = author?.isOwn(currentUserID: currentUserID) ?? false
        VStack(alignment: .leading, spacing: TFSpacing.xs) {
            ChatV1MessageRow(
                message: row.message,
                attachments: row.attachments,
                // Расшифровка голосового — тот же сырой текст сохранённой
                // строки, что уже идёт в копирование и выделение.
                transcript: row.composerMessage?.text ?? "",
                // Открытый вопрос сервер пишет ещё и текстом — запасной
                // путь для Telegram и старых клиентов. Пока карточка
                // действительно показана, этот дубль не рисуется (§4.9).
                hidesQuestionText: question != nil,
                checklist: checklist,
                isOwnMessage: isOwn,
                authorName: author?.name,
                // Цитата «В ответ на» — внутри пузыря, как в прежней
                // комнате: сверху текста, до самих блоков.
                quote: quote(saved),
                allowsCommands: allowsCommands
            )
            .equatable()
            .opacity(outgoing.map { $0.failed ? 1 : 0.6 } ?? 1)
            // Меню сохранённого сообщения: «Ответить», «Скопировать текст»,
            // «Выделить текст». Своё состояние и шторка — в
            // `ChatV1MessageTextActions`, экран о них не знает.
            .chatV1MessageTextActions(
                text: savedText,
                reply: savedReply,
                messageID: row.messageID,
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
            // Готовый набор снимка ленты: строка не просматривает всю
            // ленту на каждый проход (аудит 19.11.2026).
            if !isReadOnly, row.composerMessage != nil,
               let replies = feed.quickReplies(for: row.messageID, ownerID: currentUserID) {
                quickReplyRow(replies)
            }
            if let saved, !isOwn, outgoing == nil, row.message.role == .assistant {
                savedReplyDetails(saved)
            }
        }
    }

    /// Всё, что прежняя комната рисовала под ответом роли: сдача этапа,
    /// свёрнутая работа хода, расход токенов и ресурсов, изменённые файлы и
    /// подпись автора. Берётся из тех же полей строки (`steps`, `handoff`,
    /// `from_user_name`), поэтому после перезахода ничего не пропадает.
    @ViewBuilder
    private func savedReplyDetails(_ saved: ChatV1MessageSavedDetails) -> some View {
        VStack(alignment: .leading, spacing: TFSpacing.sm) {
            if let handoff = saved.handoff {
                ChatHandoffCard(handoff: handoff)
            }
            if let steps = saved.steps,
               RoleWorkFooter.shouldShowWork(hasDetails: steps.hasDetails, isSelecting: false) {
                RoleWorkBar(message: saved.row, stepDetailLoader: stepDetailLoader)
            }
            if let usage = saved.steps?.usage {
                RoleTurnUsageRow(usage: usage)
            }
            if let usage = saved.steps?.resourceUsage {
                RoleTurnResourceUsageRow(usage: usage)
            }
            if let changes = saved.steps?.codeChanges {
                TurnCodeChangesRow(changes: changes) { text in
                    onInsertCodeChanges(text)
                }
            }
            if let review = saved.turnReviewPresentation {
                if review.showsDifficulties {
                    ChatV1TurnReviewRow(
                        presentation: review,
                        isExpanded: isTurnReviewExpanded,
                        onToggle: onToggleTurnReview
                    )
                }
                skillLine(review)
            }
            roleReplyFooter(saved)
        }
    }

    /// Запись хода как навыка. Показывается только по решению
    /// `ChatV1TurnReviewPresentation` (кандидат без записанного навыка).
    /// 409 — тот же ответ, что «уже записан»: сервер сам знает, что навык
    /// записан или запрошен, телефон это не вычисляет.
    @ViewBuilder
    private func skillLine(_ review: ChatV1TurnReviewPresentation) -> some View {
        if let name = review.savedSkillName {
            Label("Навык: \(name)", systemImage: "bookmark.fill")
                .tfText(.meta)
                .foregroundStyle(Color.tfSub)
                .accessibilityIdentifier("chat.skillSaved")
        } else if skillRequest == .alreadySaved {
            Label("Навык уже записан", systemImage: "bookmark.fill")
                .tfText(.meta)
                .foregroundStyle(Color.tfSub)
                .accessibilityIdentifier("chat.skillSaved")
        } else if skillRequest == .requested {
            Label("Записываю навык…", systemImage: "bookmark")
                .tfText(.meta)
                .foregroundStyle(Color.tfSub)
                .accessibilityIdentifier("chat.skillSaving")
        } else if review.showsSkillButton {
            Button {
                saveSkill()
            } label: {
                Label("Записать как навык", systemImage: "bookmark")
                    .tfText(.meta)
                    .foregroundStyle(Color.tfSub)
                    .frame(minHeight: TFHitTarget.min, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("chat.saveSkill")
        }
    }

    /// Запрос навыка: после 202 — «Записываю навык…» до тех пор, пока сервер
    /// не отдаст `skill_saved` в строке истории (имя подставит `skillLine`).
    private func saveSkill() {
        guard skillRequest == .idle else { return }
        skillRequest = .requested
        Task {
            do {
                try await onSaveSkill(row.messageID)
            } catch let apiError as APIError {
                if case .conflict = apiError {
                    skillRequest = .alreadySaved
                } else {
                    skillRequest = .idle
                }
            } catch {
                skillRequest = .idle
            }
        }
    }

    /// Подпись ответа роли: иконка, имя, сколько думала, время — прежний вид
    /// (`RoleChatRoomScreen.swift:2582`).
    private func roleReplyFooter(_ saved: ChatV1MessageSavedDetails) -> some View {
        HStack(spacing: TFSpacing.xs) {
            RoleChatAvatar(message: saved.row, size: .sm)
            Text(saved.row.fromUserName ?? "Участник")
                .tfText(.caption)
            if let ms = saved.steps?.durationMs, ms > 0 {
                Text("· \(ChatV1MessageSavedDetails.turnDuration(ms))")
                    .tfText(.caption)
            }
            if let time = ChatMessageTime.label(raw: saved.row.createdAt) {
                Text("· \(time)")
                    .tfText(.caption)
                    .opacity(0.7)
            }
        }
        .lineLimit(1)
    }

    /// Цитата «В ответ на»: текст родителя из окна ленты, а пока его нет —
    /// прежняя подпись с именем автора (`RoleChatRoomScreen.swift:2186`).
    private func quote(_ saved: ChatV1MessageSavedDetails?) -> String? {
        guard let saved, let id = saved.replyToMessageID else { return nil }
        if let excerpt = feed.replyExcerpt(for: id) {
            return "В ответ на: " + excerpt
        }
        return "В ответ на сообщение" + (saved.replyToSenderName.map { " · " + $0 } ?? "")
    }

    /// Тихий чип наблюдателя памяти — тот же вид, что в прежней комнате.
    private func memoryUpdateChip(_ update: RoleChatMemoryUpdate) -> some View {
        HStack {
            Spacer()
            TFPill(surface: .tfCard, capsule: true) {
                HStack(spacing: TFSpacing.xs) {
                    Image(systemName: "brain")
                        .tfTypeFont(size: 12, weight: .medium)
                    Text(update.chipLabel)
                        .tfText(.caption)
                        .lineLimit(1)
                }
                .foregroundStyle(Color.tfDim)
                .padding(.horizontal, TFSpacing.md)
                .padding(.vertical, 4)
            }
            .accessibilityIdentifier("chat.memoryUpdateChip")
            .accessibilityLabel(update.chipLabel)
            Spacer()
        }
    }

    /// Служебный ответ сторожа: тихо, мелко, без имён и расхода токенов.
    private func serviceTurnRow(_ text: String) -> some View {
        HStack(spacing: TFSpacing.xs) {
            Image(systemName: "gearshape")
                .tfTypeFont(size: 11, weight: .regular)
            Text("Служебный ответ")
                .tfText(.caption)
            if !text.isEmpty {
                Text("· " + text.replacingOccurrences(of: "\n", with: " "))
                    .tfText(.caption)
                    .lineLimit(2)
                    .opacity(0.8)
            }
            Spacer(minLength: 0)
        }
        .foregroundStyle(Color.tfDim)
        .padding(.vertical, 2)
        .accessibilityIdentifier("chat.serviceTurn")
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
            && lhs.allowsCommands == rhs.allowsCommands
            && lhs.authorName == rhs.authorName
            && lhs.quote == rhs.quote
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
    /// Цитата «В ответ на» построена из `reply_to_message_id` сохранённой
    /// строки: текст родителя или его автор. Рисуется внутри пузыря сверху,
    /// как в прежней комнате.
    var quote: String? = nil
    /// Разрешение на команды HTML-панели приходит с экрана; само сообщение
    /// никого владельцем не назначает. Входит в сравнение строки: смена
    /// прав должна перерисовать уже показанный артефакт.
    var allowsCommands = false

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
            if let quote {
                // Цитата прежней комнаты: без своего оттенка и кегля.
                Text(quote)
                    .tfText(.meta)
                    .foregroundStyle(Color.tfSub)
                    .lineLimit(2)
                    .accessibilityIdentifier("chat.replyToMessage")
            }
            // Подряд идущие шаги и размышления — одной полосой «Действия»
            // (владелец 20.11.2026, как в удалённых сессиях).
            let segments = ChatV1ActionSegment.split(renderRows)
            ForEach(Array(segments.enumerated()), id: \.offset) { index, segment in
                switch segment {
                case let .row(row):
                    ChatV1BlockView(
                        row: row,
                        message: message,
                        checklist: checklist,
                        allowsCommands: allowsCommands
                    )
                case let .actions(group):
                    ChatV1ActionsGroupView(
                        rows: group,
                        isLive: message.status == .streaming && index == segments.count - 1
                    )
                }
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
    var allowsCommands = false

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
                    serverBlocks: row.serverBlocks,
                    serverTail: row.serverTail,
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
            // Та же песочница и те же права, что и на прежнем пути: флаг
            // владельца доходит до моста `TaskFlow.runCommand`.
            ChatHTMLView(html: html, allowsCommands: allowsCommands)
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

/// Текстовый блок рисуется готовой разметкой сервера.
///
/// Правило владельца 13.11.2026 («тонкий клиент без нагрева», уточнено
/// 19.11.2026): раскладку текста готовит сервер (`text_blocks` блока v1), а
/// телефон только рисует. Своего разбора Markdown в живом ходе нет.
private struct ChatV1TextBlockView: View {
    let content: String
    let isStreaming: Bool
    /// Готовая разметка этого текста от сервера; `nil` — её нет.
    let serverBlocks: [ChatServerBlock]?
    /// Хвост текста, которого в разметке ещё нет (владелец 19.11.2026).
    let serverTail: String?
    /// Контекст чек-листа сообщения. Сейчас в тексте виджетов нет: текст v1
    /// приходит одним Markdown-полем, а виджеты — отдельными блоками.
    /// Передаётся на случай, когда текст и виджет окажутся в одном блоке, —
    /// второго пути отрисовки он не заводит.
    let checklist: ChecklistSyncContext?

    var body: some View {
        switch ChatV1BlocksTail.drawing(
            text: content,
            blocks: serverBlocks,
            tail: serverTail,
            isStreaming: isStreaming
        ) {
        case .blocks:
            // Сервер прислал блоки на весь текст — рисуем их, текст не разбираем.
            RoleReplyMarkdown(
                text: content,
                isStreaming: isStreaming,
                checklist: checklist,
                serverBlocks: serverBlocks
            )
        case let .blocksWithTail(tail):
            // Разметка отстала от текста (приходит не чаще раза в 300 мс):
            // её хвост дописываем простым текстом, без `MarkdownParser`.
            // Иначе последние символы ответа не видел никто.
            VStack(alignment: .leading, spacing: 0) {
                RoleReplyMarkdown(
                    text: content,
                    isStreaming: isStreaming,
                    checklist: checklist,
                    serverBlocks: serverBlocks
                )
                Text(verbatim: tail)
                    .tfText(.body)
                    .foregroundStyle(Color.tfChatText)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        case .plain:
            if isStreaming {
                // Первый кадр блока (разметка приходит не позже 300 мс) или
                // разметка без хвоста: показываем текст как есть. `MarkdownParser`
                // здесь не вызывается: при `streaming` он обходит кэш и разбирает
                // весь ответ на каждый тик — это и был нагрев («тонкий клиент»).
                Text(verbatim: content)
                    .tfText(.body)
                    .foregroundStyle(Color.tfChatText)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                // Готовый ответ без серверной разметки — старое сообщение. Один
                // разбор со своим кэшем: `cached: true`, без streaming-пути.
                RoleReplyMarkdown(text: content, isStreaming: false, checklist: checklist)
            }
        }
    }
}

/// «Как шла работа» под ответом роли (19.11.2026).
///
/// Компактная строка со счётчиками хода; нажатие раскрывает трудности тем же
/// механизмом, что прочие раскрытия ленты (`RoleFeedExpansion`). Решение о
/// показе принято в `ChatV1TurnReviewPresentation`: строка только рисует, свой
/// разбор она не держит («тонкий клиент без нагрева»).
private struct ChatV1TurnReviewRow: View {
    let presentation: ChatV1TurnReviewPresentation
    let isExpanded: Bool
    let onToggle: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: TFSpacing.xs) {
            Button {
                withAnimation(TFMotion.animation(TFMotion.standard, reduceMotion: reduceMotion)) {
                    onToggle()
                }
            } label: {
                HStack(spacing: TFSpacing.xs) {
                    Image(systemName: "exclamationmark.triangle")
                        .tfTypeFont(size: 11, weight: .medium)
                        .foregroundStyle(Color.tfWarningText)
                    Text(presentation.summary)
                        .tfText(.caption)
                        .foregroundStyle(Color.tfSub)
                        .lineLimit(1)
                    Image(systemName: isExpanded ? "chevron.down" : "chevron.right") // design-system-guard: ignore — раскрывающая пара под ответом, как в RoleCoordinationCard
                        .tfTypeFont(size: 10, weight: .semibold)
                        .foregroundStyle(Color.tfDim)
                }
                .frame(maxWidth: .infinity, minHeight: TFHitTarget.min, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("chat.turnReview")
            .accessibilityLabel(presentation.summary)
            .accessibilityHint(isExpanded ? "Свернуть трудности" : "Показать трудности")

            if isExpanded {
                VStack(alignment: .leading, spacing: TFSpacing.xs) {
                    ForEach(Array(presentation.review.difficulties.enumerated()), id: \.offset) { _, difficulty in
                        difficultyLine(difficulty)
                    }
                }
                .padding(.leading, TFSpacing.md)
                .frame(maxWidth: .infinity, alignment: .leading)
                .overlay(alignment: .leading) {
                    Rectangle()
                        .fill(Color.tfStroke)
                        .frame(width: 1)
                }
                .transition(.opacity)
            }
        }
    }

    private func difficultyLine(_ difficulty: RoleChatTurnDifficulty) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: TFSpacing.xs) {
                Text(difficulty.title)
                    .tfText(.meta)
                    .fontWeight(.semibold)
                    .foregroundStyle(Color.tfWarningText)
                if difficulty.count > 1 {
                    Text("×\(difficulty.count)")
                        .tfText(.caption)
                        .monospacedDigit()
                        .foregroundStyle(Color.tfDim)
                }
            }
            if !difficulty.detail.isEmpty {
                Text(difficulty.detail)
                    .tfText(.caption)
                    .foregroundStyle(Color.tfSub)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
