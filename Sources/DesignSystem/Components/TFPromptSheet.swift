import SwiftUI

/// Одна строка нижнего окошка: Lucide-иконка, название, пояснение и шеврон
/// не нужны — это меню, а не переход.
public struct TFPromptSheetRow: Identifiable {
    public let id = UUID()
    public let title: String
    public let icon: String?
    public let subtitle: String?
    public let isDestructive: Bool
    public let action: () -> Void

    public init(
        _ title: String,
        icon: String? = nil,
        subtitle: String? = nil,
        isDestructive: Bool = false,
        action: @escaping () -> Void
    ) {
        self.title = title
        self.icon = icon
        self.subtitle = subtitle
        self.isDestructive = isDestructive
        self.action = action
    }
}

/// Нижнее окошко-меню в стиле меню троеточия треда (владелец 12.12.2026):
/// «плюсик» композера, окно сессии и дополнительные вопросы (архив, удаление)
/// открываются одним и тем же листом снизу, а не поповером со стрелкой и не
/// центрированным диалогом.
///
/// Строки — свои (`HStack` + `TFActionIcon`), потому что `TFListRow` в режиме
/// `.plain` рисует SF Symbols, а здесь иконки Lucide. Нажатие на строку
/// закрывает окошко до выполнения действия, чтобы меню не висело поверх
/// следующего экрана.
public struct TFPromptSheetList: View {
    public let title: String
    public let message: String?
    public let showsCloseButton: Bool
    public let rows: [TFPromptSheetRow]
    public let onClose: () -> Void

    public init(
        title: String,
        message: String? = nil,
        showsCloseButton: Bool = true,
        rows: [TFPromptSheetRow],
        onClose: @escaping () -> Void
    ) {
        self.title = title
        self.message = message
        self.showsCloseButton = showsCloseButton
        self.rows = rows
        self.onClose = onClose
    }

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                    if index > 0 { Divider().padding(.leading, TFSpacing.screenHorizontal + 32) }
                    rowView(row)
                }
                if let message {
                    Text(message)
                        .tfText(.meta)
                        .foregroundStyle(Color.tfSub)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, TFSpacing.screenHorizontal)
                        .padding(.top, TFSpacing.md)
                }
                if showsCloseButton {
                    TFButton("Закрыть", variant: .outline) { onClose() }
                        .padding(.horizontal, TFSpacing.screenHorizontal)
                        .padding(.top, TFSpacing.lg)
                }
            }
            .padding(.vertical, TFSpacing.sm)
        }
        .scrollBounceBehavior(.basedOnSize)
        .presentationDetents([.height(preferredHeight)])
        .presentationDragIndicator(.hidden)
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
    }

    /// Высота окошка — по числу строк: снизу не остаётся пустого места,
    /// а длинное пояснение всё равно прокручивается.
    private var preferredHeight: CGFloat {
        var height = CGFloat(rows.count) * 48 + 130
        if message != nil { height += 44 }
        if showsCloseButton { height += 72 }
        return min(520, max(220, height))
    }

    private func rowView(_ row: TFPromptSheetRow) -> some View {
        Button {
            onClose()
            row.action()
        } label: {
            HStack(spacing: TFSpacing.md) {
                if let icon = row.icon {
                    TFActionIcon(name: icon)
                        .foregroundStyle(row.isDestructive ? Color.tfRed : Color.tfSub)
                        .frame(width: 24)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(row.title)
                        .tfText(.body)
                        .foregroundStyle(row.isDestructive ? Color.tfRed : Color.tfText)
                    if let subtitle = row.subtitle {
                        Text(subtitle)
                            .tfText(.meta)
                            .foregroundStyle(Color.tfSub)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, TFSpacing.screenHorizontal)
            .frame(minHeight: 48)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

public extension View {
    /// Нижнее окошко со списком действий вместо поповера и системного диалога.
    func tfPromptSheet(
        isPresented: Binding<Bool>,
        title: String,
        message: String? = nil,
        showsCloseButton: Bool = true,
        rows: @escaping () -> [TFPromptSheetRow]
    ) -> some View {
        tfSheet(isPresented: isPresented) {
            TFBottomSheetContent(title: title, onClose: { isPresented.wrappedValue = false }) {
                TFPromptSheetList(
                    title: title,
                    message: message,
                    showsCloseButton: showsCloseButton,
                    rows: rows(),
                    onClose: { isPresented.wrappedValue = false }
                )
            }
        }
    }
}
