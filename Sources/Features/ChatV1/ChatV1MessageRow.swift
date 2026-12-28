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
    var onRetry: (ChatV1Outgoing) -> Void
    var hidesQuestionText = false
    var workStartedAt: Date? = nil
    /// Остановка обращения через `APIClient.stopRoleCoordination`.
    /// Сеть держит экран.
    var onStopCoordination: (String) async throws -> Void = { _ in }
    /// Раскрыта ли карточка обращения этого сообщения. Состояние живёт на
    /// экране (`RoleFeedExpansion`) и переживает пересоздание вида строки.
    var isCoordinationExpanded = false
    var onToggleCoordination: () -> Void = {}
    /// Тело шага по id для окна «Действия» — `APIClient.messageStep`.
    var stepDetailLoader: ((String) async -> RoleChatLiveStep?)? = nil
    /// Вставка изменённых файлов в композер из строки расхода хода.
    var onInsertCodeChanges: (String) -> Void = { _ in }
    /// Раскрыт ли список трудностей хода («как шла работа»). Состояние
    /// живёт на экране (`RoleFeedExpansion`) независимо от вида строки.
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
            .chatV1MessageTextActions(
                text: savedText, reply: savedReply,
                messageID: row.outgoing == nil && (row.saved != nil || row.composerMessage != nil && row.externalFooter != nil) ? row.messageID : nil,
                onReply: onReply)
    }

    /// Вид строки решает сохранённая строка, а не разметка: обращение роли к
    /// роли, обновление памяти, метка сессии, служебный ход — каждый вид
    /// заменяет строку целиком. Всё остальное — обычная реплика v1.
    @ViewBuilder
    private var rowContent: some View {
        let saved = row.saved
        let author = row.author
        let outgoing = row.outgoing
        if let saved, saved.kind == .coordination, let coordination = saved.coordination {
            // Обращение рисует общий `RoleCoordinationCard`.
            RoleCoordinationCard(
                coordination: coordination,
                stop: { try await onStopCoordination(row.messageID) },
                isExpanded: isCoordinationExpanded,
                onToggle: onToggleCoordination,
                // Комната строки из самого сообщения: переход в неё же не
                // предлагается — у вызова внутри своей комнаты `child_chat_id`
                // совпадает с ней (`chatCoordination.ts:80,99`).
                currentChatID: saved.row.chatID ?? ""
            )
            .hintAnchor(HintAnchorID.chatCoordination)
        } else if let saved, saved.kind == .memoryUpdate, let update = saved.memoryUpdate {
            memoryUpdateChip(update)
        } else if isSessionMarkerRow || saved?.kind == .sessionMarker {
            // Метка «Новая сессия» заменяет пузырь сообщения.
            ChatV1SessionMarkerView()
        } else if let saved, saved.kind == .serviceTurn, let service = saved.serviceTurn {
            serviceTurnRow(service)
        } else {
            messageRow(saved: saved, author: author, outgoing: outgoing)
        }
    }

    /// Обычная реплика: пузырь v1, а под ним — то, что сервер уже положил в
    /// строку: сдача этапа, полоса работы, расход, изменённые файлы, подпись
    /// «кто ответил, сколько думал».
    @ViewBuilder
    private func messageRow(
        saved: ChatV1MessageSavedDetails?,
        author: ChatV1MessageAuthor?,
        outgoing: ChatV1Outgoing?
    ) -> some View {
        let isOwn = author?.isOwn(currentUserID: currentUserID) ?? false
        let showFooter = saved != nil && !isOwn && outgoing == nil && row.message.role == .assistant
        let footerItems = showFooter && row.message.status != .streaming
            ? savedWorkItems(saved)
            : []
        VStack(alignment: .leading, spacing: TFSpacing.xs) {
            ChatV1MessageRow(
                message: row.message,
                attachments: row.attachments,
                // Расшифровка голосового — тот же сырой текст сохранённой
                // строки, что уже идёт в копирование и выделение.
                transcript: row.composerMessage?.text ?? "",
                // Открытый вопрос сервер пишет ещё и текстом — запасной
                // путь для Telegram и старых клиентов. Пока карточка
                // показана у композера, этот дубль не рисуется (§4.9).
                hidesQuestionText: hidesQuestionText,
                workStartedAt: row.message.status == .streaming ? workStartedAt : nil,
                checklist: checklist,
                isOwnMessage: isOwn,
                authorName: author?.name,
                // Цитата «В ответ на» — внутри пузыря, перед блоками.
                quote: quote(saved),
                allowsCommands: allowsCommands && saved != nil,
                hidesFinishedActionGroups: !footerItems.isEmpty
            )
            .equatable()
            .opacity(outgoing.map { $0.failed ? 1 : 0.6 } ?? 1)
            if let outgoing, outgoing.failed {
                HStack(spacing: TFSpacing.sm) {
                    Label("Не отправлено", systemImage: "exclamationmark.circle")
                        .foregroundStyle(Color.tfRed)
                    Button("Повторить") { onRetry(outgoing) }.disabled(isSending)
                }
                .tfText(.meta)
                .frame(maxWidth: .infinity, alignment: .trailing)
            }
            if showFooter, let saved {
                savedReplyDetails(saved, items: footerItems)
            }
            if !isOwn, row.message.status != .streaming, let footer = row.externalFooter {
                HStack(spacing: TFSpacing.xs) {
                    if let driver = footer.driver {
                        T3DriverIcon(driver: driver, side: 20, avatar: true)
                    }
                    Text(footer.name).tfText(.caption)
                    if let at = footer.at, let time = ChatMessageTime.label(raw: at) {
                        Text("· \(time)").tfText(.caption).opacity(0.7)
                    }
                }
                .lineLimit(1)
            }
        }
    }

    private func savedWorkItems(_ saved: ChatV1MessageSavedDetails?) -> [RoleChatLiveItem] {
        let savedItems = saved?.steps?.items.filter { !$0.isText } ?? []
        if !savedItems.isEmpty { return savedItems }
        // Завершённый снимок может ещё содержать шаги до прихода истории.
        guard row.message.blocks.contains(where: {
            switch $0.kind {
            case .step, .thinking: return true
            default: return false
            }
        }) else { return [] }
        return ChatMessageV1RenderBridge.rows(for: row.message).compactMap(ChatV1ActionSegment.activityItem)
    }

    /// Метаданные под ответом роли: сдача этапа,
    /// свёрнутая работа хода, расход токенов и ресурсов, изменённые файлы и
    /// подпись автора. Берётся из тех же полей строки (`steps`, `handoff`,
    /// `from_user_name`), поэтому после перезахода ничего не пропадает.
    @ViewBuilder
    private func savedReplyDetails(_ saved: ChatV1MessageSavedDetails, items: [RoleChatLiveItem]) -> some View {
        VStack(alignment: .leading, spacing: TFSpacing.xs) {
            if let handoff = saved.handoff {
                ChatHandoffCard(handoff: handoff)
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
            let review = saved.turnReviewPresentation
            if ChatV1WorkSummary.showsDisclosure(itemCount: items.count, hasDifficulties: review?.showsDifficulties == true,
                                                 hasRequests: review?.review.requests.isEmpty == false) {
                ChatV1TurnReviewRow(
                    presentation: review,
                    items: items,
                    isExpanded: isTurnReviewExpanded,
                    onToggle: onToggleTurnReview,
                    stepDetailLoader: stepDetailLoader
                )
            }
            if let review { skillLine(review) }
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

    /// Подпись ответа роли: аватар, имя, длительность хода и время сообщения.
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

    /// Цитата «В ответ на»: текст родителя из окна ленты либо подпись автора.
    private func quote(_ saved: ChatV1MessageSavedDetails?) -> String? {
        guard let saved, let id = saved.replyToMessageID else { return nil }
        if let excerpt = feed.replyExcerpt(for: id) {
            return "В ответ на: " + excerpt
        }
        return "В ответ на сообщение" + (saved.replyToSenderName.map { " · " + $0 } ?? "")
    }

    /// Тихий чип серверного обновления памяти.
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

    /// Цель `ChatOwnerReply.target` доступна только у
    /// сохранённой строки и не в read-only личном чате. Копирование и
    /// выделение от read-only не зависят — это чтение.
    private var savedReply: ChatOwnerReply.Target? {
        guard row.outgoing == nil, !isReadOnly, let metadata = row.composerMessage else { return nil }
        return ChatOwnerReply.target(id: metadata.id, text: metadata.text ?? "",
                                     isSessionMarker: metadata.isSessionMarker ?? false)
    }
}

/// Одна реплика чата на ядре v1: блоки сообщения как есть, по порядку.
///
/// Блоки рисуют `ChatV1BlockView` и общие компоненты текста, виджетов и шагов.
/// `ChatV1TextBlockView` показывает серверные `text_blocks` и непокрытый хвост;
/// живой текст без разметки выводится буквально. Неизвестный блок пропускается.
///
/// Отличается только сторона строки: сохранённое сообщение владельца — прежним
/// видом справа, с подписью и подложкой (`isOwnMessage` из автора самой строки).
/// Рендереры блоков одинаковы для обеих сторон.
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
            && lhs.workStartedAt == rhs.workStartedAt
            && lhs.isOwnMessage == rhs.isOwnMessage
            && lhs.allowsCommands == rhs.allowsCommands
            && lhs.hidesFinishedActionGroups == rhs.hidesFinishedActionGroups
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
    /// Карточка вопроса действительно показана в нижней пилюле (§4.9):
    /// серверный текст вопроса — запасной дубль и не рисуется. Скроются
    /// только `.text` блоки; виджет, таблица, HTML, голос и шаг остаются.
    /// В сравнение входит: появление/исчезновение карточки перерисовывает
    /// свою строку.
    var hidesQuestionText: Bool = false
    var workStartedAt: Date? = nil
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
    /// строки: текст родителя или его автор. Рисуется внутри пузыря сверху.
    var quote: String? = nil
    /// Разрешение на команды HTML-панели приходит с экрана; само сообщение
    /// никого владельцем не назначает. Входит в сравнение строки: смена
    /// прав должна перерисовать уже показанный артефакт.
    var allowsCommands = false
    var hidesFinishedActionGroups = false

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var revealWave = ChatV1RevealWave()
    @State private var hasRevealBaseline = false

    private struct RevealInput: Equatable {
        let count: Int
        let streaming: Bool
        let animate: Bool
    }

    var body: some View {
        let rows = renderRows
        let streaming = message.status == .streaming
        let animate = message.role == .assistant && !reduceMotion
        // One schedule for the whole answer, including different text blocks.
        // Historical rows don't even build this visual offset map.
        let offsets = animate && (streaming || revealWave.isTracking)
            ? Self.revealOffsets(rows) : (count: 0, after: [:])
        let input = RevealInput(count: offsets.count, streaming: streaming, animate: animate)
        let wave = hasRevealBaseline
            ? revealWave.advanced(to: input.count, streaming: input.streaming, animate: input.animate, now: .now)
            : ChatV1RevealWave.seeded(count: input.count, streaming: input.streaming)
        Group {
            if isOwnMessage {
                // Своё — справа: слева только отступ, пузырь не растягивается.
                HStack(alignment: .top, spacing: TFSpacing.sm) {
                    Spacer(minLength: 48)
                    content(rows: rows, wave: wave, after: offsets.after)
                        .padding(hasAudio ? 0 : TFSpacing.md)
                        .background {
                            if !hasAudio {
                                RoundedRectangle(cornerRadius: TFRadius.lg, style: .continuous)
                                    .fill(Color.tfFieldDark)
                            }
                        }
                }
            } else {
                content(rows: rows, wave: wave, after: offsets.after)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .onChange(of: input, initial: true) { _, value in
            if hasRevealBaseline {
                revealWave = revealWave.advanced(to: value.count, streaming: value.streaming,
                                                 animate: value.animate, now: .now)
            } else {
                revealWave = ChatV1RevealWave.seeded(count: value.count, streaming: value.streaming)
                hasRevealBaseline = true
            }
        }
        .task(id: input) {
            let remaining = wave.deadline.timeIntervalSinceNow
            guard remaining > 0 else { return }
            do { try await Task.sleep(for: .seconds(remaining + 0.02)) } catch { return }
            guard !Task.isCancelled else { return }
            revealWave = revealWave.settled()
        }
    }

    private static func revealOffsets(_ rows: [ChatMessageV1RenderRow]) -> (count: Int, after: [ChatMessageV1RenderRow.Identity: Int]) {
        var after: [ChatMessageV1RenderRow.Identity: Int] = [:]
        var count = 0
        for row in rows.reversed() {
            guard case let .text(content, _) = row.payload else { continue }
            after[row.id] = count
            count += content.count
        }
        return (count, after)
    }

    /// Автор, цитата, блоки в серверном порядке, вложения и признак прерывания.
    /// Подряд идущие шаги и размышления объединяются визуальной группой.
    private func content(rows: [ChatMessageV1RenderRow], wave: ChatV1RevealWave,
                         after: [ChatMessageV1RenderRow.Identity: Int]) -> some View {
        VStack(alignment: .leading, spacing: TFSpacing.sm) {
            if isOwnMessage, let authorName, !authorName.isEmpty, !hasAudio {
                // У голосового имя уже находится в заголовке пузыря.
                Text(authorName)
                    .tfText(.meta)
                    .foregroundStyle(Color.tfSub)
            }
            if let quote {
                // Цитата использует общую типографику метаданных.
                Text(quote)
                    .tfText(.meta)
                    .foregroundStyle(Color.tfSub)
                    .lineLimit(2)
                    .accessibilityIdentifier("chat.replyToMessage")
            }
            // Подряд идущие шаги и размышления — одной полосой «Действия»
            // (владелец 20.11.2026, как в удалённых сессиях).
            let segments = ChatV1ActionSegment.split(rows)
            let lastActionsIndex = segments.lastIndex {
                if case .actions = $0 { return true }
                return false
            }
            let isStreaming = message.status == .streaming
            if isStreaming, lastActionsIndex == nil {
                ChatV1ActionsGroupView(rows: [], isLive: true, workStartedAt: workStartedAt)
            }
            ForEach(Array(segments.enumerated()), id: \.offset) { index, segment in
                switch segment {
                case let .row(row):
                    ChatV1BlockView(
                        row: row,
                        message: message,
                        checklist: checklist,
                        allowsCommands: allowsCommands && message.role == .assistant && !isOwnMessage && message.status == .complete,
                        revealWave: wave,
                        revealCharactersAfter: after[row.id] ?? 0
                    )
                    .environment(\.ownerCommandSource, message.status == .complete && message.role == .assistant && allowsCommands ? OwnerCommandSource(chatID: message.conversationID, messageID: message.messageID) : nil)
                case let .actions(group):
                    if isStreaming || !hidesFinishedActionGroups {
                        ChatV1ActionsGroupView(
                            rows: group,
                            isLive: isStreaming && index == lastActionsIndex,
                            workStartedAt: workStartedAt,
                            precedingStepCount: index == lastActionsIndex && isStreaming
                                ? Self.stepCount(before: index, in: segments) : 0
                        )
                    }
                }
            }
            if !attachments.isEmpty {
                // Голос — `RoleChatRemoteVoiceBubble`, в порядке серверной строки; обычные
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
                // Общая плашка прерывания ответа.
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

    private static func stepCount(before index: Int, in segments: [ChatV1ActionSegment]) -> Int {
        segments.prefix(index).reduce(0) { count, segment in
            guard case .actions(let rows) = segment else { return count }
            return rows.reduce(count) { count, row in
                if case .step = row.payload { return count + 1 }
                return count
            }
        }
    }

    /// Текст вопроса уже показан у композера, расшифровка — в голосовом
    /// пузыре. Остальные блоки этих сообщений остаются в ленте.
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
    var revealWave = ChatV1RevealWave()
    var revealCharactersAfter = 0

    var body: some View {
        switch row.payload {
        case let .text(content, isStreaming):
            if message.role == .assistant, let program = PhoneProgram(content, streaming: isStreaming) {
                PhoneOpenUIBlock(program: program, message: message, blockID: row.id.blockID)
            } else if content.isEmpty, isStreaming {
                // Живой ответ начался, текст ещё не пришёл: пустая строка
                // ничего не рисует, приход дельты сам обновит список.
                EmptyView()
            } else {
                let textView = ChatV1TextBlockView(
                    content: content,
                    isStreaming: isStreaming,
                    serverBlocks: row.serverBlocks,
                    serverTail: row.serverTail,
                    checklist: checklist,
                    allowsCommands: allowsCommands,
                    revealWave: revealWave,
                    revealCharactersAfter: revealCharactersAfter
                )
                // Only newly observed assistant replies receive this probe.
                // History, empty blocks, OpenUI programs and thinking/tool rows
                // never masquerade as the first displayed answer text.
                if message.role == .assistant,
                   ChatV1FirstResponseTiming.shared.tracks(chatID: message.conversationID, messageID: message.messageID),
                   content.unicodeScalars.contains(where: { !CharacterSet.whitespacesAndNewlines.contains($0) }) {
                    let awaiting = ChatV1FirstResponseTiming.shared.awaitingDisplay(chatID: message.conversationID, messageID: message.messageID)
                    let window = awaiting ? revealWave.window(charactersAfter: revealCharactersAfter, visibleLength: content.count) : nil
                    ChatV1VisibleTextProbe(chatID: message.conversationID, messageID: message.messageID,
                                           awaitsDisplay: awaiting,
                                           waitsForGlyph: window?.firstUnsettledGlyph(glyphCount: content.count, now: .now) == 0) {
                        textView
                    }
                } else {
                    textView
                }
            }
        case let .widget(propsJSON):
            // Нативный компонент TaskFlow `ChatWidgetView` получает JSON блока.
            // Ключ чек-листа берётся из серверного `widget_index`; только для
            // старых блоков без номера `ChatV1ChecklistKey` считает ограды.
            ChatWidgetView(
                json: propsJSON,
                widgetKey: ChatV1ChecklistKey.widgetKey(in: message, blockID: row.id.blockID),
                checklist: checklist
            )
        case let .html(html):
            // Право проверяет мост HTML-панели: флаг
            // владельца доходит до моста `TaskFlow.runCommand`.
            ChatHTMLView(html: html, allowsCommands: allowsCommands)
        case .step, .thinking:
            // Шаг и размышление используют общие компоненты активности.
            ChatV1ActivityBlockView(row: row)
        case let .table(header, align, rows):
            // Адаптер к `ChatTableView` сохраняет серверные строки и ячейки.
            ChatV1TableBlockView(header: header, align: align, rows: rows)
        }
    }
}

/// The scroll viewport is the native visibility signal, not the time when a
/// SwiftUI body was evaluated. An animated first glyph also waits for the
/// renderer's one-shot draw submission; stable native text uses its viewport
/// signal. These are client UI milestones, not hardware scan-out timestamps.
private struct ChatV1VisibleTextProbe<Content: View>: View {
    let chatID: String
    let messageID: String
    let awaitsDisplay: Bool
    let waitsForGlyph: Bool
    @ViewBuilder let content: () -> Content
    @Environment(\.scenePhase) private var scenePhase
    @State private var visible = false
    @State private var finished = false
    @State private var probe = ChatV1GlyphDrawProbe()

    var body: some View {
        content()
            .environment(\.chatV1GlyphDrawProbe, awaitsDisplay && !finished ? probe : nil)
            .onScrollVisibilityChange(threshold: 0.01) { isVisible in
                visible = isVisible
                observeDisplay(isVisible: isVisible)
            }
            .onChange(of: probe.drewGlyph) { _, _ in observeDisplay() }
            .onChange(of: waitsForGlyph) { _, _ in observeDisplay() }
            .onChange(of: scenePhase) { _, _ in observeDisplay() }
    }

    private func observeDisplay(isVisible: Bool? = nil) {
        guard isVisible ?? visible, scenePhase == .active, awaitsDisplay, !finished else { return }
        let timing = ChatV1FirstResponseTiming.shared
        timing.visible(chatID: chatID, messageID: messageID, basis: "viewport")
        guard !waitsForGlyph || probe.drewGlyph else { return }
        timing.displayed(chatID: chatID, messageID: messageID,
                         basis: probe.drewGlyph ? "glyph_draw_visible" : "native_visible", glyphDrawAt: probe.drewGlyphAt)
        finished = true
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
    /// Checked by the parent row; preserve it in both Markdown rendering paths.
    let allowsCommands: Bool

    let revealWave: ChatV1RevealWave
    let revealCharactersAfter: Int

    var body: some View {
        let wave = revealWave
        let drawing = ChatV1BlocksTail.drawing(
            text: content,
            blocks: serverBlocks,
            tail: serverTail,
            isStreaming: isStreaming
        )
        switch drawing {
        case .blocks, .blocksWithTail:
            // Keep the same view identity whether there is an uncovered tail or not.
            let tailLength = if case let .blocksWithTail(tail) = drawing { tail.count } else { 0 }
            VStack(alignment: .leading, spacing: 0) {
                RoleReplyMarkdown(
                    text: content,
                    allowsCommands: allowsCommands,
                    isStreaming: isStreaming,
                    checklist: checklist,
                    serverBlocks: serverBlocks,
                    streamReveal: wave.deadline > .now ? wave : nil,
                    streamRevealCharactersAfter: revealCharactersAfter + tailLength
                )
                if case let .blocksWithTail(tail) = drawing {
                    plainText(tail, wave: wave)
                }
            }
        case .plain:
            if isStreaming {
                // Older servers can send live text before the prepared blocks.
                plainText(content, wave: wave)
            } else {
                // Historical replies without server markup retain the old renderer.
                RoleReplyMarkdown(text: content, allowsCommands: allowsCommands, isStreaming: false,
                                  checklist: checklist, streamReveal: wave.deadline > .now ? wave : nil,
                                  streamRevealCharactersAfter: revealCharactersAfter)
            }
        }
    }

    private func plainText(_ text: String, wave: ChatV1RevealWave) -> some View {
        Text(verbatim: text)
            .tfText(.body)
            .foregroundStyle(Color.tfChatText)
            .frame(maxWidth: .infinity, alignment: .leading)
            .chatV1Reveal(wave.window(charactersAfter: revealCharactersAfter, visibleLength: text.count))
    }
}

/// «Как шла работа» под ответом роли (19.11.2026).
///
/// Одна компактная строка открывает прежнюю нижнюю шторку, не меняя ленту.
private struct ChatV1TurnReviewRow: View {
    let presentation: ChatV1TurnReviewPresentation?
    let items: [RoleChatLiveItem]
    let isExpanded: Bool
    let onToggle: () -> Void
    let stepDetailLoader: ((String) async -> RoleChatLiveStep?)?

    private var title: String {
        ChatV1WorkSummary.title(reviewSummary: presentation?.summary,
                                actions: items.count(where: \.isStep))
    }

    var body: some View {
        Button(action: onToggle) {
            HStack(spacing: TFSpacing.xs) {
                if presentation?.showsDifficulties == true {
                    Image(systemName: "exclamationmark.triangle")
                        .tfTypeFont(size: 11, weight: .medium)
                        .foregroundStyle(Color.tfWarningText)
                }
                Text(title)
                    .tfText(.caption)
                    .foregroundStyle(Color.tfSub)
                    .lineLimit(1)
                Image(systemName: "chevron.right") // design-system-guard: ignore — компактный вход в шторку в строке сводки
                    .tfTypeFont(size: 10, weight: .semibold)
                    .foregroundStyle(Color.tfDim)
            }
            .frame(maxWidth: .infinity, minHeight: TFHitTarget.min, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("chat.turnReview")
        .accessibilityLabel(title)
        .accessibilityHint("Открыть ход работы")
        .tfSheet(isPresented: Binding(
            get: { isExpanded },
            set: { if $0 != isExpanded { onToggle() } }
        )) {
            RoleWorkSheet(items: items, stepDetailLoader: stepDetailLoader, readableActions: true,
                          difficulties: presentation?.review.difficulties ?? [],
                          requests: presentation?.review.requests ?? [])
        }
    }
}
