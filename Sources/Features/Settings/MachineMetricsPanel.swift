import SwiftUI

/// Снимок владельца. Отсутствующий показатель никогда не становится нулём.
struct MachineMetricsSnapshot: Decodable {
    struct Processor: Decodable {
        let name: String
        let loadPercent: Double?
        let logicalCores: Int?
        let frequencyMHz: Double?
        let temperatureC: Double?
        enum CodingKeys: String, CodingKey {
            case name, loadPercent = "load_percent", logicalCores = "logical_cores"
            case frequencyMHz = "frequency_mhz", temperatureC = "temperature_c"
        }
        var detail: String {
            [logicalCores.map { "\($0) потоков" },
             frequencyMHz.map { "\(($0 / 1000).formatted(.number.precision(.fractionLength(2)))) ГГц" },
             temperatureC.map { "\($0.formatted(.number.precision(.fractionLength(0)))) °C" }]
                .compactMap { $0 }.joined(separator: " · ")
        }
    }
    struct Capacity: Decodable {
        let totalBytes: Double
        let usedBytes: Double
        let availableBytes: Double
        let estimated: Bool?
        let temperatureC: Double?
        enum CodingKeys: String, CodingKey {
            case totalBytes = "total_bytes", usedBytes = "used_bytes", availableBytes = "available_bytes"
            case estimated, temperatureC = "temperature_c"
        }
        var percent: Double? {
            guard totalBytes > 0 else { return nil }
            return 100 * usedBytes / totalBytes
        }
        var display: String { "\(Self.gb(usedBytes)) / \(Self.gb(totalBytes)) ГБ" }
        var detail: String {
            let labels = [estimated == true ? "Оценка macOS" : "Свободно \(Self.gb(availableBytes)) ГБ",
                          temperatureC.map { "\($0.formatted(.number.precision(.fractionLength(0)))) °C" }]
            return labels.compactMap { $0 }.joined(separator: " · ")
        }
        private static func gb(_ bytes: Double) -> String {
            (bytes / 1_073_741_824).formatted(.number.precision(.fractionLength(0...1)))
        }
    }
    let sampledAt: String
    let cpu: Processor?
    let gpu: Processor?
    let memory: Capacity?
    let disk: Capacity?
    enum CodingKeys: String, CodingKey { case sampledAt = "sampled_at", cpu, gpu, memory, disk }
}

/// Монтируется только в раскрытой строке. Никакого фонового сбора на iPhone:
/// при сворачивании, выходе или неактивной сцене задача отменяется.
struct MachineMetricsPanel: View {
    let machineID: String
    @Environment(\.scenePhase) private var scenePhase
    @State private var snapshot: MachineMetricsSnapshot?
    @State private var errorMessage: String?
    private let api = APIClient()

    var body: some View {
        VStack(alignment: .leading, spacing: TFSpacing.sm) {
            if let snapshot {
                MachineMetricsGrid(snapshot: snapshot)
                if let errorMessage {
                    Text(errorMessage).tfText(.caption).foregroundStyle(Color.tfDim)
                } else if let date = DateFormats.iso8601(snapshot.sampledAt) {
                    Text("Обновлено \(date.formatted(date: .omitted, time: .standard))")
                        .tfText(.caption).foregroundStyle(Color.tfDim)
                }
            } else if let errorMessage {
                Text(errorMessage).tfText(.caption).foregroundStyle(Color.tfSub)
            } else {
                TFLoading(.block).frame(maxWidth: .infinity)
            }
        }
        .padding(.vertical, TFSpacing.sm)
        .task(id: scenePhase) {
            guard scenePhase == .active else { return }
            while !Task.isCancelled {
                do {
                    let loaded: MachineMetricsSnapshot = try await api.request(
                        .get, "/machines/\(machineID)/metrics", timeout: 7, caching: false
                    )
                    guard !Task.isCancelled else { return }
                    snapshot = loaded
                    errorMessage = nil
                } catch {
                    guard !Task.isCancelled else { return }
                    errorMessage = snapshot == nil ? "Показатели недоступны" : "Не удалось обновить · показаны предыдущие данные"
                }
                do { try await Task.sleep(for: .seconds(5)) } catch { return }
            }
        }
    }
}

