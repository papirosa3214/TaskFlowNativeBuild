import SwiftUI

struct OpenUIWidgetHost: View {
    let json: String
    let source: OpenUIWidgetSource
    @State private var state: OpenUIWidgetState?
    @State private var decodeFailure: String?
    @Environment(\.openURL) private var openURL
    @Environment(\.tfFormEndpoint) private var formEndpoint

    var body: some View {
        VStack(alignment: .leading, spacing: TFSpacing.sm) {
            if let state {
                OpenUIComponentView(node: state.widget.root, library: state.widget.library, state: state)
                if let failure = state.failure {
                    Text(failure).tfText(.caption).foregroundStyle(Color.tfRed)
                    Button("Повторить") { state.retry() }
                }
            } else if let decodeFailure {
                Text(decodeFailure).tfText(.caption).foregroundStyle(Color.tfRed)
            } else { TFLoading(.inline) }
        }
        .task {
            guard state == nil else { return }
            do {
                let widget = try JSONDecoder().decode(OpenUIWidget.self, from: Data(json.utf8))
                let model = OpenUIWidgetState(widget: widget, source: source)
                state = model
                await model.load()
            } catch { decodeFailure = "Компонент OpenUI не прочитан: \(error.localizedDescription)" }
        }
        .onChange(of: json) { _, value in
            if let widget = try? JSONDecoder().decode(OpenUIWidget.self, from: Data(value.utf8)) { state?.receive(widget) }
        }
        .onChange(of: state?.effectID) { _, _ in
            guard let state else { return }
            let effects = state.effects
            state.clearEffects()
            Task {
                for effect in effects {
                    let data = effect.openUIObject
                    switch data["type"]?.stringValue {
                    case "open_url":
                        if let raw = data["url"]?.stringValue, let url = URL(string: raw), ["https", "http"].contains(url.scheme?.lowercased() ?? "") { openURL(url) }
                    case "continue_conversation":
                        if let text = data["message"]?.stringValue, let formEndpoint {
                            do { try await formEndpoint.send(text) }
                            catch { decodeFailure = error.localizedDescription }
                        }
                    case "copy":
                        #if canImport(UIKit)
                        UIPasteboard.general.string = data["text"]?.stringValue
                        #endif
                    default: break
                    }
                }
            }
        }
    }
}

/// Type erasure at the recursive node boundary; identity is supplied by the server.
struct OpenUIComponentView: View {
    let node: OpenUINode
    let library: String
    let state: OpenUIWidgetState
    /// В ленте f1-демо открывается отдельным экраном, внутри экрана — обычный рендер.
    var f1FullScreen = false
    var body: AnyView { AnyView(content) }

    @ViewBuilder private var content: some View {
        if library == "dashboard" {
            OpenUIDashboardView(node: node, library: library, state: state)
        } else if library == "intelligent" {
            intelligent
        } else if library == "f1" && !f1FullScreen && node.name == "Stack" {
            OpenUIF1ChatCard(root: node, state: state)
        } else {
            OpenUIDemoView(node: node, library: library, state: state)
        }
    }
    @ViewBuilder private var intelligent: some View {
        switch node.name {
        case "Col", "Row", "Box", "Grid", "Card", "Carousel", "Popover", "Divider", "Spacer", "Form", "Flashcard", "Celebration":
            OpenUILayoutView(node: node, library: library, state: state)
        case "Input", "TextArea", "Select", "SegmentedControl", "Slider", "Checkbox", "RadioGroup", "DatePicker", "Timer", "Button", "IconButton", "Pressable":
            OpenUIInputView(node: node, library: library, state: state)
        case "Chart": OpenUIChartView(node: node)
        case "Svg", "Circle", "Ellipse", "Rect", "Line", "Path", "Polyline", "Polygon", "SvgText", "G": OpenUIDrawingView(node: node)
        default: OpenUITextView(node: node, library: library, state: state)
        }
    }
}

struct OpenUIChildren: View {
    let nodes: [OpenUINode]
    let library: String
    let state: OpenUIWidgetState
    var body: some View {
        ForEach(nodes) { child in
            OpenUIComponentView(node: child, library: library, state: state)
        }
    }
}
