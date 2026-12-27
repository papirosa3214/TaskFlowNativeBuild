import SwiftUI
import UIKit

// Аватарки ролей на экране «Чаты» — как истории в Telegram (владелец
// 12.11.2026: «разместить наверху как в Telegram… когда оттягивал, они
// вылазили и вставали в полосу над поиском»; «сделай с нуля»).
//
// В покое пять кружков лежат стопкой слева от заголовка. Над пилюлей разделов в
// ленте есть место под ряд, но лента стоит прокрученной ровно на его высоту —
// ряд спрятан под шапкой. Потяг вниз прокручивает к ряду, и кружки по ходу
// пальца вылетают из стопки на свои места; прокрутка вверх уводит их обратно.
// Отпустил — лента доводит ряд с учётом расстояния и скорости жеста (`ChatStoriesSnap`).
//
// Полёт рисует слой поверх экрана (`ChatStoriesFlight`): из ленты кружок в
// шапку не попадёт — его срежет затухание верхнего края. Когда ряд раскрыт
// целиком, слой уступает место настоящему ряду в ленте (`ChatStoriesRow`) —
// его можно листать вбок, если ролей больше, чем влезает.
//
// Положение прокрутки живёт в `ChatStoriesMotion`, а не в `@State` экрана:
// так кадр полёта перерисовывает только слой и ряд, а список чатов — нет.
//
// Кружок — тот же `RoleMemberAvatar`, что у строки роли в списке.
// `TFTeamAvatarStack` не подошёл: это неподвижная стопка бригады плана,
// кружки из неё не вылетают.

/// Роль в ряду: кто, как выглядит и идёт ли у неё сейчас ход.
struct ChatStory: Identifiable, Equatable {
    let id: String
    let name: String
    let member: RoleChatMember
    /// Роль прямо сейчас работает — вокруг кружка цветное кольцо.
    let working: Bool
    var communicationLinks: [ChatRoomsSnapshot.CommunicationLink] = []
    var t3Driver: String? = nil
    var t3LegacyRoleIDs: [String] = []

    static func == (lhs: ChatStory, rhs: ChatStory) -> Bool {
        lhs.id == rhs.id && lhs.name == rhs.name && lhs.working == rhs.working
            && lhs.member.avatarURL == rhs.member.avatarURL
            && lhs.t3Driver == rhs.t3Driver && lhs.t3LegacyRoleIDs == rhs.t3LegacyRoleIDs
    }
}

extension ChatStory {
    /// Тап в «Чатах» открывает разговоры роли даже без активного главного треда.
    var destination: AppRoute {
        if let t3Driver { return .t3Agent(driver: t3Driver, legacyRoleIDs: t3LegacyRoleIDs) }
        return .chatRole(id: id)
    }
}

/// Размеры ряда. Слой полёта и настоящий ряд считают места по одним числам,
/// иначе в момент подмены кружки дёрнутся.
enum ChatStoriesLayout {
    /// Кружок в ряду.
    /// Кружок в ряду — 68 pt (владелец 12.11.2026: «совсем маленькие, увеличить»;
    /// было 52).
    static let avatar = TFAvatar.Size.taskList
    /// Кружок вместе с кольцом.
    static let box: CGFloat = avatar.rawValue + 8
    /// Визуальный диаметр стопки (включая рамку) и отдельная зона касания.
    static let stackSize: CGFloat = 38
    static let stackTapHeight: CGFloat = 44
    /// Шаг кружков в стопке (они наезжают друг на друга).
    static let stackStep: CGFloat = 15
    /// Сколько кружков лежит в стопке (владелец 12.11.2026: «не три, а пять»).
    static let stackCount = 5

    static func stackWidth(count: Int) -> CGFloat {
        stackSize + CGFloat(max(count - 1, 0)) * stackStep
    }

    /// Ширина места одной роли в ряду.
    static let cell: CGFloat = 80
    static let topPadding: CGFloat = TFSpacing.xs
    static let nameGap: CGFloat = 0
    static let nameHeight: CGFloat = 18
    static let bottomPadding: CGFloat = TFSpacing.xs
    /// Отступ ряда слева: кружок первой роли стоит по краю текста списка.
    static let leading: CGFloat = max(0, TFSpacing.screenHorizontal - (cell - box) / 2)
    static let rowHeight: CGFloat = topPadding + box + nameGap + nameHeight + bottomPadding
    /// Зазор от полоски проектов до первой сессии (владелец 13.11.2026:
    /// «первые сессии чуть-чуть пониже, где-то на 10 пунктов»).
    static let listTopGap: CGFloat = 10

    /// Центр кружка `index` в раскрытом ряду, по горизонтали.
    static func rowCenterX(_ index: Int) -> CGFloat {
        leading + cell * CGFloat(index) + cell / 2
    }
}