/// Общая разметка для живых данных и точечного нативного предпросмотра.
struct MachineMetricsGrid: View {
    let snapshot: MachineMetricsSnapshot
    var body: some View {
        VStack(spacing: TFSpacing.md) {
            Grid(alignment: .top, horizontalSpacing: TFSpacing.md, verticalSpacing: TFSpacing.lg) {
                GridRow(alignment: .top) {
                    processorMetric("Процессор", snapshot.cpu)
                    if let gpu = snapshot.gpu {
                        processorMetric("Видеокарта", gpu)
                    } else {
                        capacityMetric("ОЗУ", snapshot.memory)
                    }
                }
                GridRow(alignment: .top) {
                    if snapshot.gpu != nil {
                        capacityMetric("ОЗУ", snapshot.memory)
                        capacityMetric("Основной диск", snapshot.disk)
                    } else {
                        capacityMetric("Основной диск", snapshot.disk)
                        Color.clear.gridCellUnsizedAxes([.horizontal, .vertical])
                            .accessibilityHidden(true)
                    }
                }
            }
            if snapshot.cpu?.frequencyMHz == nil && snapshot.gpu?.frequencyMHz == nil &&
                snapshot.cpu?.temperatureC == nil && snapshot.gpu?.temperatureC == nil && snapshot.disk?.temperatureC == nil {
                Text("Частота и температура не передаются системой")
                    .tfText(.caption).foregroundStyle(Color.tfDim)
                    .multilineTextAlignment(.center)
            }
        }
    }

    /// Цвет отражает долю использования ресурса, а не его температуру или диагноз.
    private func loadTint(_ percent: Double) -> Color {
        switch percent {
        case ..<60: return .tfGreen
        case ..<85: return .tfYellow
        default: return .tfMachineHighLoad
        }
    }

    private func processorMetric(_ title: String, _ processor: MachineMetricsSnapshot.Processor?) -> some View {
        metric(title: title, percent: processor?.loadPercent,
               subtitle: processor?.name.replacingOccurrences(of: "(R)", with: "").replacingOccurrences(of: "(TM)", with: "") ?? "Недоступно",
               detail: processor?.detail ?? "")
    }

    private func capacityMetric(_ title: String, _ capacity: MachineMetricsSnapshot.Capacity?) -> some View {
        metric(title: title, percent: capacity?.percent, subtitle: capacity?.display ?? "Недоступно", detail: capacity?.detail ?? "")
    }

    private func metric(title: String, percent: Double?, subtitle: String, detail: String) -> some View {
        VStack(spacing: TFSpacing.xs) {
            Text(title).tfText(.action).foregroundStyle(Color.tfSub)
            if let percent, percent.isFinite, (0...100).contains(percent) {
                Gauge(value: percent, in: 0...100) {
                    Text(title)
                } currentValueLabel: {
                    Text("\(Int(percent.rounded()))%")
                        .tfTypeFont(size: 14, weight: .semibold)
                }
                .gaugeStyle(.accessoryCircularCapacity)
                .tint(loadTint(percent))
                .scaleEffect(1.35)
                .frame(height: 76)
            } else {
                Text("—").tfText(.title).foregroundStyle(Color.tfDim)
                    .frame(height: 76)
            }
            Text(subtitle).tfText(.body).foregroundStyle(Color.tfText)
                .lineLimit(2).multilineTextAlignment(.center)
            Text(detail.isEmpty ? " " : detail).tfText(.caption).foregroundStyle(Color.tfDim)
                .lineLimit(2).multilineTextAlignment(.center)
                .accessibilityHidden(detail.isEmpty)
        }
        .frame(maxWidth: .infinity, alignment: .center)
        .accessibilityElement(children: .combine)
    }
}
