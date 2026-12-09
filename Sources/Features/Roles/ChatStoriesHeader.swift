import SwiftUI
import UIKit

// Аватарки ролей на экране «Чаты» — как истории в Telegram (владелец
// 12.11.2026: «разместить наверху как в Telegram… когда оттягивал, они
// вылазили и вставали в полосу над поиском»; «сделай с нуля»).
//
// В покое пять кружков лежат стопкой у левого края шапки. Над пилюлей разделов в
// ленте есть место под ряд, но лента стоит прокрученной ровно на его высоту —
// ряд спрятан под шапкой. Потяг вниз прокручивает к ряду, и кружки по ходу
// пальца вылетают из стопки на свои места; прокрутка вверх уводит их обратно.
// Отпустил на середине — лента доводит до ближайшего края (`ChatStoriesSnap`).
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
    /// Ключ роли (`builder`, `designer`…): по нему открывается её профиль.
    let roleKey: String?
    let member: RoleChatMember
    /// Роль прямо сейчас работает — вокруг кружка цветное кольцо.
    let working: Bool
    /// Только режим ролей: наличие личного родителя открывает страницу комнаты и её детей.
    var personalChatID: String? = nil
    var communicationLinks: [ChatRoomsSnapshot.CommunicationLink] = []

    static func == (lhs: ChatStory, rhs: ChatStory) -> Bool {
        lhs.id == rhs.id && lhs.name == rhs.name && lhs.working == rhs.working
            && lhs.member.avatarURL == rhs.member.avatarURL
            && lhs.personalChatID == rhs.personalChatID
    }
}

extension ChatStory {
    /// Куда ведёт тап по кружку (владелец 12.11.2026): роль работает — в её
    /// чаты; не работает — в её профиль («кто он, что он, навыки»).
    var destination: AppRoute {
        // Уточнение владельца 14.11.2026: профиль по иконке — только в режиме сессий.
        if personalChatID != nil { return .chatRole(id: id) }
        if !working, let roleKey, !roleKey.isEmpty { return .agentProfile(id: roleKey) }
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
    /// Кружок в стопке у заголовка.
    static let stackSize: CGFloat = 30
    /// Шаг кружков в стопке (они наезжают друг на друга).
    static let stackStep: CGFloat = 18
    /// Сколько кружков лежит в стопке (владелец 12.11.2026: «не три, а пять»).
    static let stackCount = 5
    /// Ширина места одной роли в ряду.
    static let cell: CGFloat = 80
    static let topPadding: CGFloat = TFSpacing.xs
    static let nameGap: CGFloat = 0
    static let nameHeight: CGFloat = 18
    static let bottomPadding: CGFloat = TFSpacing.xs
    /// Отступ стопки кружков слева, когда над шапкой висит системная кнопка
    /// назад (владелец 06.12.2026: кнопка налезала на свёрнутые аватарки).
    static let stackLeadingInset: CGFloat = 76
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
    var horizontalOffset: CGFloat = 0
    /// Наибольшая виденная высота ленты: из неё считается нижний отступ.
    @ObservationIgnored var fullHeight: CGFloat = 0
    /// Ряд был виден больше чем наполовину в момент отпускания пальца.
    /// Флик тогда не утаскивает ряд — он отбивается назад (владелец 13.11.2026).
    /// Не наблюдается: пишется на каждом жесте, перерисовка вида не нужна.
    @ObservationIgnored var releasedExpanded = false

    /// 0 — кружки в стопке, 1 — в ряду. Первые точки движения ленты их не трогают.
    var progress: CGFloat {
        StoryAvatarProgress.progress(offset: offset, rowHeight: ChatStoriesLayout.rowHeight)
    }
}

/// Отпустил ленту, когда ряд виден наполовину, — она доезжает до ближайшего
/// края: ряд либо раскрыт целиком, либо спрятан. Дальше ряда не вмешивается.
struct ChatStoriesSnap: ScrollTargetBehavior {
    var rowHeight: CGFloat
    /// Для короткого списка ограничиваем ход высотой ряда; длинный свободен.
    /// Строки не прячутся под панелью: список возвращается к панели
    /// (владелец 12.11.2026: «не должен заезжать за эту панельку»).
    var limit: CGFloat? = nil
    /// Где сейчас лента: из неё берётся, был ли ряд раскрыт в момент
    /// отпускания пальца. Тогда флик ряд не утаскивает.
    var motion: ChatStoriesMotion? = nil

