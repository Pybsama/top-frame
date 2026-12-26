#!/bin/sh
# Whether a newer macOS is out than the one on this Mac, and whether Apple still repairs this one.
# Needs "permissions": {"network": true}. The list of versions comes from endoflife.date (no key), because
# macOS does not let a sandboxed script ask its own Software Update. Nothing about this Mac is sent.
set -u

say() { printf '%s\n---\n' "$1"; shift; printf '%s\n' "$@"; exit 0; }
command -v jq >/dev/null 2>&1 || say 'macOS ?' 'jq is missing. On macOS 14 and older run: brew install jq'

have=$(/usr/bin/sw_vers -productVersion 2>/dev/null | tr -cd '0-9.')
[ -n "$have" ] || say 'macOS ?' 'macOS did not report its version'

cache="${TOPFRAME_CACHE:-$HOME}/macos.json"
good() { jq -e 'type == "array" and any(.[]; (.cycle | type) == "string" and (.latest | type) == "string")' >/dev/null 2>&1; }
json=$(/usr/bin/curl -q -sS -f -L --proto-redir =https --connect-timeout 3 --max-time 8 --max-filesize 1000000 https://endoflife.date/api/macos.json 2>/dev/null) || json=""
note=''
if printf '%s' "$json" | good; then
  printf '%s' "$json" > "$cache" 2>/dev/null
else
  json=$(/bin/cat "$cache" 2>/dev/null) || json=""
  printf '%s' "$json" | good || say 'macOS offline' "This Mac runs macOS $have" 'endoflife.date did not answer'
  note="No answer now, list of $(/bin/date -r "$cache" '+%d %b')"
fi

printf '%s' "$json" | jq -r --arg have "$have" --arg note "$note" --arg today "$(/bin/date +%Y-%m-%d)" '
  def parts: split(".") | map(tonumber? // 0) | . + [0, 0, 0] | .[:3];
  def day: strptime("%Y-%m-%d") | mktime | strftime("%d %b %Y");
  ($have | parts) as $mine
  # Up to 10.15 the first two numbers name a macOS, since 11 the first one does.
  | (if $mine[0] == 10 then "10.\($mine[1])" else "\($mine[0])" end) as $cycle
  | map(select((.latest | type) == "string" and (.latest | test("^[0-9.]+$")))) as $all
  | ($all | map(select(.cycle == $cycle))[0]) as $own | ($all | max_by(.latest | parts)) as $top
  | ($own != null and ($own.latest | parts) > $mine) as $behind
  | ($own != null and ($own.eol == true or (($own.eol | type) == "string" and $own.eol <= $today))) as $over
  | (if $behind then "macOS \($own.latest) is out" elif $over then "macOS \($cycle) is over" else "macOS \($have) ok" end), "---",
    "This Mac: macOS \($have)",
    (if $own == null then "Not on the list yet, so nothing newer is known for it"
     elif $behind then "Update: macOS \($own.latest)\(if $own.latestReleaseDate then " of \($own.latestReleaseDate | day)" else "" end) | color=red"
     else "Nothing newer for macOS \($cycle)" end),
    (if $over then "Apple has stopped repairing macOS \($cycle) | color=red" else empty end),
    (if ($top.latest | parts)[0] > $mine[0] then "Newest: macOS \($top.latest)\(if $top.codename then " " + ($top.codename | gsub("[[:cntrl:]|]"; " ")) else "" end)" else empty end),
    (if $note != "" then $note else empty end)' 2>/dev/null ||
  say 'macOS ?' 'endoflife.date sent an answer this plugin does not understand'
printf 'What each update repairs | href=https://support.apple.com/en-us/100100\n'
exit 0
