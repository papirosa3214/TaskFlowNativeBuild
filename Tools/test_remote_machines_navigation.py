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

    def test_both_links_have_separate_destinations(self):
        self.assertNotIn(".remoteMachines", read("Sources/Features/Settings/SettingsScreen.swift"))
        self.assertEqual(self.overview.count('NavigationLink(value: AppRoute.remoteMachines)'), 1)
        self.assertRegex(self.overview, r'if session\.currentUser\?\.role == \.owner \{\s+TFCard\(padding: 0, surface: \.grouped\) \{\s+NavigationLink\(value: AppRoute\.remoteMachines\)')
        destination = read("Sources/App/Navigation/RouteDestinationView.swift")
        self.assertRegex(destination, r"case \.remoteMachines:\s+RemoteMachinesScreen\(\)")
        self.assertIn('route: .notifications, title: "Состояние системы"', read("Sources/Features/Overview/OverviewScreen.swift"))
        self.assertIn('.navigationDestination(isPresented: $showsIncidentHistory) { incidentHistory }', self.overview)

    def test_remote_machines_only_lists_remote_hosts(self):
        self.assertNotIn("ServerStatusSection(", self.machines)
        self.assertNotIn("ServerRestartRow(", self.machines)
        self.assertIn("ServerRestartRow()", self.overview)
        self.assertIn("viewModel.remoteMachines.enumerated()", self.machines)
        self.assertIn('machines.filter { !$0.isLocalServer }', self.model)
        self.assertNotIn("Picker(", self.machines)


if __name__ == "__main__":
    unittest.main()
