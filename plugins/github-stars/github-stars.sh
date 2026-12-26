#!/bin/sh
# Stars, forks, open issues and the latest release of up to five GitHub repositories, and how many stars
# came in today. Needs "permissions": {"network": true}.
#   GITHUB_REPOS  owner/name, separated by commas
#   GITHUB_TOKEN  optional for public repositories. It is only sent to api.github.com, on standard input,
#                 so it never shows up in the process list.
set -u

say() { printf '%s\n---\n' "$1"; shift; printf '%s\n' "$@"; exit 0; }
command -v jq >/dev/null 2>&1 || say 'Stars ?' 'jq is missing. On macOS 14 and older run: brew install jq'

repos=$(printf '%s' "${GITHUB_REPOS:-}" | tr ', \t\r' '\n\n\n\n' | sed 's#^https*://##; s#^github\.com/##; s#/$##; s#\.git$##' | awk 'NF && !seen[tolower($0)]++ && n++ < 5')
[ -n "$repos" ] || say 'Set up GitHub stars' 'Enter repositories in Settings › Plugins, for example octocat/hello-world'
for repo in $repos; do
  case "$repo" in */*/* | *[!A-Za-z0-9._/-]* | /* | */ | *..*) say 'Stars ?' 'Each repository must look like owner/name' ;; */*) ;; *) say 'Stars ?' 'Each repository must look like owner/name' ;; esac
done

auth=""
if [ -n "${GITHUB_TOKEN:-}" ]; then
  # @json quotes the value for curl's config parser; newlines cannot become new options.
  auth=$(jq -r -n 'env.GITHUB_TOKEN | gsub("[\\r\\n]"; " ") | "Authorization: Bearer " + . | @json | "header = " + .' 2>/dev/null) ||
    say 'Stars ?' 'The access token could not be encoded safely'
fi

cd "${TOPFRAME_CACHE:-$HOME}" || exit 1
rm -f repo-*.json release-*.json
# The answer to "latest release" is an error when there is none, so it may be missing.
codes=$({
  [ -n "$auth" ] && printf '%s\n' "$auth"
  n=0
  for repo in $repos; do
    n=$((n + 1))
    printf 'url = "https://api.github.com/repos/%s"\noutput = "repo-%s.json"\n' "$repo" "$n"
    printf 'url = "https://api.github.com/repos/%s/releases/latest"\noutput = "release-%s.json"\n' "$repo" "$n"
  done
} | /usr/bin/curl -q -sS -L --proto-redir =https --compressed -Z --connect-timeout 3 --max-time 8 --max-filesize 2000000 -w '%{http_code}\n' \
  -A top-frame-plugin -H 'Accept: application/vnd.github+json' -H 'X-GitHub-Api-Version: 2022-11-28' -K - 2>/dev/null)
case "$codes" in
  *401*) say 'Stars ?' 'GitHub refused the access token' ;;
  *403* | *429*) say 'Stars ?' 'GitHub allows 60 requests an hour without a token' 'Enter an access token in Settings › Plugins, or wait an hour' ;;
esac

n=0
rows=$(for repo in $repos; do
  n=$((n + 1))
  jq -e '.stargazers_count | type == "number"' "repo-$n.json" >/dev/null 2>&1 || { jq -cn --arg repo "$repo" --arg gone "$(jq -r '.message // "" | tostring' "repo-$n.json" 2>/dev/null)" '{$repo, missing: ($gone == "Not Found")}'; continue; }
  jq -e '.tag_name | type == "string"' "release-$n.json" >/dev/null 2>&1 || printf '{}' > "release-$n.json"
  jq -c --arg repo "$repo" --slurpfile new "release-$n.json" '{$repo, stars: .stargazers_count, forks: (.forks_count // 0), open: (.open_issues_count // 0),
    tag: $new[0].tag_name, at: $new[0].published_at, got: ([$new[0].assets[]?.download_count // 0] | add)}' "repo-$n.json"
done)
# The last numbers stay up for six hours while GitHub does not answer.
keep="last" asked=$(printf '%s' "$repos" | tr '\n' ' ')
case "$rows" in
  *'"stars"'* | *'"missing":true'*) ;;
  *)
    seen=$(/usr/bin/stat -f %m "$keep" 2>/dev/null) || seen=0
    [ $((now - seen)) -lt 21600 ] && [ "$(sed -n 1p "$keep")" = "$asked" ] || say 'Stars offline' 'GitHub did not answer'
    sed 1d "$keep"
    printf 'No answer now, numbers from %s\n' "$(/bin/date -r "$seen" '+%H:%M')"
    exit 0 ;;
esac

# days.json keeps for each repository the last count, and the one new stars are counted from: the last of
# an earlier day, or on the first day the very first.
now=$(/bin/date +%s)
[ -s days.json ] && jq -e 'type == "object"' days.json >/dev/null 2>&1 || printf '{}' > days.json
printf '%s\n' "$rows" | jq -cs --arg day "$(/bin/date -r "$now" +%Y-%m-%d)" --slurpfile old days.json '
  $old[0] + (map(select(.stars) | . as $r | $old[0][.repo] as $o
    | {key: .repo, value: (if ($o.last | type) != "number" then {$day, from: .stars, since: $day} elif $o.day == $day then {$day, from: $o.from, since: $o.since} else {$day, from: $o.last, since: $o.day} end + {last: $r.stars})}) | from_entries)' > days.new 2>/dev/null &&
  mv days.new days.json

shown=$(printf '%s\n' "$rows" | jq -rs --slurpfile days days.json --arg yesterday "$(/bin/date -r $((now - 86400)) +%Y-%m-%d)" '
  def commas: tostring | [while(length > 0; .[:-3]) | .[-3:]] | reverse | join(",");
  def count($one; $many): "\(commas) \(if . == 1 then $one else $many end)";
  def gain: if . > 0 then "+\(commas)" else "-\(-. | commas)" end;
  def flat: tostring | gsub("[[:cntrl:]|]"; " ") | if length > 40 then .[:39] + "…" else . end;
  map(. + if .stars then {more: (.stars - ($days[0][.repo].from // .stars)), since: ($days[0][.repo].since // $yesterday)} else {} end) as $all
  | ($all[0] | if .stars then "★ \(.stars | commas)\(if .more != 0 then " \(.more | gain)" else "" end)" else "★ ?" end), "---",
    ($all[] | if .stars then
        "\(.repo): \(.stars | count("star"; "stars"))\(if .more != 0 then ", \(.more | gain) \(if .since >= $yesterday then "today" else "since \(.since | strptime("%Y-%m-%d") | mktime | strftime("%d %b"))" end)" else "" end) | href=https://github.com/\(.repo)",
        "\(.forks | count("fork"; "forks")) · \(.open | count("open issue or pull request"; "open issues and pull requests")) | href=https://github.com/\(.repo)/issues",
        (if .tag then "Latest: \(.tag | flat)\(if .at then " of \(.at | fromdate | strflocaltime("%d %b %Y"))" else "" end)\(if .got then ", \(.got | count("download"; "downloads"))" else "" end) | href=https://github.com/\(.repo)/releases/latest" else empty end)
      elif .missing then "\(.repo) was not found. A private repository needs an access token"
      else "\(.repo): no answer now" end)' 2>/dev/null) ||
  say 'Stars ?' 'GitHub sent an answer this plugin does not understand'
printf '%s\n%s\n' "$asked" "$shown" > "$keep" 2>/dev/null
printf '%s\n' "$shown"
exit 0
