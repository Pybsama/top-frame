#!/bin/sh
# The next public holidays of a country or one of its regions, from date.nager.at (no key).
# Needs "permissions": {"network": true}. HOLIDAY_COUNTRY is a country code such as US, or one with a
# region such as DE-BY. The list is kept and asked for again once a week.
set -u

say() { printf '%s\n---\n' "$1"; shift; printf '%s\n' "$@"; exit 0; }
command -v jq >/dev/null 2>&1 || say 'Holidays ?' 'jq is missing. On macOS 14 and older run: brew install jq'

place=$(printf '%s' "${HOLIDAY_COUNTRY:-}" | tr '[:lower:]' '[:upper:]' | tr -d ' \t\r\n')
[ -n "$place" ] || say 'Set up Holidays' 'Enter your country in Settings › Plugins, for example US or DE-BY'
country=${place%%-*}
case "$country" in [A-Z][A-Z]) ;; *) say 'Holidays ?' 'Enter the two letters of your country, for example US, GB or DE-BY' ;; esac
case "$place" in *[!A-Z0-9-]*) say 'Holidays ?' 'Enter the two letters of your country, for example US, GB or DE-BY' ;; esac

now=$(/bin/date +%s)
cache="${TOPFRAME_CACHE:-$HOME}/holidays-$country.json"
good() { jq -e 'type == "array" and length > 0 and all(.[]; (.date | type) == "string")' >/dev/null 2>&1; }
seen=$(/usr/bin/stat -f %m "$cache" 2>/dev/null) || seen=0
if [ $((now - seen)) -gt 604800 ]; then
  resp=$(/usr/bin/curl -q -sS --connect-timeout 3 --max-time 8 --max-filesize 1000000 -w '\n%{http_code}' "https://date.nager.at/api/v3/NextPublicHolidays/$country" 2>/dev/null) || resp=""
  code=$(printf '%s' "$resp" | /usr/bin/tail -n 1)
  json=$(printf '%s' "$resp" | sed '$d')
  if [ "$code" = 200 ] && printf '%s' "$json" | good; then printf '%s' "$json" > "$cache"
  elif [ ! -s "$cache" ]; then
    # The service answers 204, 404 or 500 for a country it has no list for.
    case "$code" in 204 | 404 | 500) say 'Holidays ?' "date.nager.at has no holidays for $country" ;; esac
    say 'Holidays offline' 'date.nager.at did not answer'
  fi
fi

jq -r --arg place "$place" --arg country "$country" --arg today "$(/bin/date +%Y-%m-%d)" '
  def flat: tostring | gsub("[[:cntrl:]|]"; " ");
  def secs: strptime("%Y-%m-%d") | mktime;
  def short($n): if length > $n then .[:$n - 1] + "…" else . end;
  def away: if . == 0 then "today" elif . == 1 then "tomorrow" else "in \(.) days" end;
  ($place != $country) as $region
  | map(select(.date >= $today and (.types == null or (.types | index("Public"))))) as $all
  | ($all | map(select(.counties == null or ($region and (.counties | index($place)))))
     | map(. + {in: (((.date | secs) - ($today | secs)) / 86400 | round), called: ((.localName // .name // "Holiday") | flat)})) as $list
  | (if ($list | length) == 0 then "No holidays"
     elif $list[0].in == 0 then ($list[0].called | short(24))
     else ($list[0].in | if . == 1 then " tomorrow" else " in \(.)d" end) as $when | ($list[0].called | short(24 - ($when | length))) + $when end), "---",
    ($list[:8][] | "\(.date | secs | strftime("%a %d %b %Y")): \(.called)\(if .name and (.name | flat) != .called then " (\(.name | flat))" else "" end) · \(.in | away)"),
    (if $region and all($all[]; .counties == null or (.counties | index($place) | not)) then "\($place) has no holidays of its own on the list"
     elif ($region | not) and any($all[]; .counties != null) then "Holidays of single regions are left out. For yours, enter it like \([$all[] | .counties // [] | .[]][0])" else empty end)' "$cache" 2>/dev/null ||
  say 'Holidays ?' 'date.nager.at sent an answer this plugin does not understand'
exit 0
