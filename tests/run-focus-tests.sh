#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
output="$(mktemp -d)"
trap 'rm -rf "$output"' EXIT
xcrun swiftc BestieLock/Domain/Models.swift BestieLock/Domain/TableRules.swift BestieLock/Domain/NookProgress.swift BestieLock/Domain/Cooperation.swift BestieLock/Domain/FocusState.swift BestieLock/Services/FocusJournal.swift tests/FocusStateTests.swift -o "$output/focus-tests"
"$output/focus-tests"
