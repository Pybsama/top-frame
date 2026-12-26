# Electricity price

The hourly price of power in Germany or Austria, and the cheapest hours to come.

Turn it on in **Settings › Plugins**. It refreshes every 15 minutes.

## Sample output

```text
9.5 ct/kWh
---
Now: 9.5 ct/kWh, until 19:00
Cheapest 3 hours: 03:00 to 06:00 tomorrow, 3.3 ct
19:00: 9.8 ct
20:00: 11.7 ct
Tomorrow: 2.6 to 10.9 ct
Market price, without taxes and fees
aWATTar | href=https://www.awattar.at/
```

## Settings

| Setting | What it does |
| --- | --- |
| Country (`POWER_ZONE`) | `DE` for Germany or `AT` for Austria |

## Good to know

- These are day-ahead market prices. What you pay adds taxes, grid fees and your supplier's share, unless you have a fixed price, in which case this does not apply.
- Tomorrow's prices appear in the afternoon.
- Network: `api.awattar.de` or `api.awattar.at`, once an hour. No key.
