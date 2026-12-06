import SwiftUI

extension View {
    /// Пока открыта клавиатура, содержимое под этим щитом не реагирует: тап или
    /// свайп только прячут клавиатуру (владелец 05.11.2026).
    ///
    /// MAK-202: перенесено из `RoleChatRoomLoader.swift` — щит нужен и старой
    /// комнате роли, и v1-комнате (`ChatV1ChatScreen`).
    @ViewBuilder func keyboardDismissShield(isActive: Bool, dismiss: @escaping () -> Void) -> some View {
        overlay {
            if isActive {
                Color.clear
                    .contentShape(Rectangle())
                    .gesture(DragGesture(minimumDistance: 0).onEnded { _ in dismiss() })
                    .accessibilityHidden(true)
            }
        }
    }
}
