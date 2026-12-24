import SwiftUI
import Observation

/// Ответ `GET /server-status` — поля сняты живым чтением серверного кода
/// (`server/src/index.ts`, роут `/api/server-status`, НЕ живым запросом —
/// он требует токен владельца, которого у исполнителя этой задачи нет и не
/// должно быть). Спека API.md полей не перечисляет («статус сервера»),
/// поэтому источник истины здесь — код сервера (правило ARCHITECTURE.md п.3).
struct ServerStatusResponse: Decodable, Sendable {
    let ok: Bool
    let uptimeSec: Int
    let commit: String?
    let commitAt: String?
    let tasksActive: Int
    let tasksTotal: Int
    let dbBytes: Int?
    let ollamaOnline: Bool
    let ollamaModel: String

    enum CodingKeys: String, CodingKey {
        case ok
        case uptimeSec = "uptime_sec"
        case commit
        case commitAt = "commit_at"
        case tasksActive = "tasks_active"
        case tasksTotal = "tasks_total"
        case dbBytes = "db_bytes"
        case ollamaOnline = "ollama_online"
        case ollamaModel = "ollama_model"
    }
}

/// Вью-модель блока «Сервер» — spec/SCREENS-2.md §6 п.5, состояния строго по
/// факту запроса (не отвечает / грузится / успех). Отдельный `APIClient()` —
/// тот же приём, что у `TodayViewModel` (клиент `Sendable`, второй экземпляр
/// безопасен).
@MainActor
@Observable
final class ServerStatusViewModel {
    private let apiClient = APIClient()

    enum Phase: Equatable { case loading, failed, loaded }
    var phase: Phase = .loading
    var status: ServerStatusResponse?
    var pingResult: String?
    var isPinging = false
    private(set) var pingHistory = ServerPingHistory()

    func load() async {
        let loaded: ServerStatusResponse? = try? await apiClient.request(.get, "/server-status")
        guard !Task.isCancelled else { return }
        status = loaded
        phase = loaded == nil ? .failed : .loaded
    }

    func ping() async {
        await measurePing()
        await load()
    }

    func pollPing() async {
        while !Task.isCancelled {
            await measurePing()
            do {
                try await Task.sleep(for: .seconds(3))
            } catch {
                return
            }
        }
    }

    private func measurePing() async {
        guard !isPinging, !Task.isCancelled else { return }
        isPinging = true
        defer { isPinging = false }
        let start = ProcessInfo.processInfo.systemUptime
        struct HealthResponse: Decodable { let ok: Bool }
        let health: HealthResponse? = try? await apiClient.request(
            .get, "/health", timeout: 5, headers: ["Cache-Control": "no-cache"], caching: false
        )
        guard !Task.isCancelled else { return }
        let end = ProcessInfo.processInfo.systemUptime
        let elapsedMs = Int(((end - start) * 1_000).rounded())
        pingHistory.record(ms: health?.ok == true ? elapsedMs : nil, at: end)
        if let health {
            pingResult = health.ok ? "\(elapsedMs) мс" : "Ошибка ответа"
        } else {
            pingResult = "Сервер недоступен"
        }
    }

}

/// Форматтеры — буквальные порты `fmtUptime`/`fmtBytes` из
/// `src/screens/SettingsScreen.tsx` (числа/пороги 1:1, чтобы значения на
/// экране совпадали с вебом).
enum ServerStatusFormat {
    static func uptime(_ sec: Int) -> String {
        if sec < 60 { return "\(sec) с" }
        let minutes = sec / 60
        if minutes < 60 { return "\(minutes) мин" }
        let hours = minutes / 60
        if hours < 24 {
            let rest = minutes % 60
            return rest != 0 ? "\(hours) ч \(rest) мин" : "\(hours) ч"
        }
        let days = hours / 24
        let restHours = hours % 24
        return restHours != 0 ? "\(days) д \(restHours) ч" : "\(days) д"
    }

    static func bytes(_ bytes: Int) -> String {
        if bytes < 1024 * 1024 { return "\(Int((Double(bytes) / 1024).rounded())) КБ" }
        return String(format: "%.1f МБ", Double(bytes) / 1024 / 1024)
    }

    /// `commit_at` — ISO8601 с офсетом (`git log --format=%cI`), формат
    /// вывода как в вебе: «31 авг.».
    static func commitDate(_ iso: String) -> String? {
        guard let date = DateFormats.iso8601(iso) else { return nil }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "ru_RU")
        formatter.dateFormat = "d MMM"
        return formatter.string(from: date)
    }
}

/// Секция «Сервер» — spec §6 п.5, три состояния буквально по спеке: не
/// ответил / грузится / успех (с шестью строками внутри). Строки собраны на
/// `TFListRow` (не `TFFieldRow`) — сверено со скриншотом `settings.png`:
/// «Сервер»/«Локальная LLM» показывают только значение (не тап-строка,
/// `action: nil`), «Проверить связь» показывает значение И шеврон вместе
/// (шеврон дорисован вручную внутри `trailing`, раз он нужен ОДНОВРЕМЕННО
/// со значением — `TFListRow` в остальных местах их не смешивает).
struct ServerStatusSection: View {
    @Environment(\.scenePhase) private var scenePhase
    let viewModel: ServerStatusViewModel
    let monitorsPing: Bool

