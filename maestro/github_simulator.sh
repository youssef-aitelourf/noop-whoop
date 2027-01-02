#!/bin/bash
# Lightens the simulator of run.sh on GitHub's small Macs. Not for use on a Mac of one's own.
#   github_simulator.sh watch     in the background: stops the push service, notes what uses the processor
#   github_simulator.sh save      keeps the simulator in build/simulator, its long first start done
#   github_simulator.sh restore   makes it again from there
set -euo pipefail
cd "$(dirname "$0")/.."
name="Noop Tests"
kept=build/simulator
[ "${GITHUB_ACTIONS:-}" = true ] || { echo "only on GitHub: it stops a part of every simulator"; exit 1; }

# device <field>: from simctl, for the simulator of run.sh.
device() {
    xcrun simctl list devices -j | python3 -c "
import json, sys
for runtime, devices in json.load(sys.stdin)['devices'].items():
    for device in devices:
        if device['name'] == '$name':
            print({**device, 'runtime': runtime}['$1'])"
}

# Apple's push service cannot register on GitHub's Macs: it connects again about ten times a second, for ever,
# and every try fills the system log. No flow uses it. Unloaded, it stays away until the next start of the simulator;
# if that is refused it is killed, each time it comes back.
stop_push() {
    local push='RuntimeRoot/System/Library/PrivateFrameworks/ApplePushService.framework/apsd'
    pgrep -f "$push" >/dev/null || return 0
    # Not more than 20 seconds: the simulator may still be starting.
    perl -e 'alarm 20; exec @ARGV' xcrun simctl spawn "$name" launchctl bootout system/com.apple.apsd || true
    sleep 1
    if pkill -9 -f "$push"; then echo "$(date +%T) push service killed"; else echo "$(date +%T) push service unloaded"; fi
}

# The processor by program, 100 % for one core, all the processes of the same name together.
measure() {
    echo "$(date +%T) load $(sysctl -n vm.loadavg) swap $(sysctl -n vm.swapusage | awk '{ print $6 }')"
    ps -Ao pcpu=,comm= | awk '{ used = $1; $1 = ""; sub(/.*\//, ""); sub(/^ +/, ""); sum[$0] += used; count[$0]++ }
        END { for (program in sum) printf "%7.1f %%  %s (%d)\n", sum[program], program, count[program] }' |
        sort -rn | sed -n 1,10p
}

case "${1:-}" in
watch)
    for ((round = 0; ; round++)); do
        stop_push || true
        # Once a minute.
        ((round % 12)) || measure || true
        sleep 5
    done
    ;;
save)
    xcrun simctl shutdown "$name" 2>/dev/null || true
    mkdir -p "$kept"
    device deviceTypeIdentifier >"$kept/type"
    device runtime >"$kept/runtime"
    tar -C "$(device dataPath)" -cf "$kept/data.tar" .
    du -sh "$kept"
    ;;
restore)
    made=$(xcrun simctl create "$name" "$(cat "$kept/type")" "$(cat "$kept/runtime")")
    data=$(device dataPath)
    mkdir -p "$data"
    tar -C "$data" -xf "$kept/data.tar"
    rm -r "$kept"
    echo "Made again: $made"
    ;;
*)
    sed -n 2,5p "$0"
    exit 1
    ;;
esac
