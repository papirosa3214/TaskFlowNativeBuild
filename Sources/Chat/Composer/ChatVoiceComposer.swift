import SwiftUI
import UIKit

/// Append recognized speech to the current draft without replacing mentions or manual edits.
enum ChatDictationDraft {
    static func appending(_ transcript: String, to draft: String) -> String {
        let words = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !words.isEmpty else { return draft }
        guard !draft.isEmpty else { return words }
        return draft + (draft.last?.isWhitespace == true ? "" : " ") + words
    }
}

/// Три пункта меню «+» (владелец 26.09.2026): фото из галереи, файл,
/// снимок камерой прямо на месте. «Из базы знаний» и отдельная пилюля для
/// квик-реплаев в том же разговоре обсуждались и отклонены владельцем.
enum ChatAttachmentSource {
    case photo, file, camera
}


/// Голосовой композер: панель ввода чата.
struct ChatVoiceComposer: View {
    @Binding var text: String
    let placeholder: String
    /// Вид поля в сессиях владельца (12.11.2026): плюс вместо трёх полосок,
    /// белые значки микрофона и отправки, подсказка печатается и стирается.
    var sessionLook = false
    /// Новый вид композера Chat V1 (план 03.12.2026): «+» с кольцом замера,
    /// удержание «+» открывает шторку контекста, а микрофон получает выбор
    /// между диктовкой и живым звонком. nil — прежний вид без изменений.
    let canSendText: Bool
    @Bindable var voice: RoleChatVoiceController
    let onAttachmentSource: (ChatAttachmentSource) -> Void
    let onSendText: () -> Void
    let onSendVoice: (VoiceMessage) async -> Bool
    let onDiscardVoice: (VoiceMessage) -> Void
    var workMode: Binding<RoleChatWorkMode>? = nil
    var availableModes: [RoleChatWorkMode] = [.work, .plan]
    /// Пилюля модели рядом с режимом; nil или пустой список — не рисуется.
    var modelChoice: ChatModelChoice? = nil
    /// Рабочая папка личного чата с одной ролью; nil — чипа нет.
    var workspaceChoice: ChatWorkspaceChoice? = nil
    /// Устаревший слот: раньше у Помощника тут был отдельный ярлык «Сессия».
    /// Теперь у всех одна схема (мозг / папка), сессия — левая круглая кнопка.
    var sessionControls: AnyView? = nil
    /// Открыть окно сессии. В личном чате с одной ролью — всегда; иначе nil,
    /// и левая кнопка остаётся меню вложений.
    var onOpenSession: (() -> Void)? = nil
    var v1Controls: ChatComposerV1Controls? = nil
    /// «База знаний»: заготовки промптов и навыки (владелец 04.12.2026).
    var onOpenPromptLibrary: (() -> Void)? = nil
    /// Доступное место над клавиатурой, за вычетом остальных строк композера.
    var availableHeight: CGFloat? = nil
    /// Вложения и режим работы — в панель сессии (владелец 29.10.2026: «в
    /// полосках то, что там есть, просто добавь в эту страничку»).
    var sessionAttachments: ((ChatAttachmentSource) -> Void)? = nil
    var sessionWorkMode: Binding<RoleChatWorkMode>? = nil
    var sessionAvailableWorkModes: [RoleChatWorkMode] = [.work]
    var onShowCommands: (() -> Void)? = nil
    /// Кольца контекста — в ряду ярлычков слева.
    var contextControls: AnyView? = nil
    /// Роли, которым можно написать в этом чате — для кнопки-собачки.
    /// Владелец 11.10.2026: «чтобы я мог точечно писать, сразу же выбрать,
    /// кому я хочу написать из агентов… ее все время от руки писать не охоту».
    /// Пусто — кнопка не рисуется (например, в 1:1-чате или в другом
    /// композере, который список не передаёт).
    var mentionCandidates: [RoleChatMember] = []
    /// Список ролей для кнопки «@» в единой панели чата.
    private var showsMentionButton: Bool {
        !mentionCandidates.isEmpty
    }
    var isResponding = false
    var isStopping = false
    var onStop: (() -> Void)? = nil
    var focus: FocusState<Bool>.Binding? = nil
    var sessionPopoverPresented: Binding<Bool>? = nil
    var sessionPopoverContent: (() -> AnyView)? = nil
    var onSessionPopoverDismiss: (() -> Void)? = nil

    @State private var player = VoicePlayer()
    @State private var isRecording = false
    /// Диктовка нового композера: `DictationEngine` даёт частичный текст, из
    /// которого в поле печатаются слова, пока идёт речь.
    @State private var glyphPhase: MoundPhase = .idle
    @State private var glyphBaseText = ""
    @State private var glyphInserted: [String] = []
    @State private var glyphWords: [MoundWord] = []
    /// Все слова текущего дубля: по ним считается, что уже легло в поле.
    @State private var glyphAllWords: [MoundWord] = []
    /// Сколько слов уже напечатано в поле (остальные ещё летят).
    @State private var glyphLandedCount = 0
    @State private var glyphLandingTask: Task<Void, Never>?
    @State private var glyphFinishTask: Task<Void, Never>?
    @State private var glyphStartTask: Task<Void, Never>?
    @State private var glyphAvailableWidth: CGFloat = 1
    @State private var glyphLaidOutText = ""
    @State private var glyphLaidOutWidth: CGFloat = 0
    @State private var glyphLayoutWords: [String] = []
    @State private var glyphLayoutFrames: [CGRect] = []
    @State private var glyphBaseWordCount = 0
    @State private var glyphScrollOffset: CGFloat = 0
    @State private var glyphScrollMetrics = GlyphScrollMetrics()
    @State private var glyphScrollFollow = GlyphScrollFollowState()
    /// Буфер между ASR и экраном: сырое приходит рывками, наружу — ровно.
    @State private var glyphPacer = DictationWordPacer()
    @State private var glyphNextID = 0
    @State private var glyphTakeStart: Date?
    @State private var glyphPhaseStart: Date?
    /// Почему диктовка не пошла: показываем в карточке, а не молчим.
    @State private var glyphError: String?
    @State private var glyphReachedDurationLimit = false
    /// Поколение причины: старая отложенная уборка не гасит новую причину.
    @State private var glyphErrorToken = 0
    @State private var isAttachmentDialogPresented = false
    @State private var preview: VoiceMessage?
    @FocusState private var isTextFieldFocused: Bool
    private var textFieldFocus: FocusState<Bool>.Binding { focus ?? $isTextFieldFocused }
    @Namespace private var composerNamespace
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Вид панели ввода: два варианта, переключаются в настройках
    /// (владелец 29.10.2026 — «свою панель ввода предложить, а мою туда
    /// закинуть, чтобы можно было переключать, если что»).
    @AppStorage(ChatComposerStyle.storageKey) private var composerStyleRaw = ChatComposerStyle.defaultStyle.rawValue
    private var composerStyle: ChatComposerStyle { ChatComposerStyle.resolve(composerStyleRaw) }

