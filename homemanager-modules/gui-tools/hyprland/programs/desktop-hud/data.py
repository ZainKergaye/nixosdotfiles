import json
import subprocess
import sys
import urllib.request


def main():
    try:
        if sys.argv[1] == "weather":
            req = urllib.request.Request("https://wttr.in/?format=j1", headers={"User-Agent": "curl/8"})
            with urllib.request.urlopen(req, timeout=15) as response:
                data = json.load(response)
            current = data["current_condition"][0]
            days = data["weather"][:4]
            print(json.dumps({"temp": current["temp_F"], "description": current["weatherDesc"][0]["value"], "feels": current["FeelsLikeF"], "humidity": current["humidity"], "days": [{"date": d["date"], "temp": d["maxtempF"]} for d in days]}))
        else:
            query = "query { viewer { login followers { totalCount } repositories(ownerAffiliations: OWNER, first: 100) { totalCount nodes { stargazerCount } } pullRequests(first: 4, orderBy: {field: CREATED_AT, direction: DESC}) { nodes { title url createdAt state repository { nameWithOwner } } } contributionsCollection { contributionCalendar { totalContributions weeks { contributionDays { contributionCount } } } } } }"
            result = subprocess.run(["gh", "api", "graphql", "-f", "query=" + query], capture_output=True, text=True, timeout=20, check=True)
            viewer = json.loads(result.stdout)["data"]["viewer"]
            calendar = viewer["contributionsCollection"]["contributionCalendar"]
            repos = viewer["repositories"]
            recent = [
                {"repo": pr["repository"]["nameWithOwner"], "message": pr["title"], "date": pr["createdAt"], "url": pr["url"], "state": pr["state"]}
                for pr in viewer["pullRequests"]["nodes"]
            ]
            print(json.dumps({"recent": recent[:4], "login": viewer["login"], "total": calendar["totalContributions"], "weeks": calendar["weeks"][-16:], "repos": repos["totalCount"], "stars": sum(r["stargazerCount"] for r in repos["nodes"]), "followers": viewer["followers"]["totalCount"]}))
    except (OSError, ValueError, KeyError, subprocess.SubprocessError):
        sys.exit(1)


if __name__ == "__main__":
    main()
