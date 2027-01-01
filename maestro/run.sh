#!/bin/sh
# Plays the flows of maestro/flows in a simulator of their own, with made-up data.
#   maestro/run.sh                 every flow
#   maestro/run.sh accueil coach   the flows whose name contains one of these words
#   NO_BUILD=1 maestro/run.sh …    with the app already built
#   UPDATE=1 maestro/run.sh …      draws the reference images again
#   KEEP=1 maestro/run.sh …        leaves the simulator on
# Two halves at once, once the app is built: another DEVICE_NAME, PORT and OUT for the second one.
#   NO_BUILD=1 DEVICE_NAME="Noop Tests 2" PORT=8767 OUT=build/maestro-2 maestro/run.sh …
# Needs: brew install openjdk@17 mobile-dev-inc/tap/maestro uv xcodegen
# Reports and captures go to build/maestro, which is not in Git.
set -eu
cd "$(dirname "$0")/.."

app_id=com.youssefaitelourf.noop
device_name=${DEVICE_NAME:-Noop Tests}
port=${PORT:-8766}
vigie_port=${VIGIE_PORT:-$((port + 100))} # maestro/vigie_stub.py, for the calcul-serveur flows.
password=mot-de-passe-de-test # The local test account of server/scripts/dev.sh.
out=${OUT:-build/maestro}
foods=${FOODS_PATH:-$(dirname "$(git rev-parse --path-format=absolute --git-common-dir)")/server/build/foods.db}
export JAVA_HOME="${JAVA_HOME:-/opt/homebrew/opt/openjdk@17/libexec/openjdk.jdk/Contents/Home}"
export PYTHONDONTWRITEBYTECODE=1 MAESTRO_CLI_NO_ANALYTICS=1 MAESTRO_CLI_ANALYSIS_NOTIFICATION_DISABLED=true
[ -f "$foods" ] || { echo "Food database missing: $foods (see server/README.md)"; exit 1; }
rm -rf "$out"
mkdir -p "$out"

# A simulator of our own, in French: no other one is touched.
device=$(xcrun simctl list devices available -j | /usr/bin/python3 -c "
import json, sys
print(next((d['udid'] for l in json.load(sys.stdin)['devices'].values() for d in l if d['name'] == '$device_name'), ''))")
if [ -z "$device" ]; then
    device=$(xcrun simctl create "$device_name" "iPhone 17 Pro")
    xcrun simctl bootstatus "$device" -b >/dev/null
    xcrun simctl spawn "$device" defaults write -g AppleLanguages -array fr-FR
    xcrun simctl spawn "$device" defaults write -g AppleLocale fr_FR
    xcrun simctl shutdown "$device"
fi

server_pid=
vigie_pid=
finish() {
    [ -z "$server_pid" ] || kill "$server_pid" 2>/dev/null || true
    [ -z "$vigie_pid" ] || kill "$vigie_pid" 2>/dev/null || true
    [ -n "${KEEP:-}" ] || xcrun simctl shutdown "$device" 2>/dev/null || true
}
trap finish EXIT
trap 'exit 1' INT TERM

# The local server, without any AI key: nothing leaves this Mac.
export DATABASE_PATH="$PWD/$out/server.db" FOODS_PATH="$foods" BACKUPS_DIR="$PWD/$out/backups" RAW_DIR="$PWD/$out/raw"
unset OPENROUTER_API_KEY || true
(
    cd server
    python="uv run --no-project --python 3.12 --with-requirements requirements.txt"
    echo "$password" | $python python -m app.admin create-user --email test@example.com
    exec $python uvicorn app.main:create_app --factory --no-access-log --host 127.0.0.1 --port $port
) >"$out/server.log" 2>&1 &
server_pid=$!
# Made-up day scores, as Vigie would compute them.
/usr/bin/python3 maestro/vigie_stub.py "$vigie_port" >"$out/vigie.log" 2>&1 &
vigie_pid=$!

xcrun simctl bootstatus "$device" -b >/dev/null
if [ -z "${NO_BUILD:-}" ]; then
    xcodegen -q
    lockf -k -t 600 /tmp/noop-xcodebuild.lock xcodebuild -project Noop.xcodeproj -scheme Noop \
        -configuration Debug -destination "platform=iOS Simulator,id=$device" \
        -derivedDataPath build/SimDerivedData CODE_SIGNING_ALLOWED=YES CODE_SIGN_IDENTITY=- \
        build >"$out/build.log" 2>&1 || { grep -E "error:" "$out/build.log"; exit 1; }
fi
# From scratch: a language chosen by hand in this simulator would stay.
xcrun simctl uninstall "$device" "$app_id" 2>/dev/null || true
xcrun simctl install "$device" build/SimDerivedData/Build/Products/Debug-iphonesimulator/Noop.app
xcrun simctl status_bar "$device" override --time 09:41 --batteryState charged --batteryLevel 100
/usr/bin/python3 maestro/seed_server.py "http://localhost:$port" "$password"

failed=
for flow in maestro/flows/*.yaml; do
    name=$(basename "$flow" .yaml)
    if [ $# -gt 0 ]; then
        wanted=
        for word in "$@"; do case "$name" in *"$word"*) wanted=1 ;; esac; done
        [ -n "$wanted" ] || continue
    fi
    # Every flow starts from the same data, signed out.
    xcrun simctl terminate "$device" "$app_id" 2>/dev/null || true
    xcrun simctl keychain "$device" reset
    # The settings too: the daily copy of the app's files would otherwise skip the later flows.
    container=$(xcrun simctl get_app_container "$device" "$app_id" data)
    # By its path: the app's settings are in its own container, not in the simulator's.
    xcrun simctl spawn "$device" defaults delete "$container/Library/Preferences/$app_id" 2>/dev/null || true
    data="$container/Library/Application Support/Noop"
    rm -rf "$data"
    /usr/bin/python3 maestro/seed.py "$data" "http://localhost:$port"
    # A day the iPhone computes itself, from made-up strap heart rate.
    case "$name" in *hors-ligne*) /usr/bin/python3 maestro/seed_strap.py "$data" ;; esac
    if ! maestro --device "$device" test -e PASSWORD="$password" -e VIGIE_URL="http://127.0.0.1:$vigie_port" --test-output-dir "$out/$name" "$flow" \
        >"$out/$name.log" 2>&1; then
        echo "FAILED  $name: $(grep -m1 -E 'FAILED|rror' "$out/$name.log")"
        failed="$failed $name"
    elif ! uv run -q --no-project --with pillow python maestro/compare.py "$out/$name" "$name" ${UPDATE:+--update}; then
        echo "FAILED  $name: a card no longer looks the same"
        failed="$failed $name"
    elif [ "$name" = 10-donnees-brutes ] && ! /usr/bin/env python3 maestro/check_raw.py "$out/raw"; then
        echo "FAILED  $name: the server did not get the same data"
        failed="$failed $name"
    else
        echo "ok      $name"
    fi
done
[ -z "$failed" ] || { echo "See $out"; exit 1; }
