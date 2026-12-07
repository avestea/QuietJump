#!/bin/bash
# Samples one process's CPU time and memory into a CSV, for the runs written up in MEASUREMENTS.md.
#
#   Tools/Sample.sh "$(pgrep -x QuietJump)" 120 5 idle.csv
#
# CPU is recorded as cumulative process time rather than an instantaneous percentage, so no work is
# lost between samples: a percentage is a difference between two rows over the wall time between
# them. `vmmap` costs about 0.6s per sample, so rows land a little further apart than the interval.

set -u
PID=$1; DUR=$2; INT=$3; OUT=$4

tokb() {
  awk -v v="$1" 'BEGIN{
    u = substr(v, length(v)); n = substr(v, 1, length(v)-1) + 0
    if (u == "G") n *= 1024*1024; else if (u == "M") n *= 1024
    printf "%.0f", n
  }'
}

echo "t_s,cpu_time_s,rss_kb,footprint_kb,peak_kb" > "$OUT"
START=$(date +%s)
while :; do
  T=$(( $(date +%s) - START ))
  [ "$T" -gt "$DUR" ] && break

  read -r RSS TIME <<< "$(ps -p "$PID" -o rss=,time= 2>/dev/null)"
  [ -z "${RSS:-}" ] && { echo "$T,,,," >> "$OUT"; echo "process $PID is gone"; exit 1; }

  # ps prints MM:SS.cc, or H:MM:SS.cc once the process has burned an hour.
  CPU=$(awk -v t="$TIME" 'BEGIN{ n = split(t, a, ":"); s = 0; for (i = 1; i <= n; i++) s = s*60 + a[i]; printf "%.2f", s }')

  VM=$(vmmap --summary "$PID" 2>/dev/null | grep "Physical footprint")
  FP=$(echo "$VM" | awk -F: '/Physical footprint:/{ gsub(/[ \t]/, "", $2); print $2 }')
  PK=$(echo "$VM" | awk -F: '/peak/{ gsub(/[ \t]/, "", $2); print $2 }')

  echo "$T,$CPU,$RSS,$(tokb "$FP"),$(tokb "$PK")" >> "$OUT"
  sleep "$INT"
done
