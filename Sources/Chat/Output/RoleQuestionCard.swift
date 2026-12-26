import SwiftUI

/// Уточнение роли у владельца из чата (26.10.2026).
///
/// Постраничный вид — доработка того же вида (29.11.2026).
///
/// Форма под ответом роли: текст вопроса, варианты с пояснениями, поле
/// «свой вариант» и кнопка отправки. После ответа карточка показывает, что
/// выбрано, и больше не даёт ответить.
///
/// Постранично (владелец 29.11.2026: «не должны слипаться в ленту, должны быть
/// как пагинация страничками — на первый ответил, карточка сменилась»): в
/// карточке всегда один вопрос, под ним — «Вопрос N из M» и переход дальше.
/// Выбор одного варианта листает сам, отметку нескольких — нет (иначе не
/// набрать).
///
/// Введённое хранится в `RoleQuestionDraft`, а не в `@State` вью: строку ленты
/// SwiftUI пересоздаёт при перерисовке, и текст пропадал («пишу, тыкаю рядом —
/// поле пустое», владелец 29.11.2026). Черновик один на вопрос, поэтому
/// перерисовка его не стирает; неактивная кнопка объясняет, чего не хватает.
///
/// Нативный вид: без своих `tint`, фонов и имитаций — только компоненты
/// дизайн-системы (`TFCard`, `TFButton`, `TFTextField`, `FlowLayout`).
struct RoleQuestionCard: View {
    let question: ChatQuestion
    var nativePresentation = false
    var nativeBodyMaxHeight: CGFloat? = nil
    let onAnswer: ([ChatQuestionAnswerEntry], String?) async throws -> Void

    @StateObject private var draft: RoleQuestionDraft
    @State private var isSending = false
    @State private var failure: String?
    @State private var nativeBodyHeight: CGFloat?
    /// Ответ ушёл: в чате карточка сразу убирается, не дожидаясь перечитки.
    @State private var submitted = false

    init(question: ChatQuestion,
         nativePresentation: Bool = false,
         nativeBodyMaxHeight: CGFloat? = nil,
         onAnswer: @escaping ([ChatQuestionAnswerEntry], String?) async throws -> Void) {
        self.question = question
        self.nativePresentation = nativePresentation
        self.nativeBodyMaxHeight = nativeBodyMaxHeight
        self.onAnswer = onAnswer
        _draft = StateObject(wrappedValue: RoleQuestionDraft.shared(for: question))
    }

    var body: some View {
        if nativePresentation {
            nativeContent
        } else if !submitted && !question.isAnswered {
            // В чате отвеченный вопрос карточкой не висит: его место — сообщение
            // владельца с ответом, которое пишет сервер (владелец 06.11.2026:
            // «форма не должна висеть, она заменяется моим ответом»).
            styledContent
        } else {
            EmptyView()
        }
    }

    // MARK: - Вид в чате

    private var styledContent: some View {
        // По образцу владельца (06.11.2026): тёмная карточка без рамки,
        // варианты — плитки столбцом, выбранный — красный, как кнопка.
        TFCard(surface: .dark) {
            VStack(alignment: .leading, spacing: TFSpacing.md) {
                header
                if let item = currentItem {
                    questionBlock(index: draft.page, item: item)
                }
                if isOnLastPage {
                    TFTextField("Заметка для роли (необязательно)", text: $draft.note, surface: .glass)
                }
                bottomActions
                if let failure {
                    Text(failure).tfText(.meta).foregroundStyle(Color.tfSub)
                }
            }
        }
        .id(question.id)
        .accessibilityIdentifier("chat.question")
        .hintAnchor(HintAnchorID.chatQuestion)
    }

    private var nativeContent: some View {
        VStack(alignment: .leading, spacing: 16) {
            if let maxHeight = nativeBodyMaxHeight {
                // The composer is not a scroll view. Fit short questions naturally;
                // for oversized questions scroll only the content, never the actions.
                ScrollView(.vertical) {
                    nativeQuestionBody
                        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: {
                            nativeBodyHeight = $0
                        }
                }
                .scrollBounceBehavior(.basedOnSize)
                .frame(height: min(maxHeight, nativeBodyHeight ?? maxHeight), alignment: .topLeading)
                .accessibilityIdentifier("chat.question.scrollBody")
            } else {
                nativeQuestionBody
            }
            bottomActions
                .padding(.top, TFSpacing.md)
                .padding(.bottom, TFSpacing.sm)
            if let failure { Text(failure) }
        }
    }

