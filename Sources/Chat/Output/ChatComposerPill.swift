import NewChatCore
import SwiftUI

/// Одна компактная пилюля над полем ввода (владелец 11.11.2026, как в T3
/// Code): «☑ 2/5 · 2 роли работают · 1 отложено ▾». Показывает только
/// непустые части; всё пусто — пилюли нет. Нажатие раскрывает панель вверх:
/// чек-лист плана, работающие исполнители (тап — их чат) и отложенные
/// сообщения владельца («Отправить сейчас» / «Убрать»). Пилюля живёт внутри
/// нижней панели ввода, поэтому лента под ней не двигается.
struct ChatComposerPill: View {
    let plans: [ChatWorkPlan]
    let members: [RoleChatMember]
    let status: ChatComposerStatus
    let onDeletePlan: ((ChatWorkPlan) -> Void)?
    let onOpenChat: (String) -> Void
    let onSendNow: (ChatComposerStatus.Queued) -> Void
    let onRemove: (ChatComposerStatus.Queued) -> Void
    /// Своя строка заголовка чек-листа: у сессий он «Список дел», у чатов
    /// ролей — как раньше («План · роль · …»). nil — как раньше.
    var planHeader: ((ChatWorkPlan) -> String)? = nil
    /// Идёт ход роли: в пилюле появляется сегмент «Стоп» (та же остановка,
    /// что кнопка в поле ввода).
    var onStop: (() -> Void)? = nil
    /// Кружок «вниз» стоит в том же ряду справа от пилюли.
    var showsScrollDown = false
    var onScrollDown: () -> Void = {}

    /// Сообщение принято, сервер ещё не прислал начало хода: «Отправлено»,
    /// не «Работает».
    var showsSent = false
    /// Идёт ход роли: пилюля есть всегда, с сегментом «Работает · 0:42».
    var isWorking = false
    var workStartedAt: Date? = nil
    /// Сессии (бета): вместо «Работает» — словечко кубика хода («Канитель…»),
    /// синхронно с ним (тот же `seed`). nil — как было, «Работает».
    var workingWordSeed: Int? = nil
    /// Зазор от пилюли до поля ввода. По умолчанию прежний; новый чат
    /// ставит вдвое меньше (владелец 20.11.2026).
    var bottomGap: CGFloat = TFSpacing.sm
    /// Линия под чек-листом в раскрытой панели. Новый чат её не рисует,
    /// когда под чек-листом нет секции «Работают» (владелец 20.11.2026).
    var showsPlanTrailingDivider = true
    var goal: ChatGoal? = nil
    var onPrepareGoalReplacement: ((String) -> Void)? = nil
    /// В ChatV1 словечко и таймер переехали в группу действий.
    var showsWorkingSegment = true
    var onResumeGoal: ((String) -> Void)? = nil
    var isResumingGoal = false
    var goalResumeError: String? = nil
    var onDismissGoal: ((String) -> Void)? = nil
    var isDismissingGoal = false
    var onOpenSecretInput: (() -> Void)? = nil
    var secretInputContent: AnyView? = nil
    var secretInputMaxHeight: CGFloat = 240
    var onCloseSecretInput: () -> Void = {}
    /// Открытый вопрос раскрывает эту же поверхность, не отдельную панель.
    var questionContent: AnyView? = nil
    /// Серверные связи только текущего живого хода; прочие чаты передают пустой список.
    var externalDelegations: [T3StepLink] = []
    @Environment(T3ExternalCatalogStore.self) private var t3Catalog: T3ExternalCatalogStore?
    @Environment(\.openRoute) private var openRoute

    /// Какая часть панели открыта. Каждый сегмент открывает своё (владелец
    /// 20.11.2026): план — планы, «роли» — работающих, «Работает» — всё, как раньше.
    private enum PanelPart { case all, plans, running, goal }
    @State private var openPart: PanelPart? = nil
    private var expanded: Bool { openPart != nil || secretInputContent != nil || questionContent != nil }
    @State private var secretInputContentHeight: CGFloat?
    @Namespace private var glassNamespace
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var showsBackground = false
    @State private var showsQueued = false
    /// Какое отложенное сообщение показано в окошке очереди: по одному.
    @State private var queuedIndex = 0