/// Где сейчас лента: сколько из ряда видно. Пишет `onScrollGeometryChange`
/// экрана, читают только слой полёта и ряд.
@Observable
final class ChatStoriesMotion {
    /// Прокрутка ленты от её верха (0 — ряд раскрыт, `rowHeight` — спрятан).
    var offset: CGFloat = ChatStoriesLayout.rowHeight
    /// Верхний отступ ленты: строка состояния плюс шапка.
    var topInset: CGFloat = 0
    /// Палец сейчас ведёт ленту (фаза `.interacting`).
    var isTracking = false

    /// Порог изменения прокрутки, ниже которого вид не перерисовывается.
    /// Событие геометрии приходит каждый кадр с дробными долями: без порога
    /// слой кружков перерисовывался на доли точки — лишняя работа на каждом
    /// кадре скролла (разбор 07.12.2026).
    static let offsetEpsilon: CGFloat = 0.1

    /// Кадр прокрутки → состояние движения. Пишет только экран; пишем через
    /// метод, чтобы мелочь меньше порога не будила наблюдение.
    func update(offset newOffset: CGFloat, topInset newTopInset: CGFloat) {
        if abs(newOffset - offset) >= Self.offsetEpsilon { offset = newOffset }
        if abs(newTopInset - topInset) >= Self.offsetEpsilon { topInset = newTopInset }
    }
    /// Ленту уже поставили в покой «ряд спрятан». Делается один раз.
    @ObservationIgnored var initialPlacement = ChatStoriesInitialPlacement()
    @ObservationIgnored var remembersCurrentDrag = false
    var horizontalOffset: CGFloat = 0
    var toolbarStackFrame: CGRect = .zero
    /// Наибольшая виденная высота ленты: из неё считается нижний отступ.
    @ObservationIgnored var fullHeight: CGFloat = 0
    /// Фиксируем начало касания и конечную точку пальца, не кадры инерции.
    @ObservationIgnored var dragStart: CGFloat?
    @ObservationIgnored var dragRelease: CGFloat?

    /// 0 — кружки в стопке, 1 — в ряду. Первые точки движения ленты их не трогают.
    var progress: CGFloat {
        StoryAvatarProgress.progress(offset: offset, rowHeight: ChatStoriesLayout.rowHeight)
    }
}

/// Нативная доводка у края ряда использует фактический жест, не один прогноз инерции.
struct ChatStoriesSnap: ScrollTargetBehavior {
    var rowHeight: CGFloat
    /// Для короткого списка ограничиваем ход высотой ряда; длинный свободен.
    /// Строки не прячутся под панелью: список возвращается к панели
    /// (владелец 12.11.2026: «не должен заезжать за эту панельку»).
    var limit: CGFloat? = nil
    var motion: ChatStoriesMotion? = nil
    var wasExpanded = false

    func updateTarget(_ target: inout ScrollTarget, context: TargetContext) {
        guard rowHeight > 0 else { return }
        let y = target.rect.minY
        let policy = ChatStoriesScrollPolicy(rowHeight: rowHeight, limit: limit)
        guard let motion, let start = motion.dragStart else {
            // Восстановление позиции и тап по стопке уже указывают точный край.
            if let limit { target.rect.origin.y = min(y, limit) }
            return
        }
        target.rect.origin.y = policy.gestureTarget(
            projected: y, start: start, release: motion.dragRelease ?? motion.offset,
            speed: context.velocity.dy, wasExpanded: wasExpanded)
    }
}

/// Кружок роли с кольцом «работает».
struct ChatStoryAvatar: View {
    let story: ChatStory
    /// Тёмная обводка, которая отделяет кружки друг от друга в стопке.
    var outline: CGFloat = 0

    @ViewBuilder private var portrait: some View {
        let role = story.member.roleKey ?? RoleAvatarAsset.role(forUserID: story.id)
        if let driver = story.t3Driver, T3Catalog.driverIconAsset(driver) != nil {
            T3DriverIcon(driver: driver, side: ChatStoriesLayout.avatar.rawValue, avatar: true)
        } else if let motion = RoleAvatarAsset.externalMotion(for: role) {
            TFRolePortrait(
                role: role, imageAsset: motion.imageAsset,
                loopName: motion.loopName, side: ChatStoriesLayout.avatar.rawValue,
                playsLoopOverCustomPhoto: true
            )
        } else {
            RoleMemberAvatar(member: story.member, size: ChatStoriesLayout.avatar)
        }
    }

