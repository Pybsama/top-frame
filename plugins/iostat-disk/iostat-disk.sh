#!/bin/sh
# Live disk throughput for the boot disk, from iostat. Read-only, no root, no network.
#
# iostat's first report is the average since boot, so two reports one second apart are taken and
# the second (the live one) is shown. A plugin is one short run, so this is a spot reading, not a
# trend; the row says which second it covers implicitly by being the last of the two.
set -u

IOST=/usr/sbin/iostat
[ -x "$IOST" ] || IOST=$(command -v iostat 2>/dev/null || true)
if [ -z "$IOST" ]; then
  printf 'Disk n/a\n'
  printf -- '---\n'
  printf 'iostat is not available on this Mac\n'
  exit 0
fi

# The boot disk is almost always disk0; if that name is wrong, iostat prints every disk instead.
sample() { "$IOST" -d -c 2 -w 1 "$@" 2>/dev/null | /usr/bin/tail -1; }
# The row is split by the shell, so no program is started to read three numbers. A data row starts with a
# number; the header or an error does not, and then every disk is sampled.
set -f
set -- $(sample disk0)
case "${1:-}" in ''|*[!0-9.]*) set -- $(sample) ;; esac
kbt=${1:-} tps=${2:-} mbs=${3:-}
case "$mbs" in ''|*[!0-9.]*) mbs='' ;; esac
case "$tps" in ''|*[!0-9]*) tps='' ;; esac
case "$kbt" in ''|*[!0-9.]*) kbt='' ;; esac
export LC_ALL=C

# The bar is the throughput of the last sample; the header row of iostat is never a data row.
if [ -n "$mbs" ]; then
  mbs=$(printf '%.1f' "$mbs")
  printf 'Disk %s MB/s\n---\nThroughput: %s MB/s (last of two 1 s samples)\n' "$mbs" "$mbs"
else
  printf 'Disk n/a\n---\nThroughput: not reported - iostat printed no data row\n'
fi
if [ -n "$tps" ]; then printf 'Transfers: %s/s\n' "$tps"; else printf 'Transfers: not reported\n'; fi
if [ -n "$kbt" ]; then printf 'Average transfer: %.1f KB\n' "$kbt"; else printf 'Average transfer: not reported\n'; fi
printf 'Source: iostat, one-second sample\n'
exit 0