    private var nativeQuestionBody: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(question.isAnswered ? "Ответ отправлен" : "Нужен ваш выбор")
                .tfChatText(.heading, weight: .semibold)
            if question.questions.count > 1 {
                Text("Вопрос \(draft.page + 1) из \(question.questions.count)")
                    .tfText(.meta)
                    .foregroundStyle(Color.tfSub)
            }
            if let item = currentItem {
                VStack(alignment: .leading, spacing: 12) {
                    if let header = item.header, !header.isEmpty {
                        Text(header).tfChatText(.body)
                    }
                    questionPrompt(item, native: true)
                    ForEach(item.options) { option in
                        Button {
                            choose(index: draft.page, label: option.label, multi: item.multiSelect)
                        } label: {
                            HStack(alignment: .top) {
                                Image(systemName: draft.isSelected(index: draft.page, label: option.label)
                                      ? "checkmark.circle.fill" : "circle")
                                    .accessibilityHidden(true)
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(option.label)
                                        .fixedSize(horizontal: false, vertical: true)
                                    if let description = option.description, !description.isEmpty {
                                        Text(description).tfChatText(.body)
                                            .fixedSize(horizontal: false, vertical: true)
                                    }
                                }
                                .multilineTextAlignment(.leading)
                                .fixedSize(horizontal: false, vertical: true)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .buttonStyle(.plain)
                    }
                    TFTextField("Свой вариант", text: customBinding(index: draft.page), surface: .glass)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Вопрос текущей страницы; `nil`, если структура пустая.
    private var currentItem: ChatQuestionItem? {
        guard draft.page >= 0, draft.page < question.questions.count else { return nil }
        return question.questions[draft.page]
    }

    private var isOnLastPage: Bool { draft.isLastPage }

    /// Шапка карточки: «Нужен ваш выбор», метка страницы и пояснение, чего не
    /// хватает для отправки.
    private var header: some View {
        VStack(alignment: .leading, spacing: TFSpacing.xs) {
            HStack(spacing: TFSpacing.sm) {
                Text(question.isAnswered ? "Ответ отправлен" : "Нужен ваш выбор")
                    .tfText(.title)
                    .foregroundStyle(Color.tfChatText)
                if question.questions.count > 1 {
                    Text("Вопрос \(draft.page + 1) из \(question.questions.count)")
                        .tfText(.meta)
                        .foregroundStyle(Color.tfSub)
                }
            }
            if question.isAnswered {
                Text("Роль продолжает работу").tfText(.meta).foregroundStyle(Color.tfSub)
            } else if let hint = draft.sendHint, isOnLastPage {
                Text(hint).tfText(.meta).foregroundStyle(Color.tfSub)
            }
        }
    }

    @ViewBuilder
    private func questionBlock(index: Int, item: ChatQuestionItem) -> some View {
        VStack(alignment: .leading, spacing: TFSpacing.sm) {
            if let header = item.header, !header.isEmpty {
                TFSectionHeader(header, style: .caps)
            }
            questionPrompt(item, native: false)
            options(index: index, item: item)
            if question.isAnswered {
                answeredSelection(index: index, item: item)
            } else {
                TFTextField("Свой вариант", text: customBinding(index: index), surface: .tile)
            }
        }
    }

    @ViewBuilder
    private func questionPrompt(_ item: ChatQuestionItem, native: Bool) -> some View {
        let disclosure = item.operationDisclosure
        let text = disclosure?.summary ?? item.question
        VStack(alignment: .leading, spacing: TFSpacing.xs) {
            if native {
                Text(text)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Text(text)
                    .tfText(.body)
                    .foregroundStyle(Color.tfChatText)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let disclosure {
                ApprovalCommandDisclosure(details: disclosure.details)
                    .id(ApprovalDisclosureID(questionID: question.id, page: draft.page))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private struct ApprovalDisclosureID: Hashable {
        let questionID: String
        let page: Int
    }

    private func customBinding(index: Int) -> Binding<String> {
        Binding(get: { draft.customText(index: index) },
                set: { draft.setCustom(index: index, text: $0) })
    }

    /// Варианты: плитки с пояснением столбцом. Один выбор — тап переключает и
    /// листает дальше, несколько — отметка накапливается.
    ///
    /// Плитки столбцом на всю ширину — как на образце владельца.
    @ViewBuilder
    private func options(index: Int, item: ChatQuestionItem) -> some View {
        VStack(spacing: TFSpacing.sm) {
            ForEach(item.options) { option in
                Button {
                    choose(index: index, label: option.label, multi: item.multiSelect)
                } label: {
                    optionPill(option, selected: draft.isSelected(index: index, label: option.label),
                               multi: item.multiSelect)
                }
                .buttonStyle(.plain)
                .disabled(question.isAnswered || isSending)
            }
        }
    }

    /// Выбор варианта: отметка, а для одиночного выбора — сразу следующая
    /// страница («на первый ответил, карточка сменилась»).
    private func choose(index: Int, label: String, multi: Bool) {
        draft.select(index: index, label: label, multi: multi)
        if !multi { draft.advanceIfAnswered() }
    }

    /// Кнопки внизу формы — одним рядом, квадратные, как в секретной пилюле
    /// (владелец 18.12.2026: «Назад» и «Отправить» рядом, без заметки).
    @ViewBuilder
    private var bottomActions: some View {
        if isOnLastPage {
            HStack(spacing: TFSpacing.sm) {
                if question.questions.count > 1, draft.page > 0 {
                    TFButton("Назад", variant: .glass) { draft.previous() }
                        .accessibilityIdentifier("chat.question.previous")
                }
                sendButton
            }
        } else {
            HStack(spacing: TFSpacing.sm) {
                if draft.page > 0 {
                    TFButton("Назад", variant: .glass) { draft.previous() }
                        .accessibilityIdentifier("chat.question.previous")
                }
                TFButton("Далее", variant: .glass,
                         isEnabled: draft.isAnswered(draft.page)) { draft.next() }
                    .accessibilityIdentifier("chat.question.next")
            }
        }
    }

    private func optionPill(_ option: ChatQuestionOption, selected: Bool, multi: Bool) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: TFSpacing.xs) {
                if multi {
                    Image(systemName: selected ? "checkmark.square.fill" : "square")
                        .tfTypeFont(size: 13, weight: .semibold)
                }
                Text(option.label)
                    .tfText(.action)
                    .fontWeight(.semibold)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let description = option.description, !description.isEmpty {
                Text(description)
                    .tfText(.caption)
                    .foregroundStyle(Color.tfSub)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .foregroundStyle(selected ? Color.tfText : Color.tfChatText)
        .padding(.horizontal, TFSpacing.lg)
        .padding(.vertical, TFSpacing.md)
        .frame(maxWidth: .infinity, alignment: .leading)
        // Плитка без рамки; выбранная — как кнопка: полупрозрачный красный и
        // тёмно-красная кромка (образец владельца 06.11.2026, там — синим).
        .background(selected ? Color.tfRed.opacity(0.18) : Color.tfTile,
                    in: RoundedRectangle(cornerRadius: TFRadius.lg, style: .continuous))
        .overlay {
            if selected {
                RoundedRectangle(cornerRadius: TFRadius.lg, style: .continuous)
                    .strokeBorder(Color.tfButtonEdge, lineWidth: TFBorder.width)
            }
        }
        .accessibilityIdentifier("chat.question.option." + option.label)
    }

    /// Что выбрано — после ответа.
    @ViewBuilder
    private func answeredSelection(index: Int, item: ChatQuestionItem) -> some View {
        let entry = question.answer?.first { $0.questionIndex == index }
        let labels = entry?.selected ?? []
        let own = entry?.custom ?? ""
        if !labels.isEmpty {
            Text("Выбрано: " + labels.joined(separator: ", "))
                .tfText(.meta)
                .foregroundStyle(Color.tfSub)
        }
        if !own.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            Text("Свой ответ: " + own)
                .tfText(.meta)
                .foregroundStyle(Color.tfSub)
        }
    }

    private var sendButton: some View {
        // Та же квадратная стеклянная кнопка, что в секретной пилюле.
        TFButton(isSending ? "Отправляю…" : "Отправить ответ",
                 variant: .glass,
                 isEnabled: draft.canSend && !isSending) {
            Task { await send() }
        }
        .accessibilityIdentifier("chat.question.send")
    }

    private func send() async {
        guard draft.canSend, !isSending else { return }
        isSending = true
        failure = nil
        defer { isSending = false }
        let entries = draft.entries().map {
            ChatQuestionAnswerEntry(questionIndex: $0.questionIndex,
                                    selected: $0.selected,
                                    custom: $0.custom)
        }
        // Клавиатуру — вниз сразу: курсор оставался в поле карточки, и опустить
        // её было нечем (владелец 06.11.2026).
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        do {
            try await onAnswer(entries, draft.trimmedNote)
            draft.markSubmitted()
            submitted = true
        } catch {
            failure = (error as? APIError)?.localizedDescription ?? error.localizedDescription
        }
    }
}

/// A genuine SwiftUI disclosure. Its state is local to the individual
/// approval, and collapsing it never changes the signed question or answer.
struct ApprovalCommandDisclosure: View {
    let details: String
    @State private var isExpanded = false

    var body: some View {
        DisclosureGroup(isExpanded: $isExpanded) {
            Text(verbatim: details)
                .tfText(.meta)
                .foregroundStyle(Color.tfText)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, TFSpacing.xs)
        } label: {
            Label("Команда и параметры", systemImage: "terminal")
                .tfText(.meta)
                .foregroundStyle(Color.tfSub)
                .frame(maxWidth: .infinity, minHeight: TFHitTarget.min, alignment: .leading)
        }
        .tint(Color.tfSub)
        .accessibilityIdentifier("chat.question.commandDetails")
    }
}