    var body: some View {
        ZStack {
            if story.working {
                Circle()
                    .strokeBorder(
                        LinearGradient(colors: [Color.tfGreen, Color.tfBlue],
                                       startPoint: .topTrailing, endPoint: .bottomLeading),
                        lineWidth: 2.5)
            }
            portrait
                // Кружок не растёт и не сжимается вслед за системным размером
                // текста: место под него в ряду постоянное (76), и на телефоне
                // с мелким текстом кружок выходил 54 pt — вокруг пустота, до
                // подписи большой зазор (владелец 12.11.2026, скриншот).
                .environment(\.dynamicTypeSize, .large)
                .background {
                    Circle()
                        .fill(Color.tfBackground)
                        .padding(-3)
                        .opacity(outline)
                }
        }
        .frame(width: ChatStoriesLayout.box, height: ChatStoriesLayout.box)
        .overlay(alignment: .topTrailing) {
            if !story.communicationLinks.isEmpty {
                ChatStoryCommunicationBadge(pairs: Array(Set(story.communicationLinks.map(\.pair))).sorted())
            }
        }
    }
}

/// Подпись под кружком.
struct ChatStoryName: View {
    let name: String

    var body: some View {
        Text(name)
            .tfText(.caption)
            .foregroundStyle(Color.tfSub)
            .lineLimit(1)
            .truncationMode(.tail)
            .frame(width: ChatStoriesLayout.cell - 6, height: ChatStoriesLayout.nameHeight)
    }
}

/// Настоящий ряд над пилюлей. В конце движения он подхватывает слой полёта,
/// сохраняя позицию горизонтальной прокрутки.
struct ChatStoriesRow: View {
    let stories: [ChatStory]
    let motion: ChatStoriesMotion
    /// Дополнительный отступ слева: во вложенном списке чатов над рядом стоит
    /// системная кнопка назад, и первый кружок уходил под неё.
    var leadingInset: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let layers = ChatStoriesAvatarLayers(offset: motion.offset, progress: motion.progress, reduceMotion: reduceMotion)
        let interactive = layers.row == 1
        ScrollView(.horizontal) {
            HStack(spacing: 0) {
                ForEach(stories) { story in
                    NavigationLink(value: story.destination) {
                        VStack(spacing: ChatStoriesLayout.nameGap) {
                            ChatStoryAvatar(story: story)
                            ChatStoryName(name: story.name)
                        }
                        .frame(width: ChatStoriesLayout.cell)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(story.name)
                    .accessibilityIdentifier("chats.story.\(story.id)")
                }
            }
            .padding(.leading, ChatStoriesLayout.leading + leadingInset)
            .padding(.trailing, TFSpacing.xs)
            .padding(.top, ChatStoriesLayout.topPadding)
            .padding(.bottom, ChatStoriesLayout.bottomPadding)
        }
        .onScrollGeometryChange(for: CGFloat.self) { geo in
            geo.contentOffset.x + geo.contentInsets.leading
        } action: { _, offset in
            if abs(offset - motion.horizontalOffset) >= ChatStoriesMotion.offsetEpsilon {
                motion.horizontalOffset = offset
            }
        }
        .scrollIndicators(.hidden)
        .scrollClipDisabled()
        .frame(height: ChatStoriesLayout.rowHeight)
        .opacity(Double(layers.row))
        .animation(nil, value: layers.row)
        .allowsHitTesting(interactive)
        .accessibilityHidden(!interactive)
    }
}

/// Стопка и название делят один нативный слот, поэтому iOS сама учитывает кнопки по сторонам.
struct ChatStoriesTitle: View {
    let title: String
    let stories: [ChatStory]
    let motion: ChatStoriesMotion
    let onTapStack: () -> Void
    var caps = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage(TFTypeScale.revisionKey) private var typeRevision = 0

    var body: some View {
        let _ = typeRevision
        HStack(spacing: TFSpacing.sm) {
            if !stories.isEmpty { stack }
            TFNavBarTitleFont.title(title, caps: caps, multiplier: TFTypeGroup.heading.multiplier, face: TFTypeFace.saved)
                .lineLimit(1)
                .accessibilityAddTraits(.isHeader)
        }
    }

    private var stack: some View {
        let visible = Array(stories.prefix(ChatStoriesLayout.stackCount))
        let layers = ChatStoriesAvatarLayers(offset: motion.offset, progress: motion.progress, reduceMotion: reduceMotion)
        return Button(action: onTapStack) {
            ZStack(alignment: .topLeading) {
                ForEach(Array(visible.enumerated()), id: \.element.id) { index, story in
                    ChatStoryAvatar(story: story, outline: 1)
                        .scaleEffect(ChatStoriesLayout.stackSize / ChatStoriesLayout.box)
                        .position(x: ChatStoriesLayout.stackSize / 2 + CGFloat(index) * ChatStoriesLayout.stackStep,
                                  y: ChatStoriesLayout.stackTapHeight / 2)
                        .zIndex(Double(-index))
                }
            }
            .frame(width: ChatStoriesLayout.stackWidth(count: visible.count), height: ChatStoriesLayout.stackTapHeight)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frame in
            if !frame.isEmpty { motion.toolbarStackFrame = frame }
        }
        .opacity(Double(layers.toolbar))
        .animation(nil, value: layers.toolbar)
        .allowsHitTesting(layers.toolbar == 1)
        .accessibilityHidden(layers.toolbar == 0)
        .accessibilityLabel("Показать роли")
        .accessibilityIdentifier("chats.stories.stack")
    }
}

