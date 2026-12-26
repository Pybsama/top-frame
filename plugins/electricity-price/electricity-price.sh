#!/bin/sh
# The hourly electricity price of the day-ahead market in Germany or Austria, and the cheapest three hours
# to come. From aWATTar's public data (no key). Needs "permissions": {"network": true}.
#   POWER_ZONE  DE or AT
# Prices are the market price in cents per kWh, without taxes, grid fees or your supplier's share.
set -u

say() { printf '%s\n---\n' "$1"; shift; printf '%s\n' "$@"; exit 0; }
command -v jq >/dev/null 2>&1 || say 'Power ?' 'jq is missing. On macOS 14 and older run: brew install jq'

zone=$(printf '%s' "${POWER_ZONE:-}" | tr '[:lower:]' '[:upper:]' | tr -d ' \t\r\n')
[ -n "$zone" ] || say 'Set up Power price' 'Enter DE for Germany or AT for Austria in Settings › Plugins'
case "$zone" in (DE) host=api.awattar.de ;; (AT) host=api.awattar.at ;; (*) say 'Power ?' 'This plugin knows DE (Germany) and AT (Austria)' ;; esac

now=$(/bin/date +%s)
midnight=$(/bin/date -j -f '%Y-%m-%d %H:%M:%S' "$(/bin/date +%Y-%m-%d) 00:00:00" +%s 2>/dev/null) || midnight=$((now - now % 86400))
cache="${TOPFRAME_CACHE:-$HOME}/prices-$zone.json"
good() { jq -e '.data | type == "array" and length > 0 and all(.[]; (.start_timestamp | type) == "number" and (.marketprice | type) == "number")' >/dev/null 2>&1; }
# Tomorrow is published in the afternoon, so the list is asked for again once an hour.
seen=$(/usr/bin/stat -f %m "$cache" 2>/dev/null) || seen=0
note=''
if [ $((now - seen)) -ge 3600 ]; then
  json=$(/usr/bin/curl -q -sS -f --connect-timeout 3 --max-time 8 --max-filesize 1000000 \
    "https://$host/v1/marketdata?start=${midnight}000&end=$((midnight + 172800))000" 2>/dev/null) || json=""
  if printf '%s' "$json" | good; then printf '%s' "$json" > "$cache" 2>/dev/null; else note='No answer now'; fi
fi
[ -s "$cache" ] || say 'Power offline' 'aWATTar did not answer'

jq -r --argjson now "$now" --argjson midnight "$midnight" --arg note "$note" '
  def ct: (. * 10 | round) as $t | (if $t < 0 then "-" else "" end) as $minus | ($t | fabs) as $a | "\($minus)\($a / 100 | floor).\($a % 100 / 10 | floor)";
  def clock: strflocaltime("%H:%M");
  [.data[] | {from: (.start_timestamp / 1000), p: .marketprice}] | sort_by(.from) as $all
  | ($all | map(select(.from <= $now and .from + 3600 > $now))[0]) as $cur
  | ($all | map(select(.from + 3600 > $now))) as $ahead
  | if ($ahead | length) == 0 then "Power offline", "---", "The last prices from aWATTar are too old" else
  # The cheapest three hours in a row that have not started yet, or are running now.
  ([range(0; ($ahead | length) - 2) as $i | $ahead[$i:$i + 3] | select(.[2].from - .[0].from == 7200) | {from: .[0].from, p: (map(.p) | add / 3)}] | min_by(.p)) as $best
  | ($all | map(select(.from >= $midnight + 86400))) as $next
  | (if $cur then "\($cur.p | ct) ct/kWh" else "Power ?" end), "---",
    (if $cur then "Now: \($cur.p | ct) ct/kWh, until \($cur.from + 3600 | clock)" else "No price for this hour" end),
    (if $best then "Cheapest 3 hours: \($best.from | clock) to \($best.from + 10800 | clock)\(if $best.from >= $midnight + 86400 then " tomorrow" else "" end), \($best.p | ct) ct" else empty end),
    ($ahead[1:7][] | "\(.from | clock): \(.p | ct) ct\(if .from >= $midnight + 86400 then " (tomorrow)" else "" end)"),
    (if ($next | length) >= 20 then "Tomorrow: \($next | map(.p) | min | ct) to \($next | map(.p) | max | ct) ct" else "Tomorrow: published in the afternoon" end),
    "Market price, without taxes and fees", (if $note != "" then $note else empty end) end' "$cache" 2>/dev/null ||
  say 'Power ?' 'aWATTar sent an answer this plugin does not understand'
printf 'aWATTar | href=https://www.awattar.%s/\n' "$(printf '%s' "$zone" | tr '[:upper:]' '[:lower:]')"
exit 0
