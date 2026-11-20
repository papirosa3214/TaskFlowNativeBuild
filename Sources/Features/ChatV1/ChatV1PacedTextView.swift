import SwiftUI

/// Идущий ответ встаёт абзацами в ровном ритме, каждый с лёгкой вибрацией
/// (владелец 20.11.2026: «вывод ритмичный и плавный… если абзацы идут, то
/// абзацами, и отдача вибрацией… симметричное, по времени, а не как мясо
/// выскочило»; прежнее решение 11.11.2026 — «целыми абзацами с лёгкой
/// вибрацией», потерянное при переходе на v1).
///
/// Ничего не разбирается и не считается: рисуются готовые серверные блоки
/// (`text_blocks`), показывается их начало. Дописываемый абзац (хвост)
/// не показывается, пока сервер не прислал его блоком, — иначе буквы идут
/// вразнобой. Если сервер прислал сразу несколько абзацев, они выходят по
/// одному через равные промежутки, а не вываливаются разом. Готовый текст
/// (ход закончен) эта вью не рисует — его показывает обычный путь целиком.
struct ChatV1PacedTextView: View {
    let content: String
    let blocks: [ChatServerBlock]
    let checklist: ChecklistSyncContext?

    /// Промежуток между абзацами одной пачки.
    static let interval: Duration = .milliseconds(320)

    @State private var visible: Int

    init(content: String, blocks: [ChatServerBlock], checklist: ChecklistSyncContext?) {
        self.content = content
        self.blocks = blocks
        self.checklist = checklist
        // Строка, которая появилась на экране посреди хода (прокрутка,
        // пересоздание ячейки), показывает уже имеющееся, а не проигрывает
        // его заново.
        _visible = State(initialValue: blocks.count)
    }

    var body: some View {
        Group {
            if visible > 0 {
                RoleReplyMarkdown(
                    text: content,
                    isStreaming: true,
                    checklist: checklist,
                    serverBlocks: Array(blocks.prefix(visible))
                )
            }
        }
        .sensoryFeedback(.impact(weight: .light, intensity: 0.55), trigger: visible) { old, new in
            new > old
        }
        .task(id: blocks.count) {
            if visible > blocks.count { visible = blocks.count }
            // Первый абзац пачки — сразу, остальные — через равные промежутки.
            while visible < blocks.count {
                visible += 1
                guard visible < blocks.count else { break }
                try? await Task.sleep(for: Self.interval)
                if Task.isCancelled { return }
            }
        }
    }
}