/// Слой полёта между стопкой в шапке и рядом в ленте.
/// Координаты — экранные, поэтому слой ставится с `.ignoresSafeArea()`.
struct ChatStoriesFlight: View {
    let stories: [ChatStory]
    let motion: ChatStoriesMotion
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        // «Уменьшить движение»: кружки не летят по экрану, а меняются на месте —
        // промежуточный кадр берётся по ближайшему краю (HIG, Motion).
        let rowOpacity = ChatStoriesHandoff.rowOpacity(offset: motion.offset, progress: motion.progress,
                                                       reduceMotion: reduceMotion)
        let p = reduceMotion ? rowOpacity : motion.progress
        let layers = ChatStoriesAvatarLayers(offset: motion.offset, progress: motion.progress, reduceMotion: reduceMotion)
        // Слой не убирается, а прячется: собранный заново, он грузил бы
        // картинки кружков с нуля, и в момент подмены ряда мелькали одни
        // подписи без аватарок.
        GeometryReader { geo in
            let frame = geo.frame(in: .global)
            let dock = motion.toolbarStackFrame
            if !dock.isEmpty {
                content(width: geo.size.width, progress: p,
                        dock: CGPoint(x: dock.midX - frame.minX, y: dock.midY - frame.minY))
            }
        }
        .opacity(Double(layers.flight))
        .animation(nil, value: layers.flight)
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private func content(width: CGFloat, progress p: CGFloat, dock: CGPoint) -> some View {
        let fits = Int(((width - ChatStoriesLayout.leading) / ChatStoriesLayout.cell).rounded(.up))
        let stackCount = min(ChatStoriesLayout.stackCount, stories.count)
        // Подхватываем те же кружки, даже если настоящий ряд был пролистан вбок.
        // Остальные в кадр не строим.
        let first = min(stories.count, max(0, Int((motion.horizontalOffset / ChatStoriesLayout.cell).rounded(.down)) - 1))
        let visibleEnd = min(stories.count, first + max(fits + 3, 0))
        let shown = stories.indices.filter { $0 < max(fits, stackCount) || (p > 0.5 && $0 >= first && $0 < visibleEnd) }
        let stackStart = dock.x - ChatStoriesLayout.stackWidth(count: stackCount) / 2
        // Кружки живут в полосе между шапкой и поиском и уменьшаются, когда
        // она сужается (как в Telegram). Стоя на месте ряда в покое, они
        // уходили под поиск; поднимаясь с лентой в полный размер — наезжали
        // на шапку и её кнопки (владелец 12.11.2026).
        let rowTop = motion.topInset - motion.offset
        let stackScale = ChatStoriesLayout.stackSize / ChatStoriesLayout.box
        let searchTop = rowTop + ChatStoriesLayout.rowHeight
        let bandTop = motion.topInset + ChatStoriesLayout.topPadding
        let fit = (searchTop - ChatStoriesLayout.topPadding - bandTop) / ChatStoriesLayout.box
        let bandScale = min(1, max(stackScale, fit))
        let bandY = bandTop + ChatStoriesLayout.box * bandScale / 2
        let actualY = rowTop + ChatStoriesLayout.topPadding + ChatStoriesLayout.box / 2
        let rowAlignment = reduceMotion ? p : 1 - Self.smooth((motion.offset - ChatStoriesHandoff.distance) / ChatStoriesHandoff.distance)
        let rowY = bandY + (actualY - bandY) * rowAlignment

        // Сбор в две фазы: кружки сходятся к месту стыка, затем едут в стопку.
        // Раскрытие идёт тем же путём обратно.
        let slide = Self.smooth((1 - p) / 0.5)
        let lift = ChatStoriesDock.lift(progress: p)
        let clusterStep = ChatStoriesLayout.stackStep + TFSpacing.sm
        let clusterFirst = dock.x - CGFloat(max(stackCount - 1, 0)) * clusterStep / 2

        ZStack(alignment: .topLeading) {
            ForEach(shown, id: \.self) { index in
                let story = stories[index]
                let slot = min(index, max(stackCount - 1, 0))
                let rowX = ChatStoriesLayout.rowCenterX(index) - motion.horizontalOffset
                let clusterX = clusterFirst + CGFloat(slot) * clusterStep
                let stackX = stackStart + ChatStoriesLayout.stackSize / 2 + CGFloat(slot) * ChatStoriesLayout.stackStep
                let flightX = p >= 0.5 ? rowX + (clusterX - rowX) * slide : clusterX + (stackX - clusterX) * lift
                let x = flightX + (rowX - flightX) * rowAlignment
                let y = rowY + (dock.y - rowY) * lift
                let flightScale = bandScale + (stackScale - bandScale) * lift
                let scale = flightScale + (1 - flightScale) * rowAlignment
                // Кто не помещается в стопку (шестой и дальше), гаснет, пока
                // съезжает в кучку.
                let alpha = index < ChatStoriesLayout.stackCount ? 1 : Double(1 - slide)
                ChatStoryAvatar(story: story, outline: max(slide, 1 - p) * (1 - rowAlignment))
                    .scaleEffect(scale)
                    .position(x: x, y: y)
                    .opacity(alpha)
                    .zIndex(Double(-index))
                // Подписи гаснут в начале сбора — дальше кружки уезжают от них.
                if p > 0.75 {
                    ChatStoryName(name: story.name)
                        .position(x: rowX,
                                  y: rowTop + ChatStoriesLayout.topPadding + ChatStoriesLayout.box + ChatStoriesLayout.nameGap + ChatStoriesLayout.nameHeight / 2)
                        .opacity(Double(max(rowAlignment, (p - 0.75) / 0.25)))
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    /// Плавный ход 0…1 с замедлением на концах.
    private static func smooth(_ t: CGFloat) -> CGFloat {
        let c = min(1, max(0, t))
        return c * c * (3 - 2 * c)
    }


}

/// Сдвигается только рисунок пилюли; высота секции, скролл и фокус не меняются.
struct ChatStoriesSearchFollow: ViewModifier {
    let motion: ChatStoriesMotion?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        let pull = motion.map { ChatStoriesLayout.rowHeight - $0.offset } ?? 0
        let lag = reduceMotion ? 0 : ChatStoriesSearchSlack.lag(pull: pull)
        content.offset(y: -lag)
    }
}

/// На вложенных экранах остаётся штатный поиск навигационной панели.
struct ChatsSystemSearch: ViewModifier {
    static let prompt = "Поиск по чатам"
    let enabled: Bool
    @Binding var text: String

    func body(content: Content) -> some View {
        if enabled {
            content.searchable(text: $text,
                               placement: .navigationBarDrawer(displayMode: .always),
                               prompt: Text(Self.prompt))
        } else {
            content
        }
    }
}

/// Линза выбранного проекта: на iOS 26 — стекло, раньше — системная заливка.
private struct FolderLens: View {
    var body: some View {
        if #available(iOS 26.0, *) {
            Capsule().fill(.clear).glassEffect(.regular.interactive(), in: Capsule())
        } else {
            Capsule().fill(Color(uiColor: .secondarySystemFill))
        }
    }
}

/// Уменьшаем только силуэт стекла, не прямоугольник взаимодействия.
private struct ChatSectionsGlassShape: Shape {
    func path(in rect: CGRect) -> Path {
        Capsule().path(in: rect.insetBy(dx: 0, dy: 2))
    }
}

/// Линза выбранного проекта — прозрачное стекло с бликом, отзывается на касание.
private extension View {
    /// Полоска целиком — прозрачное стекло `.clear`: на чёрном фоне почти не
    /// осветляет (владелец 13.11.2026); раньше iOS 26 — заливка полей.
    @ViewBuilder
    func folderBarSurface() -> some View {
        if #available(iOS 26.0, *) {
            glassEffect(.clear, in: ChatSectionsGlassShape())
        } else {
            background(Color(uiColor: .tertiarySystemFill), in: ChatSectionsGlassShape()).clipShape(Capsule())
        }
    }
}

/// Системная линза выделения: `UISegmentedControl` с пустыми подписями и
/// спрятанной дорожкой лежит под плашками, сегменты — по их ширинам. Сама
/// линза, её перелив и перетаскивание — системные (iOS 26+).
/// Допущение: линза — последний подслой контрола (так устроен UIKit iOS 26/27;
/// приём из unionst/union-tab-view). Если Apple поменяет порядок, проступит
/// серая дорожка, но выбор и меню продолжат работать.
private struct FolderSystemLens: UIViewRepresentable {
    let widths: [CGFloat]
    let selectedIndex: Int
    let onSelect: (Int) -> Void
    let menu: (Int) -> UIMenu?
    let onLensFrame: (CGRect) -> Void

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> TracklessSegmentedControl {
        let control = TracklessSegmentedControl()
        control.backgroundColor = .clear
        // Остановившаяся линза — почти чёрная капсула, как подложка выбранной
        // вкладки нижней панели (#090909 по кадру); при перетаскивании система
        // сама показывает прозрачную линзу с бликом (владелец 13.11.2026).
        // В светлой теме системный tint даёт читаемое выделение; фиксированный
        // #090909 оставляем только для тёмной.
        control.selectedSegmentTintColor = UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(red: 9 / 255, green: 9 / 255, blue: 9 / 255, alpha: 1)
                : UIColor.secondarySystemFill
        }
        control.addTarget(context.coordinator, action: #selector(Coordinator.changed(_:)), for: .valueChanged)
        control.addInteraction(UIContextMenuInteraction(delegate: context.coordinator))
        context.coordinator.control = control
        control.onLensFrame = { [weak coordinator = context.coordinator] frame in
            coordinator?.parent?.onLensFrame(frame)
        }
        return control
    }