    private var running: [ChatComposerStatus.Running] { status.activeRunning }
    private var hasRunning: Bool { !running.isEmpty || !externalDelegations.isEmpty }
    private var runningCount: Int { running.count + externalDelegations.count }
    private var allRunningAreWorking: Bool { running.allSatisfy { $0.state == .working } }
    private var runningSectionTitle: String { externalDelegations.isEmpty ? (allRunningAreWorking ? "Работают" : "Вызовы ролей") : "Вызовы агентов" }
    private var runningSummary: String {
        if !externalDelegations.isEmpty { return "Агенты: \(runningCount)" }
        return allRunningAreWorking ? Self.runningText(running.count) : "Вызовы ролей: \(running.count)"
    }
    private var planTotal: Int { plans.reduce(0) { $0 + $1.items.count } }
    private var planDone: Int { plans.reduce(0) { $0 + $1.doneCount } }
    /// Пилюля никогда не тянется: при появлении кружка «вниз» она держит
    /// свой размер, пара «пилюля + кружок» стоит по центру (владелец 11.11.2026).
    private var stretches: Bool { false }
    private var hasWorkingSegment: Bool { isWorking && showsWorkingSegment }
    private var isEmpty: Bool {
        questionContent == nil && secretInputContent == nil && onOpenSecretInput == nil && goal == nil && !hasWorkingSegment && !(showsSent && !isWorking) && onStop == nil
            && plans.isEmpty && !hasRunning && status.queued.isEmpty && status.background.isEmpty
    }
    /// В панели есть что показать. Без этого раскрытая панель — пустая
    /// плашка с отступами, тонкая полоска на месте пилюли (владелец
    /// 20.11.2026: чек-лист выполнен и закрылся — осталась полоска).
    private var showsGoalPart: Bool { (openPart == .all || openPart == .goal) && goal != nil }
    private var showsPlansPart: Bool {
        (openPart == .all || openPart == .plans || openPart == .goal) && !plans.isEmpty
    }
    private var showsRunningPart: Bool { (openPart == .all || openPart == .running) && hasRunning }
    private var openPartHasContent: Bool { showsGoalPart || showsPlansPart || showsRunningPart }

    /// Нажатие на сегмент: открыть его часть панели или закрыть. Части без
    /// содержимого не открываются — иначе остаётся пустая плашка-полоска.
    private func togglePart(_ part: PanelPart) {
        withAnimation(TFMotion.animation(TFMotion.standard, reduceMotion: reduceMotion)) {
            if openPart == part { openPart = nil; return }
            let hasContent: Bool
            switch part {
            case .all: hasContent = goal != nil || !plans.isEmpty || hasRunning
            case .plans: hasContent = !plans.isEmpty
            case .running: hasContent = hasRunning
            case .goal: hasContent = goal != nil
            }
            openPart = hasContent ? part : nil
        }
    }

