import SwiftUI

struct RoutineOccurrenceRow: View {
    let occurrence: RoutineOccurrence
    var compact = false
    let onOpen: () -> Void

    var body: some View {
        Button(action: onOpen) {
            HStack(spacing: TFSpacing.xs) {
                Image(systemName: occurrence.status == "scheduled" ? "clock.arrow.circlepath" : "bolt.circle")
                VStack(alignment: .leading, spacing: TFSpacing.xs) {
                    Text(occurrence.title).tfText(compact ? .micro : .action).lineLimit(compact ? 1 : 2)
                    if !compact {
                        Text("\(occurrence.timeLabel) · \(occurrence.timezone) · \(status)")
                            .tfText(.caption).foregroundStyle(Color.tfSub)
                    }
                }
                Spacer(minLength: 0)
            }
            .foregroundStyle(Color.tfText)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, compact ? 0 : TFSpacing.sm)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Автоматизация: \(occurrence.title), \(occurrence.timeLabel), \(status)")
        .accessibilityIdentifier("routine.occurrence.\(occurrence.id)")
    }

    private var status: String {
        // Владелец 08.12.2026: «перехожу в запланированные задачи и не вижу,
        // выполняется ли там что-то». Карточка-вхождение помнит своё
        // состояние — показываем его прямо в календаре.
        if occurrence.taskStatus == "completed" { return "Выполнена" }
        switch occurrence.taskState {
        case "in_progress": return "Выполняется"
        case "review": return "На проверке"
        case "blocked": return "Заблокирована"
        default: break
        }
        return switch occurrence.status {
        case "scheduled": "По расписанию"
        case "created": "Запуск"
        case "skipped": "Пропущено"
        case "error", "failed": "Ошибка"
        default: occurrence.status
        }
    }
}

/// Будущий запуск открывает карточку задачи с расписанием; запуск — саму задачу.
/// Расписание живёт в карточке задачи (владелец 06.12.2026), поэтому id
/// расписания — это и есть id карточки.
struct RoutineOccurrenceDestination: View {
    let occurrence: RoutineOccurrence
    @State private var cardTaskID: String?

    var body: some View {
        if let jobId = hermesJobID {
            // Вхождение рутины Гермеса: карточки задачи у неё нет, открываем
            // саму рутину — так же, как задача открывается карточкой.
            HermesOccurrenceRoutineView(jobId: jobId)
        } else {
            Group {
                if let cardTaskID {
                TFLoading(.block)
                    .taskCardSheet(taskID: $cardTaskID)
                } else {
                    TFLoading(.block)
                }
            }
            .task {
                cardTaskID = occurrence.taskId ?? occurrence.scheduleId
            }
        }
    }

    /// `hermes:<job_id>` — вхождение рутины Гермеса, а не задачи.
    private var hermesJobID: String? {
        let prefix = "hermes:"
        return occurrence.scheduleId.hasPrefix(prefix) ? String(occurrence.scheduleId.dropFirst(prefix.count)) : nil
    }
}