    func updateUIView(_ control: TracklessSegmentedControl, context: Context) {
        context.coordinator.parent = self
        if control.numberOfSegments != widths.count {
            context.coordinator.appliedWidths = []
            context.coordinator.appliedSelection = nil
            control.removeAllSegments()
            for index in widths.indices { control.insertSegment(withTitle: "", at: index, animated: false) }
        }
        if context.coordinator.appliedWidths != widths {
            for (index, width) in widths.enumerated() where width > 0 {
                control.setWidth(width, forSegmentAt: index)
            }
            context.coordinator.appliedWidths = widths
            control.sampleLensDuringMovement()
        }
        // Обновления видимого кадра не переустанавливают выбор во время жеста.
        if context.coordinator.appliedSelection != selectedIndex {
            context.coordinator.appliedSelection = selectedIndex
            if control.selectedSegmentIndex != selectedIndex {
                control.selectedSegmentIndex = selectedIndex
                control.sampleLensDuringMovement()
            }
        }
    }

    /// Переключатель занимает весь отведённый прямоугольник: своя высота
    /// у него ~32 pt, и ползунок выходил ниже полосы на 7 pt с каждой стороны.
    func sizeThatFits(_ proposal: ProposedViewSize, uiView: TracklessSegmentedControl, context: Context) -> CGSize? {
        CGSize(width: proposal.width ?? widths.reduce(0, +), height: proposal.height ?? 32)
    }

