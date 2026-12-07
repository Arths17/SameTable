#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
output="$(mktemp -d)"
trap 'rm -rf "$output"' EXIT
xcrun swiftc -parse-as-library BestieLock/Domain/NookProgress.swift BestieLock/Domain/NookPostcard.swift BestieLock/Shared/FocusSurfaceState.swift BestieLock/Domain/AppRoute.swift tests/NativeSurfaceTests.swift -o "$output/native-tests"
"$output/native-tests"
