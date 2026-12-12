#!/usr/bin/env python3
"""The machine registry is a dedicated owner-only screen under System Status."""
from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[1]
def read(path):
    return (ROOT / path).read_text()

class RemoteMachinesNavigation(unittest.TestCase):
    def test_only_system_status_links_to_machines(self):
        settings = read("Sources/Features/Settings/SettingsScreen.swift")
        system = read("Sources/Features/ServiceNotifications/NotificationsScreen.swift")
        self.assertNotIn(".remoteMachines", settings)
        self.assertEqual(system.count("NavigationLink(value: AppRoute.remoteMachines)"), 1)
        self.assertIn('.accessibilityIdentifier("system-remote-machines")', system)
        self.assertLess(system.index("AppRoute.remoteMachines"), system.index('TFSectionHeader("Сервер TaskFlow"'))

    def test_link_is_owner_only_and_opens_existing_screen(self):
        system = read("Sources/Features/ServiceNotifications/NotificationsScreen.swift")
        self.assertRegex(system, r'if session\.currentUser\?\.role == \.owner \{\s+TFCard\(padding: 0, surface: \.grouped\) \{\s+NavigationLink\(value: AppRoute\.remoteMachines\)')
        destination = read("Sources/App/Navigation/RouteDestinationView.swift")
        self.assertRegex(destination, r"case \.remoteMachines:\s+RemoteMachinesScreen\(\)")
        self.assertIn("route: .notifications, title: \"Состояние системы\"",
                      read("Sources/Features/Overview/OverviewScreen.swift"))

    def test_owner_gets_one_machine_roster_and_no_duplicate_server_card(self):
        system = read("Sources/Features/ServiceNotifications/NotificationsScreen.swift")
        self.assertRegex(system, r'system-remote-machines"\)\s+}\s+\.hintAnchor\(HintAnchorID\.systemSummary\)\s+} else \{\s+TFSectionHeader')
        machines = read("Sources/Features/Settings/RemoteMachinesScreen.swift")
        self.assertIn("viewModel.statusMachines.enumerated()", machines)
        self.assertIn("машина.isLocalServer ? nil :", machines)
        self.assertIn("ServerRestartRow()", machines)
        self.assertNotIn("Picker(", machines)

if __name__ == "__main__":
    unittest.main()
