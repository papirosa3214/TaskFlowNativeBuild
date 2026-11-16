import ActivityKit
import SwiftUI
import WidgetKit

struct ChatActivityWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: ChatActivityAttributes.self) { context in
            ChatActivityLockScreen(state: context.state, stale: context.isStale)
                .padding(14)
                .activityBackgroundTint(.black)
                .activitySystemActionForegroundColor(.white)
                .widgetURL(destination(context.attributes))
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    ChatActivityAvatar(snapshot: context.state.snapshot, size: 32)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    ChatActivityClock(state: context.state, stale: context.isStale)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(context.state.snapshot.title)
                            .font(chatActivityFont(context.state.typography.heading, bold: true))
                            .foregroundStyle(.white)
                            .lineLimit(2)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        HStack(spacing: 10) {
                            ChatActivityAction(state: context.state, stale: context.isStale)
                            Spacer(minLength: 4)
                            ChatActivityIndicators(state: context.state)
                        }
                    }
                }
            } compactLeading: {
                ChatActivityAvatar(snapshot: context.state.snapshot, size: 24)
            } compactTrailing: {
                Image(systemName: context.isStale ? "wifi.slash" : context.state.snapshot.actionSymbol)
                    .foregroundStyle(.white)
                    .accessibilityLabel(context.isStale ? "Нет связи" : context.state.snapshot.actionTitle)
            } minimal: {
                Image(systemName: context.isStale ? "wifi.slash" : context.state.snapshot.actionSymbol)
                    .accessibilityLabel(context.isStale ? "Нет связи" : context.state.snapshot.actionTitle)
            }
            .widgetURL(destination(context.attributes))
        }
    }

    private func destination(_ attributes: ChatActivityAttributes) -> URL? {
        var url = URLComponents()
        url.scheme = "taskflow"
        url.host = "chat-activity"
        url.queryItems = [URLQueryItem(name: "kind", value: attributes.kind), URLQueryItem(name: "id", value: attributes.chatID)]
        return url.url
    }
}

private func chatActivityFont(_ style: ChatActivityTypography.Style, bold: Bool = false) -> Font {
    if let name = bold ? style.bold : style.regular {
        return .custom(name, size: style.size, relativeTo: bold ? .headline : .subheadline)
    }
    return .system(size: style.size, weight: bold ? .semibold : .regular)
}

private struct ChatActivityAvatar: View {
    let snapshot: ChatActivitySnapshot
    let size: CGFloat
    var body: some View {
        AssigneeBadge(slug: snapshot.avatarSlug, initials: "А", color: "#35B8A3", size: size)
            .accessibilityHidden(true)
    }
}

private struct ChatActivityLockScreen: View {
    let state: ChatActivityAttributes.ContentState
    let stale: Bool
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                ChatActivityAvatar(snapshot: state.snapshot, size: 48)
                Text(state.snapshot.title)
                    .font(chatActivityFont(state.typography.heading, bold: true))
                    .lineLimit(2)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            Divider().overlay(.white.opacity(0.16))
            if let explanation = state.snapshot.explanation, !explanation.isEmpty {
                Text(explanation)
                    .font(chatActivityFont(state.typography.body))
                    .lineLimit(2)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            HStack(spacing: 8) {
                ChatActivityAction(state: state, stale: stale)
                Spacer(minLength: 4)
                ChatActivityClock(state: state, stale: stale)
            }
        }
        .foregroundStyle(.white)
    }
}

private struct ChatActivityAction: View {
    let state: ChatActivityAttributes.ContentState
    let stale: Bool
    var body: some View {
        Label(stale ? "Нет связи" : state.snapshot.actionTitle,
              systemImage: stale ? "wifi.slash" : state.snapshot.actionSymbol)
            .font(chatActivityFont(state.typography.meta))
            .foregroundStyle(.white)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
    }
}

private struct ChatActivityClock: View {
    let state: ChatActivityAttributes.ContentState
    let stale: Bool
    private var start: Date { Date(timeIntervalSince1970: state.snapshot.startedAt) }
    var body: some View {
        HStack(spacing: 6) {
            Text(start, style: .time).foregroundStyle(.white)
            if let end = state.endedAt {
                Text("+")
                Text(Duration.seconds(max(0, end.timeIntervalSince(start))).formatted(.time(pattern: .minuteSecond)))
            } else {
                Text("+")
                Text(timerInterval: start...max(start.addingTimeInterval(86_400), Date().addingTimeInterval(1)), countsDown: false)
                    .frame(width: CGFloat(state.typography.meta.size) * 5, alignment: .trailing)
            }
        }
        .font(chatActivityFont(state.typography.meta))
        .monospacedDigit()
        .foregroundStyle(stale ? .white : .green)
        .lineLimit(1)
        .minimumScaleFactor(0.8)
        .accessibilityElement(children: .combine)
    }
}

private struct ChatActivityIndicators: View {
    let state: ChatActivityAttributes.ContentState
    var body: some View {
        HStack(spacing: 10) {
            if state.snapshot.planTotal > 0 {
                Label("\(state.snapshot.planDone)/\(state.snapshot.planTotal)", systemImage: "checklist")
            }
            if state.snapshot.agents > 0 {
                Label("\(state.snapshot.agents)", systemImage: "person.2")
            }
            if state.snapshot.queued > 0 {
                Label("\(state.snapshot.queued)", systemImage: "text.bubble")
            }
        }
        .font(chatActivityFont(state.typography.meta))
        .foregroundStyle(.white)
        .lineLimit(1)
        .minimumScaleFactor(0.8)
        .fixedSize(horizontal: true, vertical: false)
    }
}
