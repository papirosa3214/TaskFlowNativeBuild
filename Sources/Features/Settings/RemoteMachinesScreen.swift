import SwiftUI
import Observation

/// Статусы зарегистрированных машин. Сервер в этом же списке, а его
/// расширенная диагностика и перезапуск доступны отдельно. Назначение роли
/// не меняется тапом по статусу машины.
struct RemoteMachinesScreen: View {
    @State private var viewModel = RemoteMachinesViewModel()
    @State private var serverStatus = ServerStatusViewModel()
    @State private var showsServerDiagnostics = false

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
        .navigationDestination(isPresented: $showsServerDiagnostics) { serverDiagnostics }
    }

    private var serverDiagnostics: some View {
        ScrollView {
            TFCard(padding: 0, surface: .grouped) {
                ServerStatusSection(viewModel: serverStatus, monitorsPing: showsServerDiagnostics)
                TFDivider()
                ServerRestartRow()
            }
            .padding(.horizontal, TFSpacing.screenHorizontal)
            .padding(.top, TFSpacing.md)
        }
        .refreshable { await serverStatus.load() }
        .tfScreenBackground()
        .tfNativeHeader("Диагностика сервера")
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
        Text("Здесь видно, какие машины подключены к TaskFlow.")
            .tfText(.caption)
            .foregroundStyle(Color.tfSub)

        if viewModel.machines.isEmpty {
            TFEmptyState(
                text: "Машин пока нет",
                description: "Поставьте taskflow-host на мак — он сам покажет код для сопряжения."
            )
        } else {
            TFCard(padding: 0, bordered: true) {
                VStack(spacing: 0) {
                    ForEach(Array(viewModel.statusMachines.enumerated()), id: \.element.id) { index, машина in
                        if index > 0 { TFDivider(inset: TFSpacing.lg + 40 + TFSpacing.md) }
                        MachineRow(машина: машина, onRemove: машина.isLocalServer ? nil : {
                            Task { await viewModel.отключить(машина) }
                        })
                            .padding(.vertical, TFSpacing.xs)
                            .accessibilityIdentifier("remote-machines-row-\(машина.name)")
                    }
                }
            }
            if viewModel.statusMachines.contains(where: \.isLocalServer) {
                TFCard(padding: 0, surface: .grouped) {
                    TFListRow(icon: "stethoscope", iconStyle: .plain, title: "Диагностика сервера") {
                        showsServerDiagnostics = true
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

    var body: some View {
        HStack(spacing: TFSpacing.md) {
            Image(systemName: машина.isLocalServer ? "server.rack" : (машина.online ? "desktopcomputer" : "desktopcomputer.trianglebadge.exclamationmark"))
                .foregroundStyle(машина.online ? Color.green : Color.secondary)
                .tfTypeFont(size: TFIconSize.md)

            VStack(alignment: .leading, spacing: 2) {
                Text(машина.имяДляЧеловека)
                    .tfText(.body)
                    .foregroundStyle(Color.tfText)
                Text(подпись)
                    .tfText(.meta)
                    .foregroundStyle(Color.tfSub)
            }

            Spacer(minLength: TFSpacing.sm)

            if !машина.isLocalServer, let префикс = машина.tokenPrefix {
                Text(префикс)
                    .tfText(.caption)
                    .monospaced()
                    .foregroundStyle(Color.tfSub)
            }
        }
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
        guard !машина.isLocalServer, let префикс = машина.tokenPrefix else { return "на связи" }
        return "на связи · ключ \(префикс)…"
    }
}
