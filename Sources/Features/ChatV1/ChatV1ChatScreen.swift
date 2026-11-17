import NewChatCore
import SwiftUI

/// Чат на ядре v1: сохранённая история и живой поток одним списком.
///
/// Экран тонкий: историю читает `ChatV1HistoryLoading`, события отдаёт
/// `ChatV1LiveStore`, реплику рисует `ChatV1MessageRow`. Текста он не
/// разбирает, разметку не собирает и старый формат `chats:live:*` не
/// слушает вовсе — тот остаётся другим экранам.
struct ChatV1ChatScreen: View {
    let chat: RoleChat

    @Environment(RealtimeClient.self) private var realtime
    @State private var store: ChatV1LiveStore
    @State private var draft = ""
    @State private var isLoadingHistory = true
    @State private var historyFailed = false
    @State private var isSending = false
    @State private var sendError: String?
    @State private var observer: UUID?
    /// Первое подключение уже было: перечитывать историю в ответ на него
    /// не нужно, это делает `.task` при открытии чата.
    @State private var didConnect = false
    /// Лента не обновилась после отправки: вопрос ушёл, но своей строки в
    /// ней нет. Это не `sendError`: само сообщение доставлено.
    @State private var refreshError: String?
    /// Сообщения, по которым уже идёт перечитывание снимка.
    @State private var recovering: Set<String> = []
    private let api = APIClient()

    init(chat: RoleChat) {
        self.chat = chat
        _store = State(initialValue: ChatV1LiveStore(conversationID: chat.id))
    }

    /// Участники-роли: их реплики в истории — ответ роли.
    private var roleMemberIDs: Set<String> {
        Set(chat.members.filter { $0.roleKey != nil }.map(\.id))
    }