    final class Coordinator: NSObject, UIContextMenuInteractionDelegate {
        var parent: FolderSystemLens?
        var appliedWidths: [CGFloat] = []
        var appliedSelection: Int?
        weak var control: UISegmentedControl?

        @objc func changed(_ control: UISegmentedControl) {
            parent?.onSelect(control.selectedSegmentIndex)
            (control as? TracklessSegmentedControl)?.sampleLensDuringMovement()
        }

        private func frame(of index: Int) -> CGRect? {
            guard let parent, parent.widths.indices.contains(index), let control else { return nil }
            let x = parent.widths.prefix(index).reduce(0, +)
            return CGRect(x: x, y: 0, width: parent.widths[index], height: control.bounds.height)
        }

        func contextMenuInteraction(_ interaction: UIContextMenuInteraction,
                                    configurationForMenuAtLocation location: CGPoint) -> UIContextMenuConfiguration? {
            guard let parent else { return nil }
            var x: CGFloat = 0
            var hit: Int?
            for (index, width) in parent.widths.enumerated() {
                if location.x >= x && location.x < x + width { hit = index; break }
                x += width
            }
            guard let hit, let menu = parent.menu(hit) else { return nil }
            return UIContextMenuConfiguration(identifier: hit as NSNumber, previewProvider: nil) { _ in menu }
        }

        /// При долгом нажатии подсвечивается только проект под пальцем.
        func contextMenuInteraction(_ interaction: UIContextMenuInteraction,
                                    configuration: UIContextMenuConfiguration,
                                    highlightPreviewForItemWithIdentifier identifier: any NSCopying) -> UITargetedPreview? {
            guard let control, let index = (identifier as? NSNumber)?.intValue, let rect = frame(of: index) else { return nil }
            let parameters = UIPreviewParameters()
            parameters.visiblePath = UIBezierPath(roundedRect: rect, cornerRadius: rect.height / 2)
            parameters.backgroundColor = .clear
            return UITargetedPreview(view: control, parameters: parameters)
        }
    }
}

/// Сегментный переключатель без дорожки: видна только системная линза.
private final class TracklessSegmentedControl: UISegmentedControl {
    var onLensFrame: ((CGRect) -> Void)?
    private var displayLink: CADisplayLink?
    private var sampleUntil: CFTimeInterval = 0
    private var lastLensFrame: CGRect?
    private var lastBounds: CGRect = .zero

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil {
            displayLink?.invalidate()
            displayLink = nil
        } else {
            lastLensFrame = nil
            sampleLensDuringMovement()
        }
    }

    override func beginTracking(_ touch: UITouch, with event: UIEvent?) -> Bool {
        let began = super.beginTracking(touch, with: event)
        sampleLensDuringMovement()
        return began
    }

    override func continueTracking(_ touch: UITouch, with event: UIEvent?) -> Bool {
        let tracking = super.continueTracking(touch, with: event)
        sampleLensDuringMovement()
        return tracking
    }

    override func endTracking(_ touch: UITouch?, with event: UIEvent?) {
        super.endTracking(touch, with: event)
        sampleLensDuringMovement()
    }

    override func cancelTracking(with event: UIEvent?) {
        super.cancelTracking(with: event)
        sampleLensDuringMovement()
    }

