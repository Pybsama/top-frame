# Domain expiry

How long your domain names are still registered.

Turn it on in **Settings › Plugins**. It refreshes every 12 hours.

## Sample output

```text
Domain 653d
---
github.com: 653 days left, until 09 Oct 2028 · MarkMonitor Inc.
```

## Settings

| Setting | What it does |
| --- | --- |
| Domains (`DOMAINS`) | Up to five names, separated by commas. The one that runs out first is in the menu bar |

## Good to know

- Under 30 days a name is red. A registrar may renew by itself; this only shows what the registry says.
- Some country endings, such as `.de` and `.at`, publish no record to ask, and some registries leave the date out. The plugin says so.
- Network: `rdap.org` and the registry it points to. No key.
- While offline it shows the last date it got.