    private var isMonitoring: Bool { monitorsPing && scenePhase == .active }

    var body: some View {
        VStack(spacing: 0) {
                ServerPingMatrix(history: viewModel.pingHistory, isVisible: isMonitoring)
                    .padding(.horizontal, TFSpacing.sm)
                    .padding(.top, TFSpacing.sm)
                    .padding(.bottom, TFSpacing.xs)
                TFListRow(
                    icon: "network", iconStyle: .plain, title: "Адрес сервера",
                    trailing: AnyView(valueText(APIClient.baseURL.host.map { host in
                        APIClient.baseURL.port.map { "\(host):\($0)" } ?? host
                    } ?? APIClient.baseURL.absoluteString)),
                    titleStyle: .body, verticalPadding: TFSpacing.xs
                )
                TFDivider(inset: Self.rowDividerInset)
                switch viewModel.phase {
                case .failed:
                    TFListRow(icon: "xmark.circle", iconStyle: .plain, title: "TaskFlow API", trailing: AnyView(valueText("не отвечает", color: .tfCoral)), titleStyle: .body, verticalPadding: TFSpacing.xs)
                    TFDivider(inset: Self.rowDividerInset)
                    pingRow
                case .loading:
                    TFListRow(icon: "server.rack", iconStyle: .plain, title: "TaskFlow API", trailing: AnyView(valueText("проверяю связь…")), titleStyle: .body, verticalPadding: TFSpacing.xs)
                case .loaded:
                    loadedRows
                }
        }
        .task { await viewModel.load() }
        .task(id: isMonitoring) {
            guard isMonitoring else { return }
            await viewModel.pollPing()
        }
    }

    @ViewBuilder
    private var loadedRows: some View {
        if let status = viewModel.status {
            TFListRow(
                // Была "waveform.path.ecg" (кардиограмма) — просьба владельца
                // 03.09.2026: «иконка вообще не про сервер» — server.rack
                // буквально изображает сервер. Зелёную точку тоже убрал по
                // его слову: этот ряд рисуется только когда `/server-status`
                // ОТВЕТИЛ (иначе — ветка `.failed` со своей иконкой и «не
                // отвечает»), так что аптайм на экране сам по себе уже
                // значит «онлайн» — отдельный сигнал был лишним.
                icon: "server.rack", iconStyle: .plain,
                title: "Время работы",
                trailing: AnyView(valueText(ServerStatusFormat.uptime(status.uptimeSec))),
                titleStyle: .body,
                verticalPadding: TFSpacing.xs
            )
            // Строка «Локальная LLM» отсюда убрана — просьба владельца
            // 03.09.2026: «это же про интеллект, закинь её в искусственный
            // интеллект» — и она там уже реально есть (не дубль завожу, а
            // убираю настоящий): `VoiceModelsScreen.onServerSection`,
            // строка `serverModelTitle`/`serverModelValue`, тот же Ollama-
            // статус с того же /server-status. Здесь остаётся только то, что
            // именно про инфраструктуру сервера (аптайм/пинг/версия/задачи).
            TFDivider(inset: Self.rowDividerInset)
            // «Пинг» — именно измерение задержки, а не «связь с сервером»:
            // что сервер отвечает, уже видно строкой выше (аптайм приходит
            // с того же ответа), а здесь владелец меряет только отклик.
            // Просьба владельца 20.09.2026: «надо написать просто пинг».
            pingRow
            if let bytes = status.dbBytes {
                TFDivider(inset: Self.rowDividerInset)
                TFListRow(icon: "internaldrive", iconStyle: .plain, title: "Размер базы",
                          trailing: AnyView(valueText(ServerStatusFormat.bytes(bytes))),
                          titleStyle: .body, verticalPadding: TFSpacing.xs)
            }
        }
    }

    static let rowDividerInset: CGFloat = TFSpacing.lg + 40 + TFSpacing.md

    private var pingRow: some View {
        TFListRow(
            icon: "bolt.fill", iconStyle: .plain, title: "Пинг",
            trailing: AnyView(pingAccessory),
            titleStyle: .body, verticalPadding: TFSpacing.xs,
            action: { Task { await viewModel.ping() } }
        )
        .accessibilityHint("Проверить время ответа сервера TaskFlow")
    }

    @ViewBuilder
    private var pingAccessory: some View {
        if let pingResult = viewModel.pingResult {
            valueText(pingResult)
        } else if viewModel.isPinging {
            ProgressView()
        } else {
            Image(systemName: "arrow.clockwise")
        }
    }

    // `.lineLimit(1)` — без него длинные строки («модель · время работы»)
    // рвались посреди слова, когда не хватало горизонтального места рядом с
    // длинным заголовком (жалоба владельца 03.09.2026: «буквы в разнобой»).
    private func valueText(_ text: String, color: Color = .tfSub) -> some View {
        Text(text).tfText(.action).foregroundStyle(color).lineLimit(1).fixedSize()
    }
}