    func sampleLensDuringMovement() {
        guard window != nil else { return }
        sampleUntil = CACurrentMediaTime() + 0.65
        guard displayLink == nil else { return }
        let link = CADisplayLink(target: self, selector: #selector(sampleLens))
        link.add(to: .main, forMode: .common)
        displayLink = link
    }

    @objc private func sampleLens() {
        // Та же UIKit-линза, которую оставляет layoutSubviews. Presentation
        // даёт нарисованный кадр, не конечную позицию после отпускания.
        if let layer = subviews.last?.layer {
            let frame = layer.presentation()?.frame ?? layer.frame
            if !frame.isEmpty, frame != lastLensFrame {
                lastLensFrame = frame
                onLensFrame?(frame)
            }
        }
        guard CACurrentMediaTime() >= sampleUntil, !isTracking else { return }
        displayLink?.invalidate()
        displayLink = nil
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let lens = subviews.last
        for subview in subviews where subview is UIImageView && subview !== lens {
            subview.alpha = 0
        }
        if bounds != lastBounds {
            lastBounds = bounds
            sampleLensDuringMovement()
        }
    }
}


/// Тематические разделы режима ролей. От проектов берётся только рисунок линзы.
struct ChatSectionsBar: View {
    let sections: [ChatSection]
    @Binding var selected: String
    @Binding var query: String
    let edit: ((ChatSection) -> Void)?
    let hide: ((ChatSection) -> Void)?
    let create: (() -> Void)?
    @Namespace private var tabsSpace
    @State private var tabFrames: [String: CGRect] = [:]
    @State private var lensFrame: CGRect?
    private let lensBleed: CGFloat = 3
    @State private var searching = false
    @FocusState private var searchFocused: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var ids: [String] { ChatCatalogSection.tabIDs(sections) }
    private var searchOpen: Bool { searching || !query.isEmpty }
    private let actionSize: CGFloat = 44

    private var transition: Animation { reduceMotion ? TFMotion.reduced : TFMotion.tap }

