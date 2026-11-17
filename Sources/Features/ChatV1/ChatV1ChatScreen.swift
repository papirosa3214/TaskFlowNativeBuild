import NewChatCore
import PhotosUI
import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// Чат на ядре v1: сохранённая история и живой поток одним списком.
///
/// Экран тонкий: ленту он **читает из базы** одним наблюдением
/// (`ARCHITECTURE-v1.md` §4.1), а сеть только наполняет её — история через
/// `ChatV1HistoryLoading.loadAndSave`, живой ход через `ChatV1LiveStore`.
/// Своей ленты в памяти, склейки двух представлений и `historyIDs` здесь нет:
/// порядок строк задаёт база (сохранённые по `sequence`, черновики в конце).
/// Текста он не разбирает, разметку не собирает и старый формат
/// `chats:live:*` не слушает вовсе — тот остаётся другим экранам.
struct ChatV1ChatScreen: View {
    let chat: RoleChat

    @Environment(RealtimeClient.self) private var realtime
    /// Нужен для двух правил ввода: чья это личная переписка (чужую нельзя
    /// писать) и кого показывать в подсказке «@» — владельца в списке нет.
    @Environment(SessionStore.self) private var session
    @State private var store: ChatV1LiveStore
    @State private var draft = ""
    /// Режим работы — тот же выбор, что у прежнего экрана: ключ хранения
    /// общий (`ChatV1ComposerPolicy.modeStorageKey`).
    @State private var workMode: RoleChatWorkMode
    /// Запись, волна, расшифровка: тот же мост, что у прежнего экрана.
    @State private var voice = RoleChatVoiceController()
    /// Вложения, догруженные и ещё не отправленные.
    @State private var pendingAttachments: [ApiChatAttachment] = []
    @State private var isUploadingAttachment = false
    /// Вложение не догрузилось: своя беда, отдельно от «сообщение не ушло».
    @State private var attachmentError: String?
    @State private var isPhotoPickerPresented = false
    @State private var photoPickerItem: PhotosPickerItem?
    @State private var isFileImporterPresented = false
    @State private var isCameraPresented = false
    @FocusState private var composerFocused: Bool
    /// Строки базы, уже переведённые в сообщения ленты. Источник — наблюдение
    /// базы, а не сеть и не хранилище живого хода.
    @State private var messages: [ChatMessageV1] = []
    @State private var feedTask: Task<Void, Never>?
    /// Сколько строк читает наблюдение базы. Начинается со страницы истории
    /// (`ChatV1FeedWindow.pageSize`) и растёт на прочитанную страницу вверх:
    /// окно меньше страницы выглядело бы потерянной историей.
    @State private var feedWindowLimit = ChatV1FeedWindow.pageSize
    /// `sequence` самой старой сохранённой строки на экране — курсор догрузки
    /// вверх (тот же, что у прежнего экрана).
    @State private var oldestSequence: Int?
    /// Старше того, что показано, в базе ещё есть строки.
    @State private var hasOlderInStore = true
    /// Сервер сказал, что строки старше окна есть. `nil` — сервер такого
    /// признака не отдаёт и прислал чат целиком (`RoleChatMessagesPage.hasMore`).
    @State private var serverHasOlder: Bool?
    /// Первая страница уже ответила: только после этого `serverHasOlder == nil`
    /// значит «сервер прислал чат целиком», а не «ещё не спрашивали».
    @State private var serverAnswerKnown = false
    @State private var isLoadingOlder = false
    /// Своя беда догрузки вверх: страница не разобралась или сервер говорит
    /// «старше есть», а в базе её не видно. Отдельно от `refreshError`, иначе
    /// мелкий сбой подменял бы крупный «история не прочиталась».
    @State private var olderPageError: String?
    /// Курсор, по которому сервер уже отдал страницу, а строк старше не
    /// показалось: повторять тот же запрос бессмысленно. Это НЕ конец истории
    /// — повод для него даёт только `ChatV1FeedWindow.olderEndsHistory`.
    @State private var stalledOlderCursor: Int?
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
    /// Отметки чек-листов ленты: состояние из истории, оптимистичные нажатия
    /// и запросы в пути. Одно место на экран — `ChatV1ChecklistStore`.
    @State private var checklist = ChatV1ChecklistStore()
    private let api = APIClient()

