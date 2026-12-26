#!/bin/sh
# The week of the year as ISO 8601 counts it (Monday first, week 1 holds the first Thursday), the day of
# the year and how much of the year is over. Works offline: everything comes from this Mac's clock.
set -u

# One reading of the clock, so midnight cannot fall between two of them.
set -- $(/bin/date '+%G %V %Y %j %m')
iso=$1 week=${2#0} year=$3 day=$(printf '%s' "$4" | sed 's/^0*//') month=${5#0}
# 28 December is always in the last week of its ISO year.
weeks=$(/bin/date -j -f '%Y-%m-%d' "$iso-12-28" +%V)
days=365
if [ $((year % 4)) -eq 0 ] && { [ $((year % 100)) -ne 0 ] || [ $((year % 400)) -eq 0 ]; }; then days=366; fi
left=$((days - day))
case "$left" in 0) left='the last day' ;; 1) left='1 day left' ;; *) left="$left days left" ;; esac

printf 'Week %s\n---\n' "$week"
printf 'Week %s of %s' "$week" "$weeks"
[ "$iso" = "$year" ] || printf ' in %s' "$iso"
printf '\nDay %s of %s · %s\n' "$day" "$days" "$left"
printf '%s is %s%% over\n' "$year" "$((day * 100 / days))"
printf 'Quarter %s\n' "$(((month + 2) / 3))"
exit 0