    var body: some View {
        HStack(spacing: 0) {
            ZStack {
                sectionContent
                    .opacity(searchOpen ? 0 : 1)
                    .allowsHitTesting(!searchOpen)
                    .accessibilityHidden(searchOpen)
                searchField
                    .opacity(searchOpen ? 1 : 0)
                    .offset(x: searchOpen || reduceMotion ? 0 : TFSpacing.xs)
                    .allowsHitTesting(searchOpen)
                    .accessibilityHidden(!searchOpen)
            }
            .animation(transition, value: searchOpen)

            Rectangle()
                .fill(Color.tfStroke)
                .frame(width: TFBorder.width, height: 18)
                .accessibilityHidden(true)

            Button(action: toggleSearch) {
                ZStack {
                    TFActionIcon(name: "search", size: 19)
                        .opacity(searchOpen ? 0 : 1)
                    Image(systemName: "xmark")
                        .opacity(searchOpen ? 1 : 0)
                }
                .animation(transition, value: searchOpen)
                .foregroundStyle(Color.tfSub)
                .frame(width: actionSize, height: actionSize)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .keyboardShortcut(searchOpen ? .cancelAction : nil)
            .accessibilityLabel(searchOpen ? "Закрыть поиск" : ChatsSystemSearch.prompt)
            .accessibilityIdentifier(searchOpen ? "chats.search.close" : "chats.search.open")
        }
        .frame(minHeight: actionSize)
        .folderBarSurface()
        .padding(.horizontal, TFSpacing.screenHorizontal)
        .padding(.top, TFSpacing.sm)
        .padding(.bottom, TFSpacing.xs)
    }

    @ViewBuilder
    private var sectionContent: some View {
        if create != nil {
            sectionTabs
        } else {
            Text("Все чаты")
                .tfText(.body)
                .padding(.leading, TFSpacing.md)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func toggleSearch() {
        if searchOpen {
            closeSearch()
        } else {
            searching = true
            searchFocused = true
        }
    }

    private var searchField: some View {
        TextField(ChatsSystemSearch.prompt, text: $query)
            .tfText(.body)
            .padding(.horizontal, TFSpacing.md)
            .frame(maxWidth: .infinity, minHeight: actionSize)
            .focused($searchFocused)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .submitLabel(.search)
            .onSubmit { searchFocused = false }
            .accessibilityIdentifier("chats.search")
    }

    private func closeSearch() {
        searchFocused = false
        query = ""
        searching = false
    }

    private var sectionTabs: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal) {
                HStack(spacing: 2) {
                    chip("Все", id: "")
                    chip("Непрочитанные", id: ChatCatalogSection.unread)
                    ForEach(sections) { chip($0.name, id: $0.id) }
                }
                .background {
                    FolderSystemLens(widths: ids.enumerated().map { index, id in
                        (tabFrames[id]?.width ?? 0) + (index < ids.count - 1 ? 2 : 0) + (index == 0 ? lensBleed : 0) + (index == ids.count - 1 ? lensBleed : 0)
                    }, selectedIndex: ids.firstIndex(of: selected) ?? 0, onSelect: { index in
                        guard ids.indices.contains(index) else { return }
                        withAnimation(reduceMotion ? nil : TFMotion.standard) { selected = ids[index] }
                    }, menu: { index in
                        var actions: [UIMenuElement] = []
                        if ids.indices.contains(index), let section = sections.first(where: { $0.id == ids[index] }) {
                            if let edit {
                                actions.append(UIAction(title: "Изменить раздел", image: UIImage(systemName: "pencil")) { _ in edit(section) })
                            }
                            if let hide {
                                actions.append(UIAction(title: "Скрыть с панели", image: UIImage(systemName: "eye.slash")) { _ in hide(section) })
                            }
                        }
                        if let create {
                            actions.append(UIAction(title: "Новый раздел", image: UIImage(systemName: "folder.badge.plus")) { _ in create() })
                        }
                        return UIMenu(children: actions)
                    }, onLensFrame: { frame in
                        var transaction = Transaction()
                        transaction.disablesAnimations = true
                        withTransaction(transaction) {
                            lensFrame = frame.offsetBy(dx: -lensBleed, dy: -lensBleed)
                        }
                    })
                    .padding(-lensBleed)
                }
                .coordinateSpace(name: tabsSpace)
                .padding(.vertical, 2)
                .padding(.horizontal, 4)
            }
            .scrollIndicators(.hidden)
            .onAppear { proxy.scrollTo(selected, anchor: .center) }
            .onChange(of: selected) { _, id in
                withAnimation(reduceMotion ? nil : TFMotion.standard) { proxy.scrollTo(id, anchor: .center) }
            }
            .accessibilityRepresentation {
                HStack {
                    Button("Все") { selected = "" }.accessibilityAddTraits(selected.isEmpty ? .isSelected : [])
                    Button("Непрочитанные") { selected = ChatCatalogSection.unread }
                        .accessibilityAddTraits(selected == ChatCatalogSection.unread ? .isSelected : [])
                        .accessibilityIdentifier("chats.section.unread")
                    ForEach(sections) { section in
                        Button(section.name) { selected = section.id }
                            .accessibilityAddTraits(selected == section.id ? .isSelected : [])
                            .accessibilityAction(named: Text("Скрыть с панели")) { hide?(section) }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func chip(_ title: String, id: String) -> some View {
        chipLabel(title)
            .foregroundStyle(lensFrame == nil && selected == id ? Color.white : Color.tfSub)
            .overlay {
                if let tab = tabFrames[id], let lens = lensFrame {
                    chipLabel(title)
                        .foregroundStyle(Color.white)
                        .mask(alignment: .topLeading) {
                            Capsule()
                                .frame(width: lens.width, height: lens.height)
                                .position(x: lens.midX - tab.minX, y: lens.midY - tab.minY)
                        }
                        .accessibilityHidden(true)
                        .allowsHitTesting(false)
                }
            }
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(tabsSpace)) } action: { tabFrames[id] = $0 }
            .id(id)
            .allowsHitTesting(false)
            .accessibilityAddTraits(selected == id ? .isSelected : [])
    }

    private func chipLabel(_ title: String) -> some View {
        let group = TFTypeGroup.projects
        return Text(title)
            .font(TFTypeFace.saved(for: .app, group: group.rawValue).font(size: group.size, weight: .semibold))
            .lineLimit(1)
            .padding(.horizontal, TFSpacing.md)
            // Харнесс 07.12.2026: полоска подразделов была толстовата — ниже
            // на 4 pt; касание добирается contentShape до тех же 44.
            .frame(minHeight: 30)
    }
}

/// Same pair color at both ends, as in the former rooms sidebar.
private struct ChatStoryCommunicationBadge: View {
    let pairs: [String]
    private static let colors: [Color] = [.tfBlue, .tfPurple, .tfOrange, .tfPink, .tfTeal, .tfCoral]
    var body: some View {
        HStack(spacing: 0) {
            ForEach(Array(pairs.prefix(3)), id: \.self) { pair in
                Rectangle().fill(Self.color(pair))
            }
        }
        .mask { Image(systemName: "bubble.left.fill").resizable().scaledToFit() }
        .frame(width: ChatStoriesLayout.box * 0.42, height: ChatStoriesLayout.box * 0.42)
        .shadow(color: Color.tfBackground, radius: 1)
        .offset(x: ChatStoriesLayout.box * 0.08, y: -ChatStoriesLayout.box * 0.08)
        .accessibilityHidden(true)
    }
    private static func color(_ pair: String) -> Color {
        let hash = pair.utf8.reduce(UInt64(14695981039346656037)) { ($0 ^ UInt64($1)) &* 1099511628211 }
        return colors[Int(hash % UInt64(colors.count))]
    }
}