    func updateTarget(_ target: inout ScrollTarget, context: TargetContext) {
        let y = target.rect.minY
        let startY = context.originalTarget.rect.minY
        // Флаг с фазы жеста + запас: если `updateTarget` пришёл раньше
        // `.decelerating`, смотрим исходную точку — ряд у верха считаем
        // раскрытым (владелец 19.11.2026).
        let wasExpanded = (motion?.releasedExpanded ?? false)
            || (rowHeight > 0 && startY < rowHeight * 0.5)
        let policy = ChatStoriesScrollPolicy(rowHeight: rowHeight, searchHeight: 0, limit: limit)
        target.rect.origin.y = policy.target(offset: y, wasExpanded: wasExpanded,
                                             searchRelease: motion?.offset)
    }
}

/// Кружок роли с кольцом «работает».
struct ChatStoryAvatar: View {
    let story: ChatStory
    /// Тёмная обводка, которая отделяет кружки друг от друга в стопке.
    var outline: CGFloat = 0

    var body: some View {
        ZStack {
            if story.working {
                Circle()
                    .strokeBorder(
                        LinearGradient(colors: [Color.tfGreen, Color.tfBlue],
                                       startPoint: .topTrailing, endPoint: .bottomLeading),
                        lineWidth: 2.5)
            }
            RoleMemberAvatar(member: story.member, size: ChatStoriesLayout.avatar)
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
        let rowOpacity = ChatStoriesHandoff.rowOpacity(offset: motion.offset, progress: motion.progress,
                                                       reduceMotion: reduceMotion)
        let interactive = rowOpacity > 0.98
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
        .opacity(Double(rowOpacity))
        .allowsHitTesting(interactive)
        .accessibilityHidden(!interactive)
    }
}

/// Слой поверх экрана: стопка у заголовка и полёт кружков в ряд.
/// Координаты — экранные, поэтому слой ставится с `.ignoresSafeArea()`.
struct ChatStoriesFlight: View {
    let stories: [ChatStory]
    let motion: ChatStoriesMotion
    /// Заголовок шапки: стопка его не задевает.
    let title: String
    /// Слева в шапке висит системная кнопка назад: стопка уходит правее неё.
    var stackInset: CGFloat = 0
    /// Тап по стопке раскрывает ряд.
    let onTapStack: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        // «Уменьшить движение»: кружки не летят по экрану, а меняются на месте —
        // промежуточный кадр берётся по ближайшему краю (HIG, Motion).
        let rowOpacity = ChatStoriesHandoff.rowOpacity(offset: motion.offset, progress: motion.progress,
                                                       reduceMotion: reduceMotion)
        let p = reduceMotion ? rowOpacity : motion.progress
        // Слой не убирается, а прячется: собранный заново, он грузил бы
        // картинки кружков с нуля, и в момент подмены ряда мелькали одни
        // подписи без аватарок.
        GeometryReader { geo in
            content(width: geo.size.width, progress: p)
        }
        .opacity(Double(1 - rowOpacity))
        .ignoresSafeArea()
    }

