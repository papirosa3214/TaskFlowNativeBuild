"""Exercise the installed build wrapper without running Xcode or a simulator."""
import json
import os
from pathlib import Path
import subprocess
import tempfile
import unittest


class BuildWrapperTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        root = Path(self.tmp.name)
        fake = root / "real-build"
        fake.write_text("#!/usr/bin/env python3\nimport json,sys\nprint(json.dumps(sys.argv[1:]))\n")
        fake.chmod(0o755)
        probe = root / "pgrep"
        probe.write_text('#!/bin/bash\nif [ "${TEST_ACTIVE_BUILD:-0}" = 1 ]; then echo 12345; exit 0; fi\nexit 1\n')
        probe.chmod(0o755)
        self.wrapper = root / "wrapper"
        original = (Path.home() / "bin/xcodebuild").read_text()
        self.wrapper.write_text(original.replace("REAL=/usr/bin/xcodebuild", f'REAL="{fake}"', 1))
        self.env = dict(os.environ, PATH=f"{root}:/opt/homebrew/bin:/usr/bin:/bin")

    def run_wrapper(self, *args, active=False):
        return subprocess.run(["/bin/bash", str(self.wrapper), *args],
                              env=dict(self.env, TEST_ACTIVE_BUILD="1" if active else "0"),
                              capture_output=True, text=True, timeout=5)

    def test_default_uses_four_jobs(self):
        result = self.run_wrapper("build")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(json.loads(result.stdout), ["-jobs", "4", "build"])

    def test_explicit_four_jobs_reaches_real_builder(self):
        result = self.run_wrapper("-jobs", "4", "-scheme", "TaskFlow", "build")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(json.loads(result.stdout), ["-jobs", "4", "-scheme", "TaskFlow", "build"])

    def test_larger_request_stays_capped_at_four(self):
        result = self.run_wrapper("-jobs", "99", "build")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(json.loads(result.stdout), ["-jobs", "4", "build"])

    def test_clean_is_rejected(self):
        self.assertNotEqual(self.run_wrapper("clean", "build").returncode, 0)

    def test_concurrent_build_is_rejected(self):
        self.assertNotEqual(self.run_wrapper("build", active=True).returncode, 0)


if __name__ == "__main__":
    unittest.main()
