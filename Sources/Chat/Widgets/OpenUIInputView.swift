import SwiftUI

struct OpenUIInputView: View {
    let node: OpenUINode
    let library: String
    let state: OpenUIWidgetState
    @State private var dateOpen = false
    @State private var numericDraft = ""
    @FocusState private var inputFocused: Bool
    private var label: String { node.text("label", fallback: node.text("title", fallback: node.text("name"))) }
    var body: some View {
        content.disabled(!state.interactive || node.flag("disabled"))
    }
    @ViewBuilder private var content: some View {
        switch node.name {
        case "Button", "IconButton":
            Button { state.press(node) } label: {
                HStack {
                    if !node.text("icon").isEmpty { OpenUIIcon(name: node.text("icon")) }
                    if node.name == "Button" || !label.isEmpty { Text(label).tfText(.body) }
                }
            }
            .disabled(state.busy)
            .accessibilityLabel(label.isEmpty ? node.text("icon") : label)
        case "Pressable":
            Button { state.press(node) } label: { OpenUIChildren(nodes: node.children(), library: library, state: state) }
                .disabled(state.busy)
                .accessibilityAddTraits(node.flag("selected") ? [.isSelected] : [])
        case "Input":
            VStack(alignment: .leading, spacing: TFSpacing.xs) {
                if !label.isEmpty { Text(label).tfText(.caption) }
                Group {
                    if node.text("type") == "password" { SecureField(node.text("placeholder"), text: stringBinding) }
                    else { TextField(node.text("placeholder"), text: stringBinding).keyboardType(node.text("type") == "number" ? .decimalPad : node.text("type") == "email" ? .emailAddress : .default) }
                }
                .focused($inputFocused)
                .textFieldStyle(.roundedBorder)
                .accessibilityLabel(label)
                .onChange(of: inputFocused) { _, focused in if focused { numericDraft = state.value(node).openUIText ?? "" } }
            }
        case "TextArea":
            VStack(alignment: .leading, spacing: TFSpacing.xs) {
                if !label.isEmpty { Text(label).tfText(.caption) }
                TextEditor(text: stringBinding)
                    .frame(minHeight: CGFloat(min(max(node.number("rows", fallback: 3), 2), 12)) * 24)
                    .accessibilityLabel(label.isEmpty ? "Текст" : label)
            }
        case "Select", "SegmentedControl", "RadioGroup":
            Group {
                if node.name == "SegmentedControl" {
                    picker.pickerStyle(.segmented)
                } else if node.name == "RadioGroup" { picker.pickerStyle(.inline) }
                else { picker.pickerStyle(.menu) }
            }
        case "Checkbox", "Toggle":
            let field = node.name == "Checkbox" ? "checked" : "on"
            Toggle(label, isOn: Binding(get: { state.value(node, field: field) == .bool(true) }, set: { state.change(node, field: field, value: .bool($0)) })) // design-system-guard: ignore — чистый системный Toggle по правилу владельца «нативный»
        case "Slider":
            VStack(alignment: .leading, spacing: TFSpacing.xs) {
                LabeledContent(label, value: (state.value(node).openUIText ?? "") + node.text("unit"))
                if case let .array(values) = state.value(node) {
                    ForEach(values.indices, id: \.self) { index in
                        Slider(value: rangeBinding(index), in: sliderRange, step: max(node.number("step", fallback: 1), 0.0001))
                            .accessibilityLabel((label.isEmpty ? "Значение" : label) + " \(index + 1)")
                    }
                } else {
                    Slider(value: numberBinding, in: sliderRange, step: max(node.number("step", fallback: 1), 0.0001))
                        .accessibilityLabel(label.isEmpty ? "Значение" : label)
                }
            }
        case "DatePicker":
            Button {
                dateOpen = true
            } label: {
                LabeledContent(label.isEmpty ? "Дата" : label, value: state.value(node).openUIText ?? "Выбрать")
            }
            .popover(isPresented: $dateOpen) {
                DatePicker(label.isEmpty ? "Дата" : label, selection: dateBinding, in: dateRange, displayedComponents: .date)
                    .datePickerStyle(.graphical)
                    .padding()
                    .presentationCompactAdaptation(.popover)
            }
        case "Timer": OpenUITimerView(node: node, state: state)
        default: Text("Поле \(node.name) недоступно").tfText(.caption)
        }
    }
    private var stringBinding: Binding<String> {
        Binding(get: { node.text("type") == "number" && inputFocused ? numericDraft : state.value(node).openUIText ?? "" }, set: { raw in
            if node.text("type") == "number" {
                numericDraft = raw
                if raw.isEmpty { state.change(node, value: .null) }
                else if let number = Double(raw.replacingOccurrences(of: ",", with: ".")), number.isFinite { state.change(node, value: .number(number)) }
            } else { state.change(node, value: .string(raw)) }
        })
    }
    private func rangeBinding(_ index: Int) -> Binding<Double> {
        Binding(get: { state.value(node).openUIArray.indices.contains(index) ? state.value(node).openUIArray[index].openUINumber ?? sliderRange.lowerBound : sliderRange.lowerBound }, set: { value in
            var values = state.value(node).openUIArray
            guard values.indices.contains(index) else { return }
            let lower = index > 0 ? values[index - 1].openUINumber ?? sliderRange.lowerBound : sliderRange.lowerBound
            let upper = index + 1 < values.count ? values[index + 1].openUINumber ?? sliderRange.upperBound : sliderRange.upperBound
            values[index] = .number(min(max(value, lower), upper))
            state.change(node, value: .array(values))
        })
    }
    private var numberBinding: Binding<Double> {
        Binding(get: { min(max(state.value(node).openUINumber ?? sliderRange.lowerBound, sliderRange.lowerBound), sliderRange.upperBound) }, set: { state.change(node, value: .number($0)) })
    }
    private var sliderRange: ClosedRange<Double> {
        let lower = node.number("min")
        return lower ... max(node.number("max", fallback: 100), lower)
    }
    private struct Option: Identifiable { let id: String; let value: String; let label: String }
    private var options: [Option] {
        let items = node.array("options").isEmpty ? node.children("items").map { JSONValue.object($0.props) } : node.array("options")
        return items.enumerated().map { index, value in
            let object = value.openUIObject
            return Option(id: "\(node.id)/option/\(index)", value: object["value"]?.openUIText ?? value.openUIText ?? "", label: object["label"]?.openUIText ?? value.openUIText ?? "")
        }
    }
    private var picker: some View {
        Picker(label, selection: stringBinding) {
            if (state.value(node).openUIText ?? "").isEmpty { Text(node.text("placeholder", fallback: "Выбрать")).tag("") }
            ForEach(options) { option in Text(option.label).tag(option.value) }
        }
    }
    private static let dateFormatter: DateFormatter = {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.timeZone = TimeZone(secondsFromGMT: 0); f.dateFormat = "yyyy-MM-dd"; return f
    }()
    private var dateBinding: Binding<Date> {
        Binding(get: { Self.dateFormatter.date(from: state.value(node).openUIText ?? "") ?? Date() }, set: { state.change(node, value: .string(Self.dateFormatter.string(from: $0))) })
    }
    private var dateRange: ClosedRange<Date> {
        let lower = Self.dateFormatter.date(from: node.text("min")) ?? .distantPast
        let upper = Self.dateFormatter.date(from: node.text("max")) ?? .distantFuture
        return lower ... max(lower, upper)
    }
}

private struct OpenUITimerView: View {
    let node: OpenUINode
    let state: OpenUIWidgetState
    @State private var started: Date?
    @State private var initial: Double = 0
    var body: some View {
        TimelineView(.animation(minimumInterval: 1, paused: started == nil)) { context in
            let seconds = started.map { max(0, initial - context.date.timeIntervalSince($0)) } ?? (state.value(node, field: "seconds").openUINumber ?? node.number("seconds"))
            VStack(alignment: .leading, spacing: TFSpacing.sm) {
                Text(node.text("label", fallback: "Таймер")).tfText(.caption)
                Text(Duration.seconds(seconds).formatted(.time(pattern: .minuteSecond))).tfText(.title).monospacedDigit()
                Button(started == nil ? "Запустить" : "Пауза") {
                    if started == nil { initial = seconds; started = Date() }
                    else { started = nil; state.change(node, field: "seconds", value: .number(seconds.rounded(.up))) }
                }
            }
            .onChange(of: seconds <= 0) { _, finished in
                if finished, started != nil { started = nil; state.change(node, field: "seconds", value: 0) }
            }
        }
    }
}
