import SwiftUI

/// The sole native conversation viewport. Data adapters supply stable rows and
/// pagination; the original viewport geometry and scroll policy live here.
struct ChatV1FeedViewport<Row: Identifiable, RowContent: View, Header: View, Footer: View>: View where Row.ID == String {
    let rows: [Row]
    @Binding var turnAnchor: ChatV1TurnAnchor
    let scrollFollower: ChatV1ScrollFollower
    @Binding var isNearBottomByGeometry: Bool
    @Binding var endMarkerVisible: Bool
    let scrollDownTick: Int
    let composerAccessoriesHeight: CGFloat
    let loadOlderPage: () async -> Void
    @ViewBuilder let header: () -> Header
    @ViewBuilder let rowContent: (Row) -> RowContent
    @ViewBuilder let footer: () -> Footer
    @State private var followScrollTick = 0
    /// Высота полосы над полем (пилюля, раскрытый план) в прошлом кадре.
    /// По её приросту держим конец ленты на месте: панель растёт вверх и
    /// иначе поднимает весь видимый текст (владелец 11.12.2026).
    @State private var lastAccessoriesHeight: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static var feedEndID: String { "chat-v1-feed-end" }
    private static var feedContentSpace: String { "chat-v1-feed-content" }

    var body: some View { ScrollViewReader(content: scrollableFeed) }

