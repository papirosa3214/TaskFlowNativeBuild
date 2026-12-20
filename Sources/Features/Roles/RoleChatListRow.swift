import SwiftUI
import AVFoundation
import UniformTypeIdentifiers
import PhotosUI
import UIKit
import QuickLook

/// Строка списка чатов — одна на все виды (роль, группа, помощник владельца):
/// аватар, имя, превью, время, бейдж непрочитанных. Строка во всю ширину,
/// без карточки и шеврона — вид списка, а не меню настроек.
struct ChatListRow: View {
    static let avatarSize: TFAvatar.Size = .rail
    static let avatarGap = TFSpacing.md
    static let verticalPadding = TFSpacing.sm
    private static let minimumHeight = avatarSize.rawValue + verticalPadding * 2

    let title: String
    let preview: String
    let time: String?
    let unread: Int
    /// Название задачи, за которой закреплён чат (`nil` — свободный).
    var taskTitle: String?
    /// Ход роли в комнате: идёт сейчас или нет.
    var turn: RoomTurn? = nil
    /// Занятый контекст сессии, например «Контекст 42%».
    var contextLabel: String? = nil
    /// Подпись стадии, если вызывающая сторона передаёт её сама.
    var status: String? = nil
    var projectName: String? = nil
    var sessionModel: String? = nil
    var workingDirectory: String? = nil
    var showsSessionDetails = false
    /// Участник слева. Нет участника — строка без кружка.
    var member: RoleChatMember? = nil
    /// Кружок рисует соседняя кнопка. Строка отдаёт только текст,
    /// без левого отступа: его занимает кружок.
    var omitsAvatar = false

    /// Сессии передают свой цвет; состояния ролей оформляются отдельно.
    var statusColor: Color? = nil

    /// Единственная отметка стадии на строке: подпись и цвет в одном месте.
    /// Сначала явная подпись вызывающей стороны (сессии), затем подтверждённая
    /// сервером стадия хода роли. Палитра общая со статусами задач
    /// (`TFTaskStatus`): в работе — бирюзовый, выполнено — зелёный.
    private var statusMark: (label: String, color: Color)? {
        if let status, !status.isEmpty {
            return (status, statusColor ?? .tfDim)
        }
        switch turn?.status {
        case "working": return ("в работе", TFTaskStatus.inProgress.color)
        case "done": return ("выполнено", TFTaskStatus.done.color)
        case "waiting": return ("ожидает", .tfDim)
        case "blocked": return ("заблокировано", TFTaskStatus.blocked.color)
        default: return turn?.running == true ? ("в работе", TFTaskStatus.inProgress.color) : nil
        }
    }

