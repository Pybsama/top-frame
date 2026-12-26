# GitHub stars

Stars, forks, issues and the latest release of your repositories.

Turn it on in **Settings › Plugins**. It refreshes every half hour.

## Sample output

```text
★ 1,204 +18
---
octocat/hello-world: 1,204 stars, +18 today | href=https://github.com/octocat/hello-world
96 forks · 7 open issues and pull requests | href=https://github.com/octocat/hello-world/issues
Latest: v2.1.0 of 20 Dec 2026, 5,310 downloads | href=https://github.com/octocat/hello-world/releases/latest
```

## Settings

| Setting | What it does |
| --- | --- |
| Repositories (`GITHUB_REPOS`) | Up to five as `owner/name`, separated by commas. The first one is in the menu bar |
| Access token (`GITHUB_TOKEN`) | Optional. Needed for private repositories, and when GitHub says there were too many requests |

## Good to know

- "Today" counts from the last number seen on an earlier day. After days without a look it says since when.
- Downloads are those of the files of the latest release.
- Network: two requests to `api.github.com` for each repository. Without a token GitHub allows 60 an hour for your whole network.
- Through a short outage the last numbers stay up for up to six hours.
