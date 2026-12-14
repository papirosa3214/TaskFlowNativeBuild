import SwiftUI

/// На каких моделях работает контекст ролей.
struct ContextModelsRows: View {
    let models: ContextObservability.Models

    var body: some View {
        VStack(alignment: .leading, spacing: TFSpacing.xs) {
            TFInfoRow(label: "Эмбеддинг", value: models.embedding)
            TFInfoRow(label: "JEV", value: models.jev ?? "Не задана")
            TFInfoRow(label: "Наблюдатель памяти", value: models.observer ?? "Не задана")
        }
    }
}

struct StageContextRow: View {
    let source: TaskContextObservability.StageSource

    private var tint: Color {
        switch source.status {
        case "ok": .tfGreen
        case "error", "timeout": .tfOrange
        default: .tfDim
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: TFSpacing.sm) {
                Text("\(source.kind == "jev" ? "JEV · " : "")\(ContextObservability.title(source.scenario))")
                    .tfText(.body)
                    .foregroundStyle(Color.tfText)
                Spacer(minLength: 0)
                Text(ContextObservability.outcome(reason: source.reason, status: source.status))
                    .tfText(.caption)
                    .foregroundStyle(tint)
                    .multilineTextAlignment(.trailing)
            }
            if let items = source.items, !items.isEmpty {
                ForEach(items) { item in ContextItemRow(item: item) }
            } else {
                ForEach(Array(source.details.prefix(5).enumerated()), id: \.offset) { _, detail in
                    Text(detail).tfText(.action).foregroundStyle(Color.tfSub).lineLimit(2)
                }
            }
        }
    }
}

/// Одна запись контекста: что это, откуда и сколько весит. Нажатие показывает текст.
struct ContextItemRow: View {
    let item: ContextItem
    @State private var isExpanded = false

    var body: some View {
        Button { isExpanded.toggle() } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(item.title).tfText(.action).foregroundStyle(Color.tfSub).lineLimit(isExpanded ? nil : 1)
                Text("\(item.sourceTitle) · \(ContextObservability.sizeText(chars: item.chars))")
                    .tfText(.caption)
                    .foregroundStyle(Color.tfDim)
                if isExpanded, !item.excerpt.isEmpty {
                    Text(item.excerpt).tfText(.caption).foregroundStyle(Color.tfSub).textSelection(.enabled)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