    var body: some View {
        ZStack {
            promptComposer
                .allowsHitTesting(!isRecording && preview == nil)
                .accessibilityHidden(isRecording || preview != nil)
            if isRecording { promptRecordingComposer }
            if let preview { promptPreviewComposer(preview) }
        }
        .contentShape(Rectangle())
        // Тап по «+» в Chat V1: фото, файл, камера — те же три источника, что
        // в меню прежнего композера (план 03.12.2026).
        // «+» и вложения открывают нижнее окошко-меню, как троеточие треда
        // (владелец 12.12.2026): без центрированного диалога и без стрелки.
        .tfPromptSheet(isPresented: $isAttachmentDialogPresented, title: "Вложение", showsCloseButton: false) {
            [
                TFPromptSheetRow("Фото", icon: "image") { onAttachmentSource(.photo) },
                TFPromptSheetRow("Файл", icon: "file") { onAttachmentSource(.file) },
                TFPromptSheetRow("Камера", icon: "camera") { onAttachmentSource(.camera) },
            ]
        }
        // Карточка с холмом живёт только на время диктовки: если движок
        // остановился сам (прервали запись, выключили диктовку), причина
        // видна словами, а напечатанное остаётся в поле.
        .onChange(of: dictationState) { _, state in
            syncGlyphDictation(state)
        }
        .onChange(of: DictationEngine.shared.recordingTimeLimitReached) { _, reached in
            handleGlyphTimeLimit(reached)
        }
        .onAppear { startGlyphPreviewIfRequested() }
        .onDisappear {
            glyphStartTask?.cancel()
            glyphLandingTask?.cancel()
            glyphFinishTask?.cancel()
            if glyphPhase != .idle {
                text = ChatDictationDraft.appending(glyphInserted.joined(separator: " "), to: glyphBaseText)
                DictationEngine.shared.cancelRecording()
                endGlyphTake()
            }
            voice.cancel()
            player.stop()
        }
    }

    private var promptAttachmentMenu: some View {
        attachmentMenu(circle: false)
    }

    /// Меню действий чата. `circle` — круглая подложка: так кнопка выглядит
    /// в новой раскладке, где она стоит вне капсулы поля.
    private func attachmentMenu(circle: Bool) -> some View {
        Menu {
            Section("Вложения") {
                Button { onAttachmentSource(.photo) } label: { Label("Фото", systemImage: "photo.on.rectangle") }
                Button { onAttachmentSource(.file) } label: { Label("Файл", systemImage: "doc") }
                Button { onAttachmentSource(.camera) } label: { Label("Камера", systemImage: "camera") }
            }
            if let workMode {
                Section("Режим") {
                    Picker("Режим работы", selection: workMode) {
                        ForEach(availableModes, id: \.self) { mode in
                            Label(mode.title, systemImage: mode.symbol).tag(mode)
                        }
                    }
                }
            }
            if let onShowCommands {
                Button("Навыки и инструменты", systemImage: "slash", action: onShowCommands)
            }
        } label: {
            if circle {
                Image(systemName: sessionLook ? "plus" : "slider.horizontal.3")
                    .tfTypeFont(size: 19, weight: .regular)
                    // В сессиях плюс белый, как микрофон (владелец 12.11.2026).
                    .foregroundStyle(sessionLook ? Color.white : Color.secondary)
                    // Тот же размер, что у правого кружка компактной панели:
                    // были 40 против 50, кружки разной высоты (владелец 12.11.2026).
                    .frame(width: Self.compactKnobSize, height: Self.compactKnobSize)
                    .voiceCircleSurface()
            } else {
                promptIcon(sessionLook ? "plus" : "slider.horizontal.3")
                    .foregroundStyle(sessionLook ? Color.white : Color.secondary)
            }
        }
        .accessibilityLabel("Действия чата" + (workMode.map { ": " + $0.wrappedValue.title } ?? ""))
        .accessibilityIdentifier("chat.actions")
        .hintAnchor(HintAnchorID.chatComposerActions)
    }

    /// Панель ввода: **одно** поле, меняется только его окружение.
    ///
    /// Раньше компактная и полная панели были двумя разными вью с двумя
    /// разными `TextField`: при развороте поле уничтожалось, каретка
    /// пропадала, и в чат нельзя было написать (владелец 30.10.2026).
    /// Динамика окна осталась прежней: пока ввода нет — капсула в одну
    /// строку, начали вводить — разворачивается ряд действий.
    /// Прежние стили ввода; glyph использует отдельную единую панель
    /// по уточнению владельца 03.12.2026.
    private var promptPanel: some View { standardPanel }