/// The dot grid stays still; only the trace advances between network probes.
private struct ServerPingMatrix: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let history: ServerPingHistory
    let isVisible: Bool

    private struct Pixel: Hashable {
        let column: Int
        let row: Int
    }

    private struct Grid {
        static let pitch: CGFloat = 3.5
        let columns: Int
        let rows: Int
        let left: CGFloat
        let top: CGFloat

        init(_ size: CGSize) {
            columns = max(2, Int((size.width - 16) / Self.pitch))
            rows = max(5, Int((size.height - 16) / Self.pitch))
            left = (size.width - CGFloat(columns - 1) * Self.pitch) / 2
            top = (size.height - CGFloat(rows - 1) * Self.pitch) / 2
        }

        func dot(_ col: Int, _ row: Int, radius: CGFloat) -> CGRect {
            CGRect(x: left + CGFloat(col) * Self.pitch - radius,
                   y: top + CGFloat(row) * Self.pitch - radius,
                   width: radius * 2, height: radius * 2)
        }
    }

    private var color: Color { history.signal == .unreachable ? .tfCoral : .tfTeal }
    private var moves: Bool { isVisible && !reduceMotion && history.signal == .responding }

    var body: some View {
        ZStack {
            Canvas { context, size in
                let grid = Grid(size)
                var dots = Path()
                for column in 0..<grid.columns {
                    for row in 0..<grid.rows { dots.addEllipse(in: grid.dot(column, row, radius: 1.05)) }
                }
                let gridColor: Color = history.signal == .waiting ? .tfSub : color
                context.fill(dots, with: .color(gridColor.opacity(0.10)))
            }
            TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: !moves)) { _ in
                trace(now: moves ? ProcessInfo.processInfo.systemUptime : nil)
            }
        }
        .frame(height: 76)
        .background(Color.tfCardDeep, in: RoundedRectangle(cornerRadius: 16))
        .accessibilityHidden(true)
    }

    private func trace(now: TimeInterval?) -> some View {
        Canvas { context, size in
            let grid = Grid(size)
            let columns = grid.columns
            let rows = grid.rows
            let baseline = rows * 2 / 3
            let rise = Double(baseline) * 1.08
            let dip = Double(baseline - 2) * 0.88
            let samples = history.trace(columns: columns, now: now)
            var previous: (row: Int, intensity: Double)?
            var core: [Pixel: Double] = [:]
            for (column, sample) in samples.enumerated() {
                guard sample.intensity > 0 else {
                    previous = nil
                    continue
                }
                let amplitude = sample.level >= 0 ? rise : dip
                let row = min(rows - 1, max(0, baseline - Int((sample.level * amplitude).rounded())))
                if let before = previous,
                   abs(before.row - row) > 1,
                   abs(before.intensity - sample.intensity) < 0.45 {
                    let bridge = (before.row + row) / 2
                    for y in min(before.row, bridge)...max(before.row, bridge) {
                        core[Pixel(column: column - 1, row: y)] = before.intensity
                    }
                    for y in min(bridge, row)...max(bridge, row) {
                        core[Pixel(column: column, row: y)] = sample.intensity
                    }
                }
                core[Pixel(column: column, row: row)] = sample.intensity
                previous = (row, sample.intensity)
            }

            let opacity: [Double] = [0.0125, 0.025, 0.0375, 0.05, 0.075, 0.12, 0.18,
                                      0.26, 0.36, 0.48, 0.62, 0.76, 0.89, 1]
            var dots = Array(repeating: Path(), count: opacity.count)
            var edge: [Pixel: Double] = [:]
            let offsets = [(-1, 0), (1, 0), (0, -1), (0, 1)]
            for (pixel, intensity) in core where intensity > 0.075 {
                for (dx, dy) in offsets {
                    let x = pixel.column + dx, y = pixel.row + dy
                    guard x >= 0, x < columns, y >= 0, y < rows else { continue }
                    let neighbor = Pixel(column: x, row: y)
                    // Keep the near-dark gap between the fresh and older trace.
                    if core[neighbor] == nil, samples[x].intensity > 0.075 {
                        edge[neighbor] = max(edge[neighbor] ?? 0, intensity * 0.27)
                    }
                }
            }

            func add(_ pixel: Pixel, intensity: Double, radius: CGFloat) {
                let index = opacity.firstIndex { $0 >= intensity - 1e-8 } ?? opacity.count - 1
                dots[index].addEllipse(in: grid.dot(pixel.column, pixel.row, radius: radius))
            }

            for (pixel, intensity) in edge { add(pixel, intensity: intensity, radius: 1.13) }
            for (pixel, intensity) in core {
                add(pixel, intensity: intensity, radius: 1.02 + CGFloat(intensity) * 0.43)
            }
            for (index, path) in dots.enumerated() where !path.isEmpty {
                context.fill(path, with: .color(color.opacity(opacity[index])))
            }
        }
    }
}
