import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import urllib.request


def cache_data(name, data):
    """Keep the latest successful data available to the lock screen."""
    directory = Path(os.environ.get("XDG_CACHE_HOME") or Path.home() / ".cache") / "desktop-hud"
    temporary = None
    try:
        directory.mkdir(mode=0o700, parents=True, exist_ok=True)
        with tempfile.NamedTemporaryFile(mode="w", dir=directory, delete=False) as output:
            temporary = Path(output.name)
            json.dump(data, output)
        os.replace(temporary, directory / f"{name}.json")
    except OSError:
        # Caching is optional; a failure must not interrupt the desktop HUD.
        if temporary is not None:
            try:
                temporary.unlink(missing_ok=True)
            except OSError:
                pass


def main():
    try:
        if sys.argv[1] == "weather":
            req = urllib.request.Request("https://wttr.in/?format=j1", headers={"User-Agent": "curl/8"})
            with urllib.request.urlopen(req, timeout=15) as response:
                data = json.load(response)
            current = data["current_condition"][0]
            days = data["weather"][:4]
            weather = {"temp": current["temp_F"], "description": current["weatherDesc"][0]["value"], "feels": current["FeelsLikeF"], "humidity": current["humidity"], "days": [{"date": d["date"], "temp": d["maxtempF"]} for d in days]}
            cache_data("weather", weather)
            print(json.dumps(weather))
        else:
            query = "query { viewer { login followers { totalCount } repositories(ownerAffiliations: OWNER, first: 100) { totalCount nodes { stargazerCount } } pullRequests(first: 4, orderBy: {field: CREATED_AT, direction: DESC}) { nodes { title url createdAt state repository { nameWithOwner } } } contributionsCollection { contributionCalendar { totalContributions weeks { contributionDays { contributionCount weekday } } } } } }"
            result = subprocess.run(["gh", "api", "graphql", "-f", "query=" + query], capture_output=True, text=True, timeout=20, check=True)
            viewer = json.loads(result.stdout)["data"]["viewer"]
            calendar = viewer["contributionsCollection"]["contributionCalendar"]
            repos = viewer["repositories"]
            recent = [
                {"repo": pr["repository"]["nameWithOwner"], "message": pr["title"], "date": pr["createdAt"], "url": pr["url"], "state": pr["state"]}
                for pr in viewer["pullRequests"]["nodes"]
            ]
            github = {"recent": recent[:4], "login": viewer["login"], "total": calendar["totalContributions"], "weeks": calendar["weeks"][-16:], "repos": repos["totalCount"], "stars": sum(r["stargazerCount"] for r in repos["nodes"]), "followers": viewer["followers"]["totalCount"]}
            cache_data("github", {"total": github["total"], "weeks": github["weeks"]})
            print(json.dumps(github))
    except (OSError, ValueError, KeyError, subprocess.SubprocessError):
        sys.exit(1)


if __name__ == "__main__":
    main()
