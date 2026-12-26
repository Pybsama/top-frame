# Earthquakes

The latest earthquakes around you, or the strong ones worldwide.

Turn it on in **Settings › Plugins**. It refreshes every 5 minutes.

## Sample output

```text
M2.8 3h ago
---
Magnitude 2.5 or more within 300 km of San Francisco, United States
2.8 · 16 km NW of Pinnacles, CA · 3h ago | href=https://earthquake.usgs.gov/earthquakes/eventpage/nc75484381
2.9 · 3 km NE of San Ramon, CA · 1d ago | href=https://earthquake.usgs.gov/earthquakes/eventpage/nc75484056
Map of the last week | href=https://earthquake.usgs.gov/earthquakes/map/
```

## Settings

| Setting | What it does |
| --- | --- |
| City (`QUAKE_PLACE`) | Optional. Empty: the whole world |
| Weakest magnitude (`QUAKE_MAGNITUDE`) | Default 2.5 around a city, 5 worldwide |
| Distance in km (`QUAKE_KM`) | How far around the city, default 300 |

## Good to know

- The last seven days, newest first, at most eight. A magnitude of 6 or more is red.
- This is not a warning system: an earthquake shows up minutes after it happened.
- Outside the United States the Geological Survey lists small earthquakes only in part.
- Network: `earthquake.usgs.gov`, and `geocoding-api.open-meteo.com` once for the city. No key.
- While the Geological Survey does not answer, the last list stays up for up to six hours, and a row says so.
