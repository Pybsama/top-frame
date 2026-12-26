#!/bin/sh
# The latest earthquakes around a place, or strong ones anywhere, from the U.S. Geological Survey (no key).
# Needs "permissions": {"network": true}. The place is looked up once at Open-Meteo and then kept.
#   QUAKE_PLACE      a city; empty for the whole world
#   QUAKE_MAGNITUDE  the weakest one to show: 2.5 around a place, 5 for the world
#   QUAKE_KM         how far from the place, 300 unless set
set -u

say() { printf '%s\n---\n' "$1"; shift; printf '%s\n' "$@"; exit 0; }
command -v jq >/dev/null 2>&1 || say 'Quakes ?' 'jq is missing. On macOS 14 and older run: brew install jq'

place=$(printf '%s' "${QUAKE_PLACE:-}" | sed 's/^[[:space:]]*//; s/[[:space:]]*$//')

cache="${TOPFRAME_CACHE:-$HOME}/place.json"
at=$(jq -c --arg q "$place" 'select(.q == $q and .lat != null)' "$cache" 2>/dev/null)
if [ -n "$place" ] && [ -z "$at" ]; then
  # "Paris, Texas": the service looks for the name alone; what follows a comma picks one of its answers.
  found=$(/usr/bin/curl -q -sS -f --connect-timeout 3 --max-time 5 -G --data-urlencode "name=${place%%,*}" --data 'count=20&language=en&format=json' \
    https://geocoding-api.open-meteo.com/v1/search 2>/dev/null) || found=""
  # jq exits successfully for empty input, so an empty answer is looked for first.
  case "$found" in *[![:space:]]*) ;; *) say 'Quakes offline' 'Open-Meteo did not answer' ;; esac
  at=$(printf '%s' "$found" | jq -c --arg q "$place" '
    ($q | ascii_downcase | split(",") | map(gsub("^\\s+|\\s+$"; ""))[1:] | map(select(. != ""))) as $in
    | [.results[]? | select(.timezone != null)
        | . as $r | select(all($in[]; . as $w | any($r.admin1, $r.admin2, $r.country, $r.country_code; (. // "" | ascii_downcase) == $w)))][0] // empty
    | {q: $q, lat: .latitude, lon: .longitude, tz: .timezone,
       name: ([.name, (if ($in | length) > 0 and .admin1 != .name then .admin1 else null end), .country] | map(select(.)) | join(", ") | gsub("[[:cntrl:]|]"; " "))}' 2>/dev/null)
  [ -n "$at" ] || say 'Quakes ?' 'No place found. Try the city in English, or with its country: Paris, France'
  printf '%s\n' "$at" > "$cache" 2>/dev/null
fi

number() { # value, lowest, highest, what it is
  printf '%s' "$1" | awk -v lo="$2" -v hi="$3" '!/^[0-9]+([.][0-9]+)?$/ || $0 + 0 < lo || $0 + 0 > hi { bad = 1 } END { exit bad || NR != 1 }' || say 'Quakes ?' "$4 must be a number from $2 to $3"
}
least=$(printf '%s' "${QUAKE_MAGNITUDE:-}" | tr ',' '.' | tr -d ' ')
km=$(printf '%s' "${QUAKE_KM:-300}" | tr -d ' ')
if [ -n "$place" ]; then
  least=${least:-2.5} name=$(printf '%s' "$at" | jq -r .name)
  number "$km" 1 5000 'The distance'
  around=$(printf '%s' "$at" | jq -r --arg km "$km" '"&latitude=\(.lat)&longitude=\(.lon)&maxradiuskm=\($km)"')
  title="Magnitude $least or more within $km km of $name"
else
  least=${least:-5} around=''
  title="Magnitude $least or more, worldwide"
fi
number "$least" 0 9 'The magnitude'

now=$(/bin/date +%s)
from=$(/bin/date -u -r $((now - 604800)) +%Y-%m-%dT%H:%M:%S)
json=$(/usr/bin/curl -q -sS -f --compressed --connect-timeout 3 --max-time 8 --max-filesize 2000000 \
  "https://earthquake.usgs.gov/fdsnws/event/1/query?format=geojson&eventtype=earthquake&orderby=time&limit=8&minmagnitude=$least&starttime=$from$around" 2>/dev/null) || json=""
# The last answer to the same question stays up for six hours while there is no new one. How long ago
# each earthquake was is worked out on every run.
keep="${TOPFRAME_CACHE:-$HOME}/last" asked="$least$around"
note=''
if printf '%s' "$json" | jq -e '.features | type == "array"' >/dev/null 2>&1; then
  printf '%s\n%s' "$asked" "$json" > "$keep" 2>/dev/null
else
  seen=$(/usr/bin/stat -f %m "$keep" 2>/dev/null) || seen=0
  if [ $((now - seen)) -lt 21600 ] && [ "$(sed -n 1p "$keep")" = "$asked" ]; then
    json=$(sed 1d "$keep") note="No answer now, list of $(/bin/date -r "$seen" '+%H:%M')"
  else
    case "$json" in *[![:space:]]*) ;; *) say 'Quakes offline' 'The U.S. Geological Survey did not answer' ;; esac
  fi
fi
printf '%s' "$json" | jq -r --argjson now "$now" --arg title "$title" '
  def flat: tostring | gsub("[[:cntrl:]|]"; " ");
  def mag: (. * 10 | round) as $n | "\($n / 10 | floor).\($n % 10)";
  def ago: ([0, $now - . / 1000] | max | floor) as $s | if $s < 3600 then "\($s / 60 | floor)m" elif $s < 86400 then "\($s / 3600 | floor)h" else "\($s / 86400 | floor)d" end;
  if (.features | type) != "array" then error else . end
  | [.features[].properties | select((.mag | type) == "number" and (.time | type) == "number")] as $all
  | (if $all[0] then "M\($all[0].mag | mag) \($all[0].time | ago) ago" else "No earthquakes" end), "---", $title,
    (if $all[0] then empty else "None in the last 7 days" end),
    ($all[] | "\(.mag | mag) · \(.place // "Unknown place" | flat) · \(.time | ago) ago\(if .tsunami == 1 then " · tsunami information" else "" end)\(if .mag >= 6 then " | color=red" else "" end)\(if (.url // "") | test("^https://earthquake\\.usgs\\.gov/[A-Za-z0-9/_-]+$") then " | href=\(.url)" else "" end)")' 2>/dev/null ||
  say 'Quakes ?' 'The U.S. Geological Survey sent an answer this plugin does not understand'
[ -z "$note" ] || printf '%s\n' "$note"
printf 'Map of the last week | href=https://earthquake.usgs.gov/earthquakes/map/\n'
exit 0
