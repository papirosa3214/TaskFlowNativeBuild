import SwiftUI

/// Плашка «В ответ на» над полем ввода — тот же вид, что в чате
/// (`RoleChatRoomScreen`, `ChatV1ChatScreen`). Владелец 19.11.2026: ответ на
/// комментарий в карточке оформляется существующей плашкой, а не своей.
struct TFReplyDraftBar: View {
    let excerpt: String
    let onCancel: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: TFSpacing.sm) {
            VStack(alignment: .leading, spacing: TFSpacing.xs) {
                Text("В ответ на")
                    .tfText(.meta)
                    .foregroundStyle(Color.tfSub)
                Text(excerpt)
                    .tfText(.action)
                    .foregroundStyle(Color.tfText)
                    .lineLimit(2)
            }
            Spacer(minLength: 0)
            Button(action: onCancel) {
                Image(systemName: "xmark")
                    .frame(width: TFHitTarget.min, height: TFHitTarget.min)
            }
            .accessibilityLabel("Не отвечать")
        }
        .padding(.horizontal, TFSpacing.lg)
        .accessibilityIdentifier("task.feed.replyDraft")
    }
}
