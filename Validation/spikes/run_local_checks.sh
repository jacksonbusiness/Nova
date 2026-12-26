#!/bin/bash
# Reproduces the local, no-hardware checks listed in docs/TECHNICAL_VALIDATION.md.
# Builds each probe from the sources in this folder, runs it, and inspects pmset output.
# It does not change any power or energy setting. Expected runtime: about 1 minute.
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/nova-validation.XXXXXX")"
cd "$WORK" || exit 1
pass=0; fail=0

report() {
    if [ "$1" -eq 0 ]; then echo "PASS  $2"; pass=$((pass + 1)); else echo "FAIL  $2"; fail=$((fail + 1)); fi
}
# Number of power assertion lines that carry a given NOVA spike label.
spike_lines() { pmset -g assertions | grep -c "NOVA spike $1"; }

echo "== Build"
swiftc -swift-version 6 "$HERE/activity_hold.swift" -o activity_hold || exit 1
swiftc -swift-version 6 "$HERE/power_probe.swift" -o power_probe || exit 1
swiftc -swift-version 6 "$HERE/sandbox_probe.swift" -o sandbox_probe \
    -Xlinker -sectcreate -Xlinker __TEXT -Xlinker __info_plist -Xlinker "$HERE/info.plist" || exit 1
codesign --force -s - --entitlements "$HERE/ent_nonet.plist" sandbox_probe >/dev/null 2>&1 || exit 1

echo "== Activity lifecycle (unsandboxed)"
# Usage: run_case <mode> <hold-seconds> <signal: none|TERM|KILL>
run_case() {
    local mode="$1" hold="$2" sig="$3"
    ./activity_hold "$mode" "$hold" >/dev/null 2>&1 &
    local pid=$!
    sleep 1.5
    local during; during=$(spike_lines "$mode")
    if [ "$sig" = none ]; then wait "$pid" 2>/dev/null; else kill "-$sig" "$pid"; wait "$pid" 2>/dev/null; fi
    sleep 1
    local after; after=$(spike_lines "$mode")
    [ "$during" -ge 2 ] && [ "$after" -eq 0 ]
    report $? "[$mode] signal=$sig: assertions during=$during (expect >=2), after=$after (expect 0)"
}
run_case end 3 none        # normal endActivity
run_case exit 30 none      # exits without endActivity
run_case crash 30 none     # fatalError without endActivity
run_case hang 30 TERM      # SIGTERM while held
run_case hang 30 KILL      # SIGKILL while held

# "Allow display sleep" mode: only the system-sleep assertion should exist.
./activity_hold systemonly 30 >/dev/null 2>&1 &
sp=$!
sleep 1.5
sys_lines=$(pmset -g assertions | grep "NOVA spike systemonly" | grep -c PreventUserIdleSystemSleep)
disp_lines=$(pmset -g assertions | grep "NOVA spike systemonly" | grep -c PreventUserIdleDisplaySleep)
kill -TERM "$sp"; wait "$sp" 2>/dev/null
[ "$sys_lines" -eq 1 ] && [ "$disp_lines" -eq 0 ]
report $? "[systemonly] system-sleep assertion=$sys_lines (expect 1), display-sleep assertion=$disp_lines (expect 0)"

echo "== Sandboxed probe (App Sandbox, no network entitlement)"
./sandbox_probe > sandbox_out.txt 2>&1 &
sb=$!
sleep 2
sb_during=$(pmset -g assertions | grep -c "NOVA sandbox spike")
wait "$sb"; sb_rc=$?
sb_after=$(pmset -g assertions | grep -c "NOVA sandbox spike")
grep -q "SANDBOX activity begun" sandbox_out.txt; report $? "sandboxed activity began"
grep -q "SANDBOX activity ended" sandbox_out.txt; report $? "sandboxed activity ended"
[ "$sb_rc" -eq 0 ] && [ "$sb_during" -ge 2 ] && [ "$sb_after" -eq 0 ]
report $? "sandboxed activity visible in pmset (during=$sb_during) and released (after=$sb_after), exit=$sb_rc"
grep -q "errno=1 (Operation not permitted)" sandbox_out.txt
report $? "sandbox denies socket connect without network entitlement (EPERM)"

echo "== Power source (read-only)"
iops=$(./power_probe snapshot)
echo "$iops"
if pmset -g batt | head -1 | grep -q "Battery Power"; then expected="Battery Power"; else expected="AC Power"; fi
echo "$iops" | grep -q "providing=$expected"
report $? "IOPS providing source matches pmset (expected: $expected)"

echo
echo "Summary: $pass passed, $fail failed"
rm -rf "$WORK"
[ "$fail" -eq 0 ]
