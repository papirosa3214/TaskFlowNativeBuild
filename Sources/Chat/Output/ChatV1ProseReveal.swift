import Foundation
import SwiftUI

/// Affects how glyphs are drawn, not text width/height, message state or the
/// server clock. This modifier is attached to individual prose Text views,
/// never to a row, table, action, or widget container.
extension View {
    @ViewBuilder
    func chatV1ProseReveal<Revision: Equatable>(enabled: Bool, revision: Revision) -> some View {
        if enabled {
            modifier(ChatV1ProseRevealModifier(revision: revision))
        } else {
            self
        }
    }
}

private struct ChatV1ProseRevealModifier<Revision: Equatable>: ViewModifier {
    let revision: Revision
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var visibility = ChatV1ProseVisibility()
    @State private var ticking = true

    func body(content: Content) -> some View {
        if reduceMotion {
            content
        } else {
            TimelineView(.animation(minimumInterval: 1.0 / 60.0, paused: !ticking)) { _ in
                content.textRenderer(ChatV1ProseRenderer(visibility: visibility))
            }
            .task(id: revision) {
                ticking = true
                do { try await Task.sleep(for: .milliseconds(210)) } catch { return }
                ticking = false
            }
        }
    }
}

// One clock per Text. Draw ticks do not mutate observable SwiftUI properties.
private final class ChatV1ProseVisibility {
    var timeline = ChatV1ProseTimeline()
}

private struct ChatV1ProseRenderer: TextRenderer {
    let visibility: ChatV1ProseVisibility

    func draw(layout: Text.Layout, in context: inout GraphicsContext) {
        let now = ProcessInfo.processInfo.systemUptime
        let count = layout.reduce(0) { total, line in total + glyphCount(line) }
        visibility.timeline.observe(count, at: now)
        var index = 0
        for line in layout {
            let lineCount = glyphCount(line)
            if index + lineCount <= visibility.timeline.settledCount {
                context.draw(line)
                index += lineCount
                continue
            }
            for run in line {
                for glyph in run {
                    let opacity = visibility.timeline.opacity(of: index, at: now)
                    index += 1
                    if opacity >= 1 {
                        context.draw(glyph)
                    } else if opacity > 0 {
                        var local = context
                        local.opacity *= opacity
                        local.draw(glyph)
                    }
                }
            }
        }
    }

    private func glyphCount(_ line: Text.Layout.Line) -> Int {
        line.reduce(0) { $0 + $1.count }
    }
}
