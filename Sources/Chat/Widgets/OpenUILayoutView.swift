import SwiftUI

struct OpenUILayoutView: View {
    let node: OpenUINode
    let library: String
    let state: OpenUIWidgetState
    @State private var expanded = false
    @State private var flipped = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private var gap: CGFloat { CGFloat(min(max(node.number("gap", fallback: 12), 0), 96)) }
    private var children: [OpenUINode] { node.children() }
    var body: some View {
        content
            .accessibilityElement(children: .contain)
    }
    @ViewBuilder private var content: some View {
        switch node.name {
        case "Divider": Divider()
        case "Spacer": Spacer(minLength: 0)
        case "Row": row
        case "Box":
            Group {
                if node.text("direction") == "row" { row }
                else { column }
            }
            .padding(CGFloat(min(max(node.number("padding"), 0), 96)))
            .background(OpenUIStyle.color(node.text("background"), fallback: .clear))
            .clipShape(RoundedRectangle(cornerRadius: OpenUIStyle.radius(node.text("radius"))))
            .frame(width: dimension("width"), height: dimension("height"))
        case "Grid":
            LazyVGrid(columns: columns, alignment: .leading, spacing: gap) {
                OpenUIChildren(nodes: children, library: library, state: state)
            }
        case "Carousel":
            ScrollView(.horizontal) {
                LazyHStack(alignment: .top, spacing: gap) {
                    ForEach(children) { child in
                        OpenUIComponentView(node: child, library: library, state: state)
                            .frame(width: CGFloat(min(max(node.number("itemWidth", fallback: 240), 80), 800)))
                    }
                }
                .scrollTargetLayout()
            }
            .scrollTargetBehavior(.viewAligned)
            .modifier(TFCarouselEdgeFade())
        case "Popover":
            Button { expanded.toggle() } label: { slot("trigger") }
                .popover(isPresented: $expanded) { slot("content").padding().presentationCompactAdaptation(.popover) }
        case "Flashcard":
            Button {
                withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.25)) { flipped.toggle() }
            } label: {
                VStack(alignment: .leading, spacing: TFSpacing.sm) {
                    slot(flipped ? "back" : "front")
                    Text(node.text("hint", fallback: "Нажмите, чтобы перевернуть"))
                        .tfText(.caption).foregroundStyle(Color.tfSub)
                }
                .frame(maxWidth: .infinity, minHeight: 120, alignment: .leading)
            }
            .accessibilityValue(flipped ? "Оборот" : "Лицевая сторона")
        case "Celebration":
            if node.flag("when") {
                Label("Готово!", systemImage: "checkmark.circle.fill")
                    .tfText(.body)
                    .symbolEffect(.bounce, options: .nonRepeating, isActive: !reduceMotion)
            }
        case "Card":
            GroupBox { column }
        default: column
        }
    }
    private var column: some View {
        VStack(alignment: alignment, spacing: gap) { OpenUIChildren(nodes: children, library: library, state: state) }
            .frame(maxWidth: .infinity, alignment: .leading)
    }
    @ViewBuilder private var row: some View {
        if node.flag("wrap") {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .center, spacing: gap) { OpenUIChildren(nodes: children, library: library, state: state) }
                VStack(alignment: .leading, spacing: gap) { OpenUIChildren(nodes: children, library: library, state: state) }
            }
        } else {
            HStack(alignment: .center, spacing: gap) { OpenUIChildren(nodes: children, library: library, state: state) }
        }
    }
    @ViewBuilder private func slot(_ key: String) -> some View {
        if !node.children(key).isEmpty { OpenUIChildren(nodes: node.children(key), library: library, state: state) }
        else { Text(node.text(key)).tfText(.body) }
    }
    private var alignment: HorizontalAlignment {
        switch node.text("align") { case "center": .center; case "end": .trailing; default: .leading }
    }
    private var columns: [GridItem] {
        if node.number("minChildWidth") > 0 { return [GridItem(.adaptive(minimum: CGFloat(min(node.number("minChildWidth"), 800))), spacing: gap)] }
        return Array(repeating: GridItem(.flexible(), spacing: gap), count: min(max(Int(node.number("columns", fallback: 2)), 1), 12))
    }
    private func dimension(_ key: String) -> CGFloat? {
        guard let n = node.props[key]?.openUINumber, n > 0, n <= 2000 else { return nil }
        return CGFloat(n)
    }
}

/// Visual tokens for rendered data and drawings; input controls keep the system appearance.
enum OpenUIStyle {
    static func radius(_ value: String) -> CGFloat {
        switch value { case "none": 0; case "sm": 4; case "md": 8; case "lg": 16; case "xl": 24; case "full": 1000; default: 0 }
    }
    static func color(_ value: String, fallback: Color = .primary) -> Color {
        switch value.lowercased() {
        case "none", "transparent": return .clear
        case "muted", "secondary", "neutral": return .secondary
        case "primary", "text", "ink", "currentcolor": return .primary
        case "success", "good", "green", "emerald": return .green
        case "danger", "bad", "red", "coral": return .red
        case "warning", "amber", "orange": return .orange
        case "info", "blue", "cobalt": return .blue
        case "purple": return .purple
        case "pink", "magenta": return .pink
        case "white": return .white
        case "black": return .black
        default:
            let hex = value.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
            guard hex.count == 6, let n = UInt64(hex, radix: 16) else { return fallback }
            return Color(red: Double((n >> 16) & 255) / 255, green: Double((n >> 8) & 255) / 255, blue: Double(n & 255) / 255)
        }
    }
}


/// Карусель: мягкая кромка только пока лента едет.
///
/// В iOS 26 `ScrollView` постоянно рисует `ScrollEdgeEffect` у краёв, и у
/// неподвижной карточки он навсегда закрывает часть фото (владелец
/// 12.12.2026). Затухание во время движения владельцу нравится, стоящая
/// полоса — нет. Поэтому системный эффект выключен совсем, а свой градиент
/// цвета фона включается только в не-idle фазе прокрутки.
/// Вынесено модификатором: `.scrollEdgeEffectHidden` есть лишь с iOS 26, а
/// `if #available` внутри цепочки модификаторов дал бы две ветки типа.
private struct TFCarouselEdgeFade: ViewModifier {
    @State private var scrolling = false
    private let edgeWidth: CGFloat = 24

    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            decorated(content.scrollEdgeEffectHidden(true, for: .horizontal))
        } else {
            decorated(content)
        }
    }

    private func decorated<V: View>(_ content: V) -> some View {
        content
            .onScrollPhaseChange { _, phase in
                let moving: Bool
                if case .idle = phase { moving = false } else { moving = true }
                guard moving != scrolling else { return }
                withAnimation(.easeOut(duration: 0.22)) { scrolling = moving }
            }
            .overlay(alignment: .leading) {
                fade(from: .leading)
                    .opacity(scrolling ? 1 : 0)
                    .allowsHitTesting(false)
            }
            .overlay(alignment: .trailing) {
                fade(from: .trailing)
                    .opacity(scrolling ? 1 : 0)
                    .allowsHitTesting(false)
            }
    }

    private func fade(from edge: Edge) -> some View {
        LinearGradient(
            colors: [Color.tfBackground, Color.tfBackground.opacity(0)],
            startPoint: edge == .leading ? .leading : .trailing,
            endPoint: edge == .leading ? .trailing : .leading
        )
        .frame(width: edgeWidth)
    }
}
