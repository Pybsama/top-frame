#!/bin/sh
# How long your domain names are still registered. Needs "permissions": {"network": true}.
# The date comes from the registry's public record (RDAP), found through rdap.org; no key.
# DOMAINS: up to five names, separated by commas. Some country endings have no such record.
# The last answer is kept, so a date stays visible while offline.
set -u

say() { printf '%s\n---\n' "$1"; shift; printf '%s\n' "$@"; exit 0; }
command -v jq >/dev/null 2>&1 || say 'Domain ?' 'jq is missing. On macOS 14 and older run: brew install jq'

list=$(printf '%s' "${DOMAINS:-}" | tr '[:upper:]' '[:lower:]' | tr ', \t\r' '\n\n\n\n' | sed 's#^[a-z]*://##; s#[/:?].*##; s#^www\.##; s#\.$##' | awk 'NF && !seen[$0]++ && n++ < 5')
[ -n "$list" ] || say 'Set up Domains' 'Enter domain names in Settings › Plugins, for example example.com'
for name in $list; do
  case "$name" in *[!a-z0-9.-]* | .* | -* | *..*) say 'Domain ?' 'A domain looks like example.com. Names with other letters are entered in their xn-- form' ;; *.*) ;; *) say 'Domain ?' "\"$name\" has no ending, such as .com" ;; esac
done

cd "${TOPFRAME_CACHE:-$HOME}" || exit 1
rm -f answer-*.json
codes=$(for name in $list; do printf 'url = "https://rdap.org/domain/%s"\noutput = "answer-%s.json"\n' "$name" "$name"; done |
  /usr/bin/curl -q -sS -L --proto-redir =https -Z --connect-timeout 3 --max-time 9 --max-filesize 1000000 -H 'Accept: application/rdap+json' -w '%{filename_effective} %{http_code}\n' -K - 2>/dev/null)

today=$(/bin/date +%Y-%m-%d)
rows=$(for name in $list; do
  code=$(printf '%s\n' "$codes" | sed -n "s/^answer-$name.json //p" | /usr/bin/tail -n 1)
  # The registry's date of expiry and, if it names one, the registrar.
  found=$(jq -c '([.events[]? | select(.eventAction == "expiration") | .eventDate][0] // "" | .[:10]) as $end
      | select($end | test("^[0-9]{4}-[0-9]{2}-[0-9]{2}$"))
      | {end: $end, by: ([.entities[]? | select((.roles // []) | index("registrar")) | .vcardArray[1][]? | select(.[0] == "fn") | .[3]][0] // "")}' "answer-$name.json" 2>/dev/null)
  state=ok
  if [ -n "$found" ]; then printf '%s' "$found" > "domain-$name.json"
  elif [ "$code" = 404 ]; then
    if jq -e '.title // "" | test("No RDAP")' "answer-$name.json" >/dev/null 2>&1; then state=none; else state=free; fi
    rm -f "domain-$name.json"
  else
    found=$(/bin/cat "domain-$name.json" 2>/dev/null)
    if [ -n "$found" ]; then state=old; else state=quiet; [ "$code" = 200 ] && state=nodate; fi
  fi
  [ -n "$found" ] || found='{}'
  printf '%s' "$found" | jq -c --arg name "$name" --arg state "$state" '. + {$name, $state}' 2>/dev/null
done)

printf '%s\n' "$rows" | jq -rs --arg today "$today" '
  def secs: strptime("%Y-%m-%d") | mktime;
  def flat: tostring | gsub("[[:cntrl:]|]"; " ");
  map(if .end then . + {left: (((.end | secs) - ($today | secs)) / 86400 | round)} else . end)
  | sort_by(.left // 1000000) as $all | ($all | map(select(.left != null))) as $dated
  | (if ($dated | length) > 0 then ($dated[0].left as $d | if $d < 0 then "Domain expired" else "Domain \($d)d" end)
     elif any($all[]; .state == "quiet") then "Domains offline" else "Domain ?" end), "---",
    ($all[] | if .left != null then
        "\(.name): \(if .left < 0 then "expired \(-.left) days ago" elif .left == 0 then "expires today" else "\(.left) days left" end), until \(.end | secs | strftime("%d %b %Y"))\(if (.by // "") != "" then " · \(.by | flat)" else "" end)\(if .state == "old" then " (no answer now)" else "" end)\(if .left < 30 then " | color=red" else "" end)"
      elif .state == "free" then "\(.name): the registry does not know it. It may be free to register"
      elif .state == "none" then "\(.name): this ending has no public record to ask"
      elif .state == "nodate" then "\(.name): the registry does not say when it expires"
      else "\(.name): no answer now" end)' 2>/dev/null || say 'Domain ?' 'The registry sent an answer this plugin does not understand'
exit 0