    /// Строка под превью: контекст и проект. Стадия — рядом с названием.
    private var metaLine: String? {
        let parts = [contextLabel, projectName]
            .compactMap { $0 }
            .filter { !$0.isEmpty }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    /// Стадия стоит рядом с названием — одно место на строке
    /// (владелец 15.11.2026: убрать вторую такую же отметку снизу).
    private var displayedTitle: AttributedString {
        var text = AttributedString(title)
        if let mark = statusMark {
            var suffix = AttributedString(" · " + mark.label)
            suffix.foregroundColor = mark.color
            text.append(suffix)
        }
        return text
    }

    var body: some View {
        HStack(alignment: .center, spacing: Self.avatarGap) {
            if let member, !omitsAvatar {
                RoleMemberAvatar(member: member, size: Self.avatarSize)
                    .environment(\.tfAvatarAnimationAllowed, false)
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 2) {
                if showsSessionDetails {
                    HStack(alignment: .firstTextBaseline, spacing: TFSpacing.xs) {
                        Text(title).tfText(.listTitle).fontWeight(unread > 0 ? .semibold : .regular)
                            .foregroundStyle(Color.tfText).lineLimit(1)
                        if let mark = statusMark {
                            Text(mark.label).tfText(.micro).foregroundStyle(mark.color).lineLimit(1)
                        }
                    }
                } else {
                    Text(displayedTitle)
                        .tfText(.listTitle)
                        .fontWeight(unread > 0 ? .semibold : .regular)
                        .foregroundStyle(Color.tfText)
                        .lineLimit(1)
                }
                Text(preview)
                    .tfText(.body)
                    .foregroundStyle(Color.tfSub)
                    .lineLimit(1)
                if showsSessionDetails {
                    HStack(alignment: .firstTextBaseline, spacing: TFSpacing.sm) {
                        Text(contextLabel ?? "Контекст —")
                            .tfText(.caption).monospacedDigit().foregroundStyle(Color.tfDim)
                        if let sessionModel {
                            Text(sessionModel).tfText(.meta).foregroundStyle(Color.tfSub)
                                .lineLimit(1).truncationMode(.middle)
                        }
                    }
                    if let projectName {
                        Text(projectName).tfText(.caption).foregroundStyle(Color.tfDim).lineLimit(1)
                    }
                    Label(workingDirectory ?? "Папка не указана", systemImage: "folder")
                        .tfText(.caption).foregroundStyle(Color.tfDim)
                        .lineLimit(1).truncationMode(.middle)
                        .accessibilityLabel("Рабочая папка: " + (workingDirectory ?? "не указана"))
                } else if let metaLine {
                    Text(metaLine)
                        .tfText(.caption)
                        .foregroundStyle(Color.tfDim)
                        .lineLimit(1)
                }
                // Пометка «чат за задачей»: по ней видно, куда уходит
                // переписка (владелец 21.09.2026: «пометка нужна»).
                if let taskTitle, !taskTitle.isEmpty {
                    Label(taskTitle, systemImage: "checklist")
                        .tfText(.caption)
                        .foregroundStyle(Color.tfDim)
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if time != nil || unread > 0 {
                VStack(alignment: .trailing, spacing: TFSpacing.xs) {
                    if let time {
                        Text(time)
                            .tfText(.meta)
                            .foregroundStyle(Color.tfDim)
                    }
                    if unread > 0 { badge }
                }
                .fixedSize(horizontal: true, vertical: false)
            }
        }
        .padding(.leading, omitsAvatar ? 0 : TFSpacing.screenHorizontal)
        .padding(.trailing, TFSpacing.screenHorizontal)
        .padding(.vertical, Self.verticalPadding)
        .frame(minHeight: Self.minimumHeight)
        .contentShape(Rectangle())
        // Строка целиком — одна единица для VoiceOver: без этого он читает
        // аватар, имя, превью и время как четыре отдельных элемента.
        .accessibilityElement(children: .combine)
    }

    private var badge: some View {
        Text(unread > 99 ? "99+" : "\(unread)")
            .tfText(.caption)
            .fontWeight(.semibold)
            .foregroundStyle(Color.tfPaper)
            .padding(.horizontal, TFSpacing.xs + 2)
            .frame(minWidth: 20, minHeight: 20)
            .background(Capsule().fill(Color.tfRedSolid))
            .accessibilityLabel("Непрочитанных: \(unread)")
    }
}

// FlowLayout переехал в Sources/DesignSystem/Components/FlowLayout.swift
// (28.09.2026) — чипам «Сведения» на карточке задачи нужна та же раскладка.

/// Аватар участника чата — фото, если оно есть у учётки, иначе инициалы.
struct RoleMemberAvatar: View {
    let member: RoleChatMember
    var size: TFAvatar.Size = .xl

    var body: some View {
        let initials = member.initials ?? String(member.name.prefix(1))
        let tint = Color(hex: member.avatarColor ?? TFHexDefault.unassigned)
        // Внешний агент: серверная картинка — чужой краб, не портрет. Пока
        // владелец не поставил своё фото, рисуем инициалы. Своё фото читает
        // `TFAvatar` из `AvatarCrop`, серверный адрес сюда не подмешиваем.
        // Картинку грузит TFAvatar (SDWebImage с кэшем). Раньше здесь стоял
        // AsyncImage без кэша: при прокрутке списка строки пересоздаются, и
        // аватар каждый раз скачивался заново — кружки в шапке и строки чатов
        // подрагивали заглушкой вместо фото (владелец 05.12.2026).
        if RoleAvatarAsset.isExternalChatRole(roleKey: member.roleKey, userID: member.id) {
            TFAvatar(size: size, initials: initials, tint: tint, userID: member.id)
        } else {
            TFAvatar(size: size, initials: initials, tint: tint, userID: member.id, urlPath: member.avatarURL)
        }
    }
}

/// Время в строке списка чатов: сегодня — часы, вчера — словом, дальше до
/// недели — день недели, ещё дальше — дата. Формат взят у Teams, потому что
/// строка списка читается «когда было последнее сообщение», а не «сколько
/// прошло» (`RelativeTime` в этой же папке отвечает на второй вопрос).
enum ChatListTime {
    /// Московские часы: строка списка и плашка дня внутри чата обязаны
    /// называть один и тот же день одним и тем же словом (общее правило
    /// проекта — все даты в Europe/Moscow).
    private static var moscow: TimeZone { TimeZone(identifier: "Europe/Moscow") ?? .current }
    private static func moscowCalendar() -> Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = moscow
        return cal
    }

    private static let clock: DateFormatter = {
        let formatter = DateFormatter()
        formatter.timeZone = moscow
        formatter.dateFormat = "HH:mm"
        return formatter
    }()

    private static let weekday: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "ru_RU")
        formatter.timeZone = moscow
        formatter.dateFormat = "EEE"
        return formatter
    }()

    private static let shortDate: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "ru_RU")
        formatter.timeZone = moscow
        formatter.dateFormat = "dd.MM"
        return formatter
    }()

    static func label(_ raw: String?) -> String? {
        guard let moment = DateFormats.sqliteUTC(raw) else { return nil }
        let calendar = moscowCalendar()
        if calendar.isDateInToday(moment) { return clock.string(from: moment) }
        if calendar.isDateInYesterday(moment) { return "Вчера" }
        let days = calendar.dateComponents(
            [.day],
            from: calendar.startOfDay(for: moment),
            to: calendar.startOfDay(for: Date())
        ).day ?? 0
        if days < 7 { return weekday.string(from: moment).capitalized }
        return shortDate.string(from: moment)
    }
}
