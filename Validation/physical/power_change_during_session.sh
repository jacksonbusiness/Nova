#!/bin/bash
# PHYSICAL TEST (requires a Mac with a charger). Not run by CI.
# Question: does an active keep-awake activity survive an AC <-> battery change, and does the
# power-source listener report the change? Follow the prompts; the script records what it sees.
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
SPIKES="$HERE/../spikes"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/nova-physical.XXXXXX")"
cd "$WORK" || exit 1
swiftc -swift-version 6 "$SPIKES/activity_hold.swift" -o activity_hold || exit 1
swiftc -swift-version 6 "$SPIKES/power_probe.swift" -o power_probe || exit 1
LOG="$WORK/session.log"

echo "Holding a keep-awake activity for 150 seconds. Log: $LOG"
./activity_hold hang 150 > "$LOG.activity" 2>&1 & ACT=$!
./power_probe watch 150 > "$LOG.power" 2>&1 & PWR=$!
sleep 2
echo "[$(date +%T)] start: $(pmset -g batt | head -1)"
echo "Step 1: within 30 seconds, UNPLUG the charger (or plug it in if already unplugged)."
sleep 30
echo "[$(date +%T)] checkpoint 1: $(pmset -g batt | head -1)"
echo "       assertions: $(pmset -g assertions | grep -c 'NOVA spike hang') NOVA lines (expect 2)"
echo "Step 2: wait 30 seconds, then PLUG the charger back in."
sleep 30
echo "[$(date +%T)] checkpoint 2: $(pmset -g batt | head -1)"
echo "       assertions: $(pmset -g assertions | grep -c 'NOVA spike hang') NOVA lines (expect 2)"
wait "$ACT"; ARC=$?
wait "$PWR"
echo "--- power-change callbacks:"; grep CHANGE "$LOG.power" || echo "none recorded"
echo "--- activity exit code: $ARC (expect 0)"
echo "--- assertions after: $(pmset -g assertions | grep -c 'NOVA spike hang') (expect 0)"
echo "Record the results in docs/TECHNICAL_VALIDATION.md. Logs are in $WORK"
