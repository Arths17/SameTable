#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
device="${1:?Usage: run-storekit-integration.sh SIMULATOR_UDID [DERIVED_DATA_PATH]}"
derived="${2:-/tmp/sametable-derived}"
log="$(mktemp -t sametable-store-tests)"
if ! xcodebuild -project BestieLock.xcodeproj -scheme SameTableLocalStore -configuration Debug -destination "platform=iOS Simulator,id=$device" -derivedDataPath "$derived" -disableAutomaticPackageResolution -parallel-testing-enabled NO CODE_SIGNING_ALLOWED=NO test > "$log" 2>&1; then
    rg 'error:|failed|TEST FAILED' "$log" | tail -15 || true
    printf 'Full log: %s\n' "$log" >&2
    exit 1
fi
if ! rg -q 'Executed [1-9][0-9]* test' "$log"; then
    printf 'No XCTest cases executed; inspect %s\n' "$log" >&2
    exit 1
fi
rg 'Executed .* test|TEST SUCCEEDED' "$log" | tail -4
