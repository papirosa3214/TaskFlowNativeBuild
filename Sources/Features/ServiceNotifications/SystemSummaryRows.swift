import SwiftUI

/// Одна строка на поломку TaskFlow. Источник один — `GET /api/system-state`:
/// проверки инфра-сервиса `.110:5198` в сводку больше не входят (владелец
/// 19.11.2026: «Состояние системы» показывает только поломки самого TaskFlow).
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
    let taskID: String?

    /// Поломки TaskFlow из `GET /api/system-state`. Закрытые архивом карточки
    /// починки сервер в `incidents` не отдаёт, поэтому отдельный список
    /// `closed` здесь не нужен: скрывать из `incidents` нечего.
    static func compose(incidents: [SystemState.Incident]) -> [Self] {
        incidents.map { incident in
            Self(id: incident.id, title: incident.title,
                 area: "Работа по устранению неисправности",
                 message: [incident.statusLine, incident.workLine].compactMap { $0 }
                    .joined(separator: "\n"),
                 kind: incident.fixed ? .repaired : .broken, taskID: incident.id)
        }
    }
}

struct SystemSummaryRows: View {
    let items: [SystemSummaryItem]
    let openTask: (String) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: TFSpacing.lg) {
            HStack(spacing: TFSpacing.lg) {
                ForEach(SystemSummaryItem.Kind.allCases, id: \.self) { kind in
                    Label("\(items.filter { $0.kind == kind }.count)", systemImage: kind.icon)
                        .foregroundStyle(kind.color)
                        .accessibilityLabel("\(kind.title): \(items.filter { $0.kind == kind }.count)")
                }
            }.tfText(.row)
            ForEach(SystemSummaryItem.Kind.allCases, id: \.self) { kind in
                VStack(alignment: .leading, spacing: TFSpacing.md) {
                    Text(kind.title).tfText(.title).foregroundStyle(Color.tfText)
                    let matching = items.filter { $0.kind == kind }
                    if matching.isEmpty { Text("Нет").tfText(.row).foregroundStyle(Color.tfDim) }
                    ForEach(matching) { item in
                        if let taskID = item.taskID {
                            Button { openTask(taskID) } label: { SystemSummaryInformationRow(item: item, showsLink: true) }
                                .buttonStyle(TFTapRowStyle())
                                .accessibilityIdentifier("system-summary-task-\(taskID)")
                        } else { SystemSummaryInformationRow(item: item, showsLink: false) }
                    }
                }
            }
        }
        .padding(TFSpacing.lg)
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
