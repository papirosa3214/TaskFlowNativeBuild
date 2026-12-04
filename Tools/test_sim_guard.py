"""Exercise the installed guard with simulated inventories; no real simulator calls."""
import importlib.util
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

spec = importlib.util.spec_from_file_location("guard", Path.home() / ".local/libexec/taskflow-xcode-guard.py")
guard = importlib.util.module_from_spec(spec)
spec.loader.exec_module(guard)


class SimulatorGuardTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.addCleanup(patch.stopall)
        patch.object(guard, "ROOT", Path(self.tmp.name)).start()
        self.inventory = patch.object(guard, "booted_devices", return_value=["A"]).start()
        patch.object(guard, "sim_gui_open", return_value=False, create=True).start()
        patch.object(guard, "sim_lease", return_value=set(), create=True).start()
        self.shutdown = patch.object(guard.subprocess, "run").start()
        self.g = guard.Guard.__new__(guard.Guard)
        self.g.active_sim = None

    def test_one_headless_simulator_needs_no_lease(self):
        self.g.sim_step()
        self.shutdown.assert_not_called()

    def test_window_does_not_disable_limit(self):
        guard.sim_gui_open.return_value = True
        self.inventory.return_value = ["A", "B"]
        self.g.sim_step()
        self.assertEqual(self.shutdown.call_count, 1)
        self.assertEqual(self.shutdown.call_args.args[0][-1], "B")

    def test_keep_existing_when_inventory_order_changes(self):
        self.g.sim_step()
        self.inventory.return_value = ["B", "A"]
        self.g.sim_step()
        self.assertEqual(self.shutdown.call_count, 1)
        self.assertEqual(self.shutdown.call_args.args[0][-1], "B")

    def test_old_lease_cannot_displace_running_simulator(self):
        self.g.active_sim = "A"
        guard.sim_lease.return_value = {"B"}
        self.inventory.return_value = ["A", "B"]
        self.g.sim_step()
        self.assertEqual(self.shutdown.call_count, 1)
        self.assertEqual(self.shutdown.call_args.args[0][-1], "B")

    def test_remaining_simulator_takes_over(self):
        self.g.active_sim = "A"
        self.inventory.return_value = ["B"]
        self.g.sim_step()
        self.shutdown.assert_not_called()
        self.assertEqual(self.g.active_sim, "B")

    def test_disappearing_keeper_does_not_kill_only_remaining_device(self):
        self.g.active_sim = "A"
        self.inventory.side_effect = [["A", "B"], ["B"]]
        self.g.sim_step()
        self.shutdown.assert_not_called()


if __name__ == "__main__":
    unittest.main()
