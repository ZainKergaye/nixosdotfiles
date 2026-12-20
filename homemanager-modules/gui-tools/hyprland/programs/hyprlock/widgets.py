import html
import json
import os
from pathlib import Path
import sys
import textwrap


def read_cache(name):
    directory = Path(os.environ.get("XDG_CACHE_HOME") or Path.home() / ".cache") / "desktop-hud"
    try:
        with (directory / f"{name}.json").open() as source:
            data = json.load(source)
        return data if isinstance(data, dict) else {}
    except (OSError, ValueError):
        return {}


def heading(text, accent):
    return f'<span foreground="#{accent}" weight="bold">{text}</span>'


def weather(accent):
    data = read_cache("weather")
    title = heading("W E A T H E R", accent)
    if not all(key in data for key in ("temp", "description", "feels", "humidity")):
        return f"{title}\nWeather unavailable"

    temperature, feels, humidity = (html.escape(str(data[key])) for key in ("temp", "feels", "humidity"))
    description = "\n".join(
        html.escape(line) for line in textwrap.wrap(str(data["description"]), width=25, max_lines=2, placeholder="…")
    )
    return (
        f'{title}\n<span size="xx-large" weight="bold">{temperature}°F</span>\n'
        f"{description}\nFeels {feels}°F · Humidity {humidity}%"
    )


def read_value(path):
    try:
        return path.read_text().strip()
    except OSError:
        return ""


def read_number(path):
    try:
        return int(read_value(path))
    except ValueError:
        return None


def battery(accent, foreground, warning, critical, root=Path("/sys/class/power_supply")):
    title = heading("B A T T E R Y", accent)
    try:
        supplies = list(root.iterdir())
    except OSError:
        supplies = []
    batteries = [
        supply for supply in supplies
        if read_value(supply / "type") == "Battery"
        and read_value(supply / "scope") != "Device"
        and read_value(supply / "present") != "0"
    ]
    if not batteries:
        return f"{title}\nBattery unavailable"

    percentage = None
    for unit in ("energy", "charge"):
        values = [(read_number(b / f"{unit}_now"), read_number(b / f"{unit}_full")) for b in batteries]
        if all(now is not None and full is not None and full > 0 for now, full in values):
            percentage = round(100 * sum(now for now, _ in values) / sum(full for _, full in values))
            break
    if percentage is None:
        capacities = [read_number(b / "capacity") for b in batteries]
        if any(value is None for value in capacities):
            return f"{title}\nBattery unavailable"
        percentage = round(sum(capacities) / len(capacities))
    percentage = max(0, min(100, percentage))

    statuses = {read_value(b / "status") for b in batteries}
    if "Charging" in statuses:
        status = "Charging"
    elif "Discharging" in statuses:
        status = "Discharging"
    elif statuses == {"Full"}:
        status = "Fully charged"
    elif "Not charging" in statuses:
        status = "Not charging"
    else:
        status = "Unknown"
    color = critical if percentage <= 15 else warning if percentage <= 30 else foreground
    return (
        f'{title}\n<span size="xx-large" weight="bold" foreground="#{color}">{percentage}%</span>'
        f"\n{status} · {len(batteries)} {'battery' if len(batteries) == 1 else 'batteries'}"
    )


def blend(empty, accent, amount):
    return "".join(
        f"{round(int(empty[i:i + 2], 16) * (1 - amount) + int(accent[i:i + 2], 16) * amount):02x}"
        for i in (0, 2, 4)
    )


def contributions(empty, accent):
    data = read_cache("github")
    title = heading("G I T H U B", accent)
    weeks = data.get("weeks")
    total = data.get("total")
    if not isinstance(weeks, list) or not weeks or not isinstance(total, int):
        return f"{title}\nContribution data unavailable"

    rows = []
    for day in range(7):
        cells = []
        for week in weeks[-16:]:
            days = week.get("contributionDays", []) if isinstance(week, dict) else []
            if not isinstance(days, list):
                days = []
            day_data = next(
                (entry for index, entry in enumerate(days) if isinstance(entry, dict) and entry.get("weekday", index) == day),
                None,
            )
            if day_data is None:
                cells.append(" ")
                continue
            count = day_data.get("contributionCount", 0)
            count = max(0, count) if isinstance(count, int) else 0
            color = blend(empty, accent, min(1, 0.35 + count * 0.13)) if count else empty
            cells.append(f'<span foreground="#{color}">■</span>')
        rows.append(" ".join(cells))
    return f"{title}  ·  {total} / year\n" + "\n".join(rows)


def main():
    empty, accent, foreground, warning, critical, widget = sys.argv[1:]
    if widget == "weather":
        print(weather(accent))
    elif widget == "battery":
        print(battery(accent, foreground, warning, critical))
    elif widget == "github":
        print(contributions(empty, accent))
    else:
        raise ValueError(f"Unknown widget: {widget}")


if __name__ == "__main__":
    main()