    var body: some View {
        VStack(spacing: 0) {
            feed
            composer
        }
        .tfScreenBackground()
        .navigationTitle(chat.title ?? "Чат")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            subscribe()
            await reloadHistory()
        }
        .onDisappear {
            if let observer { realtime.removeObserver(observer) }
            observer = nil
        }
    }

    // MARK: - Лента

    /// Плашка сбоя снимка — только для сообщения, у которого есть строка в
    /// ленте: иначе она всплывала бы над пустым экраном.
    private var unrecoveredMessageIDs: Set<String> {
        let shown = Set(store.messages.map(\.messageID))
        return store.snapshotFailures.intersection(shown)
    }

    @ViewBuilder
    private var feed: some View {
        if isLoadingHistory, store.messages.isEmpty {
            TFLoading(.block)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if historyFailed, store.messages.isEmpty {
            TFEmptyState(
                icon: "bubble.left",
                text: "История не загрузилась",
                description: "Проверьте связь и попробуйте ещё раз.",
                actionTitle: "Повторить",
                action: { Task { await reloadHistory() } }
            )
        } else {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: TFSpacing.lg) {
                    ForEach(store.messages, id: \.messageID) { message in
                        ChatV1MessageRow(message: message)
                            .equatable()
                    }
                    if !unrecoveredMessageIDs.isEmpty {
                        snapshotFailureFooter
                    }
                }
                .padding(.horizontal, TFSpacing.screenHorizontal)
                .padding(.vertical, TFSpacing.lg)
            }
            .defaultScrollAnchor(.bottom)
        }
    }

    /// Ответ не восстановился целиком: говорим прямо и даём повторить.
    /// Молчание здесь означало бы вечный недописанный пузырь.
    private var snapshotFailureFooter: some View {
        VStack(alignment: .leading, spacing: TFSpacing.xs) {
            Text("Ответ не восстановился: часть текста могла не дойти.")
                .tfText(.meta)
                .foregroundStyle(Color.tfSub)
                .frame(maxWidth: .infinity, alignment: .leading)
            TFButton("Повторить", icon: "arrow.clockwise", variant: .outline) {
                Task { await recoverSnapshots() }
            }
        }
    }

    // MARK: - Ввод

    private var composer: some View {
        VStack(spacing: TFSpacing.sm) {
            if let sendError {
                Text(sendError)
                    .tfText(.meta)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            if let refreshError {
                HStack(spacing: TFSpacing.sm) {
                    Text(refreshError)
                        .tfText(.meta)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    TFButton("Обновить", icon: "arrow.clockwise", variant: .outline) {
                        Task { await reloadHistory() }
                    }
                }
            }
            HStack(alignment: .bottom, spacing: TFSpacing.sm) {
                TFTextField("Сообщение", text: $draft)
                TFIconButton("arrow.up.circle.fill", label: "Отправить", action: send)
                    .opacity(canSend ? 1 : 0.45)
                    .allowsHitTesting(canSend)
            }
        }
        .padding(.horizontal, TFSpacing.screenHorizontal)
        .padding(.vertical, TFSpacing.sm)
    }

    private var canSend: Bool {
        !isSending && !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    // MARK: - Действия

    /// Подписка на поток. Старые `chats:live:*` не разбираются: у нового
    /// контракта свой конверт, а совместимость форматов владельцем отменена.
    private func subscribe() {
        guard observer == nil else { return }
        observer = realtime.addChatObserver(chatID: chat.id, includeGlobal: true) { event in
            Task { @MainActor in
                switch event {
                case let .roleChatV1Event(_, _, event):
                    store.apply(event)
                    // Требование снимка не оставляем без ответа: живой ответ
                    // не должен замереть недописанным.
                    if !store.recoveryMessageIDs.isEmpty { await recoverSnapshots() }
                case .connected:
                    // Переподключение: сервер не хранит пропущенное, историю
                    // перечитываем явно. Первое подключение идёт сразу за
                    // `.task` и вторую загрузку не повторяет — решение по
                    // признаку подключения, а не по гонке с загрузкой.
                    guard didConnect else {
                        didConnect = true
                        return
                    }
                    await reloadHistory()
                default:
                    break
                }
            }
        }
    }

    @discardableResult
    private func reloadHistory() async -> Bool {
        isLoadingHistory = true
        defer { isLoadingHistory = false }
        do {
            let saved = try await ChatV1HistoryLoading.load(
                chatID: chat.id,
                roleMemberIDs: roleMemberIDs,
                api: api
            )
            store.apply(saved: saved)
            historyFailed = false
            refreshError = nil
            return true
        } catch {
            historyFailed = true
            // Новый факт важнее прежнего: повторно упавшее «Обновить» не
            // должно оставлять старый текст ошибки.
            refreshError = "Лента не обновилась: история не прочиталась. Нажмите «Обновить»."
            return false
        }
    }

    /// Снимки, которых ждёт хранилище. Сеть — дело экрана, разбор — ядра:
    /// здесь только чтение истории и передача результата в хранилище.
    /// Не нашли или не прочитали — хранилище получит факт, а не догадку.
    private func recoverSnapshots() async {
        let ids = store.recoveryMessageIDs.union(unrecoveredMessageIDs)
        for messageID in ids where !recovering.contains(messageID) {
            await recoverSnapshot(messageID)
        }
    }

    private func recoverSnapshot(_ messageID: String) async {
        recovering.insert(messageID)
        defer { recovering.remove(messageID) }
        do {
            if let snapshot = try await ChatV1HistoryLoading.snapshot(
                messageID: messageID,
                chatID: chat.id,
                roleMemberIDs: roleMemberIDs,
                api: api
            ) {
                store.resolveSnapshot(with: snapshot)
            } else {
                store.failSnapshot(for: messageID)
            }
        } catch {
            store.failSnapshot(for: messageID)
        }
    }

    private func send() {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !isSending else { return }
        isSending = true
        sendError = nil
        Task { @MainActor in
            defer { isSending = false }
            do {
                _ = try await api.sendRoleChatMessage(chatID: chat.id, text: text)
            } catch {
                sendError = "Сообщение не ушло. Попробуйте ещё раз."
                return
            }
            draft = ""
            // Сохранённая строка — та же, что придёт в потоке: историю
            // перечитываем, чтобы пузырь не разошёлся с записью сервера.
            // Сбой этого чтения — не «сообщение не ушло»: отправка уже
            // прошла, поэтому у перечитывания своя ошибка.
            if !(await reloadHistory()) {
                refreshError = "Сообщение ушло, но лента не обновилась. Попробуйте ещё раз."
            }
        }
    }
}
