import SwiftUI
import Observation

/// Локальный сервер и сопряжённые хосты, без дублирования метрик сервера.
struct RemoteMachinesScreen: View {
    @State private var viewModel = RemoteMachinesViewModel()
    @State private var expandedMachineID: String?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        // Урок 2026-09-25 (чёрные треугольники в углах системной клавиатуры,
        // iOS 26): фон одним слоем на самом верху тела экрана, `ZStack` +
        // `.ignoresSafeArea()` без ограничения edges.
        ZStack {
            TFScreenFill()
            ScrollView {
                VStack(alignment: .leading, spacing: TFSpacing.lg) {
                    content
                }
                .padding(.horizontal, TFSpacing.screenHorizontal)
                .padding(.top, TFSpacing.md)
                .padding(.bottom, TFSpacing.xl)
            }
        }
        .tfNativeHeader("Удалённые машины")
        .accessibilityIdentifier("remote-machines-screen")
        .task { await viewModel.load() }
        .refreshable { await viewModel.load() }
    }

    @ViewBuilder
    private var content: some View {
        switch viewModel.phase {
        case .loading:
            TFLoading(.block)
        case .failed:
            // Сообщение и действие принадлежат ЭТОМУ экрану, а не списку
            // настроек: здесь «Повторить» читается однозначно — повторить
            // загрузку списка машин.
            VStack(alignment: .leading, spacing: TFSpacing.md) {
                TFErrorBanner("Не удалось прочитать список машин", variant: .block)
                    .accessibilityIdentifier("remote-machines-error")
                TFButton("Повторить", icon: "arrow.clockwise", variant: .secondary) {
                    Task { await viewModel.load() }
                }
                .accessibilityIdentifier("remote-machines-retry")
            }
        case .loaded:
            loaded
        }
    }

    @ViewBuilder
    private var loaded: some View {
        Text("Сервер TaskFlow и сопряжённые машины.")
            .tfText(.caption)
            .foregroundStyle(Color.tfSub)

        if viewModel.displayedMachines.isEmpty {
            TFEmptyState(
                text: "Машин пока нет",
                description: "Поставьте taskflow-host на мак — он сам покажет код для сопряжения."
            )
        } else {
            VStack(spacing: 0) {
                ForEach(Array(viewModel.displayedMachines.enumerated()), id: \.element.id) { index, машина in
                    if index > 0 { TFDivider() }
                    if машина.online && машина.revokedAt == nil {
                        Button {
                            withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.22)) {
                                expandedMachineID = expandedMachineID == машина.id ? nil : машина.id
                            }
                        } label: {
                            MachineRow(машина: машина, onRemove: машина.isLocalServer ? nil : {
                                Task { await viewModel.отключить(машина) }
                            }, expanded: expandedMachineID == машина.id)
                        }
                        .buttonStyle(TFTapRowStyle())
                        .accessibilityValue(expandedMachineID == машина.id ? "Развёрнуто" : "Свёрнуто")
                        .accessibilityIdentifier("remote-machines-row-\(машина.name)")
                        if expandedMachineID == машина.id {
                            MachineMetricsPanel(machineID: машина.id)
                                .transition(.opacity.combined(with: .move(edge: .top)))
                                .clipped()
                        }
                    } else {
                        MachineRow(машина: машина, onRemove: машина.isLocalServer ? nil : {
                            Task { await viewModel.отключить(машина) }
                        })
                        .accessibilityIdentifier("remote-machines-row-\(машина.name)")
                    }
                }
            }
        }

        TFButton(
            viewModel.hasRemoteMachineOnline ? "Сопрячь ещё одну машину" : "Подключить MacBook",
            icon: "qrcode",
            variant: .secondary,
            isEnabled: !viewModel.идётОбмен
        ) {
            Task { await viewModel.выдатьКодСопряжения() }
        }
        .accessibilityIdentifier("remote-machines-pair")

        if let отказ = viewModel.отказОбмена {
            TFErrorBanner(отказ, variant: .block)
                .accessibilityIdentifier("remote-machines-pair-error")
        }

        if let код = viewModel.кодСопряжения {
            pairingCodeView(код)
        }
    }

    /// Код для сканирования телефоном. Показываем и текстом, и картинкой:
    /// сканировать с этого же телефона нельзя, а ввести руками — можно.
    private func pairingCodeView(_ код: PairingCodeResponse) -> some View {
        TFCard(padding: TFSpacing.md, surface: .card2, radius: TFRadius.md, bordered: true) {
            VStack(alignment: .leading, spacing: TFSpacing.sm) {
                Text("Отсканируй этот код на маке (или введи вручную):")
                    .tfText(.meta)
                    .foregroundStyle(Color.tfSub)

                Text(код.code)
                    .tfText(.title)
                    .monospaced()
                    .textSelection(.enabled)
                    .accessibilityIdentifier("remote-machines-code")

                Text("Код действует \(viewModel.секундДоИстечения / 60) мин \(viewModel.секундДоИстечения % 60) с")
                    .tfText(.meta)
                    .foregroundStyle(Color.tfSub)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// Строка «удалённый хост»: индикатор связи и подпись последнего контакта.
/// Вынесена из `RemoteMachinesModel.swift` без изменений — на новом экране
/// ей нужен тот же вид, а правило проекта: одна правка — одно место.
struct MachineRow: View {
    let машина: RemoteMachine
    /// Действие «убрать запись». Владелец 18.10.2026: удалить машину из
    /// настроек было нечем, поэтому в списке навсегда висели отозванные
    /// тестовые записи. Зажатие строки открывает меню — как он и просил.
    var onRemove: (() -> Void)?
    var expanded: Bool? = nil

    var body: some View {
        HStack(spacing: TFSpacing.md) {
            VStack(alignment: .leading, spacing: 4) {
                Text(машина.имяДляЧеловека)
                    .tfText(.body)
                    .foregroundStyle(Color.tfText)
                Text(машина.connectionDescription)
                    .tfText(.meta)
                    .foregroundStyle(Color.tfSub)
            }
            Spacer(minLength: TFSpacing.sm)
            Image(systemName: машина.online && машина.revokedAt == nil ? "desktopcomputer" : "desktopcomputer.trianglebadge.exclamationmark")
                .foregroundStyle(машина.online && машина.revokedAt == nil ? Color.green : Color.tfDim)
                .tfTypeFont(size: TFIconSize.md)
                .accessibilityLabel(подпись)
            if let expanded {
                Image(systemName: expanded ? "chevron.up" : "chevron.down")
                    .tfTypeFont(size: TFIconSize.xs)
                    .foregroundStyle(Color.tfDim)
                    .accessibilityHidden(true)
            }
        }
        .padding(.vertical, TFSpacing.md)
        .contentShape(Rectangle())
        .contextMenu {
            if let onRemove {
                Button(role: .destructive, action: onRemove) {
                    Label(машина.revokedAt == nil ? "Отключить и убрать запись" : "Убрать запись", systemImage: "trash")
                }
            }
        }
        .accessibilityHint(onRemove == nil ? "" : (машина.revokedAt == nil ? "Удерживайте, чтобы отключить" : "Удерживайте, чтобы убрать запись"))
    }

    /// «на связи» / «нет связи» — словами, а не только цветом: индикатор
    /// без подписи для незрячего пользователя не значит ничего.
    private var подпись: String {
        if машина.revokedAt != nil { return "отключено" }
        guard машина.online else { return "нет связи" }
        return "на связи"
    }
}