    @ViewBuilder
    private func content(width: CGFloat, progress p: CGFloat) -> some View {
        let fits = Int(((width - ChatStoriesLayout.leading) / ChatStoriesLayout.cell).rounded(.up))
        let stackCount = min(ChatStoriesLayout.stackCount, max(fits, 0), stories.count)
        // Подхватываем те же кружки, даже если настоящий ряд был пролистан вбок.
        // Остальные в кадр не строим.
        let first = min(stories.count, max(0, Int((motion.horizontalOffset / ChatStoriesLayout.cell).rounded(.down)) - 1))
        let visibleEnd = min(stories.count, first + max(fits + 3, 0))
        let shown = stories.indices.filter { $0 < max(fits, 0) || (p > 0.5 && $0 >= first && $0 < visibleEnd) }
        let stackWidth = ChatStoriesLayout.stackSize + CGFloat(max(stackCount - 1, 0)) * ChatStoriesLayout.stackStep
        // Стопка выровнена по левому краю — по линии аватаров списка: слева в
        // шапке корня кнопок нет, к заголовку прижиматься незачем (владелец
        // 12.11.2026). Длинный заголовок она всё равно не задевает.
        let stackStart = min(TFSpacing.screenHorizontal + stackInset,
                             width / 2 - Self.titleWidth(title) / 2 - TFSpacing.md - stackWidth)
        let barCenter = (Self.windowTopInset + motion.topInset) / 2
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

        // Сбор в две фазы (владелец 12.11.2026): сначала кружки в полный
        // размер съезжают влево плотной кучкой — крайний правый встаёт у начала
        // заголовка; потом кучка резко уменьшается и уходит вверх в стопку.
        // Раскрытие — тот же путь обратно. p: 1 — ряд, 0 — стопка.
        let slide = Self.smooth((1 - p) / 0.5)          // фаза 1: ряд → кучка
        let lift = Self.smooth((0.5 - p) / 0.5)         // фаза 2: кучка → стопка
        let titleLeft = width / 2 - Self.titleWidth(title) / 2 - TFSpacing.xs
        let clusterFirst = TFSpacing.screenHorizontal + stackInset + ChatStoriesLayout.box / 2
        let clusterLast = max(clusterFirst, titleLeft - ChatStoriesLayout.box / 2)
        let clusterStep = stackCount > 1
            ? min(ChatStoriesLayout.cell, (clusterLast - clusterFirst) / CGFloat(stackCount - 1))
            : 0

        ZStack(alignment: .topLeading) {
            ForEach(shown, id: \.self) { index in
                let story = stories[index]
                let slot = min(index, max(stackCount - 1, 0))
                let rowX = ChatStoriesLayout.rowCenterX(index) - motion.horizontalOffset
                let clusterX = clusterFirst + CGFloat(slot) * clusterStep
                let stackX = stackStart + ChatStoriesLayout.stackSize / 2 + CGFloat(slot) * ChatStoriesLayout.stackStep
                let flightX = p >= 0.5 ? rowX + (clusterX - rowX) * slide : clusterX + (stackX - clusterX) * lift
                let x = flightX + (rowX - flightX) * rowAlignment
                let y = rowY + (barCenter - rowY) * lift
                let flightScale = bandScale + (stackScale - bandScale) * lift
                let scale = flightScale + (1 - flightScale) * rowAlignment
                // Кто не помещается в стопку (шестой и дальше), гаснет, пока
                // съезжает в кучку.
                let alpha = index < ChatStoriesLayout.stackCount ? 1 : Double(1 - slide)
                ChatStoryAvatar(story: story, outline: max(slide, 1 - p))
                    .scaleEffect(scale)
                    .position(x: x, y: y)
                    .opacity(alpha)
                    .zIndex(Double(-index))
                // Подписи гаснут в начале сбора — дальше кружки уезжают от них.
                if p > 0.75 {
                    ChatStoryName(name: story.name)
                        .position(x: rowX,
                                  y: rowTop + ChatStoriesLayout.topPadding + ChatStoriesLayout.box + ChatStoriesLayout.nameGap + ChatStoriesLayout.nameHeight / 2)
                        .opacity(Double((p - 0.75) / 0.25))
                }
            }
            if p < 0.02, stackCount > 0 {
                Color.clear
                    .frame(width: stackWidth + 16, height: ChatStoriesLayout.stackSize + 16)
                    .contentShape(Rectangle())
                    .position(x: stackStart + stackWidth / 2, y: barCenter)
                    .onTapGesture(perform: onTapStack)
                    .accessibilityElement()
                    .accessibilityLabel("Показать роли")
                    .accessibilityAddTraits(.isButton)
                    .accessibilityIdentifier("chats.stories.stack")
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .allowsHitTesting(p < 0.02)
        .accessibilityHidden(p >= 0.999)
    }

    /// Плавный ход 0…1 с замедлением на концах.
    private static func smooth(_ t: CGFloat) -> CGFloat {
        let c = min(1, max(0, t))
        return c * c * (3 - 2 * c)
    }

    /// Ширина системного заголовка в шапке (17 pt, полужирный).
    /// Ширина заголовка запоминается: раньше она считалась через UIKit на
    /// каждом кадре полёта кружков (по два вызова на тело), и на быстром
    /// скролле это давало заметный подхват кадра (владелец 05.12.2026).
    private static var titleWidths: [String: CGFloat] = [:]

    private static func titleWidth(_ title: String) -> CGFloat {
        if let cached = titleWidths[title] { return cached }
        let font = UIFont.systemFont(ofSize: 17, weight: .semibold)
        let width = ceil((title as NSString).size(withAttributes: [.font: font]).width)
        titleWidths[title] = width
        return width
    }

    /// Высота строки состояния: шапка начинается под ней. Считается один
    /// раз на процесс: обход сцен и окон на каждом кадре скролла — лишняя
    /// работа в главном потоке, а высота за жизнь окна не меняется.
    private static var cachedWindowTopInset: CGFloat?
    private static var windowTopInset: CGFloat {
        if let cached = cachedWindowTopInset { return cached }
        let value = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
            .first(where: \.isKeyWindow)?
            .safeAreaInsets.top ?? 0
        // Ноль не запоминаем: окна могло ещё не быть в момент первого кадра.
        if value > 0 { cachedWindowTopInset = value }
        return value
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

/// Линза выбранного проекта — прозрачное стекло с бликом, отзывается на касание.
private extension View {
    /// Полоска целиком — прозрачное стекло `.clear`: на чёрном фоне почти не
    /// осветляет (владелец 13.11.2026); раньше iOS 26 — заливка полей.
    @ViewBuilder
    func folderBarSurface() -> some View {
        if #available(iOS 26.0, *) {
            glassEffect(.clear, in: Capsule())
        } else {
            background(Color(uiColor: .tertiarySystemFill), in: Capsule()).clipShape(Capsule())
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

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> TracklessSegmentedControl {
        let control = TracklessSegmentedControl()
        control.backgroundColor = .clear
        // Остановившаяся линза — почти чёрная капсула, как подложка выбранной
        // вкладки нижней панели (#090909 по кадру); при перетаскивании система
        // сама показывает прозрачную линзу с бликом (владелец 13.11.2026).
        control.selectedSegmentTintColor = UIColor(red: 9 / 255, green: 9 / 255, blue: 9 / 255, alpha: 1)
        control.addTarget(context.coordinator, action: #selector(Coordinator.changed(_:)), for: .valueChanged)
        control.addInteraction(UIContextMenuInteraction(delegate: context.coordinator))
        context.coordinator.control = control
        return control
    }

    func updateUIView(_ control: TracklessSegmentedControl, context: Context) {
        context.coordinator.parent = self
        if control.numberOfSegments != widths.count {
            control.removeAllSegments()
            for index in widths.indices { control.insertSegment(withTitle: "", at: index, animated: false) }
        }
        for (index, width) in widths.enumerated() where width > 0 {
            control.setWidth(width, forSegmentAt: index)
        }
        if control.selectedSegmentIndex != selectedIndex { control.selectedSegmentIndex = selectedIndex }
    }

    /// Переключатель занимает весь отведённый прямоугольник: своя высота
    /// у него ~32 pt, и ползунок выходил ниже полосы на 7 pt с каждой стороны.
    func sizeThatFits(_ proposal: ProposedViewSize, uiView: TracklessSegmentedControl, context: Context) -> CGSize? {
        CGSize(width: proposal.width ?? widths.reduce(0, +), height: proposal.height ?? 32)
    }

    final class Coordinator: NSObject, UIContextMenuInteractionDelegate {
        var parent: FolderSystemLens?
        weak var control: UISegmentedControl?

        @objc func changed(_ control: UISegmentedControl) {
            parent?.onSelect(control.selectedSegmentIndex)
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
    override func layoutSubviews() {
        super.layoutSubviews()
        let lens = subviews.last
        for subview in subviews where subview is UIImageView && subview !== lens {
            subview.alpha = 0
        }
    }
}


/// Тематические разделы режима ролей. От проектов берётся только рисунок линзы.
struct ChatSectionsBar: View {
    let sections: [ChatSection]
    @Binding var selected: String
    @Binding var query: String
    let edit: ((ChatSection) -> Void)?
    let create: (() -> Void)?
    @State private var widths: [String: CGFloat] = [:]
    @State private var searching = false
    @FocusState private var searchFocused: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var ids: [String] { [""] + sections.map(\.id) }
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
                    ForEach(sections) { chip($0.name, id: $0.id) }
                }
                .background {
                    FolderSystemLens(widths: ids.enumerated().map { index, id in
                        (widths[id] ?? 0) + (index < ids.count - 1 ? 2 : 0) + (index == 0 ? 3 : 0) + (index == ids.count - 1 ? 3 : 0)
                    }, selectedIndex: ids.firstIndex(of: selected) ?? 0, onSelect: { index in
                        guard ids.indices.contains(index) else { return }
                        withAnimation(reduceMotion ? nil : TFMotion.standard) { selected = ids[index] }
                    }, menu: { index in
                        var actions: [UIMenuElement] = []
                        if let edit, index > 0, sections.indices.contains(index - 1) {
                            let section = sections[index - 1]
                            actions.append(UIAction(title: "Изменить раздел", image: UIImage(systemName: "pencil")) { _ in edit(section) })
                        }
                        if let create {
                            actions.append(UIAction(title: "Новый раздел", image: UIImage(systemName: "folder.badge.plus")) { _ in create() })
                        }
                        return UIMenu(children: actions)
                    })
                    .padding(-3)
                }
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
                    ForEach(sections) { section in
                        Button(section.name) { selected = section.id }
                            .accessibilityAddTraits(selected == section.id ? .isSelected : [])
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func chip(_ title: String, id: String) -> some View {
        let group = TFTypeGroup.projects
        return Text(title)
            .font(TFTypeFace.saved(for: .app, group: group.rawValue).font(size: group.size, weight: .semibold))
            .foregroundStyle(selected == id ? Color.tfRed : Color.tfText)
            .lineLimit(1)
            .padding(.horizontal, TFSpacing.md)
            // Харнесс 07.12.2026: полоска подразделов была толстовата — ниже
            // на 4 pt; касание добирается contentShape до тех же 44.
            .frame(minHeight: 30)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { widths[id] = $0 }
            .id(id)
            .allowsHitTesting(false)
            .accessibilityAddTraits(selected == id ? .isSelected : [])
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