    private var standardPanel: some View {
        let compact = composerLayout == .compact
        return VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                // В виде «холм» левая кнопка не нужна: действия уже в меню
                // сверху (владелец 03.12.2026: «убери крестик с кольцом в круге
                // слева, всё должно быть в меню вверху»).
                if compact, composerStyle != .glyph { compactLeadingButton }
                promptField(compact: compact)
                // В покое справа микрофон, но как только есть что отправить
                // или роль отвечает — там же отправка и остановка: в
                // компактной панели их раньше не было вовсе (ревью панели
                // ввода п.A1).
                if compact {
                    // «Стоп» — в пилюле над полем ввода; здесь, пока роль
                    // работает, остаются микрофон и отправка (владелец 11.11.2026).
                    if canSendText {
                        sendButton(knob: Self.compactKnobSize)
                    } else {
                        compactMicButton
                    }
                }
            }
            if !compact { promptActionRow }
        }
        .padding(compact ? 0 : 8)
        .background {
            if !compact {
                Color.clear.voiceRoundedSurface(cornerRadius: 24)
            }
        }
        .opacity(isRecording || preview != nil ? 0 : 1)
        .matchedGeometryEffect(id: "voiceComposerPill", in: composerNamespace)
        .padding(.horizontal)
    }

    /// Само поле. Одно и то же в обоих видах панели — поэтому каретка не
    /// теряется при развороте.
    private func promptField(compact: Bool) -> some View {
        HStack(spacing: 4) {
            TextField(sessionLook ? "" : placeholder, text: $text, axis: .vertical)
                .lineLimit(compact ? 1...4 : 2...5)
                .overlay(alignment: .topLeading) {
                    if sessionLook, text.isEmpty, !isRecording, preview == nil {
                        ChatTypingPlaceholder(phrases: [placeholder, "Что сделать сегодня?", "Найди задачу…", "Спроси что угодно…"])
                            .allowsHitTesting(false)
                            .accessibilityHidden(true)
                    }
                }
                .accessibilityLabel(placeholder)
                .textInputAutocapitalization(.sentences)
                .focused(textFieldFocus)
                .onSubmit { if !(isRecording || preview != nil) { onSubmitText() } }
                .foregroundStyle(isRecording || preview != nil ? Color.clear : Color.primary)
                .accessibilityIdentifier("chat.message")
                .padding(.horizontal, compact ? 0 : 10)
                .padding(.top, compact ? 0 : 10)
            // В полной панели «@» стоит в ряду действий под полем, а не рядом
            // с полем — иначе кнопка дублировалась.
            if compact, showsMentionButton { mentionButton }
        }
        .padding(.leading, compact ? 14 : 0)
        .padding(.trailing, compact ? 4 : 0)
        .padding(.vertical, compact ? 2 : 0)
        .frame(minHeight: compact ? Self.compactKnobSize : nil)
        .background {
            if compact {
                Color.clear.voiceRoundedSurface(cornerRadius: Self.compactKnobSize / 2)
            }
        }
        .foregroundStyle(Color.secondary)
    }

    /// Ряд действий под полем — в полной панели.
    private var promptActionRow: some View {
        HStack(spacing: 0) {
            if v1Controls != nil {
                compactLeadingButton
            } else if let onOpenSession {
                // Модель, папка, вложения и режимы — в окне сессии.
                // Здесь только три полоски (владелец 03.11.2026).
                Button(action: onOpenSession) {
                    promptIcon("slider.horizontal.3")
                }
                .buttonStyle(.plain)
                .modifier(sessionPopover)
                .accessibilityLabel("Сессия")
                .accessibilityIdentifier("chat.session")
                .hintAnchor(HintAnchorID.chatSession)
            } else {
                promptAttachmentMenu
                if let sessionControls {
                    sessionControls
                } else {
                    if let modelChoice, modelChoice.isAvailable {
                        ChatModelMenu(choice: modelChoice) {
                            HStack(spacing: 4) {
                                Image("ModelBrain")
                                    .renderingMode(.template)
                                    .resizable()
                                    .scaledToFit()
                                    .frame(width: 20, height: 20)
                            }
                            .frame(minWidth: 40, minHeight: 40)
                            .contentShape(Rectangle())
                        }
                    }
                    if let workspaceChoice, workspaceChoice.isAvailable {
                        ChatWorkspaceMenu(choice: workspaceChoice) {
                            HStack(spacing: 4) {
                                Image(systemName: "folder")
                                    .tfTypeFont(size: 20, weight: .regular)
                                    .frame(width: 20, height: 20)
                            }
                            .frame(minWidth: 40, minHeight: 40)
                            .contentShape(Rectangle())
                        }
                        .padding(.leading, 4)
                    }
                    if let contextControls { contextControls }
                }
            }
            if showsMentionButton { mentionButton }
            Spacer(minLength: 8)
            micButton
            sendButton()
        }
        .foregroundStyle(Color.secondary)
    }

    /// Левая кнопка в новой панели: открывает окно сессии, если оно есть в
    /// этом чате (владелец 29.10.2026). Иначе — прежнее меню действий.
    @ViewBuilder private var compactLeadingButton: some View {
        if let v1Controls {
            // Chat V1: «+» с кольцом серверного замера. Тап — вложения,
            // удержание — шторка контекста.
            ChatComposerPlusKnob(
                fraction: v1Controls.fraction,
                onTap: { isAttachmentDialogPresented = true },
                onHold: v1Controls.onOpenContext
            )
            .hintAnchor(HintAnchorID.chatComposerActions)
            .hintAnchor(HintAnchorID.chatContextWindow)
        } else if let onOpenSession {
            Button(action: onOpenSession) {
                Image(systemName: "slider.horizontal.3")
                    .tfTypeFont(size: 19, weight: .regular)
                    .foregroundStyle(Color.secondary)
                    .frame(width: Self.compactKnobSize, height: Self.compactKnobSize)
                    .voiceCircleSurface()
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .modifier(sessionPopover)
            .accessibilityLabel("Сессия")
            .accessibilityIdentifier("chat.session")
            .hintAnchor(HintAnchorID.chatSession)
        } else {
            attachmentMenu(circle: true)
        }
    }

    private var sessionPopover: ChatSessionPopover {
        ChatSessionPopover(isPresented: sessionPopoverPresented ?? .constant(false),
                           panel: sessionPopoverContent, onDismiss: onSessionPopoverDismiss)
    }

    /// Высота круглых кнопок новой панели — по высоте самой панели ввода
    /// (владелец 29.10.2026: «почему он, и правый шарик, они меньше, чем
    /// высота панели ввода. Надо, чтобы одинаковые были по высоте»).
    /// Поле ввода и круглые кнопки рядом — 50, выше пилюли (44) (владелец 11.11.2026).
    private static let compactKnobSize: CGFloat = 50

    /// Микрофон отдельной круглой кнопкой справа — на месте отправки, пока
    /// текста нет. Нажатие не ставит каретку: клавиатура не поднимается
    /// (владелец 29.10.2026).
    @ViewBuilder private var compactMicButton: some View {
        if let v1Controls {
            // Chat V1: тап — прежняя диктовка, удержание (только в личном чате
            // Помощника и при скрытой клавиатуре) — выбор звонка протяжкой.
            ChatComposerMicKnob(
                callAvailable: v1Controls.onCall != nil,
                keyboardVisible: v1Controls.keyboardVisible || textFieldFocus.wrappedValue,
                onDictation: dictationAction,
                onCall: v1Controls.onCall
            )
            .hintAnchor(HintAnchorID.chatDictation)
        } else {
            Button(action: dictationAction) {
                Image(systemName: "mic")
                    .tfTypeFont(size: 19, weight: .regular)
                    .foregroundStyle(sessionLook ? Color.white : Color.secondary)
                    .frame(width: Self.compactKnobSize, height: Self.compactKnobSize)
                    .voiceCircleSurface()
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Начать диктовку")
            .accessibilityIdentifier("chat.voice")
            .hintAnchor(HintAnchorID.chatDictation)
        }
    }

    /// Вид панели ввода в покое: однострочная, пока пользователь не начал
    /// ввод; дальше — привычная панель целиком (владелец 29.10.2026).
    ///
    /// Разворачивается панель по двум признакам: поле в фокусе или в
    /// черновике есть текст. Когда клавиатуру сворачивают и текста нет, панель
    /// сжимается обратно (владелец 29.10.2026: «когда я сворачиваю опять
    /// клавиатуру, он опять в маленький не превращается»).
    private var composerLayout: ChatComposerLayout {
        ChatComposerLayoutPolicy.layout(style: composerStyle,
                                        isFocused: textFieldFocus.wrappedValue,
                                        hasText: !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
    }
    /// Отправка по кнопке «вверх» на клавиатуре.
    private func onSubmitText() {
        guard !isRecording, preview == nil else { return }
        onSendText()
    }

    /// Кнопка диктовки — в обоих вариантах одна и та же.
    private var micButton: some View {
        Button(action: dictationAction) {
            promptIcon("mic")
                .foregroundStyle(sessionLook ? Color.white : Color.secondary)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Начать диктовку")
        .accessibilityIdentifier("chat.voice")
        .hintAnchor(HintAnchorID.chatDictation)
    }

    /// Отправка — в обоих вариантах одна и та же.
    ///
    /// `knob` — высота круглой кнопки новой панели: там она одного роста с
    /// капсулой поля и круглым микрофоном (владелец 29.10.2026).
    @ViewBuilder private func sendButton(knob: CGFloat = 40, iconSize: CGFloat = 17,
                                         iconWeight: Font.Weight = .semibold, hitSize: CGFloat? = nil) -> some View {
        // Квадрат «Стоп» здесь не показывается: остановка — в пилюле над
        // полем ввода (владелец 11.11.2026).
        Button(action: onSendText) {
            Image(systemName: "arrow.up")
                .tfTypeFont(size: iconSize, weight: iconWeight)
                .foregroundStyle((sessionLook ? Color.white : Color.primary).opacity(canSendText ? 1 : (sessionLook ? 0.45 : 0.25)))
                .frame(width: knob, height: knob)
                .voiceCircleSurface()
                .frame(width: hitSize ?? knob, height: hitSize ?? knob)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!canSendText)
        .accessibilityLabel("Отправить")
        .accessibilityIdentifier("chat.send")
    }

    @ViewBuilder private var promptComposer: some View {
        if composerStyle == .glyph { glyphCard } else { promptPanel }
    }

    // MARK: - Единая панель glyph: ширину предлагает контейнер, Canvas её не задаёт.

    private var glyphLayoutText: String {
        guard glyphPhase != .idle else { return text }
        return ChatDictationDraft.appending(glyphAllWords.map(\.text).joined(separator: " "), to: glyphBaseText)
    }

    private var glyphTextHeight: CGFloat {
        max(GlyphComposerGeometry.minimumTextHeight, (glyphLayoutFrames.last?.maxY ?? 0) + 12)
    }

    private func refreshGlyphLayout() {
        guard glyphPhase != .idle else { return }
        let value = glyphLayoutText
        let width = max(1, glyphAvailableWidth)
        guard value != glyphLaidOutText || width != glyphLaidOutWidth else { return }
        let words = DictationWordReveal.words(in: value)
        let frames = GlyphWordLayout.frames(for: words, width: width)
        glyphLaidOutText = value
        glyphLaidOutWidth = width
        glyphLayoutWords = words
        glyphLayoutFrames = frames
        glyphBaseWordCount = DictationWordReveal.words(in: glyphBaseText).count
    }

    private var glyphMaximumTextHeight: CGFloat {
        GlyphComposerGeometry.maximumTextHeight(availableHeight: availableHeight)
    }

    private var glyphViewportHeight: CGFloat {
        GlyphComposerGeometry.textHeight(for: glyphTextHeight, availableHeight: availableHeight)
    }

    private var glyphCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            if glyphPhase == .idle {
                TextField(placeholder, text: $text, axis: .vertical)
                    .lineLimit(1...max(1, Int((glyphMaximumTextHeight - 24) / GlyphWordLayout.lineHeight)))
                    .tfTypeFont(size: GlyphWordLayout.fontSize, weight: .regular)
                    .focused(textFieldFocus)
                    .onSubmit { onSubmitText() }
                    .textInputAutocapitalization(.sentences)
                    .padding(.horizontal, 16).padding(.top, 8)
                    .frame(minHeight: GlyphComposerGeometry.minimumTextHeight, maxHeight: glyphMaximumTextHeight, alignment: .topLeading)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityLabel(placeholder)
                    .accessibilityIdentifier("chat.message")
            } else {
                glyphDictationViewport
            }
            if let glyphStatusText {
                Text(glyphStatusText).tfText(.meta).foregroundStyle(Color.tfSub)
                    .padding(.horizontal, 16)
            }
            glyphToolbar
        }
        .frame(minWidth: 0, maxWidth: .infinity)
        .background {
            ZStack {
                Color.clear.voiceRoundedSurface(cornerRadius: 22)
                if glyphPhase != .idle {
                    GeometryReader { geometry in
                        GlyphMoundCanvas(words: glyphWords, phase: glyphPhase,
                            wordFrames: glyphLayoutFrames, scrollOffset: glyphScrollOffset,
                            textViewport: CGRect(x: 0, y: 0, width: geometry.size.width, height: glyphViewportHeight),
                            moundFrame: GlyphComposerGeometry.footerFrames(in: geometry.size).mound,
                            baseWordCount: glyphBaseWordCount,
                            takeStart: glyphTakeStart, phaseStart: glyphPhaseStart)
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 22))
                    .allowsHitTesting(false)
                }
            }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width in
            glyphAvailableWidth = max(1, width)
            refreshGlyphLayout()
        }
        .padding(.horizontal)
        .onChange(of: glyphPhase == .idle) { _, idle in
            if idle {
                glyphLaidOutText = ""
                glyphLaidOutWidth = 0
                glyphLayoutWords = []
                glyphLayoutFrames = []
                glyphBaseWordCount = 0
            } else { refreshGlyphLayout() }
        }
        .onChange(of: glyphPartial) { _, value in applyGlyphPartial(value) }
    }

    private var glyphStatusText: String? {
        if let glyphError { return glyphError }
        return glyphPhase == .idle && glyphReachedDurationLimit
            ? "Лимит записи. Нажми микрофон, чтобы продолжить черновик."
            : nil
    }

    private var glyphDictationViewport: some View {
        Color.clear
            .frame(height: glyphViewportHeight)
            .overlay {
                GeometryReader { geometry in
                    ScrollViewReader { proxy in
                        ScrollView {
                            VStack(spacing: 0) {
                                GlyphWordsView(text: glyphLaidOutText, words: glyphLayoutWords,
                                               frames: glyphLayoutFrames, width: geometry.size.width,
                                               flights: glyphAllWords, baseWordCount: glyphBaseWordCount)
                                    .equatable()
                                    .frame(height: glyphTextHeight, alignment: .topLeading)
                                Color.clear.frame(height: 1).id("glyph-bottom")
                            }
                        }
                        .defaultScrollAnchor(.bottom, for: .initialOffset)
                        .scrollBounceBehavior(.basedOnSize)
                        .onScrollGeometryChange(for: GlyphScrollMetrics.self) { geometry in
                            GlyphScrollMetrics(
                                offset: geometry.contentOffset.y + geometry.contentInsets.top,
                                contentHeight: geometry.contentSize.height + geometry.contentInsets.top + geometry.contentInsets.bottom,
                                containerHeight: geometry.containerSize.height)
                        } action: { old, current in
                            glyphScrollMetrics = current
                            glyphScrollOffset = max(0, current.offset)
                            glyphScrollFollow.updateDistanceToBottom(current.distanceToBottom)
                            if current.needsBottomAlignment(comparedTo: old), glyphScrollFollow.shouldFollow {
                                proxy.scrollTo("glyph-bottom", anchor: .bottom)
                            }
                        }
                        .onScrollPhaseChange { _, phase in
                            switch phase {
                            case .tracking, .interacting, .decelerating:
                                glyphScrollFollow.beginInteraction()
                            case .idle:
                                glyphScrollFollow.endInteraction(distanceToBottom: glyphScrollMetrics.distanceToBottom)
                            case .animating:
                                break
                            @unknown default:
                                break
                            }
                        }
                    }
                }
            }
            .clipped()
    }

    private var glyphToolbar: some View {
        HStack(spacing: 4) {
            if glyphPhase != .idle {
                Spacer(minLength: 0)
                glyphStopButton
            } else {
                Button { isAttachmentDialogPresented = true } label: {
                    TFActionIcon(name: "plus", size: 20).frame(width: 44, height: 44)
                }
                .buttonStyle(.plain).accessibilityLabel("Вложения")
                .accessibilityIdentifier("chat.attachments")
                .hintAnchor(HintAnchorID.chatComposerActions)
                if let onOpenPromptLibrary {
                    Button(action: onOpenPromptLibrary) {
                        TFActionIcon(name: "book-open", size: 20).frame(width: 44, height: 44)
                    }
                    .buttonStyle(.plain).accessibilityLabel("База знаний")
                    .accessibilityIdentifier("chat.promptLibrary")
                }
                if let v1Controls {
                    Button(action: v1Controls.onOpenContext) {
                        ChatComposerContextDisc(fraction: v1Controls.fraction)
                            .frame(width: 20, height: 20).frame(width: 44, height: 44)
                    }
                    .buttonStyle(.plain).accessibilityLabel("Контекст")
                    .accessibilityValue(v1Controls.context?.summary ?? "Нет замера")
                    .accessibilityIdentifier("chat.context-window")
                    .hintAnchor(HintAnchorID.chatContextWindow)
                }
                // Тип работы — сразу за спидометром, как было изначально:
                // строка лимитов уходила вперёд и значок «уезжал» вправо
                // (владелец 06.12.2026).
                if let workMode {
                    glyphModeMenu(workMode)
                }
                if workMode == nil {
                    Spacer(minLength: 12)
                }
                if let v1Controls {
                    ChatComposerMicKnob(size: 44, flat: true,
                        callAvailable: v1Controls.onCall != nil,
                        keyboardVisible: v1Controls.keyboardVisible,
                        onDictation: startGlyphDictation, onCall: v1Controls.onCall)
                        .hintAnchor(HintAnchorID.chatDictation)
                } else { glyphMicButton }
                if GlyphComposerGeometry.showsSend(isFocused: textFieldFocus.wrappedValue,
                                                   hasDraft: !text.isEmpty || canSendText) {
                    sendButton(knob: 28, iconSize: 16, iconWeight: .regular, hitSize: 44)
                }
            }
        }
        .foregroundStyle(Color.tfText)
        .frame(height: GlyphComposerGeometry.footerHeight - GlyphComposerGeometry.footerBottomInset, alignment: .bottom)
        .padding(.horizontal, GlyphComposerGeometry.horizontalInset)
        .padding(.bottom, GlyphComposerGeometry.footerBottomInset)
    }

    private func glyphModeMenu(_ selection: Binding<RoleChatWorkMode>) -> some View {
        Menu {
            Picker("Режим работы", selection: selection) {
                ForEach(availableModes, id: \.self) { mode in
                    Label { Text(mode.composerTitle) } icon: { TFActionIcon(name: mode.actionIcon) }
                        .tag(mode)
                }
            }
        } label: {
            HStack(spacing: 0) {
                TFActionIcon(name: selection.wrappedValue.actionIcon, size: 20)
                    .frame(width: 44, height: 44)
                HStack(spacing: 5) {
                    Text(selection.wrappedValue.composerTitle).tfText(.action).lineLimit(1)
                    TFActionIcon(name: "chevron-down", size: 12)
                }
            }
            .frame(minHeight: 44)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .accessibilityLabel("Режим работы")
        .accessibilityValue(selection.wrappedValue.title)
        .accessibilityIdentifier("chat.session.workMode")
        .hintAnchor(HintAnchorID.chatWorkMode)
    }

    private var glyphStopButton: some View {
        Button(action: toggleGlyphDictation) {
            Image(systemName: "stop.fill")
                .tfTypeFont(size: 11, weight: .regular)
                .frame(width: 28, height: 28)
                .voiceCircleSurface()
                .frame(width: GlyphComposerGeometry.controlSize, height: GlyphComposerGeometry.controlSize)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(glyphPhase == .listening ? "Остановить диктовку" : "Вернуться к черновику")
        .accessibilityIdentifier("chat.dictation.stop")
    }

    /// Микрофон панели: в этом виде — диктовка, в остальных — голосовое.
    private var dictationAction: () -> Void {
        composerStyle == .glyph ? startGlyphDictation : startVoiceRecording
    }

    private var glyphPartial: String { DictationEngine.shared.partialText }

    /// Отладка раскладки: `TASKFLOW_GLYPH_PREVIEW=1 simctl launch` показывает
    /// карточку без микрофона — чтобы проверять вид в симуляторе, а не гадать.
    private func startGlyphPreviewIfRequested() {
        #if DEBUG
        guard ProcessInfo.processInfo.environment["TASKFLOW_GLYPH_PREVIEW"] == "1",
              glyphPhase == .idle else { return }
        glyphBaseText = ""
        glyphAllWords = []
        glyphNextID = 0
        glyphTakeStart = Date().addingTimeInterval(-1.2)
        glyphPhaseStart = Date()
        glyphPhase = .listening
        let sample = ["тест", "раскладки", "холма"]
        glyphWords = sample.enumerated().map { index, word in
            MoundWord(id: index, text: word, born: Date().addingTimeInterval(-0.9 + Double(index) * 0.1))
        }
        glyphAllWords = glyphWords
        glyphLandedCount = sample.count
        rebuildGlyphText()
        #endif
    }

    /// Состояние записи движка: по нему карточка уходит, если запись
    /// прервалась снаружи, а не по нашей кнопке.
    private var dictationState: DictationEngine.RecordingState { DictationEngine.shared.recordingState }

    /// Громкость микрофона добавляет амплитуду куче; без записи она спит.
    private var glyphLevel: Double {
        glyphPhase == .listening ? min(1, max(0, DictationEngine.shared.currentLevel)) : 0
    }

    /// Движок может остановиться сам: прервали запись, выключили диктовку в
    /// настройках, микрофон отобрали. Карточка не должна висеть мёртвой —
    /// причину показываем словами, напечатанное оставляем в поле.
    private func syncGlyphDictation(_ state: DictationEngine.RecordingState) {
        guard glyphPhase == .preparing || glyphPhase == .listening else { return }
        switch state {
        case .failed(let message):
            glyphError = message
            // Слова из последнего частичного ответа могут ещё ждать анимацию.
            // Прерванная запись сохраняет их так же, как ручная отмена.
            text = ChatDictationDraft.appending(glyphInserted.joined(separator: " "), to: glyphBaseText)
            endGlyphTake()
            scheduleGlyphErrorDismiss()
        case .idle:
            text = ChatDictationDraft.appending(glyphInserted.joined(separator: " "), to: glyphBaseText)
            endGlyphTake()
        case .recording, .transcribing:
            break
        }
    }

    /// Сбросить дубль и вернуть прежний источник распознавания. Карточка
    /// уходит вместе с `glyphPhase == .idle` — на её место встаёт панель.
    private func endGlyphTake() {
        glyphLandingTask?.cancel()
        glyphLandingTask = nil
        glyphPhase = .idle
        glyphAllWords = []
        glyphPhaseStart = nil
        glyphTakeStart = nil
        glyphInserted = []
        glyphWords = []
        glyphBaseText = ""
    }

    /// Причина видна 4 секунды, потом карточка уходит и возвращается
    /// обычная панель: держать её дольше — значит не дать печатать.
    private func scheduleGlyphErrorDismiss() {
        glyphErrorToken &+= 1
        let token = glyphErrorToken
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(4))
            guard token == glyphErrorToken else { return }
            glyphError = nil
        }
    }

    /// Что сказать, если запись не началась, а движок не назвал причину.
    private var glyphStartFailureMessage: String {
        switch DictationEngine.shared.modelState {
        case .failed(let message):
            return message
        case .notDownloaded:
            return "Модель не скачана — Настройки → Приложение"
        case .unknown, .downloading, .ready:
            return "Диктовка не началась"
        }
    }

    /// Исправления ASR обновляют уже выпущенный префикс без повторного полёта.
    /// Новый хвост остаётся в очереди анимации.
    private func applyGlyphPartial(_ value: String) {
        guard glyphPhase == .listening else { return }
        let words = DictationWordReveal.words(in: value)
        guard !words.isEmpty else { return }
        guard words != glyphInserted else { return }
        glyphPacer.update(with: words)
        glyphInserted = words
        glyphAllWords = glyphAllWords.prefix(glyphPacer.releasedCount).enumerated().map { index, old in
            MoundWord(id: index, text: words[index], born: old.born,
                      sourceLevel: old.sourceLevel, sourceEnvelope: old.sourceEnvelope)
        }
        glyphNextID = glyphAllWords.count
        glyphWords = Array(glyphAllWords.suffix(6))
        glyphLandedCount = min(glyphLandedCount, glyphAllWords.count)
        refreshGlyphLayout()
        rebuildGlyphText()
    }

    /// Петля выдачи: забирает у пейсера готовые слова, ставит их в поле и
    /// запускает частицы к тому месту, где слово оказалось.
    private func startGlyphLanding() {
        glyphLandingTask?.cancel()
        glyphLandedCount = 0
        glyphLandingTask = Task { @MainActor in
            while !Task.isCancelled, glyphPhase == .listening {
                let released = glyphPacer.release(at: ProcessInfo.processInfo.systemUptime)
                if !released.isEmpty {
                    // Слово вылетает сейчас, а в поле садится, когда долетят
                    // частицы — как в образце (flight 0.62).
                    for word in released {
                        var said = MoundWord(id: glyphNextID, text: word, born: Date(), sourceLevel: glyphLevel)
                        glyphNextID += 1
                        said.sourceEnvelope = GlyphFlight.moundEnvelope(
                            age: glyphTakeStart.map { said.born.timeIntervalSince($0) } ?? 0,
                            thinkingAge: glyphPhase == .thinking ? glyphPhaseStart.map { said.born.timeIntervalSince($0) } : nil)
                        glyphAllWords.append(said)
                        glyphWords.append(said)
                    }
                    if glyphWords.count > 6 {
                        glyphWords.removeFirst(glyphWords.count - 6)
                    }
                    refreshGlyphLayout()
                }
                // Печать — по прилёту: текст не обгоняет частицы. Такт 33 мс:
                // слово встаёт в поле на ближайшем кадре после прилёта, а не
                // через лишние ~60 мс (владелец 06.12.2026).
                let landed = GlyphFlight.landedCount(in: glyphAllWords, from: glyphLandedCount, at: Date(), born: { $0.born })
                if landed != glyphLandedCount {
                    glyphLandedCount = landed
                    rebuildGlyphText()
                }
                try? await Task.sleep(for: .milliseconds(33))
            }
        }
    }

    /// Поле = база до диктовки + то, что уже отдал пейсер.
    private func rebuildGlyphText() {
        let tail = glyphAllWords.prefix(glyphLandedCount).map(\.text).joined(separator: " ")
        text = glyphBaseText.isEmpty ? tail : glyphBaseText + (tail.isEmpty ? "" : " " + tail)
    }

    private var glyphMicButton: some View {
        Button(action: toggleGlyphDictation) {
            ZStack {
                Image(systemName: glyphButtonGlyph)
                    .tfTypeFont(size: glyphPhase == .listening ? 13 : 20, weight: .regular)
                    .foregroundStyle(Color.tfText)
            }
            .frame(width: 44, height: 44)
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(glyphButtonLabel)
        .accessibilityIdentifier("chat.voice")
        .hintAnchor(HintAnchorID.chatDictation)
    }

    private var glyphButtonGlyph: String {
        switch glyphPhase {
        case .idle: return glyphError == nil ? "mic" : "xmark"
        case .preparing, .thinking: return "ellipsis"
        case .listening: return "stop.fill"
        }
    }

    private var glyphButtonLabel: String {
        switch glyphPhase {
        case .idle: return glyphError == nil ? "Начать диктовку" : "Закрыть"
        case .preparing: return "Готовлю модель"
        case .listening: return "Остановить диктовку"
        case .thinking: return "Разбираю запись"
        }
    }

    /// Старт и стоп диктовки. На стопе финальный проход заменяет напечатанное:
    /// он точнее частичных, поэтому текст перезаписывается целиком.
    ///
    /// Поток «слова по ходу речи» даёт телефонное превью (скользящее окно
    /// Parakeet) и серверное (GigaAM-v4 по WebSocket) — оба через
    /// `DictationEngine.partialText`. Включённый живой предпросмотр (тумблер
    /// «Композер с холмом» в настройках) показывает их в холме. Выключен —
    /// карточка честно показывает «Разбираю», а текст приходит после стопа,
    /// как у обычной диктовки.
    /// Если модель не готова, в карточке видно, сколько скачано; если запись
    /// не началась — причину словами, а не тишину.
    private func startGlyphDictation() {
        guard glyphPhase == .idle, !isRecording else { return }
        glyphError = nil
        glyphReachedDurationLimit = false
        glyphBaseText = text
        glyphInserted = []
        glyphWords = []
        glyphAllWords = []
        glyphLandedCount = 0
        glyphNextID = 0
        glyphScrollOffset = 0
        glyphScrollMetrics = GlyphScrollMetrics()
        glyphScrollFollow = GlyphScrollFollowState()
        glyphPacer.reset()
        glyphTakeStart = Date()
        glyphPhaseStart = Date()
        glyphPhase = .preparing
        refreshGlyphLayout()
        // Карточка встаёт на место поля — клавиатуре там делать нечего.
        textFieldFocus.wrappedValue = false

        glyphStartTask = Task { @MainActor in
            await DictationEngine.shared.startRecording()
            guard !Task.isCancelled else { return }
            guard DictationEngine.shared.recordingState == .recording else {
                // Причину из движка уже показал syncGlyphDictation; здесь —
                // только случай, когда состояние не менялось вовсе.
                if glyphPhase == .preparing {
                    glyphError = DictationEngine.shared.recordingState == .transcribing
                        ? "Предыдущая расшифровка ещё завершается"
                        : glyphStartFailureMessage
                    endGlyphTake()
                    scheduleGlyphErrorDismiss()
                }
                return
            }
            glyphPhase = .listening
            glyphPhaseStart = Date()
            startGlyphLanding()
            // Первый проход мог прийти, пока грузилась модель.
            applyGlyphPartial(DictationEngine.shared.partialText)
        }
    }

    private func handleGlyphTimeLimit(_ reached: Bool) {
        guard reached, glyphPhase == .listening else { return }
        glyphReachedDurationLimit = true
        finishGlyphDictation()
    }

    private func toggleGlyphDictation() {
        switch glyphPhase {
        case .listening:
            finishGlyphDictation()
        case .preparing, .thinking:
            cancelGlyphDictation()
        case .idle:
            if glyphError != nil {
                glyphError = nil
            } else {
                startGlyphDictation()
            }
        }
    }

    private func cancelGlyphDictation() {
        glyphStartTask?.cancel()
        glyphFinishTask?.cancel()
        glyphLandingTask?.cancel()
        text = ChatDictationDraft.appending(glyphInserted.joined(separator: " "), to: glyphBaseText)
        DictationEngine.shared.cancelRecording()
        endGlyphTake()
    }

    /// Финальная расшифровка сразу становится черновиком: очередь полётов
    /// не должна задерживать возвращение кнопки отправки.
    private func finishGlyphDictation() {
        glyphPhase = .thinking
        glyphPhaseStart = Date()
        glyphLandingTask?.cancel()
        glyphFinishTask = Task { @MainActor in
            let transcript = await DictationEngine.shared.stopRecordingAndTranscribe()
            guard !Task.isCancelled else { return }
            let final = transcript?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let tail = final.isEmpty ? glyphInserted.joined(separator: " ") : final
            text = ChatDictationDraft.appending(tail, to: glyphBaseText)
            endGlyphTake()
        }
    }

    /// Выбор адресата рядом со скрепкой и режимом работы.
    private var mentionButton: some View {
        Menu {
            ForEach(mentionCandidates) { member in
                // Без иконки в строке: в меню она дублировала бы то самое
                // «@», ради которого меню и открыто. Плюс у ролей уже есть
                // свои аватары в шапке чата — здесь достаточно имени.
                Button { insertMention(member) } label: {
                    Text(member.name)
                }
            }
        } label: {
            promptIcon("at")
        }
        .accessibilityLabel("Выбрать адресата")
        .accessibilityIdentifier("chat.mention")
    }

    /// Значок нижней строки поля: один размер и одна зона нажатия у всех.
    private func promptIcon(_ symbol: String) -> some View {
        Image(systemName: symbol)
            .tfTypeFont(size: 19, weight: .regular)
            .frame(width: 40, height: 40)
    }

    /// «@Имя » в конец черновика. Пробел в конце — как у набранного руками
    /// упоминания в `RoleChatsScreen.insertMention`: без него продолжение
    /// набора слилось бы с именем, и подсказка адресатов не закрылась бы.
    /// Пустое поле получает упоминание без ведущего пробела.
    private func insertMention(_ member: RoleChatMember) {
        let needsSpace = !text.isEmpty && !text.hasSuffix(" ")
        text += (needsSpace ? " " : "") + "@\(member.name) "
        // Упоминание вставлено по тапу на «@» — здесь каретка нужна.
        if ChatComposerLayoutPolicy.focusesField(.mentionInserted) {
            textFieldFocus.wrappedValue = true
        }
    }

    private var promptRecordingComposer: some View {
        // Одна строка в том же поле: время, волна на всю ширину, стоп.
        HStack(spacing: 12) {
            HStack(spacing: 6) {
                Circle().fill(.red).frame(width: 8, height: 8)
                Text(recordingDuration).tfText(.body).monospacedDigit().foregroundStyle(Color.primary)
            }
            VoiceRecordingWaveformView(level: recordingLevel, elapsed: recordingElapsed,
                                       color: .red.mix(with: .black, by: 0.55), peakColor: .red, maxHeight: 30)
                .frame(maxWidth: .infinity)
            Button(action: stopVoiceRecording) {
                Image(systemName: "stop.fill")
                    .tfTypeFont(size: 15, weight: .semibold)
                    .foregroundStyle(Color.primary)
                    .frame(width: 36, height: 36)
                    .voiceCircleSurface()
                    .frame(width: 40, height: 40)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Остановить запись")
        }
        .padding(.leading, 16).padding(.trailing, 8)
        .frame(minHeight: 56)
        .padding(.vertical, 8)
        .voiceRoundedSurface(cornerRadius: 24)
        .matchedGeometryEffect(id: "voiceComposerPill", in: composerNamespace)
        .padding(.horizontal)
        .transition(.opacity)
    }

    /// Превью записи в оформлении панели чата (владелец
    /// 10.10.2026). Тот же тёмный фон и та же кнопка отправки, что у нового
    /// поля, — иначе перед отправкой интерфейс выглядит старым.
    private func promptPreviewComposer(_ message: VoiceMessage) -> some View {
        VStack(spacing: 12) {
            if let transcript = readyTranscript(message) {
                Text(transcript)
                    .tfText(.body)
                    .foregroundStyle(Color.primary)
                    .lineLimit(3)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityIdentifier("chat.voice.transcript")
            } else if message.transcript == .pending {
                // Надпись — в нижней строке, на месте волны (владелец 20.10.2026).
                EmptyView()
            } else {
                Text("Не удалось распознать речь. Черновик сохранён — удалите запись и попробуйте ещё раз.")
                    .tfText(.body).foregroundStyle(.gray)
                    .accessibilityIdentifier("chat.voice.transcription-error")
            }
            HStack(spacing: 12) {
                Button(action: discardPreview) {
                    Image(systemName: "xmark")
                        .tfTypeFont(size: 18, weight: .medium)
                        .foregroundStyle(Color.primary)
                        .frame(width: 40, height: 40)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Удалить запись")
                .accessibilityIdentifier("chat.voice.discard")
                // Пока расшифровывается — ни серой волны, ни кнопки справа:
                // только «Расшифровываю…» на их месте (владелец 20.10.2026).
                let transcribing = message.transcript == .pending
                if transcribing {
                    HStack(spacing: 8) {
                        ProgressView()
                        Text("Расшифровываю…").tfText(.action).foregroundStyle(.gray)
                    }
                    .frame(maxWidth: .infinity, minHeight: 30, alignment: .leading)
                } else {
                    WaveformView(levels: message.waveform, color: .gray)
                        .frame(maxWidth: .infinity)
                        .frame(height: 30)
                }
                Text(durationText(message.duration))
                    .tfText(.body).monospacedDigit()
                    .foregroundStyle(.gray)
                if transcribing {
                    EmptyView()
                } else {
                    Button(action: sendPreview) {
                        Image(systemName: "square.and.pencil")
                            .tfTypeFont(size: 20, weight: .medium)
                            .foregroundStyle(Color.primary)
                            .frame(width: 40, height: 40)
                            .voiceCircleSurface()
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Редактировать текст")
                    .accessibilityIdentifier("chat.voice.send")
                    .disabled(readyTranscript(message)?.isEmpty != false)
                }
            }
            .foregroundStyle(Color.primary)
        }
        .padding(14)
        .voiceRoundedSurface(cornerRadius: 24)
        .matchedGeometryEffect(id: "voiceComposerPill", in: composerNamespace)
        .padding(.horizontal)
        .transition(.opacity)
    }

    /// Расшифровка, если она готова. Пустая строка — тоже nil: показать нечего.
    private func readyTranscript(_ message: VoiceMessage) -> String? {
        guard case let .ready(t) = message.transcript else { return nil }
        let trimmed = t.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private var recordingElapsed: TimeInterval {
        guard case let .recording(elapsed, _) = voice.recordingState else { return 0 }
        return elapsed
    }

    private var recordingLevel: Double {
        guard case let .recording(_, level) = voice.recordingState else { return 0 }
        return level
    }

    private var recordingDuration: String {
        guard case let .recording(elapsed, _) = voice.recordingState else { return "0:00" }
        return durationText(elapsed)
    }

    private func durationText(_ duration: TimeInterval) -> String {
        String(format: "%d:%02d", Int(duration) / 60, Int(duration) % 60)
    }

    private func startVoiceRecording() {
        guard !isRecording, preview == nil else { return }
        withAnimation(reduceMotion ? .linear(duration: 0.12) : .spring(duration: 0.32, bounce: 0)) {
            isRecording = true
        }
        // Каретку в поле не ставим, а если она там была — снимаем: иначе
        // клавиатура висит под полосой записи и ест треть экрана (ревью
        // панели ввода п.A2; владелец 29.10.2026: «когда я сразу на микрофон
        // нажимаю, клавиатура не должна реагировать»).
        if ChatComposerLayoutPolicy.focusesField(.microphonePressed) {
            DispatchQueue.main.async { textFieldFocus.wrappedValue = true }
        } else {
            textFieldFocus.wrappedValue = false
        }
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        #if DEBUG
        if ProcessInfo.processInfo.environment["TASKFLOW_DICTATION_PREVIEW"] == "1" { return }
        #endif
        Task {
            await voice.start()
            guard voice.phase == .recording else {
                withAnimation(reduceMotion ? .linear(duration: 0.12) : .spring(duration: 0.2, bounce: 0)) {
                    isRecording = false
                }
                return
            }
        }
    }

    private func stopVoiceRecording() {
        #if DEBUG
        if ProcessInfo.processInfo.environment["TASKFLOW_DICTATION_PREVIEW"] == "1", isRecording {
            let message = VoiceMessage(audioURL: FileManager.default.temporaryDirectory.appendingPathComponent("dictation-preview.wav"), duration: 1)
            isRecording = false
            preview = message
            let result: TranscriptState = ProcessInfo.processInfo.environment["TASKFLOW_DICTATION_PREVIEW_FAIL"] == "1"
                ? .failed : .ready("Проверка диктовки.")
            Task { await receiveTranscription(result, for: message) }
            return
        }
        #endif
        guard voice.phase == .recording else { return }
        withAnimation(reduceMotion ? .linear(duration: 0.12) : .spring(duration: 0.32, bounce: 0)) {
            isRecording = false
            preview = voice.finish()
        }
        guard let message = preview else { return }
        Task {
            let transcript = await voice.transcribe(message)
            await receiveTranscription(transcript, for: message)
        }
    }

    private func receiveTranscription(_ transcript: TranscriptState, for message: VoiceMessage) async {
        guard preview?.id == message.id else { return }
        preview?.transcript = transcript
        voice.complete()
        if case .ready(let words) = transcript, !words.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            placeTranscriptInDraft(words, from: message)
        }
    }

    private func placeTranscriptInDraft(_ words: String, from message: VoiceMessage) {
        guard preview?.id == message.id else { return }
        text = ChatDictationDraft.appending(words, to: text)
        player.stop()
        voice.complete()
        withAnimation(reduceMotion ? .linear(duration: 0.12) : .spring(duration: 0.32, bounce: 0)) {
            preview = nil
        }
        onDiscardVoice(message)
        try? VoiceRecorder.cancelRecordingFile(at: message.audioURL)
        // Каретку в поле не ставим: расшифровка сама вставила текст,
        // клавиатура после диктовки не нужна. Панель развернётся сама — по
        // наличию текста в черновике.
        if ChatComposerLayoutPolicy.focusesField(.transcriptionInserted) {
            textFieldFocus.wrappedValue = true
        }
    }

    private func discardPreview() {
        guard let message = preview else { return }
        player.stop()
        onDiscardVoice(message)
        try? VoiceRecorder.cancelRecordingFile(at: message.audioURL)
        voice.complete()
        withAnimation(reduceMotion ? .linear(duration: 0.12) : .spring(duration: 0.32, bounce: 0)) {
            preview = nil
        }
    }

    private func sendPreview() {
        guard let message = preview, message.transcript != .pending,
              let transcript = readyTranscript(message) else { return }
        placeTranscriptInDraft(transcript, from: message)
    }

}

// `voiceCircleSurface()`/`voiceCapsuleSurface()` переехали в
// `Sources/DesignSystem/Components/TFKeyboardPill.swift` (LOCK-254) — теперь
// нужны не только чату, но и панели форматирования Markdown.

/// Системная нижняя safe area следует за клавиатурой, как в QuickAddTaskView.
extension View {
    @ViewBuilder func chatComposerBar<BarContent: View>(@ViewBuilder content: () -> BarContent) -> some View {
        if #available(iOS 26.0, *) {
            // Без своей заливки. Сплошной tfBackground прячет текст под чёрной
            // подложкой, материал даёт серую полосу. Затухание рисует система,
            // как у шапки сверху, и лента уходит под панель (владелец
            // 10.11.2026). Высоту панели в inset ленты не пишем: safe area
            // считает таблица, иначе поле ввода отстаёт от прокрутки.
            safeAreaBar(edge: .bottom, content: content)
        } else {
            safeAreaInset(edge: .bottom, content: content)
        }
    }


    /// `safeAreaBar` (iOS 26+) сама включает системный blur-переход там, где
    /// лента сообщений уходит под панель ввода — визуально это подложка под
    /// композером и рядом стоящими квик-реплаями/подсказками (владелец
    /// 26.09.2026: «какая-то подложка/повидла», просил убрать). Это штатный
    /// `ScrollEdgeEffectStyle`, а не наш фон — выключается своим модификатором.
    /// На iOS до 26 `chatComposerBar` использует `safeAreaInset`, у которого
    /// такого эффекта нет вовсе — модификатор просто недоступен.
    @ViewBuilder func hideComposerScrollEdgeEffect() -> some View {
        if #available(iOS 26.0, *) { scrollEdgeEffectHidden(true, for: .bottom) }
        else { self }
    }
}

#if DEBUG
/// Exercises the production composer and renderer without a server session.
struct AgentChatComposerPreview: View {
    @State private var text = ""
    @State private var sentText = ""
    @State private var mode: RoleChatWorkMode = .work
    @State private var voice = RoleChatVoiceController()
    @State private var responding = ProcessInfo.processInfo.environment["TASKFLOW_PROMPT_BOX_PREVIEW"] != "1"
    @State private var stream = ""
    @State private var complete = false
    @State private var playbackComplete = false
    private let response = "Сначала изучу исходные данные и сравню независимые источники. Затем проверю противоречия, составлю план и отмечу критерии приёмки. Текст появляется постепенно и спокойно, а готовый ответ сохраняет своё место в ленте."
    private var smoothPreview: Bool { ProcessInfo.processInfo.environment["TASKFLOW_SMOOTH_STREAM_PREVIEW"] == "1" }
    private var previewItems: [RoleChatLiveItem] {
        if ProcessInfo.processInfo.environment["TASKFLOW_RICH_FAST_PREVIEW"] == "1" {
            let prefix = String(repeating: "Пояснение появляется плавно. ", count: 100)
            let html = "```html\n<title>Быстрый интерактив</title><button onclick=\"this.textContent='Нажато'\">Проверить HTML</button>\n```"
            let widget = "```widget\n{\"type\":\"card\",\"title\":\"Быстрый виджет\",\"subtitle\":\"Готов сразу\"}\n```"
            return [.text(prefix + "\n" + html + "\n" + widget + "\nХВОСТ ПОЯСНЕНИЯ")]
        }
        guard smoothPreview, !stream.isEmpty else { return [.text(stream)] }
        return [.text(stream)] + (0..<4).map {
            .step(RoleChatLiveStep(id: "smooth-\($0)", tool: "read", detail: "Файл \($0 + 1)", status: .done))
        } + [.text("Проверка завершена. Все действия показаны последовательно.")]
    }
    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                ScrollView {
                    RoleLiveTurnBubble(
                        turn: RoleChatLiveTurn(chatID: "preview", userID: "role_researcher", name: "Исследователь", startedAt: nil,
                                               items: previewItems, thinking: nil),
                        showsName: false, isComplete: complete,
                        onPlaybackComplete: { playbackComplete = true }
                    )
                    .padding()
                    if playbackComplete { Text("Ответ показан").accessibilityIdentifier("chat.preview.complete") }
                }
                if ProcessInfo.processInfo.environment["TASKFLOW_DICTATION_PREVIEW"] == "1", !sentText.isEmpty {
                    Text(sentText).accessibilityIdentifier("chat.preview.sent-text")
                }
                ChatVoiceComposer(text: $text, placeholder: "Сообщение", canSendText: !text.isEmpty,
                                  voice: voice, onAttachmentSource: { _ in }, onSendText: { sentText = text; text = "" },
                                  onSendVoice: { _ in false }, onDiscardVoice: { _ in },
                                  workMode: $mode, availableModes: RoleChatWorkMode.allCases,
                                  mentionCandidates: [RoleChatMember(id: "preview-role", name: "Архитектор", avatarColor: nil, avatarURL: nil, initials: nil, roleKey: "architect")],
                                  isResponding: responding, onStop: { responding = false })
            }
            .background(Color.tfBackground.ignoresSafeArea())
            .navigationTitle("Исследователь")
            .task {
                if smoothPreview {
                    stream = String(repeating: response + " ", count: 3)
                    complete = true
                    return
                }
                let words = response.split(separator: " ").map(String.init)
                for word in words {
                    do { try await Task.sleep(for: .milliseconds(150)) } catch { return }
                    stream += (stream.isEmpty ? "" : " ") + word
                }
                complete = true
            }
        }
    }
}
#endif

