#!/bin/sh
set -eu
# Pass an already-built Debug simulator .app and a booted simulator UDID.
app="${1:?Usage: run-simulator-checks.sh APP_PATH SIMULATOR_UDID}"
device="${2:?Simulator UDID required}"
xcrun simctl install "$device" "$app"
container="$(xcrun simctl get_app_container "$device" com.atharvranjan.offlimits data)"
result="$container/Library/Application Support/focus-checks.txt"
rm -f "$result"
xcrun simctl launch --terminate-running-process "$device" com.atharvranjan.offlimits -focusPreview -runFocusChecks
for attempt in 1 2 3 4 5 6 7 8 9 10; do
    if test -f "$result"; then cat "$result"; exit 0; fi
    sleep 1
done
printf '%s\n' 'Controller checks did not finish. Inspect simulator crash/log output.' >&2
exit 1
