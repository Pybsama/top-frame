# UV index and pollen

How strong the sun is, when to protect your skin, and the pollen in the air.

Turn it on in **Settings › Plugins**. It refreshes every 15 minutes.

## Sample output

```text
UV 6 high
---
Sydney, Australia
Now: 6, high
Highest today: 11, extreme, at 13:00
Protect your skin from 09:00 to 18:00
Pollen: known for Europe only
Open-Meteo, data from Copernicus | href=https://open-meteo.com/en/docs/air-quality-api
```

## Settings

| Setting | What it does |
| --- | --- |
| City (`UV_LOCATION`) | A city, such as `Vienna`, or `Paris, Texas` |

## Good to know

- Protection is advised from a UV index of 3, as the World Health Organization does.
- Pollen of alder, birch, olive, grass, mugwort and ragweed is forecast for Europe only. Its levels follow the American National Allergy Bureau.
- Network: `geocoding-api.open-meteo.com` once for the city, then `air-quality-api.open-meteo.com` every three hours. No key.
- All times are those of the city.
