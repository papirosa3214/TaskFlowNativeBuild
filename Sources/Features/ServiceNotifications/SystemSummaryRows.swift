import SwiftUI

/// Строка истории сбоев TaskFlow. Источник — `GET /api/system-state`.
/// Не является показателем доступности машины или свежести её телеметрии.
struct SystemSummaryItem: Identifiable {
    enum Kind: Int, CaseIterable {
        case broken, warning, repaired, normal
        var title: String {
            switch self {
            case .broken: "Поломки"
            case .warning: "Тревоги"
            case .repaired: "Починено"
            case .normal: "Работает в штатном режиме"
            }
        }
        var icon: String {
            switch self {
            case .broken: "xmark.circle"
            case .warning: "exclamationmark.circle"
            case .repaired: "checkmark.circle.fill"
            case .normal: "checkmark.circle"
            }
        }
        var color: Color {
            switch self {
            case .broken: .tfRed
            case .warning: .tfOrange
            case .repaired, .normal: .tfGreen
            }
        }
    }
    let id: String
    let title: String
    /// `nil` — подпись нечего рисовать: её не было или она была заглушкой
    /// («Сервер» у трёх проверок из шестнадцати). Пустой подписью строка
    /// выглядит полнее, но содержательно не добавляет ничего.
    let area: String?
    let message: String
    let kind: Kind
    let opensCard: Bool

    /// Поломки TaskFlow из `GET /api/system-state`. Закрытые архивом карточки
    /// починки сервер в `incidents` не отдаёт, поэтому отдельный список
    /// `closed` здесь не нужен: скрывать из `incidents` нечего.
    static func compose(incidents: [SystemState.Incident]) -> [Self] {
        incidents.map { incident in
            Self(id: incident.id, title: incident.title,
                 area: "Работа по устранению неисправности",
                 message: [incident.statusLine, incident.workLine].compactMap { $0 }
                    .joined(separator: "\n"),
                 kind: incident.fixed ? .repaired : .broken, opensCard: incident.opensCard)
        }
    }
}

struct SystemSummaryRows: View {
    let items: [SystemSummaryItem]
    let openTask: (String) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: TFSpacing.lg) {
            HStack(spacing: TFSpacing.sm) {
                ForEach(SystemSummaryItem.Kind.allCases, id: \.self) { kind in
                    Label("\(items.filter { $0.kind == kind }.count)", systemImage: kind.icon)
                        .foregroundStyle(kind.color)
                        .frame(maxWidth: .infinity)
                        .accessibilityLabel("\(kind.title): \(items.filter { $0.kind == kind }.count)")
                }
            }
            .frame(maxWidth: .infinity)
            .tfText(.row)
            ForEach(SystemSummaryItem.Kind.allCases, id: \.self) { kind in
                VStack(alignment: .leading, spacing: TFSpacing.md) {
                    Text(kind.title).tfText(.title).foregroundStyle(Color.tfText)
                    let matching = items.filter { $0.kind == kind }
                    if matching.isEmpty { Text("Нет").tfText(.row).foregroundStyle(Color.tfDim) }
                    ForEach(matching) { item in
                        if item.opensCard {
                            Button { openTask(item.id) } label: { SystemSummaryInformationRow(item: item, showsLink: true) }
                                .buttonStyle(TFTapRowStyle())
                                .accessibilityIdentifier("system-summary-task-\(item.id)")
                        } else { SystemSummaryInformationRow(item: item, showsLink: false) }
                    }
                }
            }
        }
        .padding(.vertical, TFSpacing.lg)
    }
}

struct SystemSummaryInformationRow: View {
    let item: SystemSummaryItem
    var showsLink = true

    var body: some View {
        TFListRow(
            leading: AnyView(
                Image(systemName: item.kind.icon).foregroundStyle(item.kind.color)
            ),
            content: AnyView(
                VStack(alignment: .leading, spacing: TFSpacing.xs) {
                    Text(item.title).tfText(.body).foregroundStyle(Color.tfText)
                    // Подпись рисуется, только когда несёт смысл: заглушка «Сервер»
                    // — это шум без содержания (владелец 16.10.2026).
                    if let area = item.area {
                        Text(area).tfText(.caption).foregroundStyle(Color.tfDim)
                    }
                    Text(item.message).tfText(.row).foregroundStyle(Color.tfSub)
                }
            ),
            verticalPadding: 0,
            horizontalPadding: 0,
            spacing: TFSpacing.sm,
            alignment: .top,
            chevron: showsLink ? .shown : .hidden
        )
        .multilineTextAlignment(.leading)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
    }
}
