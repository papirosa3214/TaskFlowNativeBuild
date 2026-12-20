import SwiftUI

/// Общая шторка инспектора узла: системный `.sheet` с `presentationDetents`
/// и родным граббером, внутри — `NavigationStack` и `Form` с секциями.
/// Своей анатомии шторки, шапки и кнопки закрытия нет: всё, что умеет
/// система, отдано системе (владелец 20.12.2026).
///
/// Вызывается как содержимое `.sheet`:
/// ```
/// .sheet(isPresented: $open) {
///     WorkflowInspectorSheet(title: node.title, kind: node.kind, status: node.status,
///                            onClose: { open = false }) {
///         Section("Действия") { ... }
///     }
/// }
/// ```
struct WorkflowInspectorSheet<Content: View>: View {
    let title: String
    var kind: FactoryNodeKind? = nil
    var status: String? = nil
    var detail: String? = nil
    var tool: String? = nil
    var onClose: (() -> Void)? = nil
    var primaryActionTitle: String? = nil
    var primaryAction: (() -> Void)? = nil
    var primaryActionDisabled: Bool = false
    @ViewBuilder var content: () -> Content

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    header
                }
                if detail != nil || tool != nil {
                    Section("Детали") {
                        if let detail, !detail.isEmpty {
                            Text(detail)
                                .tfText(.meta)
                                .foregroundStyle(Color.tfSub)
                        }
                        if let tool, !tool.isEmpty {
                            LabeledContent("Инструмент") {
                                Text(tool)
                                    .tfText(.caption)
                                    .monospaced()
                                    .foregroundStyle(Color.tfSub)
                            }
                        }
                    }
                }
                content()
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if let onClose {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Закрыть", action: onClose)
                    }
                }
                if let primaryActionTitle, let primaryAction {
                    ToolbarItem(placement: .confirmationAction) {
                        Button(primaryActionTitle, action: primaryAction)
                            .disabled(primaryActionDisabled)
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private var header: some View {
        HStack(spacing: TFSpacing.md) {
            Image(systemName: kind?.symbol ?? "gearshape.fill")
                .tfTypeFont(size: 16, weight: .semibold)
                .foregroundStyle(Color.tfSub)
                .frame(width: TFGraph.glyph, height: TFGraph.glyph)
                .background(Color.tfCard2,
                            in: RoundedRectangle(cornerRadius: TFGraph.glyphRadius, style: .continuous))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .tfText(.body)
                    .fontWeight(.semibold)
                    .foregroundStyle(Color.tfText)
                    .lineLimit(2)
                if let kind {
                    Text(kind.title)
                        .tfText(.caption)
                        .foregroundStyle(Color.tfSub)
                }
            }
            Spacer(minLength: 0)
            if let status {
                let style = WorkflowStatusStyle(status)
                HStack(spacing: 4) {
                    Circle()
                        .fill(style.tint)
                        .frame(width: 8, height: 8)
                    Text(style.label)
                        .tfText(.caption)
                        .foregroundStyle(style.tint)
                        .lineLimit(1)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }
}