    var body: some View {
        if isEmpty {
            // Без пилюли кружок — по центру над полем ввода, как в T3 Code
            // (владелец 11.11.2026). Кружок занимает свой ряд: висящий в
            // overlay нулевой высоты он был вне панели и не нажимался
            // (владелец 11.11.2026: «кружочек не работает»).
            if showsScrollDown {
                ChatScrollToBottomButton(action: onScrollDown)
                    .frame(maxWidth: .infinity, minHeight: TFHitTarget.min)
                    .padding(.bottom, TFSpacing.xs)
            } else {
                Color.clear.frame(height: 0)
            }
        } else {
            // Пилюля сама раскрывается в чек-лист и сворачивается обратно в
            // пилюлю — одно стекло перетекает (glassEffectID), без отдельной
            // плашки над пилюлей (владелец 11.11.2026: «пилюля должна сразу
            // раскрывать чек-лист… а не плашка, на которую надо нажать»).
            TFGlassGroup(spacing: TFSpacing.sm) {
                if secretInputContent != nil || questionContent != nil || openPartHasContent {
                    Group {
                        if let secretInputContent {
                            secretInputPanel(secretInputContent)
                        } else if let questionContent {
                            questionContent
                        } else {
                            panel
                        }
                    }
                        // Раскрытие идёт из пилюли: масштаб от неё, а не «фейд
                        // из воздуха» — так поверхность читается как один слой
                        // (HIG: движение начинается там, где было нажатие).
                        .transition(.asymmetric(
                            insertion: .scale(scale: 0.92, anchor: .bottom).combined(with: .opacity),
                            removal: .opacity
                        ))
                        .tfGlassID("pill", in: glassNamespace)
                } else {
                    // Кружок на фиксированном расстоянии от пилюли, стекло не
                    // сливается (как в T3 Code, владелец 11.11.2026).
                    HStack(spacing: TFSpacing.md) {
                        // Пилюля по центру над полем ввода (владелец 11.11.2026).
                        Spacer(minLength: 0)
                        pill
                        if showsScrollDown {
                            ChatScrollToBottomButton(action: onScrollDown, glassNamespace: glassNamespace)
                        }
                        Spacer(minLength: 0)
                    }
                    // Ряд всегда высотой кружка: пилюля не подпрыгивает от
                    // поля ввода, когда кружок появляется (владелец 11.11.2026).
                    .frame(minHeight: TFHitTarget.min)
                }
            }
            .animation(TFMotion.animation(TFMotion.standard, reduceMotion: reduceMotion), value: expanded)
            .animation(TFMotion.animation(TFMotion.standard, reduceMotion: reduceMotion), value: stretches)
            .animation(TFMotion.animation(TFMotion.standard, reduceMotion: reduceMotion), value: showsScrollDown)
            .animation(TFMotion.animation(TFMotion.standard, reduceMotion: reduceMotion), value: segmentKey)
            // Содержимое панели исчезло (план выполнен и убран, роли закончили):
            // забываем «раскрыто», иначе панель раскроется пустой или сама
            // выскочит открытой при следующем плане.
            .onChange(of: openPartHasContent) { _, has in
                if !has { openPart = nil }
            }
            .frame(maxWidth: .infinity, alignment: .center)
            .padding(.horizontal, TFSpacing.lg)
            // Зазор до поля ввода (владелец 15.11.2026: «чуть-чуть побольше»).
            .padding(.bottom, bottomGap)
        }
    }

    // MARK: Пилюля

    /// Высота пилюли — ниже поля ввода (владелец 11.11.2026: «чуть поуже по высоте»).
    static let segmentHeight: CGFloat = 36

