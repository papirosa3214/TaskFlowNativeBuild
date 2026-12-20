import SwiftUI

/// Общая шторка инспектора узла: системный `.sheet` с `presentationDetents`
/// и родным граббером, внутри — `NavigationStack` и `Form` с секциями.
/// Своей анатомии шторки, шапки и кнопки закрытия нет: всё, что умеет
/// система, отдано системе (владелец 20.12.2026).
///
/// Подложка шторки закреплена за `tfSheetBackground`, а цвет управления за
/// `tfText`. Это не украшение: без явного фона системная стеклянная шторка
/// смешивается с полотном под ней (у узлов есть зелёные и бирюзовые акценты
/// видов), и шторка выглядит болотно-зелёной, хотя такого цвета в палитре нет.
/// Явные фон и tint не дают окружению перекрасить интерфейс.
///
/// Вызывается как содержимое `.sheet`:
/// ```
/// .sheet(isPresented: $open) {
///     WorkflowInspectorSheet(title: node.title, kind: node.kind, status: node.status) {
///         Section("Действия") { ... }
///     }
/// }
/// ```
struct WorkflowInspectorSheet<Content: View>: View {
    let title: String
    var kind: FactoryNodeKind? = nil
    /// Сырой статус: подпись и цвет берутся из общей палитры `WorkflowStatusStyle`.
    var status: String? = nil
    /// Готовая подпись статуса, когда сырого статуса нет (шторка узла запуска).
    var statusText: String? = nil
    var statusTint: Color = .tfSub
    var detail: String? = nil
    var tool: String? = nil
    var primaryActionTitle: String? = nil
    var primaryAction: (() -> Void)? = nil
    var primaryActionDisabled: Bool = false
    var primaryActionIdentifier: String? = nil
    @ViewBuilder var content: () -> Content

    @ScaledMetric(relativeTo: .body) private var glyphSize: CGFloat = TFGraph.glyph

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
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
                                    .fixedSize(horizontal: false, vertical: true)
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
                .onPreferenceChange(WorkflowHelpRevealPreferenceKey.self) { anchor in
                    guard let anchor else { return }
                    withAnimation(TFMotion.standard) { proxy.scrollTo(anchor, anchor: .center) }
                }
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if let primaryActionTitle, let primaryAction {
                    ToolbarItem(placement: .confirmationAction) {
                        Button(primaryActionTitle, action: primaryAction)
                            .disabled(primaryActionDisabled)
                            .accessibilityIdentifier(primaryActionIdentifier ?? "workflow.inspector.primary")
                    }
                }
            }
        }
        .tint(Color.tfText)
        .presentationBackground(Color.tfSheetBackground)
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private var header: some View {
        HStack(spacing: TFSpacing.md) {
            Image(systemName: kind?.symbol ?? "gearshape.fill")
                .tfTypeFont(size: 16, weight: .semibold)
                .foregroundStyle(Color.tfSub)
                .frame(width: glyphSize, height: glyphSize)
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
                if let kind {
                    Text(kind.nodeDescription)
                        .tfText(.caption)
                        .foregroundStyle(Color.tfSub)
                        .lineLimit(3)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 0)
            statusBadge
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private var statusBadge: some View {
        if let statusText {
            badge(label: statusText, tint: statusTint)
        } else if let status {
            let style = WorkflowStatusStyle(status)
            badge(label: style.label, tint: style.tint)
        }
    }

    private func badge(label: String, tint: Color) -> some View {
        HStack(spacing: 4) {
            Circle()
                .fill(tint)
                .frame(width: 8, height: 8)
            Text(label)
                .tfText(.caption)
                .foregroundStyle(tint)
                .lineLimit(1)
        }
    }
}
