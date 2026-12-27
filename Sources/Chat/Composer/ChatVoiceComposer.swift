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
    let canSendText: Bool
    let onAttachmentSource: (ChatAttachmentSource) -> Void
    let onSendText: () -> Void
    var workMode: Binding<RoleChatWorkMode>? = nil
    var goalManagedMode: RoleChatWorkMode? = nil
    var availableModes: [RoleChatWorkMode] = [.work, .plan]
    var v1Controls: ChatComposerV1Controls? = nil
    var workflows: [ChatWorkflowToggle] = []
    var workflowSelection: Binding<String?>? = nil
    var workflowSaving = false
    var onReloadWorkflows: (() -> Void)? = nil
    var operationConfirmation: Binding<Bool>? = nil
    var operationConfirmationSaving = false
    var workSettingsError: String? = nil
    /// Доступное место над клавиатурой, за вычетом остальных строк композера.
    var availableHeight: CGFloat? = nil
    var focus: FocusState<Bool>.Binding? = nil
    /// External transports that do not yet accept attachments must not offer them.
    var allowsAttachments = true
    /// Optional provider control; existing TaskFlow composer callers leave this nil.
    var externalToolbarControl: AnyView? = nil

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
    @State private var isWorkMenuPresented = false
    @State private var workMenuDetent: PresentationDetent = .medium
    @FocusState private var isTextFieldFocused: Bool
    private var textFieldFocus: FocusState<Bool>.Binding { focus ?? $isTextFieldFocused }

    var body: some View {
        glyphCard
            .contentShape(Rectangle())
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
            }
    }

    @ViewBuilder private func sendButton(knob: CGFloat = 40, iconSize: CGFloat = 17,
                                         iconWeight: Font.Weight = .semibold, hitSize: CGFloat? = nil) -> some View {
        // Квадрат «Стоп» здесь не показывается: остановка — в пилюле над
        // полем ввода (владелец 11.11.2026).
        Button(action: onSendText) {
            Image(systemName: "arrow.up")
                .tfTypeFont(size: iconSize, weight: iconWeight)
                .foregroundStyle(Color.primary.opacity(canSendText ? 1 : 0.25))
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
                // Лимиты только в шторке контекста. Пустое текстовое поле и
                // диктовка используют одну высоту: minimumTextHeight + footerHeight.
                TextField(placeholder, text: $text, axis: .vertical)
                    .lineLimit(1...max(1, Int((glyphMaximumTextHeight - 24) / GlyphWordLayout.lineHeight)))
                    .tfTypeFont(size: GlyphWordLayout.fontSize, weight: .regular)
                    .focused(textFieldFocus)
                    .onSubmit(onSendText)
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
                // Три простых действия — штатное Menu iOS, не отдельная шторка.
                if allowsAttachments {
                Menu {
                    Button("Фото", systemImage: "photo.on.rectangle") { onAttachmentSource(.photo) }
                    Button("Файл", systemImage: "doc") { onAttachmentSource(.file) }
                    Button("Камера", systemImage: "camera") { onAttachmentSource(.camera) }
                } label: {
                    Image(systemName: "paperclip")
                        .tfTypeFont(size: 20, weight: .regular)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .menuOrder(.fixed)
                .buttonStyle(.plain).accessibilityLabel("Вложения")
                .accessibilityIdentifier("chat.attachments")
                .hintAnchor(HintAnchorID.chatComposerActions)
                }
                if let v1Controls, let onOpenContext = v1Controls.onOpenContext {
                    Button(action: onOpenContext) {
                        ChatComposerContextDisc(fraction: v1Controls.fraction)
                            .frame(width: 22, height: 22).frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).accessibilityLabel("Контекст")
                    .accessibilityValue(v1Controls.context?.summary ?? "Нет замера")
                    .accessibilityIdentifier("chat.context-window")
                    .hintAnchor(HintAnchorID.chatContextWindow)
                }
                // Все настройки чата живут за одной системой управления;
                // активная цель показывает текущий этап внутри шторки, не даёт
                // вручную поменять управляемый сервером режим.
                if let workMode {
                    glyphModeMenu(workMode)
                } else if let goalManagedMode {
                    HStack(spacing: TFSpacing.xs) {
                        Image(systemName: goalManagedMode.symbol).tfTypeFont(size: 20, weight: .regular)
                        Text(goalManagedMode.title).tfText(.action).lineLimit(1)
                    }
                    .accessibilityLabel("Этап цели")
                    .accessibilityValue(goalManagedMode.title)
                    .accessibilityIdentifier("chat.session.goalPhase")
                }
                Spacer(minLength: TFSpacing.md)
                if let externalToolbarControl { externalToolbarControl }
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
        Button { isWorkMenuPresented = true } label: {
            Image(systemName: "gearshape")
                .tfTypeFont(size: 20, weight: .regular)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .tfSheet(isPresented: $isWorkMenuPresented) {
            // То же системное представление, что у спидометра: шторка со
            // скроллом, без ручной отрисовки поверхности и жестов закрытия.
            NavigationStack {
                List {
                    if let workSettingsError {
                        TFErrorBanner(workSettingsError, variant: .inline)
                    }
                    Section("Режим работы") {
                        if let goalManagedMode {
                            Label {
                                VStack(alignment: .leading, spacing: TFSpacing.xs) {
                                    Text("Текущий этап: " + goalManagedMode.title).tfText(.body)
                                    Text("Этап активной цели меняет сервер; его нельзя переключить вручную.")
                                        .tfText(.action).foregroundStyle(Color.tfSub)
                                }
                            } icon: {
                                Image(systemName: goalManagedMode.symbol)
                            }
                        } else {
                            ForEach(Array(availableModes.reversed()), id: \.self) { mode in
                                composerMenuChoice(mode.composerTitle, description: modeDescription(mode),
                                                   symbol: mode.symbol, selected: selection.wrappedValue == mode) {
                                    selection.wrappedValue = mode
                                }
                            }
                        }
                    }
                    if let operationConfirmation {
                        Section("Разрешения") {
                            composerMenuChoice("Подтверждать",
                                               description: "Правки кода, приложений и сервера требуют согласования. Обычная диагностика и документы вне проекта не требуют.",
                                               symbol: "checkmark.shield", selected: operationConfirmation.wrappedValue) {
                                operationConfirmation.wrappedValue = true
                            }
                            .disabled(operationConfirmationSaving)
                            composerMenuChoice("Без подтверждений",
                                               description: "Изменения в выбранной рабочей области выполняются без согласования и без проверки Qwen. Ограничения сервера сохраняются.",
                                               symbol: "xmark.shield", selected: !operationConfirmation.wrappedValue,
                                               warning: true) {
                                operationConfirmation.wrappedValue = false
                            }
                            .disabled(operationConfirmationSaving)
                            if operationConfirmationSaving { ProgressView("Сохранение разрешений…") }
                        }
                    }
                    if let onReloadWorkflows {
                        Section("Подход к работе") {
                            if let workflowSelection {
                                ForEach(workflows) { workflow in
                                    composerMenuChoice(workflow.title, description: approachDescription(workflow.id),
                                                       symbol: composerApproachSymbol(workflow.id),
                                                       selected: workflowSelection.wrappedValue == workflow.id) {
                                        workflowSelection.wrappedValue = workflow.id
                                    }
                                    .disabled(workflowSaving)
                                }
                                composerMenuChoice("Выключено", description: "Обычная работа без дополнительных фоновых указаний.",
                                                   symbol: "circle.slash", selected: workflowSelection.wrappedValue == nil) {
                                    workflowSelection.wrappedValue = nil
                                }
                                .disabled(workflowSaving)
                            } else if !workflowSaving {
                                Button("Обновить список", systemImage: "arrow.clockwise", action: onReloadWorkflows)
                            }
                            if workflowSaving { ProgressView("Загрузка подходов…") }
                        }
                    }
                }
                .navigationTitle("Настройки работы")
                .navigationBarTitleDisplayMode(.inline)
            }
            .presentationDetents([.medium, .large], selection: $workMenuDetent)
            .presentationDragIndicator(.hidden)
        }
        .accessibilityLabel("Настройки работы")
        .accessibilityValue((goalManagedMode ?? selection.wrappedValue).title)
        .accessibilityIdentifier("chat.session.workMode")
        .hintAnchor(HintAnchorID.chatWorkMode)
    }

    private func composerMenuChoice(_ title: String, description: String, symbol: String, selected: Bool,
                                    warning: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(alignment: .top, spacing: TFSpacing.md) {
                Image(systemName: symbol)
                    .tfTypeFont(size: 18, weight: .regular)
                    .frame(width: 26, height: 22)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: TFSpacing.xs) {
                    Text(title).tfText(.body)
                    Text(description)
                        .tfText(.action)
                        .foregroundStyle(warning ? Color.tfOrange : Color.tfSub)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: TFSpacing.xs)
                Image(systemName: "checkmark")
                    .tfTypeFont(size: 17, weight: .semibold)
                    .opacity(selected ? 1 : 0)
                    .frame(width: 20, height: 22)
                    .accessibilityHidden(true)
            }
            .frame(minHeight: 44, alignment: .leading)
            .padding(.vertical, TFSpacing.xs)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    // Краткие описания сверены с chatWorkMode.ts и серверными workflows/*.json.
    private func modeDescription(_ mode: RoleChatWorkMode) -> String {
        switch mode {
        case .work: "Отвечает или выполняет поручение. Начинает действия только по твоему запросу."
        case .plan: "Изучает материалы и составляет план с критериями проверки, но не вносит правки."
        case .goal: "Ведёт работу по сохранённой цели до проверяемого результата; запрашивает ввод, если без него не продолжить."
        case .deepResearch: "Исследует вопрос по источникам, делает выводы и сохраняет отчёт со ссылками (не менее трёх)."
        }
    }

    private func approachDescription(_ id: String) -> String {
        switch id {
        case "sequential-verification": "Учитывает зависимости и проверяет важный результат. Не считает ошибку успехом."
        case "self-improvement-cycle": "Из ошибок и удачных решений извлекает уроки, проверяет улучшения и сохраняет полезный опыт, если доступна память."
        case "learning-forward": "Закрывает пробелы знаний по текущей задаче, проверяет новое на практике и сохраняет подтверждённое знание, если доступна память."
        default: "Дополнительные инструкции к обычной работе в пределах выбранного режима и разрешений."
        }
    }

    private func composerApproachSymbol(_ id: String) -> String {
        switch id {
        case "sequential-verification": "checklist"
        case "self-improvement-cycle": "arrow.triangle.2.circlepath"
        case "learning-forward": "book"
        default: "circle.grid.cross"
        }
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
            // Снятие предыдущей ошибки перед новым стартом не завершает новую запись.
            // Во время подготовки результат обрабатывает glyphStartTask.
            guard glyphPhase == .listening else { return }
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
        // Preserve the published character prefix, not whole word equality:
        // extending the final word updates its existing animation slot.
        if DictationEngine.shared.preservesLivePrefix,
           !StableDictationText.canExtend(accepted: glyphInserted.joined(separator: " "),
                                          candidate: words.joined(separator: " ")) { return }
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
    /// Холм использует частичный текст этой записи, не меняя общую настройку диктовки.
    /// Если модель не готова, в карточке видно, сколько скачано; если запись
    /// не началась — причину словами, а не тишину.
    private func startGlyphDictation() {
        guard glyphPhase == .idle else { return }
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
            await DictationEngine.shared.startRecording(alwaysShowLiveText: true)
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
            let tail = DictationEngine.shared.preservesLivePrefix
                ? StableDictationText.finalText(accepted: glyphInserted.joined(separator: " "),
                                                candidate: DictationWordReveal.words(in: final).joined(separator: " "))
                : (final.isEmpty ? glyphInserted.joined(separator: " ") : final)
            text = ChatDictationDraft.appending(tail, to: glyphBaseText)
            glyphError = DictationEngine.shared.lastFinalizationError
            endGlyphTake()
            if glyphError != nil { scheduleGlyphErrorDismiss() }
        }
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
                                  onAttachmentSource: { _ in }, onSendText: { sentText = text; text = "" },
                                  workMode: $mode, availableModes: RoleChatWorkMode.allCases)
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
