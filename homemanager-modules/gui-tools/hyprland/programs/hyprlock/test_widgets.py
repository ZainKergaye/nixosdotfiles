import importlib.util
import io
import json
import os
from pathlib import Path
import tempfile
import unittest
from unittest import mock


def load_module(name, path):
    spec = importlib.util.spec_from_file_location(name, path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


DIRECTORY = Path(__file__).parent
widgets = load_module("widgets", DIRECTORY / "widgets.py")
desktop_data = load_module("desktop_data", DIRECTORY.parent / "desktop-hud" / "data.py")
COLORS = ("c6a0f6", "cad3f5", "eed49f", "ed8796")


class WidgetTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        self.environment = mock.patch.dict(os.environ, {"XDG_CACHE_HOME": str(self.root)})
        self.environment.start()
        self.addCleanup(self.environment.stop)

    def supply(self, name, **values):
        directory = self.root / name
        directory.mkdir()
        for key, value in {"type": "Battery", **values}.items():
            (directory / key).write_text(str(value))

    def test_battery_uses_combined_energy_and_ignores_device_batteries(self):
        self.supply("BAT0", energy_now=90, energy_full=100, status="Not charging")
        self.supply("BAT1", energy_now=30, energy_full=300, status="Discharging")
        self.supply("mouse", scope="Device", capacity=100)
        self.supply("absent", present=0, capacity=100)

        result = widgets.battery(*COLORS, root=self.root)
        self.assertIn(">30%</span>", result)
        self.assertIn("#eed49f", result)
        self.assertIn("Discharging · 2 batteries", result)

    def test_battery_falls_back_to_capacity_and_handles_missing_data(self):
        self.supply("BAT0", capacity=12, energy_full=0, status="Charging")
        result = widgets.battery(*COLORS, root=self.root)
        self.assertIn(">12%</span>", result)
        self.assertIn("#ed8796", result)
        self.assertIn("Charging · 1 battery", result)
        self.assertIn("Battery unavailable", widgets.battery(*COLORS, root=self.root / "missing"))

    def test_weather_uses_cached_values_and_escapes_markup(self):
        desktop_data.cache_data("weather", {
            "temp": "64", "description": "Rain & <wind>", "feels": "62", "humidity": "80"
        })
        result = widgets.weather(COLORS[0])
        self.assertIn("64°F", result)
        self.assertIn("Rain &amp; &lt;wind&gt;", result)
        self.assertIn("Feels 62°F · Humidity 80%", result)

    def test_contributions_are_week_columns_and_missing_days_are_blank(self):
        desktop_data.cache_data("github", {
            "total": 42,
            "weeks": [
                {"contributionDays": [{"contributionCount": i} for i in range(7)]},
                {"contributionDays": [{"contributionCount": 1}]},
            ],
        })
        title, *rows = widgets.contributions("363a4f", COLORS[0]).splitlines()
        self.assertIn("42 / year", title)
        self.assertEqual(len(rows), 7)
        self.assertEqual(rows[0].count("■"), 2)
        self.assertTrue(all(row.count("■") == 1 for row in rows[1:]))
        self.assertIn("#363a4f", rows[0])
        self.assertNotIn("#363a4f", rows[1])

    def test_missing_or_corrupt_cache_has_a_readable_fallback(self):
        self.assertIn("Weather unavailable", widgets.weather(COLORS[0]))
        cache = self.root / "desktop-hud"
        cache.mkdir()
        (cache / "github.json").write_text("{")
        self.assertIn("Contribution data unavailable", widgets.contributions("363a4f", COLORS[0]))

    def test_partial_first_week_starts_on_the_correct_weekday(self):
        desktop_data.cache_data("github", {
            "total": 3,
            "weeks": [
                {"contributionDays": [{"weekday": day, "contributionCount": 1} for day in range(3, 7)]},
                {"contributionDays": [{"weekday": 0, "contributionCount": 1}]},
            ],
        })
        _, *rows = widgets.contributions("363a4f", COLORS[0]).splitlines()
        self.assertTrue(rows[0].startswith("  "))
        self.assertTrue(rows[0].endswith("</span>"))
        self.assertTrue(rows[3].startswith("<span"))
        self.assertTrue(rows[3].endswith(" "))

    def test_github_cache_excludes_pull_request_titles(self):
        viewer = {
            "login": "user",
            "followers": {"totalCount": 0},
            "repositories": {"totalCount": 0, "nodes": []},
            "pullRequests": {"nodes": [{
                "title": "Private title", "url": "https://example.test", "createdAt": "2026-01-01",
                "state": "OPEN", "repository": {"nameWithOwner": "user/repo"},
            }]},
            "contributionsCollection": {"contributionCalendar": {"totalContributions": 1, "weeks": []}},
        }
        response = mock.Mock(stdout=json.dumps({"data": {"viewer": viewer}}))
        with mock.patch.object(desktop_data.subprocess, "run", return_value=response), \
             mock.patch.object(desktop_data.sys, "argv", ["data.py", "github"]), \
             mock.patch("sys.stdout", new_callable=io.StringIO) as output:
            desktop_data.main()
        self.assertIn("Private title", output.getvalue())
        cache = json.loads((self.root / "desktop-hud" / "github.json").read_text())
        self.assertEqual(cache, {"total": 1, "weeks": []})

    def test_weather_fetch_populates_cache_without_changing_hud_output(self):
        response = {
            "current_condition": [{
                "temp_F": "64", "weatherDesc": [{"value": "Sunny"}], "FeelsLikeF": "62", "humidity": "55",
            }],
            "weather": [{"date": "2026-12-17", "maxtempF": "66"}],
        }
        with mock.patch.object(desktop_data.urllib.request, "urlopen", return_value=io.BytesIO(json.dumps(response).encode())), \
             mock.patch.object(desktop_data.sys, "argv", ["data.py", "weather"]), \
             mock.patch("sys.stdout", new_callable=io.StringIO) as output:
            desktop_data.main()
        cache = json.loads((self.root / "desktop-hud" / "weather.json").read_text())
        self.assertEqual(json.loads(output.getvalue()), cache)
        self.assertEqual(cache["days"], [{"date": "2026-12-17", "temp": "66"}])

    def test_unwritable_cache_is_nonfatal(self):
        with mock.patch.object(Path, "mkdir", side_effect=OSError("read-only")):
            desktop_data.cache_data("weather", {"temp": "64"})


if __name__ == "__main__":
    unittest.main()
