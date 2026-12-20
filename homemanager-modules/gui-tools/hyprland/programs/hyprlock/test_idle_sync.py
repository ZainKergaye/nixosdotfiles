import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest


SCRIPT = Path(__file__).with_name("sync-idle.sh")


class LockIdleSyncTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        self.state = self.root / "state"
        self.log = self.root / "log"
        self.env = {
            **os.environ,
            "XDG_RUNTIME_DIR": str(self.root),
            "TEST_STATE": str(self.state),
            "TEST_LOG": str(self.log),
        }
        self.busctl = self.executable("busctl", 'cat "$TEST_STATE"')
        self.systemctl = self.executable("systemctl", 'echo "systemctl $*" >> "$TEST_LOG"')
        self.hyprctl = self.executable("hyprctl", 'echo "hyprctl $*" >> "$TEST_LOG"')

    def executable(self, name, body):
        path = self.root / name
        path.write_text(f"#!/bin/sh\n{body}\n")
        path.chmod(0o755)
        return str(path)

    def run_sync(self, event, state):
        self.state.write_text(state)
        return subprocess.run(
            ["bash", str(SCRIPT), event, self.busctl, self.systemctl,
             shutil.which("flock"), self.hyprctl],
            env=self.env, capture_output=True, text=True, check=False,
        )

    def actions(self):
        return self.log.read_text().splitlines() if self.log.exists() else []

    def test_lock_restarts_the_timer_and_timeout_powers_off(self):
        self.assertEqual(self.run_sync("lock", "b true\n").returncode, 0)
        self.assertEqual(self.run_sync("timeout", "b true\n").returncode, 0)
        self.assertEqual(self.actions(), [
            "systemctl --user restart hyprlock-idle.service",
            "hyprctl dispatch dpms off",
        ])

    def test_unlock_stops_timer_and_turns_display_on(self):
        self.assertEqual(self.run_sync("unlock", "b false\n").returncode, 0)
        self.assertEqual(self.actions(), [
            "systemctl --user stop hyprlock-idle.service",
            "hyprctl dispatch dpms on",
        ])

    def test_stale_callbacks_follow_current_state(self):
        self.assertEqual(self.run_sync("lock", "b false\n").returncode, 0)
        self.assertEqual(self.run_sync("unlock", "b true\n").returncode, 0)
        self.assertEqual(self.run_sync("timeout", "b false\n").returncode, 0)
        self.assertEqual(self.actions(), [
            "systemctl --user stop hyprlock-idle.service",
            "hyprctl dispatch dpms on",
            "systemctl --user start hyprlock-idle.service",
        ])

    def test_unknown_state_does_not_change_the_display(self):
        self.assertNotEqual(self.run_sync("timeout", "unexpected\n").returncode, 0)
        self.assertEqual(self.actions(), [])


if __name__ == "__main__":
    unittest.main()
