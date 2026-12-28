import SwiftUI

/// Shared native conversation shell. Transport-specific adapters provide content
/// and callbacks; there is one keyboard shield, composer placement and backdrop.
struct ChatV1ConversationSurface<Feed: View, Composer: View>: View {
    let keyboardActive: Bool
    let dismissKeyboard: () -> Void
    let onHeight: (CGFloat) -> Void
    @ViewBuilder let feed: () -> Feed
    @ViewBuilder let composer: () -> Composer

    var body: some View {
        ZStack { feed() }
            // Владелец 19.11.2026: «убери только в самом уже чате, чтобы не
            // крутились видеоролики» — аватарки маленькие, ролики жгли
            // процессор. В открытом чате портреты ролей статичны.
            .environment(\.tfAvatarAnimationAllowed, false)
            .keyboardDismissShield(isActive: keyboardActive, dismiss: dismissKeyboard)
            .chatComposerBar { composer() }
            .hideComposerScrollEdgeEffect()
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { onHeight($0) }
            .tfScreenBackground()
    }
}

/// Identical vertical arrangement and measurement of the accessory strip for
/// every conversation. Individual actions are supplied by the backend adapter.
struct ChatV1ComposerChrome<Accessories: View, Input: View>: View {
    let focused: Bool
    let onAccessoriesHeight: (CGFloat) -> Void
    @ViewBuilder let accessories: () -> Accessories
    @ViewBuilder let input: () -> Input

    var body: some View {
        VStack(spacing: 0) {
            accessories()
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { onAccessoriesHeight($0) }
            input()
        }
        .padding(.bottom, focused ? TFSpacing.xs : 0)
    }
}
