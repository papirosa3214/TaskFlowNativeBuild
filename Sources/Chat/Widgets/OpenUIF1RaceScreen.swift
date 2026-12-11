import SwiftUI

/// Полноэкранный обзор гонки OpenUI × F1. Данные уже посчитаны сервером
/// (OpenUI Lang → дерево виджетов), экран только рисует: болид, Гран-при,
/// контур трассы, переключатель пилота, сравнение и график кругов.
/// Переключение пилота отправляет событие `change` на сервер — модель не
/// вызывается, ответ приходит тем же путём, что и в ленте чата.
struct OpenUIF1RaceScreen: View {
    let root: OpenUINode
    let state: OpenUIWidgetState
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: TFSpacing.xl) {
                    OpenUIComponentView(node: root, library: "f1", state: state, f1FullScreen: true)
                    if let failure = state.failure {
                        Text(failure).tfText(.caption).foregroundStyle(Color.tfSub)
                    }
                }
                .padding(.horizontal, TFSpacing.lg)
                .padding(.vertical, TFSpacing.lg)
            }
            .navigationTitle("Гонка")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Закрыть") { dismiss() }
                }
            }
        }
    }
}

/// Карточка в ленте чата: короткая сводка и переход на отдельный экран.
/// Возврат закрывает полноэкранный вид — чат остаётся там же, где был.
struct OpenUIF1ChatCard: View {
    let root: OpenUINode
    let state: OpenUIWidgetState
    @State private var presented = false

    private var header: OpenUINode? {
        Self.find(root, "CardHeader")
    }

    var body: some View {
        TFCard {
            VStack(alignment: .leading, spacing: TFSpacing.md) {
                if let header {
                    VStack(alignment: .leading, spacing: TFSpacing.xs) {
                        Text(header.text("title")).tfText(.title).accessibilityAddTraits(.isHeader)
                        if !header.text("subtitle").isEmpty {
                            Text(header.text("subtitle")).tfText(.caption).foregroundStyle(Color.tfSub)
                        }
                    }
                }
                OpenUIF1Preview(root: root, state: state)
                TFButton("Открыть дашборд", icon: "arrow.up.right.square") { presented = true }
            }
        }
        .fullScreenCover(isPresented: $presented) {
            OpenUIF1RaceScreen(root: root, state: state)
        }
    }

    static func find(_ node: OpenUINode, _ name: String) -> OpenUINode? {
        if node.name == name { return node }
        for children in node.slots.values {
            for child in children {
                if let found = find(child, name) { return found }
            }
        }
        return nil
    }
}

/// Компактная выжимка для ленты: болид и контур трассы, без графиков.
private struct OpenUIF1Preview: View {
    let root: OpenUINode
    let state: OpenUIWidgetState

    var body: some View {
        HStack(alignment: .center, spacing: TFSpacing.lg) {
            if let car = OpenUIF1ChatCard.find(root, "Car3D") {
                OpenUIF1AssetView(node: sizing(car), state: state)
            }
            if let track = OpenUIF1ChatCard.find(root, "CircuitMap") {
                OpenUIF1AssetView(node: sizing(track), state: state)
            }
            Spacer(minLength: 0)
        }
    }

    /// Лента показывает уменьшенный вариант того же узла.
    private func sizing(_ node: OpenUINode) -> OpenUINode {
        var props = node.props
        props["size"] = .string("s")
        return OpenUINode(id: node.id + "/preview", name: node.name, props: props, slots: [:])
    }
}
