#!/bin/bash
# usage: perf.sh <label> <app-bundle> <active-seconds>
LABEL="$1"; APP="$2"; ACTIVE="$3"; BIN="$APP/Contents/MacOS/NOVA"
sample() { # pid, seconds, label
  top -l 3 -s 2 -pid "$1" -stats cpu,mem 2>/dev/null | awk 'NR>0 && $1 ~ /^[0-9.]+$/ {print}' | tail -3
}
run() { # autostart, duration, label
  pkill -x NOVA 2>/dev/null; sleep 2
  env NOVA_UI_TESTING=1 NOVA_UI_AUTOSTART="$1" "$BIN" >/dev/null 2>&1 &
  sleep 6
  P=$(pgrep -x NOVA | head -1)
  echo "== $LABEL (autostart=$1) pid=$P"
  echo "-- memory at launch (RSS):"; ps -o rss= -p "$P" | awk '{printf "   RSS %.1f MB\n", $1/1024}'
  echo "-- CPU samples (top, %cpu / mem):"; sample "$P" 2 | sed 's/^/   /'
  if [ "$1" = "1" ]; then
    for i in $(seq 1 $(( $2 / 30 ))); do
      sleep 30
      echo "   t=$((i*30))s: $(top -l 1 -pid "$P" -stats cpu,mem | awk 'NR>0 && $1 ~ /^[0-9]/ {print}' | tail -1)"
    done
  fi
  pkill -x NOVA; sleep 2
}
run 0 0 "$LABEL idle"
run 1 "$ACTIVE" "$LABEL active"
echo "DONE $LABEL"
