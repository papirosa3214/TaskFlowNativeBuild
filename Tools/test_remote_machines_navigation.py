#!/usr/bin/env python3
"""Structural checks for the System Status landing page and its two routes."""
from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[1]


def read(path):
    return (ROOT / path).read_text()


class RemoteMachinesNavigation(unittest.TestCase):
    def setUp(self):
        self.system = read("Sources/Features/ServiceNotifications/NotificationsScreen.swift")
        self.overview = self.system.split("private var incidentHistory", 1)[0]
        self.machines = read("Sources/Features/Settings/RemoteMachinesScreen.swift")
        self.model = read("Sources/Features/Settings/RemoteMachinesModel.swift")

    def test_primary_server_status_before_both_destinations(self):
        self.assertIn('ServerStatusSection(', self.overview)
        self.assertEqual(self.overview.count('ServerStatusSection('), 1)
        self.assertLess(self.overview.index('ServerStatusSection('), self.overview.index('AppRoute.remoteMachines'))
        self.assertLess(self.overview.index('AppRoute.remoteMachines'), self.overview.index('title: "Сбой TaskFlow"'))
        self.assertIn('.refreshable { await serverStatus.load() }', self.overview)
        self.assertIn('monitorsPing: isSystemOverviewVisible', self.overview)

    def test_one_card_contains_metrics_and_actions_with_unchanged_access(self):
        group = self.overview.split('TFSectionHeader("Сервер TaskFlow", style: .inbox)', 1)[1]
        group = group.split('.padding(.horizontal, TFSpacing.screenHorizontal)', 1)[0]
        self.assertEqual(group.count("TFCard("), 1)
        card, rest = group.split(".hintAnchor(HintAnchorID.systemSummary)", 1)
        for marker in ("ServerStatusSection(", "ServerRestartRow()", "AppRoute.remoteMachines", 'title: "Сбой TaskFlow"'):
            self.assertIn(marker, card)
            self.assertNotIn(marker, rest)
        self.assertNotIn("TFDivider()", card)
        self.assertIn("VStack(spacing: 0)", card)
        self.assertRegex(card, r'(?s)if session\.currentUser\?\.role == \.owner \{\s+TFDivider\(inset: ServerStatusSection.rowDividerInset\)\s+ServerRestartRow\(\)\s+TFDivider\(inset: ServerStatusSection.rowDividerInset\)\s+NavigationLink\(value: AppRoute\.remoteMachines\).*?\.accessibilityIdentifier\("system-remote-machines"\)\s+\}\s+TFDivider\(inset: ServerStatusSection.rowDividerInset\)\s+TFListRow\(icon: "clock\.arrow\.circlepath"')

    def test_both_links_have_separate_destinations(self):
        self.assertNotIn(".remoteMachines", read("Sources/Features/Settings/SettingsScreen.swift"))
        self.assertEqual(self.overview.count('NavigationLink(value: AppRoute.remoteMachines)'), 1)
        destination = read("Sources/App/Navigation/RouteDestinationView.swift")
        self.assertRegex(destination, r"case \.remoteMachines:\s+RemoteMachinesScreen\(\)")
        self.assertIn('route: .notifications, title: "Состояние системы"', read("Sources/Features/Overview/OverviewScreen.swift"))
        self.assertIn('.navigationDestination(isPresented: $showsIncidentHistory) { incidentHistory }', self.overview)

    def test_machine_list_includes_local_server_but_does_not_change_pairing(self):
        self.assertNotIn("ServerStatusSection(", self.machines)
        self.assertNotIn("ServerRestartRow(", self.machines)
        self.assertIn("ServerRestartRow()", self.overview)
        self.assertIn("viewModel.displayedMachines.enumerated()", self.machines)
        self.assertIn("machines.filter { $0.isLocalServer } + remoteMachines", self.model)
        self.assertIn("машина.isLocalServer ? nil", self.machines)
        self.assertNotIn("TFCard(padding: 0, bordered: true)", self.machines)
        self.assertIn('connectionIp = "connection_ip"', self.model)
        self.assertIn('connectionKind = "connection_kind"', self.model)
        self.assertIn('case "direct": kind = "Публичный IP"', self.model)
        self.assertIn("машина.connectionDescription", self.machines)
        self.assertNotIn("машина.tokenPrefix", self.machines)
        self.assertIn('machines.filter { !$0.isLocalServer }', self.model)
        self.assertNotIn("Picker(", self.machines)

    def test_metrics_are_only_mounted_in_expanded_online_row(self):
        self.assertIn("@State private var expandedMachineID: String?", self.machines)
        self.assertIn("if expandedMachineID == машина.id", self.machines)
        self.assertIn("MachineMetricsPanel(machineID: машина.id)", self.machines)
        self.assertIn("машина.online && машина.revokedAt == nil", self.machines)
        panel = read("Sources/Features/Settings/MachineMetricsPanel.swift")
        self.assertIn(".gaugeStyle(.accessoryCircularCapacity)", panel)
        self.assertIn(".task(id: scenePhase)", panel)
        self.assertIn("guard scenePhase == .active", panel)
        self.assertIn("while !Task.isCancelled", panel)
        self.assertIn("caching: false", panel)


    def test_metrics_keep_two_columns_and_three_load_bands(self):
        panel = read("Sources/Features/Settings/MachineMetricsPanel.swift")
        self.assertNotIn(".gridCellColumns(2)", panel)
        self.assertIn("Color.clear.gridCellUnsizedAxes([.horizontal, .vertical])", panel)
        self.assertIn("case ..<60: return .tfGreen", panel)
        self.assertIn("case ..<85: return .tfYellow", panel)
        self.assertIn("default: return .tfMachineHighLoad", panel)
        palette = read("Sources/DesignSystem/Theme/Color+Palette.swift")
        self.assertIn('tfMachineHighLoad = dynamic(dark: "#ff691f", light: "#b23e00")', palette)
        self.assertIn(".tint(loadTint(percent))", panel)


if __name__ == "__main__":
    unittest.main()