/// Системное всплывающее окно остаётся popover и в компактном классе iPhone.
private struct ChatSessionPopover: ViewModifier {
    @Binding var isPresented: Bool
    let panel: (() -> AnyView)?
    let onDismiss: (() -> Void)?

    /// Окно сессии — нижнее окошко, как меню троеточия (владелец 12.12.2026):
    /// поповер со стрелкой у кнопки не нужен.
    func body(content: Content) -> some View {
        content.tfSheet(isPresented: $isPresented, onDismiss: onDismiss) {
            if let panel {
                TFBottomSheetContent(title: "Сессия", onClose: { isPresented = false }) {
                    ScrollView { panel() }
                }
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.hidden)
            }
        }
    }
}

/// Подсказка пустого поля, которая печатается и стирается по фразам
/// (владелец 12.11.2026: «пишется и исчезает, потом пишется — парочку слов
/// таким же сереньким цветом»). Цвет — системный цвет подсказки поля.
struct ChatTypingPlaceholder: View {
    let phrases: [String]
    @State private var shown = ""

    /// Смена фразы — раз в минуту (владелец 14.11.2026: «сделай, чтобы интервал
    /// смены был раз в минуту»). Печать и стирание остаются прежними и идут
    /// внутри этой минуты: целая фраза стоит до конца интервала.
    private static let period: Duration = .seconds(60)

    var body: some View {
        Text(shown.isEmpty ? " " : shown)
            .foregroundStyle(Color(uiColor: .placeholderText))
            .lineLimit(1)
            .task(id: phrases) { await run() }
    }

    private func run() async {
        var index = 0
        while !Task.isCancelled, !phrases.isEmpty {
            let started = ContinuousClock.now
            let phrase = phrases[index % phrases.count]
            for count in 1...max(phrase.count, 1) {
                shown = String(phrase.prefix(count))
                try? await Task.sleep(for: .milliseconds(55))
            }
            // Фраза целиком стоит до конца минуты — смена строго раз в минуту.
            let elapsed = started.duration(to: .now)
            if elapsed < Self.period {
                try? await Task.sleep(for: Self.period - elapsed)
            }
            while !shown.isEmpty, !Task.isCancelled {
                shown.removeLast()
                try? await Task.sleep(for: .milliseconds(25))
            }
            index += 1
        }
    }
}
