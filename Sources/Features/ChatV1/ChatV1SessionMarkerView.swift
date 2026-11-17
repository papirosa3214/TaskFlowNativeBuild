import SwiftUI

/// Метка «Новая сессия» в ленте v1 — прежний `sessionMarkerRow`
/// (`RoleChatRoomScreen`, владелец 25.09.2026): не пузырь, а центрированная
/// плашка, как разрыв даты в iMessage.
///
/// Вид показывается **только** по серверному флагу строки
/// (`is_session_marker` в `ChatV1ComposerMessage.isSessionMarker`): текст
/// сообщения не разбирается и «Новая сессия» по словам не выводится
/// (`ARCHITECTURE-v1.md` §4.8). Ответ на метку запрещает существующий
/// `ChatOwnerReply` — здесь про это ничего нет.
struct ChatV1SessionMarkerView: View {
    var body: some View {
        HStack {
            Spacer()
            TFPill(surface: .tfCard, capsule: true) {
                Text("Новая сессия")
                    .tfText(.caption)
                    .foregroundStyle(Color.tfDim)
                    .padding(.horizontal, TFSpacing.md)
                    .padding(.vertical, 4) // design-system-guard: ignore — прежний sessionMarkerRow, вид без изменений
            }
            Spacer()
        }
    }
}
