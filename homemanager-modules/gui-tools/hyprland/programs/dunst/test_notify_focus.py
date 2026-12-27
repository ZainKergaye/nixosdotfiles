import importlib.util
from pathlib import Path
import tempfile
import unittest

spec = importlib.util.spec_from_file_location(
    "notify_focus", Path(__file__).parent / "notify-focus.py"
)
notify_focus = importlib.util.module_from_spec(spec)
spec.loader.exec_module(notify_focus)


class FakeProc:
    def __init__(self, root):
        self.root = Path(root)

    def add(self, pid, ppid, comm, environ=None):
        directory = self.root / str(pid)
        directory.mkdir()
        (directory / "stat").write_text(f"{pid} ({comm}) S {ppid} 1 1 0 -1\n")
        (directory / "comm").write_text(comm + "\n")
        if environ is not None:
            (directory / "environ").write_bytes(
                b"\0".join(f"{k}={v}".encode() for k, v in environ.items())
            )


class AncestryTests(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.proc = FakeProc(temp.name)

    def test_walks_parents_until_init(self):
        self.proc.add(300, 200, "notify send")  # spaces in comm
        self.proc.add(200, 100, "zsh")
        self.proc.add(100, 1, "kitty")
        self.assertEqual(notify_focus.ancestry(300, self.proc.root), [300, 200, 100])

    def test_stops_when_process_is_gone(self):
        self.assertEqual(notify_focus.ancestry(999, self.proc.root), [999])

    def test_tmux_location_from_sender_environment(self):
        self.proc.add(300, 50, "notify-send", {"TMUX": "/tmp/tmux-1000/default,50,0", "TMUX_PANE": "%3"})
        self.proc.add(50, 1, "tmux: server")
        chain = notify_focus.ancestry(300, self.proc.root)
        self.assertEqual(
            notify_focus.tmux_location(300, chain, self.proc.root),
            ("/tmp/tmux-1000/default", "%3"),
        )

    def test_no_tmux_location_outside_tmux(self):
        self.proc.add(300, 1, "notify-send", {"TMUX_PANE": "%3"})
        self.assertIsNone(notify_focus.tmux_location(300, [300], self.proc.root))


CLIENTS = [
    {"address": "0xa", "pid": 100, "class": "kitty", "initialClass": "kitty", "focusHistoryID": 3},
    {"address": "0xb", "pid": 100, "class": "kitty", "initialClass": "kitty", "focusHistoryID": 1},
    {"address": "0xc", "pid": 400, "class": "firefox", "initialClass": "firefox", "focusHistoryID": 0},
]


class WindowTests(unittest.TestCase):
    def test_nearest_ancestor_with_most_recent_window(self):
        window = notify_focus.window_for_pids(CLIENTS, [300, 200, 100])
        self.assertEqual(window["address"], "0xb")

    def test_no_window_for_unknown_pids(self):
        self.assertIsNone(notify_focus.window_for_pids(CLIENTS, [7, 8]))

    def test_matches_reverse_dns_desktop_entry(self):
        window = notify_focus.window_for_names(CLIENTS, ["org.mozilla.firefox", "Firefox"])
        self.assertEqual(window["address"], "0xc")


class DecisionTests(unittest.TestCase):
    def test_single_left_click_dismissal_focuses(self):
        self.assertTrue(notify_focus.should_focus([5], set(), 5, False))

    def test_close_all_burst_does_not_focus(self):
        self.assertFalse(notify_focus.should_focus([5, 6], set(), 6, False))

    def test_dismiss_click_does_not_focus(self):
        self.assertFalse(notify_focus.should_focus([5], set(), 5, True))

    def test_action_already_focused(self):
        self.assertFalse(notify_focus.should_focus([5], {5}, 5, False))


if __name__ == "__main__":
    unittest.main()