    init(chat: RoleChat) {
        self.chat = chat
        _store = State(initialValue: ChatV1LiveStore(conversationID: chat.id))
        // Режим — из того же ключа, что у прежнего экрана: переключение
        // маршрута на v1 не стирает выбранный режим работы.
        let saved = UserDefaults.standard.string(
            forKey: ChatV1ComposerPolicy.modeStorageKey(createdBy: chat.createdBy, chatID: chat.id))
        _workMode = State(initialValue: ChatV1ComposerPolicy.initialMode(
            savedRawValue: saved,
            hasOwnSettings: chat.hasOwnSettings,
            available: RoleChatWorkMode.available(in: chat)))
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
            watchFeed()
            await reloadHistory()
        }
        .onDisappear {
            if let observer { realtime.removeObserver(observer) }
            observer = nil
            feedTask?.cancel()
            feedTask = nil
            // Уход из чата не должен оставлять недописанный черновик в окне
            // записи: хвост ответа пишется сразу.
            store.flushDrafts()
        }
    }

    // MARK: - Лента

    /// Плашка сбоя снимка — только для сообщения, у которого есть строка в
    /// ленте: иначе она всплывала бы над пустым экраном.
    private var unrecoveredMessageIDs: Set<String> {
        let shown = Set(messages.map(\.messageID))
        return store.snapshotFailures.intersection(shown)
    }

    @ViewBuilder
    private var feed: some View {
        if isLoadingHistory, messages.isEmpty {
            TFLoading(.block)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if historyFailed, messages.isEmpty {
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
                    ForEach(messages, id: \.messageID) { message in
                        ChatV1MessageRow(message: message, checklist: checklistContext(for: message))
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
            // Верх ленты — граница окна: подгружаем страницу старше. Решение
            // — `ChatV1FeedWindow`, чтение — база (курсор `sequence`).
            .onScrollGeometryChange(for: Bool.self) { geometry in
                geometry.contentOffset.y - geometry.contentInsets.top < 40
            } action: { _, atTop in
                guard atTop else { return }
                Task { await loadOlderPage() }
            }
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
            if let attachmentError {
                Text(attachmentError)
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
            // Беда догрузки вверх живёт в своём слоте: она мельче, чем
            // «история не прочиталась», и не должна её подменять.
            if let olderPageError {
                HStack(spacing: TFSpacing.sm) {
                    Text(olderPageError)
                        .tfText(.meta)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    // Совет без кнопки — ложная инструкция: своего обновления
                    // у этой беды нет, лента не тянется вниз.
                    TFButton("Обновить", icon: "arrow.clockwise", variant: .outline) {
                        Task { await reloadHistory() }
                    }
                }
            }
            // Вложения ждут отправки — те же плашки, что у прежнего экрана
            // (`RoleChatRoomScreen.swift:663-677`).
            if !pendingAttachments.isEmpty {
                HStack {
                    ForEach(pendingAttachments) { attachment in
                        Label(attachment.fileName, systemImage: "paperclip")
                            .lineLimit(1)
                        Button { pendingAttachments.removeAll { $0.id == attachment.id } } label: {
                            Image(systemName: "xmark")
                        }
                        .accessibilityLabel("Убрать вложение")
                    }
                }
            }
            if isReadOnlyDirectRoom {
                // Личка двух ролей: владелец читает, пишет — в личной комнате роли.
                Text("Личная переписка ролей — только чтение")
                    .tfText(.action)
                    .foregroundStyle(Color.tfDim)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, TFSpacing.md)
                    .accessibilityIdentifier("chat.readOnlyDirect")
            } else {
                // Панель ввода — тот же вид, что у прежнего экрана: рост поля,
                // отправка по Enter, голос с расшифровкой в черновик, меню
                // вложений и режим работы. Своего поля у v1 нет.
                ChatVoiceComposer(
                    text: $draft,
                    placeholder: "Сообщение",
                    canSendText: canSend,
                    voice: voice,
                    onAttachmentSource: presentAttachmentSource,
                    onSendText: send,
                    // Запись голосом отдельным сообщением не уходит: расшифровка
                    // кладётся в черновик, отправит её владелец текстом.
                    onSendVoice: { _ in false },
                    onDiscardVoice: { _ in },
                    workMode: chat.hasOwnSettings ? $workMode : nil,
                    availableModes: RoleChatWorkMode.available(in: chat),
                    mentionCandidates: mentionCandidates,
                    focus: $composerFocused
                )
            }
        }
        .padding(.horizontal, TFSpacing.screenHorizontal)
        .padding(.vertical, TFSpacing.sm)
        .fileImporter(isPresented: $isFileImporterPresented, allowedContentTypes: [.item]) { result in
            handleFileImport(result)
        }
        .photosPicker(isPresented: $isPhotoPickerPresented, selection: $photoPickerItem, matching: .images)
        .onChange(of: photoPickerItem) { _, item in
            guard let item else { return }
            photoPickerItem = nil
            Task { await uploadPickedPhoto(item) }
        }
        .fullScreenCover(isPresented: $isCameraPresented) {
            CameraCaptureView(
                onCapture: { image in
                    isCameraPresented = false
                    Task { await uploadCameraPhoto(image) }
                },
                onCancel: { isCameraPresented = false }
            )
            .ignoresSafeArea()
        }
        .onChange(of: voice.errorMessage) { _, reason in
            if let reason { attachmentError = reason }
        }
        .onChange(of: workMode) { _, mode in
            UserDefaults.standard.set(
                mode.rawValue,
                forKey: ChatV1ComposerPolicy.modeStorageKey(createdBy: chat.createdBy, chatID: chat.id))
        }
        .onChange(of: chat.members.map(\.id)) { _, _ in
            workMode = ChatV1ComposerPolicy.clampedMode(
                workMode,
                hasOwnSettings: chat.hasOwnSettings,
                available: RoleChatWorkMode.available(in: chat))
        }
    }

    /// Годен ли ввод к отправке: правило экрана — `ChatV1ComposerPolicy`,
    /// второе такое же не пишется.
    private var canSend: Bool {
        ChatV1ComposerPolicy.canSend(
            text: draft,
            attachmentCount: pendingAttachments.count,
            isSending: isSending,
            isUploading: isUploadingAttachment)
    }

    /// Личка двух ролей без владельца — только чтение (как у прежнего экрана).
    private var isReadOnlyDirectRoom: Bool {
        ChatV1ComposerPolicy.isReadOnly(
            roomKind: chat.roomKind,
            memberIDs: chat.members.map(\.id),
            currentUserID: session.currentUser?.id)
    }

    /// «@» предлагает только участников: в чате из двух человек подсказка не
    /// нужна, владельца в списке нет.
    private var mentionCandidates: [RoleChatMember] {
        chat.members.count > 2 ? chat.mentionMembers(excluding: session.currentUser?.id) : []
    }

    // MARK: - Вложения

    private func presentAttachmentSource(_ source: ChatAttachmentSource) {
        switch source {
        case .photo: isPhotoPickerPresented = true
        case .file: isFileImporterPresented = true
        case .camera: isCameraPresented = true
        }
    }

    /// Файл из «Файлов»: грузится прежним путём, своим типом.
    private func handleFileImport(_ result: Result<URL, Error>) {
        guard case .success(let url) = result else { return }
        Task {
            let access = url.startAccessingSecurityScopedResource()
            defer { if access { url.stopAccessingSecurityScopedResource() } }
            isUploadingAttachment = true
            defer { isUploadingAttachment = false }
            do {
                let data = try Data(contentsOf: url)
                let mime = UTType(filenameExtension: url.pathExtension)?.preferredMIMEType
                    ?? "application/octet-stream"
                let attachment = try await api.uploadRoleChatAttachment(
                    fileName: url.lastPathComponent, data: data, mime: mime)
                pendingAttachments.append(attachment)
            } catch { attachmentError = error.localizedDescription }
        }
    }

    /// Фото из галереи: JPEG 0.9 — как у прежнего экрана.
    private func uploadPickedPhoto(_ item: PhotosPickerItem) async {
        isUploadingAttachment = true
        defer { isUploadingAttachment = false }
        do {
            guard let data = try await item.loadTransferable(type: Data.self),
                  let image = UIImage(data: data),
                  let jpeg = image.jpegData(compressionQuality: 0.9) else { return }
            let attachment = try await api.uploadRoleChatAttachment(
                fileName: "photo.jpg", data: jpeg, mime: "image/jpeg")
            pendingAttachments.append(attachment)
        } catch { attachmentError = error.localizedDescription }
    }

    /// Снимок камерой: JPEG 0.9 — как у прежнего экрана.
    private func uploadCameraPhoto(_ image: UIImage) async {
        isUploadingAttachment = true
        defer { isUploadingAttachment = false }
        guard let jpeg = image.jpegData(compressionQuality: 0.9) else { return }
        do {
            let attachment = try await api.uploadRoleChatAttachment(
                fileName: "camera.jpg", data: jpeg, mime: "image/jpeg")
            pendingAttachments.append(attachment)
        } catch { attachmentError = error.localizedDescription }
    }

    // MARK: - Действия

    /// Контекст отметок одного сообщения: семя из истории и прежний вызов
    /// отметки (`APIClient.setRoleChatChecklistItem`) как отправка. Ничего
    /// нового на сервере: тот же ключ виджета, тот же ответ `checklist_state`.
    /// Отметку ставит любой участник чата — отдельного ограничения нет.
    private func checklistContext(for message: ChatMessageV1) -> ChecklistSyncContext? {
        let chatID = message.conversationID.isEmpty ? chat.id : message.conversationID
        let messageID = message.messageID
        guard !chatID.isEmpty, !messageID.isEmpty else { return nil }
        return checklist.context(chatID: chatID, messageID: messageID) { item in
            try await api.setRoleChatChecklistItem(chatID: chatID, messageID: messageID, item: item)
        }
    }

    /// Одно наблюдение базы на всю ленту: сохранённые строки и черновики
    /// приходят вместе, в порядке строк. Своего слияния у экрана нет — иначе
    /// порядок снова решался бы правилами на телефоне.
    ///
    /// Окно наблюдения — страница истории и растёт на прочитанную страницу
    /// вверх (`loadOlderPage`), поэтому история, написанная в базу пачкой 200,
    /// видна целиком, а не последними 30 строками.
    private func watchFeed() {
        feedTask?.cancel()
        let observation = LocalStore.shared.v1FeedUpdates(chatID: chat.id, limit: feedWindowLimit)
        let chatID = chat.id
        let roleMemberIDs = roleMemberIDs
        feedTask = Task { @MainActor in
            do {
                for try await rows in observation {
                    messages = ChatV1Feed.messages(
                        from: rows,
                        chatID: chatID,
                        roleMemberIDs: roleMemberIDs
                    )
                    // Отметки чек-листов приходят в каждой сохранённой строке
                    // (`checklist_state`) — кладём их в общий набор экрана.
                    // Перечитывание при этом не откатывает только что
                    // поставленную отметку: в `ChatV1ChecklistStore` она важнее
                    // истории, пока сервер не подтвердил.
                    for row in rows where !row.isDraft {
                        checklist.applyHistory(
                            messageID: row.id,
                            states: ChatV1HistoryLoading.checklistState(fromStoredPayload: row.payload)
                        )
                    }
                    // Черновики идут в конце, поэтому первая строка без
                    // черновика — самая старая на экране.
                    oldestSequence = rows.first { !$0.isDraft }?.sequence
                }
            } catch {
                // Упавшее наблюдение — не сеть и не история: пустую ленту уже
                // видно, а следующее изменение базы снова разбудит экран.
            }
        }
    }

    /// Страница старше текущего окна. Читается база, а не память: курсор —
    /// `sequence` самой старой показанной строки.
    ///
    /// Когда под курсором в базе пусто, это ещё не конец истории: в базу
    /// кладут только то, что из неё пришло, а первая страница — 200 строк.
    /// Если сервер в ответе на первую страницу сказал `has_more`, старше окна
    /// строки на сервере ЕСТЬ, и страница забирается курсом `before:`.
    /// Признак «сервер говорит, что старше есть» — состояние экрана, не база:
    /// он про полноту сервера, а не про строку базы, и после перезагрузки
    /// приходит заново вместе с первой страницей.
    ///
    /// Пришли строки — окно наблюдения растёт на их число, и они появляются
    /// над видимой частью тем же источником, что и вся лента. Конец истории —
    /// только явное «старше нет» от сервера.
    private func loadOlderPage() async {
        guard ChatV1FeedWindow.shouldRequestOlder(hasOlder: hasOlderInStore, isLoading: isLoadingOlder),
              let cursor = oldestSequence else { return }
        // Этот курсор уже дал пустую страницу: второй раз не просим, но
        // историю не закрываем — её закрывает только слово сервера.
        guard stalledOlderCursor != cursor else { return }
        isLoadingOlder = true
        defer { isLoadingOlder = false }
        // Страница истории читается читателем ленты: он отдаёт строки без
        // разбора прежнего формата. Прежний `messages(beforeSequence:)` здесь
        // тоже работает (правило — `ARCHITECTURE-v1.md` §4.1, поправка 17.11.2026).
        // Сбой чтения базы — не «страница пустая»: не знаем ничего и
        // состояние не трогаем (`olderOutcome(readFailed:)`).
        let local = await olderPage(before: cursor)
        var older = local ?? []
        var readFailed = local == nil
        if !readFailed, older.isEmpty, ChatV1FeedWindow.shouldAskServer(serverHasOlder: serverHasOlder) {
            // Страница пишется в базу тем же путём, что и первая (§4.1), и
            // показывается наблюдением, а не напрямую.
            do {
                let facts = try await ChatV1HistoryLoading.loadOlderAndSave(
                    chatID: chat.id,
                    before: cursor,
                    api: api,
                    store: LocalStore.shared
                )
                // Признак от сервера может прийти пустым (`nil`) — тогда
                // прежнее знание не затираем: `nil` не значит «старше нет».
                serverHasOlder = facts.hasMore ?? serverHasOlder
            } catch {
                // Тело страницы не разобралось — это дефект контракта, а не
                // сеть: оставляем след, иначе он исчезнет бесследно.
                if error is ChatV1OlderPage.PageError {
                    olderPageError = "Страница истории не разобралась. При следующей прокрутке вверх запросим ещё раз."
                }
                // Сеть отвалилась: это НЕ «истории больше нет», следующая
                // прокрутка спросит снова.
                return
            }
            // Тем же курсором: страница легла в базу и она уже старше него.
            let reread = await olderPage(before: cursor)
            older = reread ?? []
            readFailed = reread == nil
        }
        switch ChatV1FeedWindow.olderOutcome(
            readFailed: readFailed,
            locallyEmpty: older.isEmpty,
            serverAnswerKnown: serverAnswerKnown,
            serverHasOlder: serverHasOlder
        ) {
        case .unknown:
            return
        case .ended:
            olderPageError = nil
            hasOlderInStore = false
        case .stalled:
            // Достижимо, когда сервер строки прислал, а в базе их не видно:
            // молча вешать курсор нельзя, иначе догрузка тихо умрёт.
            stalledOlderCursor = cursor
            olderPageError = "Сервер отдал страницу старше, но в базе её не видно. Обновите ленту кнопкой."
        case .extend:
            stalledOlderCursor = nil
            olderPageError = nil
            feedWindowLimit = ChatV1FeedWindow.grown(window: feedWindowLimit, by: older.count)
            watchFeed()
        }
    }

    /// Страница базы старше курсора читателем ленты. `nil` — прочитать не
    /// удалось: это не «страница пустая», и выводить из этого конец истории
    /// нельзя (границу решает `ChatV1FeedWindow.olderOutcome`).
    private func olderPage(before cursor: Int) async -> [LocalStore.FeedRow]? {
        do {
            return try await LocalStore.shared.v1OlderMessages(
                chatID: chat.id,
                beforeSequence: cursor,
                limit: ChatV1FeedWindow.pageSize
            )
        } catch {
            return nil
        }
    }

    /// Подписка на поток. Старые `chats:live:*` не разбираются: у нового
    /// контракта свой конверт, а совместимость форматов владельцем отменена.
    private func subscribe() {
        guard observer == nil else { return }
        observer = realtime.addChatObserver(chatID: chat.id, includeGlobal: true) { event in
            Task { @MainActor in
                switch event {
                case let .roleChatV1Event(_, _, event):
                    // Событие уходит в хранилище и в базу; экран увидит текст
                    // из наблюдения базы, а не из памяти.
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
            // Страница истории пишется в базу, а не отдаётся ленте напрямую:
            // у ленты один источник (§4.1).
            let hasMore = try await ChatV1HistoryLoading.loadAndSave(
                chatID: chat.id,
                api: api,
                store: LocalStore.shared
            )
            // Признак «старше окна ещё есть» приходит с первой страницей:
            // длинный чат догружается курсом `before:`, а не считается
            // закончившимся на 200 строках.
            serverHasOlder = hasMore
            serverAnswerKnown = true
            hasOlderInStore = true
            stalledOlderCursor = nil
            olderPageError = nil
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
    /// здесь только чтение сохранённой строки и запись её в базу.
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
            if let row = try await ChatV1HistoryLoading.savedRow(
                messageID: messageID,
                chatID: chat.id,
                api: api
            ) {
                // Восстановленная строка обязана попасть в базу: иначе
                // перезапуск вернул бы обрывок черновика.
                try store.commitSaved(row, messageID: messageID)
            } else {
                // Сообщения нет в истории: строка не появится никогда,
                // поэтому это отказ, а не ожидание.
                store.failSnapshot(for: messageID)
            }
        } catch {
            store.failSnapshot(for: messageID)
        }
    }

    private func send() {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard ChatV1ComposerPolicy.canSend(
            text: text,
            attachmentCount: pendingAttachments.count,
            isSending: isSending,
            isUploading: isUploadingAttachment), !isSending else { return }
        let attachmentIDs = pendingAttachments.map(\.id)
        isSending = true
        sendError = nil
        attachmentError = nil
        Task { @MainActor in
            defer { isSending = false }
            do {
                // Прежний вызов прежнего экрана: режим работы и вложения уходят
                // тем же телом, что у `RoleChatRoomScreen.send()`.
                _ = try await api.sendRoleChatMessage(
                    chatID: chat.id,
                    text: text,
                    attachmentIDs: attachmentIDs,
                    mode: workMode,
                    executionMode: chat.composerExecutionMode)
            } catch {
                sendError = "Сообщение не ушло. Попробуйте ещё раз."
                // Черновик и вложения остаются: без них повторять нечего.
                return
            }
            draft = ""
            pendingAttachments = []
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
