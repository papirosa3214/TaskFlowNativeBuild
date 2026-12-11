import SwiftUI

/// Panel — несколько блоков под одним заголовком (11.12.2026).
///
/// Внутри `children` сервер уже положил готовые блоки теми же виджетами, что и
/// в ленте, поэтому панель их просто раскладывает друг под другом и ничего не
/// пересобирает: один формат виджета на всю глубину.
struct PanelWidget: View {
    let data: WidgetData
    /// Отметки пунктов вложенных checklist работают так же, как в ленте.
    var checklist: ChecklistSyncContext? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: TFSpacing.md) {
            let title = data.string("title")
            let subtitle = data.string("subtitle")
            if title != nil || subtitle != nil {
                VStack(alignment: .leading, spacing: 2) {
                    if let title {
                        Text(title)
                            .tfChatText(.body, weight: .semibold)
                            .foregroundStyle(Color.tfChatText)
                            .lineLimit(3)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if let subtitle {
                        Text(subtitle)
                            .tfText(.caption)
                            .foregroundStyle(Color.tfDim)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            ForEach(Array(children.enumerated()), id: \.offset) { _, child in
                ChatWidgetView(json: child.json, widgetKey: nil, checklist: checklist)
            }
            if children.isEmpty {
                WidgetEmptyNote(text: "Внутри панели пока пусто")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
    }

    /// Дети приходят объектами: обычный `data.array` их отдаст, а нам нужен
    /// JSON каждого — его читает тот же разбор виджета, что и для ленты.
    private var children: [(json: String, type: String)] {
        (data.raw["children"] as? [[String: Any]] ?? []).compactMap { child in
            guard let type = child["type"] as? String,
                  let encoded = try? JSONSerialization.data(withJSONObject: child),
                  let json = String(data: encoded, encoding: .utf8) else { return nil }
            return (json, type)
        }
    }
}

/// Tabs — вкладки: несколько наборов блоков под своими подписями, видно один
/// за раз (11.12.2026). Переключение — та же сегментная плашка, что у сегментов
/// приложения, а не системный `TabView`: внутри ленты он тянет свою панель.
struct TabsWidget: View {
    let data: WidgetData
    var checklist: ChecklistSyncContext? = nil
    @State private var selected = 0

    private var tabs: [(label: String, children: [[String: Any]])] {
        (data.raw["tabs"] as? [[String: Any]] ?? []).compactMap { tab in
            guard let label = tab["label"] as? String else { return nil }
            return (label, tab["children"] as? [[String: Any]] ?? [])
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: TFSpacing.md) {
            if let title = data.string("title") {
                Text(title)
                    .tfChatText(.body, weight: .semibold)
                    .foregroundStyle(Color.tfChatText)
                    .lineLimit(3)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if !tabs.isEmpty {
                TabBar(labels: tabs.map(\.label), selected: $selected)
                let current = min(selected, tabs.count - 1)
                ForEach(Array(tabs[current].children.enumerated()), id: \.offset) { _, child in
                    if let json = Self.json(child) {
                        ChatWidgetView(json: json, widgetKey: nil, checklist: checklist)
                    }
                }
            } else {
                WidgetEmptyNote(text: "Во вкладках пока пусто")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onChange(of: tabs.count) { _, count in
            if selected >= count { selected = 0 }
        }
        .accessibilityElement(children: .contain)
    }

    static func json(_ child: [String: Any]) -> String? {
        guard let encoded = try? JSONSerialization.data(withJSONObject: child) else { return nil }
        return String(data: encoded, encoding: .utf8)
    }
}

/// Ряд вкладок: выбранная — плашка `tfTile`, остальные — только подпись.
private struct TabBar: View {
    let labels: [String]
    @Binding var selected: Int

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: TFSpacing.xs) {
                ForEach(Array(labels.enumerated()), id: \.offset) { index, label in
                    Button {
                        withAnimation(.easeOut(duration: 0.15)) { selected = index }
                    } label: {
                        Text(label)
                            .tfChatText(.caption, weight: index == selected ? .semibold : .regular)
                            .foregroundStyle(index == selected ? Color.tfChatText : Color.tfDim)
                            .padding(.horizontal, TFSpacing.md)
                            .padding(.vertical, TFSpacing.xs)
                            .background(index == selected ? Color.tfTile : .clear,
                                        in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(index == selected ? [.isSelected] : [])
                }
            }
        }
    }
}