    private func scrollableFeed(_ reader: ScrollViewProxy) -> some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: TFSpacing.lg) {
                header()
                ForEach(rows) { row in
                    rowContent(row)
                    .background {
                        if turnAnchor.rowID == row.id {
                            let needsPosition = turnAnchor.positionRequest == row.id
                            Color.clear.onGeometryChange(for: ChatV1TurnAnchor.Measurement.self) { geometry in
                                .init(id: row.id,
                                      y: geometry.frame(in: .named(Self.feedContentSpace)).minY.rounded(),
                                      viewportY: needsPosition
                                          ? geometry.frame(in: .scrollView(axis: .vertical)).minY.rounded() : nil)
                            } action: { measurement in
                                turnAnchor.updateRowTop(measurement)
                            }
                        }
                    }
                }
                footer()
                VStack(spacing: 0) {
                    feedEndMarker
                        .background {
                            if let id = turnAnchor.rowID {
                                Color.clear.onGeometryChange(for: ChatV1TurnAnchor.Measurement.self) { geometry in
                                    .init(id: id, y: geometry.frame(in: .named(Self.feedContentSpace)).maxY.rounded())
                                } action: { measurement in
                                    if turnAnchor.updateTailBottom(measurement), scrollFollower.canFollow {
                                        followScrollTick += 1
                                    }
                                }
                            }
                        }
                    Color.clear.frame(height: turnAnchor.spacerHeight)
                        .accessibilityHidden(true)
                }
                // Direct LazyVStack child: the inner marker is not materialized
                // when reading far above the end, and scrollTo silently failed.
                .id(Self.feedEndID)
            }
            .coordinateSpace(name: Self.feedContentSpace)
            .padding(.horizontal, TFSpacing.screenHorizontal)
            .padding(.top, TFSpacing.lg)
        }
        .hideComposerScrollEdgeEffect()
        .defaultScrollAnchor(.bottom, for: .initialOffset)
        .defaultScrollAnchor(.bottom, for: .alignment)
        .defaultScrollAnchor(scrollFollower.canFollow && !turnAnchor.blocksTailFollow ? .bottom : nil, for: .sizeChanges)
        .onScrollGeometryChange(for: ChatV1ScrollFollower.Sample.self) { geometry in
            Self.followSample(geometry)
        } action: { _, sample in
            if isNearBottomByGeometry != sample.isNearEnd { isNearBottomByGeometry = sample.isNearEnd }
            // containerSize already represents the safe scroll viewport. The
            // system bar/keyboard insets must not be subtracted a second time.
            let viewportHeight = max(0, sample.viewportHeight)
            if turnAnchor.viewport != viewportHeight { turnAnchor.updateViewport(viewportHeight) }
            if scrollFollower.observe(sample), !turnAnchor.blocksTailFollow { followScrollTick += 1 }
        }
        .onScrollPhaseChange { _, phase, context in
            switch phase {
            case .tracking:
                // A tap on an action or a nested scrolling list is not a drag of the feed.
                break
            case .interacting, .decelerating:
                turnAnchor.detachForUserScroll()
                scrollFollower.userScrollBegan()
            case .idle:
                scrollFollower.userScrollEnded(at: Self.followSample(context.geometry),
                                               endMarkerVisible: endMarkerVisible)
            case .animating:
                break
            @unknown default:
                break
            }
        }
        // Верх ленты — граница окна: подгружаем страницу старше. Решение
        // — `ChatV1FeedWindow`, чтение — база (курсор `sequence`).
        .onScrollGeometryChange(for: Bool.self) { geometry in
            geometry.contentOffset.y - geometry.contentInsets.top < 40
        } action: { _, atTop in
            guard atTop else { return }
            Task { await loadOlderPage() }
        }
        .task(id: turnAnchor.positionRequest) {
            guard let id = turnAnchor.positionRequest else { return }
            // The database projection and LazyVStack layout are separate.
            // scrollTo immediately after projection can silently clamp to
            // the old content extent, particularly while the keyboard moves.
            // Wait for layout, verify the visible row, and retry only twice.
            do {
                try await Task.sleep(for: .milliseconds(40))
                for attempt in 0..<3 {
                    guard !Task.isCancelled, turnAnchor.positionRequest == id else { return }
                    scrollFollower.resume()
                    withAnimation(reduceMotion || attempt > 0 ? nil : .smooth(duration: 0.26, extraBounce: 0)) {
                        reader.scrollTo(id, anchor: .top)
                    }
                    try await Task.sleep(for: .milliseconds(attempt == 0 ? 320 : 100))
                    guard !Task.isCancelled, turnAnchor.positionRequest == id else { return }
                    if turnAnchor.didPosition(id) { return }
                }
                // Do not trap the feed behind an impossible anchor. A new
                // message starts its own request; manual scrolling stays free.
                turnAnchor.abandonPosition(id)
            } catch { return }
        }
        .task(id: scrollDownTick) {
            guard scrollDownTick > 0 else { return }
            let request = scrollDownTick
            turnAnchor.clear()
            scrollFollower.resume()
            // Clear the spacer first and wait for the real lazy tail layout.
            // Retry once with no animation if a resize was still in flight.
            do {
                try await Task.sleep(for: .milliseconds(40))
                guard !Task.isCancelled, scrollDownTick == request, scrollFollower.canFollow else { return }
                moveToFeedBookmark(reader)
                try await Task.sleep(for: .milliseconds(320))
                guard !Task.isCancelled, scrollDownTick == request, scrollFollower.canFollow,
                      !endMarkerVisible else { return }
                withTransaction(Transaction(animation: nil)) { reader.scrollTo(Self.feedEndID, anchor: .bottom) }
            } catch { return }
        }
        .onChange(of: followScrollTick) { _, _ in
            if scrollFollower.canFollow, !turnAnchor.blocksTailFollow { moveToFeedBookmark(reader) }
        }
        // Панель над полем выросла или сжалась (раскрылся план из пилюли,
        // пришёл новый вопрос): конец ленты остаётся тем же местом на экране.
        // Раньше inset пересчитывался системой, а прокрутка за ним не шла —
        // лента дёргалась вверх рывком (владелец 11.12.2026).
        .onChange(of: composerAccessoriesHeight) { _, height in
            keepFeedTailOnPanelChange(reader, height: height)
        }
    }

    // Reserve below the last line, with a marker on its last point. The
    // arrow can disappear on real visibility even if LazyVStack's estimate
    // of the end is temporarily wrong.
    private var feedEndMarker: some View {
        VStack(spacing: 0) {
            Color.clear.frame(height: ChatV1ScrollFollower.reserve - 1)
            Color.clear.frame(height: 1)
                .onScrollVisibilityChange(threshold: 0.01) { endMarkerVisible = $0 }
                .onDisappear { endMarkerVisible = false }
        }
        .accessibilityHidden(true)
    }

    private static func followSample(_ geometry: ScrollGeometry) -> ChatV1ScrollFollower.Sample {
        .init(contentHeight: geometry.contentSize.height.rounded(),
              viewportHeight: geometry.containerSize.height.rounded(),
              offsetY: geometry.contentOffset.y.rounded(),
              topInset: geometry.contentInsets.top.rounded(),
              bottomInset: geometry.contentInsets.bottom.rounded())
    }

    /// Панель над полем выросла или сжалась — конец ленты остаётся тем же
    /// местом на экране. Раньше раскрытие плана из пилюли сдвигало ленту
    /// вверх рывком: safe area пересчитывала inset, а прокрутка за ней нет.
    /// Теперь, если владелец у конца ленты, конец держится внизу без
    /// анимации (сама панель анимируется), а если он читает выше — не
    /// двигаем ничего: позиция сообщений не зависит от высоты панели.
    private func keepFeedTailOnPanelChange(_ reader: ScrollViewProxy, height: CGFloat) {
        let growth = height - lastAccessoriesHeight
        lastAccessoriesHeight = height
        guard abs(growth) >= 1, scrollFollower.canFollow, !turnAnchor.blocksTailFollow else { return }
        // Считаем, был ли конец на экране ДО изменения: inset уже новый, а
        // прокрутка ещё старая, поэтому прирост панели вычитаем из расстояния.
        let wasAtTail = scrollFollower.distanceToEnd - max(0, growth)
            <= ChatV1ScrollFollower.reattachDistance
        guard wasAtTail || endMarkerVisible else { return }
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            reader.scrollTo(Self.feedEndID, anchor: .bottom)
        }
    }

    private func moveToFeedBookmark(_ reader: ScrollViewProxy) {
        withAnimation(reduceMotion ? nil : .smooth(duration: 0.24, extraBounce: 0)) {
            reader.scrollTo(Self.feedEndID, anchor: .bottom)
        }
    }

}
