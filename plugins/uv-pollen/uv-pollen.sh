#!/bin/sh
# The UV index now and at its highest today, and in Europe the pollen in the air, for one place.
# Needs "permissions": {"network": true}. From Open-Meteo (no key), which is asked every three hours at most:
# one answer holds the forecast of two days. All times are the local times of that place.
set -u

say() { printf '%s\n---\n' "$1"; shift; printf '%s\n' "$@"; exit 0; }
command -v jq >/dev/null 2>&1 || say 'UV ?' 'jq is missing. On macOS 14 and older run: brew install jq'

place=$(printf '%s' "${UV_LOCATION:-}" | sed 's/^[[:space:]]*//; s/[[:space:]]*$//')
[ -n "$place" ] || say 'Set up UV index' 'Enter a city in Settings › Plugins'

cache="${TOPFRAME_CACHE:-$HOME}/place.json"
at=$(jq -c --arg q "$place" 'select(.q == $q and .lat != null)' "$cache" 2>/dev/null)
if [ -z "$at" ]; then
  # "Paris, Texas": the service looks for the name alone; what follows a comma picks one of its answers.
  found=$(/usr/bin/curl -q -sS -f --connect-timeout 3 --max-time 5 -G --data-urlencode "name=${place%%,*}" --data 'count=20&language=en&format=json' \
    https://geocoding-api.open-meteo.com/v1/search 2>/dev/null) || found=""
  # jq exits successfully for empty input, so an empty answer is looked for first.
  case "$found" in *[![:space:]]*) ;; *) say 'UV offline' 'Open-Meteo did not answer' ;; esac
  at=$(printf '%s' "$found" | jq -c --arg q "$place" '
    ($q | ascii_downcase | split(",") | map(gsub("^\\s+|\\s+$"; ""))[1:] | map(select(. != ""))) as $in
    | [.results[]? | select(.timezone != null)
        | . as $r | select(all($in[]; . as $w | any($r.admin1, $r.admin2, $r.country, $r.country_code; (. // "" | ascii_downcase) == $w)))][0] // empty
    | {q: $q, lat: .latitude, lon: .longitude, tz: .timezone,
       name: ([.name, (if ($in | length) > 0 and .admin1 != .name then .admin1 else null end), .country] | map(select(.)) | join(", ") | gsub("[[:cntrl:]|]"; " "))}' 2>/dev/null)
  [ -n "$at" ] || say 'UV ?' 'No place found. Try the city in English, or with its country: Paris, France'
  printf '%s\n' "$at" > "$cache" 2>/dev/null
fi

now=$(/bin/date +%s)
where=$(printf '%s' "$at" | jq -r '"latitude=\(.lat)&longitude=\(.lon)"')
air="${TOPFRAME_CACHE:-$HOME}/air.json"
# An answer for the same place that is younger than three hours is kept.
if ! jq -e --arg where "$where" --argjson now "$now" '.where == $where and $now - .asked < 10800 and $now >= .asked' "$air" >/dev/null 2>&1; then
  resp=$(/usr/bin/curl -q -sS -f --connect-timeout 3 --max-time 6 --max-filesize 1000000 \
    "https://air-quality-api.open-meteo.com/v1/air-quality?$where&hourly=uv_index,alder_pollen,birch_pollen,grass_pollen,mugwort_pollen,olive_pollen,ragweed_pollen&timezone=auto&timeformat=unixtime&forecast_days=2" 2>/dev/null) || resp=""
  printf '%s' "$resp" | jq -ce --arg where "$where" --argjson now "$now" 'select((.hourly.time | type) == "array" and (.hourly.uv_index | type) == "array") | {$where, asked: $now, hourly}' > "$air.new" 2>/dev/null &&
    mv "$air.new" "$air"
fi
jq -e --arg where "$where" --argjson now "$now" '.where == $where and .hourly.time[-1] > $now - 3600' "$air" >/dev/null 2>&1 || say 'UV offline' 'Open-Meteo did not answer'

tz=$(printf '%s' "$at" | jq -r .tz)
# UV bands of the World Health Organization; pollen bands of the American National Allergy Bureau.
TZ="$tz" jq -r --argjson now "$now" --arg name "$(printf '%s' "$at" | jq -r .name)" '
  def band: if . < 3 then "low" elif . < 6 then "moderate" elif . < 8 then "high" elif . < 11 then "very high" else "extreme" end;
  def clock: strflocaltime("%H:%M");
  def day: strflocaltime("%Y-%m-%d");
  .hourly as $h | ($now | day) as $today
  | [range($h.time | length) as $i | {t: $h.time[$i], uv: $h.uv_index[$i], i: $i} | select(.uv != null)] as $all
  | ($all | map(select(.t <= $now)) | last // $all[0]) as $cur
  | ($all | map(select(.t | day == $today))) as $day
  | if $cur == null or ($day | length) == 0 then "UV ?", "---", "Open-Meteo has no UV index for \($name)" else
  ($day | max_by(.uv)) as $peak | ($day | map(select(.uv | round >= 3))) as $sun
  | "UV \($cur.uv | round) \($cur.uv | round | band)", "---", $name,
    "Now: \($cur.uv | round), \($cur.uv | round | band)\(if ($cur.uv | round) >= 8 then " | color=red" else "" end)",
    (if ($peak.uv | round) == 0 then "Today: no UV worth a mention" else "Highest today: \($peak.uv | round), \($peak.uv | round | band), at \($peak.t | clock)" end),
    (if ($sun | length) > 0 then "Protect your skin from \($sun[0].t | clock) to \($sun[-1].t + 3600 | clock)" else "No sun protection needed today" end),
    ([["Alder", "alder", 15, 90], ["Birch", "birch", 15, 90], ["Olive", "olive", 15, 90], ["Grass", "grass", 5, 20], ["Mugwort", "mugwort", 10, 50], ["Ragweed", "ragweed", 10, 50]]
      | map(. as [$n, $k, $mid, $top] | $h["\($k)_pollen"] as $p | select($p != null)
          | [$day[] | $p[.i] | select(. != null)] | select(length > 0) | max | {n: $n, v: ., rank: (if . >= $top then 2 elif . >= $mid then 1 elif . >= 1 then 0 else -1 end)})
      | if length == 0 then "Pollen: known for Europe only"
        elif all(.[]; .rank < 0) then "Pollen: none today"
        else sort_by(-.rank)[] | select(.rank >= 0) | "\(.n) pollen: \(["low", "moderate", "high"][.rank]) today\(if .rank == 2 then " | color=red" else "" end)" end) end' "$air" 2>/dev/null ||
  say 'UV ?' 'Open-Meteo sent an answer this plugin does not understand'
printf 'Open-Meteo, data from Copernicus | href=https://open-meteo.com/en/docs/air-quality-api\n'
exit 0
