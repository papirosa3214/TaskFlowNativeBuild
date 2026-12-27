import SwiftUI

/// The same compact composer surface and collapsed operation disclosure used
/// by native confirmations. Decision buttons are strictly T3's one-shot
/// options; there is no free-text or "always allow" answer.
struct T3ExternalApprovalCard: View {
    let approval: T3PendingApproval
    let canRespond: Bool
    var maxHeight: CGFloat = 240
    let submit: (String) async throws -> Void
    @State private var sending = false
    @State private var error: String?
    @State private var bodyHeight: CGFloat?

    var body: some View {
        VStack(alignment: .leading, spacing: TFSpacing.md) {
            ScrollView {
                VStack(alignment: .leading, spacing: TFSpacing.sm) {
                    Text("Требуется разрешение").tfChatText(.heading, weight: .semibold)
                    if let host = approval.hostLabel {
                        Text(host + " · " + (approval.threadTitle ?? "T3 Code"))
                            .tfText(.caption).foregroundStyle(Color.tfSub)
                    }
                    if let reason = approval.matchingItem?.reason, !reason.isEmpty {
                        Text(reason).tfChatText(.body).fixedSize(horizontal: false, vertical: true)
                    }
                    if let prompt = approval.matchingItem?.prompt, !prompt.isEmpty {
                        // Explicit operation is never discarded, but not expanded by default.
                        ApprovalCommandDisclosure(details: prompt).id(approval.id)
                    }
                    if approval.matchingItem == nil || (approval.matchingItem?.reason ?? "").isEmpty && (approval.matchingItem?.prompt ?? "").isEmpty {
                        Text("T3 не передал описание операции. Разрешение недоступно; подробности можно посмотреть в T3 Code.")
                            .tfText(.body).foregroundStyle(Color.tfSub)
                    }
                    if approval.fingerprint == nil {
                        Text("Ожидаем актуальное подтверждение операции от T3 Code.").tfText(.caption).foregroundStyle(Color.tfSub)
                    }
                    ForEach(approval.choices) { option in
                        if let warning = option.warning, !warning.isEmpty {
                            Text(option.label + ": " + warning).tfText(.caption).foregroundStyle(Color.tfSub)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { bodyHeight = $0 }
            }
            .scrollBounceBehavior(.basedOnSize)
            .frame(height: min(maxHeight, bodyHeight ?? maxHeight), alignment: .topLeading)
            ForEach(approval.choices) { option in
                TFButton(option.label, variant: .glass, isEnabled: canRespond && !sending) {
                    Task { await answer(option.decision) }
                }
                .accessibilityIdentifier("t3.approval." + option.decision)
            }
            TFErrorBanner(error)
        }
        .padding(.horizontal, TFSpacing.lg)
        .padding(.vertical, TFSpacing.md)
        .voiceRoundedSurface(cornerRadius: TFRadius.xl)
        .id(approval.id)
        .accessibilityIdentifier("chat.composerQuestion")
    }

    private func answer(_ decision: String) async {
        guard canRespond, !sending, approval.choices.contains(where: { $0.decision == decision }) else { return }
        sending = true
        error = nil
        defer { sending = false }
        do { try await submit(decision) }
        catch { self.error = error.localizedDescription }
    }
}