    /// Плавающая стеклянная капсула из сегментов через тонкие разделители:
    /// [люди · «Работают 2 роли»] | [Стоп] | [☑ 2/5] | [1 отложено].
    private var pill: some View {
        // Два вида пилюли (владелец 12.11.2026): полный — словами, компактный —
        // значками и цифрами. Пилюля не шире места между краями экрана:
        // показывается первый вид, который влезает, и чат не растягивается.
        // Три ступени по ширине телефона (владелец 12.11.2026: «что сможет
        // помещаться, то и помещается»): всё словами; «Работает» словами, а
        // остальное значками и числами; всё значками и числами.
        ViewThatFits(in: .horizontal) {
            pillBody(compact: false)
            pillBody(compact: true, keepsWorkingText: true)
            pillBody(compact: true)
        }
        .tfSheet(isPresented: $showsBackground) {
            NavigationStack {
                List {
                    if status.background.isEmpty {
                        Text("В этом чате нет фоновых операций")
                    }
                    ForEach(status.background) { job in
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Text(job.title).tfText(.body).fontWeight(.semibold)
                                Spacer()
                                Text(job.role).tfText(.meta).foregroundStyle(Color.tfSub)
                            }
                            if let description = job.description, !description.isEmpty {
                                Text(description).tfText(.body)
                            }
                            if let stage = job.stage, !stage.isEmpty {
                                Text(stage).tfText(.meta).foregroundStyle(Color.tfSub)
                            }
                            if let percent = job.progressPercent {
                                ProgressView(value: Double(percent), total: 100)
                                    .animation(.easeInOut(duration: 0.6), value: percent)
                            } else if job.state == "running" {
                                // Полоса без процента — осознанно indeterminate (не спиннер загрузки).
                                ProgressView().progressViewStyle(.linear) // design-system-guard: ignore
                            }
                            Text(job.command).tfText(.body).textSelection(.enabled).lineLimit(4)
                            if let tail = job.tail, !tail.isEmpty {
                                ScrollView {
                                    Text(tail)
                                        .tfText(.meta)
                                        .monospaced()
                                        .textSelection(.enabled)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                }
                                .frame(maxHeight: 160)
                            } else if job.state == "running" {
                                Text("Вывода пока нет").tfText(.meta).foregroundStyle(Color.tfSub)
                            }
                            TimelineView(.periodic(from: .now, by: 1)) { context in
                                let seconds = Int(max(0, job.durationMs ?? (context.date.timeIntervalSince1970 * 1000 - job.startedAt)) / 1000)
                                Text("\(seconds) с" + (job.exitCode.map { " · код \($0)" } ?? ""))
                                    .tfText(.meta).foregroundStyle(Color.tfSub)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                }
                .navigationTitle("Фоновые операции")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Готово") { showsBackground = false }
                    }
                }
            }
            .presentationDetents([.medium])
            .presentationDragIndicator(.visible)
        }
    }

    private func pillBody(compact: Bool, keepsWorkingText: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 0) {
                let segments = segmentViews(compact: compact, keepsWorkingText: keepsWorkingText)
                ForEach(Array(segments.enumerated()), id: \.offset) { index, segment in
                    if index > 0 {
                        Rectangle().fill(Color.tfStroke).frame(width: 1, height: 16)
                    }
                    segment
                }
            }
        }
        .frame(maxWidth: stretches ? .infinity : nil, alignment: .leading)
        // Высота пилюли зафиксирована: она не зависит от числа сегментов
        // (владелец 15.11.2026: «должна быть ровно такой, какая она есть»).
        .frame(height: Self.segmentHeight)
        .voiceCapsuleSurface()
        .tfGlassID("pill", in: glassNamespace)
        .fixedSize(horizontal: !stretches, vertical: true)
        .accessibilityIdentifier("chat.composerPill")
    }

    /// Состав сегментов: при его смене пилюля плавно меняет ширину.
    private var segmentKey: [Bool] {
        [showsSent && !isWorking, hasWorkingSegment, hasRunning, onStop != nil, !plans.isEmpty, !status.queued.isEmpty, goal != nil, onOpenSecretInput != nil]
    }

    private func segmentViews(compact: Bool, keepsWorkingText: Bool = false) -> [AnyView] {
        var views: [AnyView] = []
        if let onOpenSecretInput {
            views.append(AnyView(secretInputSegment(compact: compact, action: onOpenSecretInput)))
        }
        if let goal { views.append(AnyView(goalSegment(goal, compact: compact))) }
        if showsSent, !isWorking {
            views.append(AnyView(segment(symbol: "paperplane",
                                         text: "Отправлено",
                                         id: "sent",
                                         part: .all,
                                         label: "Отправлено")))
        }
        if hasWorkingSegment { views.append(AnyView(workingSegment(compact: compact && !keepsWorkingText))) }
        if hasRunning {
            views.append(AnyView(segment(symbol: "person.2",
                                         text: compact ? "\(runningCount)" : runningSummary,
                                         id: "running", part: .running, label: runningSummary)))
        }
        if let onStop {
            views.append(AnyView(
                Button(action: onStop) {
                    Group {
                        if compact { Image(systemName: "stop.fill") } else { Text("Стоп") }
                    }
                    .padding(.horizontal, TFSpacing.md).frame(height: Self.segmentHeight)
                    .tfText(.meta).foregroundStyle(Color.tfChatText).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Стоп")
                .accessibilityIdentifier("chat.composerPill.stop")
            ))
        }
        if !plans.isEmpty {
            views.append(AnyView(
                segment(symbol: planDone == planTotal ? "checkmark.square.fill" : "checklist",
                        text: "\(planDone)/\(planTotal)", id: "plan", part: .plans)
                    .contextMenu {
                        if let onDeletePlan {
                            ForEach(plans, id: \.roleID) { plan in
                                let title = planHeader?(plan) ?? members.first { $0.id == plan.roleID }?.name ?? plan.roleID
                                Button(plans.count == 1 ? "Удалить чек-лист" : "Удалить: " + title,
                                       systemImage: "trash", role: .destructive) { onDeletePlan(plan) }
                            }
                        }
                    }
            ))
        }
        if !status.queued.isEmpty {
            views.append(AnyView(queuedSegment(compact: compact)))
        }
        if !status.background.isEmpty {
            views.append(AnyView(
                Button { showsBackground = true } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "terminal") // design-system-guard: ignore — фоновые команды
                        Text(compact ? "\(status.background.count)" : "Фон · \(status.background.count)")
                    }
                    .padding(.horizontal, TFSpacing.md)
                    .frame(height: Self.segmentHeight)
                    .tfText(.meta)
                    .foregroundStyle(Color.tfChatText)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Фоновые операции этого чата")
                .accessibilityIdentifier("chat.composerPill.background")
            ))
        }
        return views
    }

    private func secretInputSegment(compact: Bool, action: @escaping () -> Void) -> some View {
        Button {
            secretInputContentHeight = nil
            withAnimation(TFMotion.animation(TFMotion.standard, reduceMotion: reduceMotion), action)
        } label: {
            HStack(spacing: TFSpacing.xs) {
                Image(systemName: "lock.shield").accessibilityHidden(true)
                if !compact { Text("Ввести секрет").lineLimit(1) }
            }
            .tfText(.meta)
            .foregroundStyle(Color.tfChatText)
            .padding(.horizontal, TFSpacing.md)
            .frame(height: Self.segmentHeight)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Ввести секрет")
        .accessibilityHint("Раскрыть защищённое поле ввода в чате")
        .accessibilityIdentifier("chat.composerPill.secretInput")
    }

    private func goalSegment(_ goal: ChatGoal, compact: Bool) -> some View {
        Button { togglePart(.goal) } label: {
            VStack(alignment: .leading, spacing: 0) {
                Text(verbatim: goal.text)
                    .tfText(.meta)
                    .foregroundStyle(Color.tfChatText)
                    .lineLimit(1)
                Text(goal.statusTitle)
                    .tfText(.caption)
                    .foregroundStyle(Color.tfSub)
                    .lineLimit(1)
            }
            .frame(maxWidth: compact ? 86 : 152, alignment: .leading)
            .padding(.horizontal, compact ? TFSpacing.xs : TFSpacing.md)
            .frame(height: Self.segmentHeight)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Цель: \(goal.text). \(goal.statusTitle)")
        .accessibilityHint("Показать цель и чек-лист")
        .accessibilityIdentifier("chat.composerPill.goal")
        .contextMenu { goalDismissAction(goal) }
    }

    @ViewBuilder private func goalDismissAction(_ goal: ChatGoal) -> some View {
        if goal.status.canDismiss, let onDismissGoal {
            Button("Убрать цель", systemImage: "trash", role: .destructive) {
                onDismissGoal(goal.id)
            }
            .disabled(isDismissingGoal || isResumingGoal)
        }
    }

    /// «Работает» или, когда ход идёт, словечко кубика на этот момент.
    /// Список слов и перебор — `TFActivityWords`, секундомер —
    /// `ChatComposerWorkStatus` (чистая логика, проверяется на хосте).
    private func workingTitle(at date: Date) -> String {
        guard let seed = workingWordSeed else { return "Работает" }
        return TFActivityStatus.word(at: date, seed: seed) + "…"
    }

    /// «Работает · 0:42»: значок пульсирует, таймер тикает раз в секунду
    /// только здесь — лента и остальная пилюля не перерисовываются.
    private func workingSegment(compact: Bool) -> some View {
        Button {
            togglePart(.all)
        } label: {
            HStack(spacing: TFSpacing.xs) {
                // В сессиях вместо значка — только словечко (владелец 13.11.2026).
                if workingWordSeed == nil {
                    Image(systemName: "brain")
                        .symbolEffect(.pulse, options: .repeating)
                        .accessibilityHidden(true)
                }
                if let start = workStartedAt {
                    TimelineView(.periodic(from: .now, by: 1)) { context in
                        Text(compact ? Self.clock(from: start, to: context.date)
                                     : "\(workingTitle(at: context.date)) · \(Self.clock(from: start, to: context.date))")
                            .monospacedDigit()
                    }
                } else {
                    TimelineView(.periodic(from: .now, by: 1)) { context in
                        Text(workingTitle(at: context.date))
                    }
                }
            }
            .lineLimit(1)
            .tfText(.meta)
            .foregroundStyle(Color.tfChatText)
            .padding(.horizontal, TFSpacing.md)
            .frame(height: Self.segmentHeight)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("chat.composerPill.working")
    }

    static func clock(from start: Date, to now: Date) -> String {
        ChatComposerWorkStatus.clock(from: start, to: now)
    }

    /// Ярлычок отложенных сообщений: значок и счётчик; тап открывает окошко
    /// с полным текстом и кнопками «Отправить сейчас» / «Убрать».
    private func queuedSegment(compact: Bool) -> some View {
        Button { showsQueued = true } label: {
            HStack(spacing: TFSpacing.xs) {
                Image(systemName: "bubble.left").accessibilityHidden(true)
                Text(compact ? "\(status.queued.count)"
                     : (status.queued.count == 1 ? "1 сообщение" : "\(status.queued.count) сообщ.")).lineLimit(1)
            }
            .tfText(.meta)
            .foregroundStyle(Color.tfChatText)
            .padding(.horizontal, TFSpacing.md)
            .frame(height: Self.segmentHeight)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Отложено сообщений: \(status.queued.count)")
        .accessibilityIdentifier("chat.composerPill.queued")
        .popover(isPresented: $showsQueued) {
            queuedSheet
                .presentationCompactAdaptation(.popover)
        }
        .onChange(of: status.queued.isEmpty) { _, empty in if empty { showsQueued = false } }
    }

    /// Отложенные сообщения по одному: «1 из 3» и стрелки между ними
    /// (владелец 20.11.2026). Стрелки — не строка списка, а листание.
    private var queuedSheet: some View {
        let items = status.queued
        let index = min(queuedIndex, max(0, items.count - 1))
        return VStack(alignment: .leading, spacing: TFSpacing.xs) {
            if items.count > 1 {
                HStack {
                    Button { queuedIndex = max(0, index - 1) } label: {
                        Image(systemName: "chevron.left") // design-system-guard: ignore
                            .frame(width: TFHitTarget.min, height: TFHitTarget.min)
                    }
                    .disabled(index == 0)
                    .accessibilityLabel("Предыдущее")
                    Spacer(minLength: 0)
                    Text("\(index + 1) из \(items.count)")
                        .tfText(.meta)
                        .foregroundStyle(Color.tfSub)
                    Spacer(minLength: 0)
                    Button { queuedIndex = min(items.count - 1, index + 1) } label: {
                        Image(systemName: "chevron.right") // design-system-guard: ignore
                            .frame(width: TFHitTarget.min, height: TFHitTarget.min)
                    }
                    .disabled(index >= items.count - 1)
                    .accessibilityLabel("Следующее")
                }
                .buttonStyle(.plain)
                .foregroundStyle(Color.tfText)
                .padding(.horizontal, TFSpacing.sm)
                .accessibilityIdentifier("chat.composerPill.queuedPager")
            }
            ScrollView {
                if items.indices.contains(index) { queuedRow(items[index]) }
            }
            // Несколько сообщений: высота окошка одна, стрелки не уезжают
            // между короткими и длинными текстами. Одно сообщение — по тексту.
            .frame(height: items.count > 1 ? 130 : nil)
        }
        .padding(.vertical, TFSpacing.sm)
        .frame(minWidth: 280, idealWidth: 320, maxHeight: 360)
    }

    /// Сегмент-кнопка: нажатие раскрывает и сворачивает панель.
    private func segment(symbol: String?, text: String, id: String, part: PanelPart, label: String? = nil) -> some View {
        Button {
            togglePart(part)
        } label: {
            HStack(spacing: TFSpacing.xs) {
                if let symbol { Image(systemName: symbol).accessibilityHidden(true) }
                Text(text).lineLimit(1)
            }
            .tfText(.meta)
            .foregroundStyle(Color.tfChatText)
            .padding(.horizontal, TFSpacing.md)
            // Одна высота у всех сегментов: с чек-листом пилюля раньше
            // подрастала до 44 и становилась выше (владелец 15.11.2026).
            .frame(height: Self.segmentHeight)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label ?? text)
        .accessibilityValue(openPart == part ? "Раскрыто" : "Свёрнуто")
        .accessibilityIdentifier("chat.composerPill.\(id)")
    }

    /// «Работает 1 роль», «Работают 2 роли», «Работают 5 ролей».
    static func runningText(_ count: Int) -> String {
        let n = count % 100
        let last = count % 10
        if n < 11 || n > 14 {
            if last == 1 { return "Работает \(count) роль" }
            if (2...4).contains(last) { return "Работают \(count) роли" }
        }
        return "Работают \(count) ролей"
    }

    // MARK: Раскрытая панель

    private func secretInputPanel(_ content: AnyView) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                withAnimation(TFMotion.animation(TFMotion.tap, reduceMotion: reduceMotion), onCloseSecretInput)
            } label: {
                HStack(spacing: TFSpacing.xs) {
                    Label("Защищённый ввод", systemImage: "lock.shield")
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.down")
                }
                .tfText(.meta)
                .foregroundStyle(Color.tfSub)
                .frame(minHeight: TFHitTarget.min)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Свернуть защищённый ввод")
            .accessibilityIdentifier("chat.composerPill.secretInput.collapse")

            ScrollView {
                content
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.bottom, TFSpacing.sm)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { secretInputContentHeight = $0 }
            }
            .frame(height: min(secretInputContentHeight ?? secretInputMaxHeight, secretInputMaxHeight))
            .scrollBounceBehavior(.basedOnSize)
            .scrollIndicators(.hidden)
        }
        .padding(.horizontal, TFSpacing.lg)
        .frame(maxWidth: .infinity, alignment: .leading)
        .voiceRoundedSurface(cornerRadius: TFRadius.xl)
    }

    private var panel: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let onOpenSecretInput {
                secretInputSegment(compact: false, action: onOpenSecretInput)
            }
            if showsGoalPart, let goal {
                goalDetails(goal)
            }
            if showsPlansPart {
                // Чек-лист открыт сразу; нажатие на строку плана сворачивает
                // всё обратно в пилюлю.
                ChatWorkPlanRows(plans: plans, members: members,
                                 initiallyExpanded: true,
                                 onDelete: onDeletePlan,
                                 onHeaderTap: collapse,
                                 headerText: planHeader,
                                 trailingDivider: showsPlanTrailingDivider || showsRunningPart)
            }
            if showsRunningPart {
                if !showsPlansPart && !showsGoalPart {
                    Button(action: collapse) {
                        HStack {
                            section(runningSectionTitle)
                            Spacer(minLength: 0)
                            Image(systemName: "chevron.down")
                                .tfText(.meta)
                                .foregroundStyle(Color.tfDim)
                                .padding(.trailing, TFSpacing.lg)
                                .padding(.top, TFSpacing.sm)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Свернуть")
                } else {
                    section(runningSectionTitle)
                }
                ForEach(running) { item in
                    TFListRow(title: runningLine(item), titleStyle: .action,
                              verticalPadding: 0, minHeight: TFHitTarget.min,
                              chevron: .shown) { onOpenChat(item.chatID) }
                        .accessibilityIdentifier("chat.composerPill.running.\(item.chatID)")
                }
                ForEach(externalDelegations, id: \.delegationId) { link in
                    let host = t3Catalog?.hosts.first { $0.host.id == link.hostId }
                    let provider = host?.providers.first { $0.instanceId == link.providerInstanceId }
                    TFListRow(
                        leading: AnyView(T3DriverIcon(driver: provider?.driver ?? "", side: 22)),
                        title: provider?.displayName ?? link.providerInstanceId,
                        subtitle: (host?.host.label ?? link.hostId) + " · " +
                            T3Presentation.status(T3DelegationPresentation.statusTitle(link.status)),
                        titleStyle: .action, verticalPadding: 0,
                        minHeight: TFHitTarget.min, chevron: .shown
                    ) {
                        collapse()
                        openRoute?(.t3Thread(hostID: link.hostId, threadID: link.threadId))
                    }
                    .accessibilityIdentifier("chat.composerPill.t3.\(link.delegationId)")
                }
            }
        }
        .padding(.vertical, TFSpacing.xs)
        .frame(maxWidth: .infinity, alignment: .leading)
        .voiceRoundedSurface(cornerRadius: TFRadius.xl)
    }

    private func goalDetails(_ goal: ChatGoal) -> some View {
        VStack(alignment: .leading, spacing: TFSpacing.xs) {
            Button(action: collapse) {
                HStack {
                    Text("Цель · " + goal.statusTitle)
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.down") // design-system-guard: ignore — закрытие панели
                }
                .tfText(.meta)
                .foregroundStyle(Color.tfSub)
                .frame(minHeight: TFHitTarget.min)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint("Свернуть цель")
            .contextMenu { goalDismissAction(goal) }
            ScrollView {
                VStack(alignment: .leading, spacing: TFSpacing.sm) {
                    Text(verbatim: goal.text)
                        .tfText(.body)
                        .foregroundStyle(Color.tfText)
                        .textSelection(.enabled)
                    if let criterion = goal.criterion, !criterion.isEmpty {
                        Text("Критерий: " + criterion)
                            .tfText(.meta)
                            .foregroundStyle(Color.tfSub)
                    }
                    if let detail = goal.detail, !detail.isEmpty {
                        Text(verbatim: detail)
                            .tfText(.meta)
                            .foregroundStyle(Color.tfSub)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollBounceBehavior(.basedOnSize)
            .frame(maxHeight: 128)
            .fixedSize(horizontal: false, vertical: true)
            if goal.status.canResume, let onResumeGoal {
                TFButton(isResumingGoal ? "Запускаю…" : "Продолжить", icon: "play.fill") {
                    onResumeGoal(goal.id)
                }
                .disabled(isResumingGoal)
                .accessibilityIdentifier("chat.composerPill.goal.resume")
                if let goalResumeError {
                    Text(goalResumeError)
                        .tfText(.meta)
                        .foregroundStyle(Color.tfSub)
                }
            }
            if let onPrepareGoalReplacement, goal.status != .completed {
                Button("Подготовить замену цели") {
                    collapse()
                    onPrepareGoalReplacement(goal.id)
                }
                .tfText(.meta)
                .foregroundStyle(Color.tfText)
                .frame(minHeight: TFHitTarget.min, alignment: .leading)
            }
        }
        .padding(.horizontal, TFSpacing.lg)
        .padding(.bottom, TFSpacing.sm)
    }

    private func collapse() {
        // Закрытие по тапу — короткий отклик (HIG: отклик на нажатие короче
        // раскрытия), открытие остаётся основной пружиной.
        withAnimation(TFMotion.animation(TFMotion.tap, reduceMotion: reduceMotion)) { openPart = nil }
    }

    private func section(_ title: String) -> some View {
        Text(title)
            .tfText(.meta)
            .foregroundStyle(Color.tfSub)
            .padding(.horizontal, TFSpacing.lg)
            .padding(.top, TFSpacing.sm)
    }

    private func runningLine(_ item: ChatComposerStatus.Running) -> String {
        let task = item.title.flatMap { $0.isEmpty ? nil : $0 }
        switch item.state {
        case .waiting: return task.map { "\(item.name) — ждёт: \($0)" } ?? "\(item.name) — ждёт"
        default: return task.map { "\(item.name) — работает над \($0)" } ?? "\(item.name) — работает"
        }
    }

    private func queuedRow(_ item: ChatComposerStatus.Queued) -> some View {
        VStack(alignment: .leading, spacing: TFSpacing.xs) {
            Text(item.text)
                .tfText(.action)
                .foregroundStyle(Color.tfText)
                .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: TFSpacing.sm) {
                Button("Отправить сейчас") { onSendNow(item) }
                    .tfText(.meta)
                    // Белым, как обычный текст (владелец 20.11.2026), не синим.
                    .foregroundStyle(Color.tfText)
                    .accessibilityIdentifier("chat.composerPill.sendNow.\(item.messageID)")
                Spacer(minLength: 0)
                Button { onRemove(item) } label: {
                    Image(systemName: "xmark")
                        .frame(width: TFHitTarget.min, height: TFHitTarget.min)
                }
                .foregroundStyle(Color.tfSub)
                .accessibilityLabel("Убрать")
                .accessibilityIdentifier("chat.composerPill.remove.\(item.messageID)")
            }
        }
        .padding(.horizontal, TFSpacing.lg)
        .padding(.vertical, TFSpacing.xs)
    }
}

