#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
output="$(mktemp -d)"
trap 'rm -rf "$output"' EXIT
xcrun swiftc -parse-as-library BestieLock/Domain/Models.swift BestieLock/Domain/TableRules.swift BestieLock/Domain/NookProgress.swift BestieLock/Domain/Cooperation.swift BestieLock/Domain/FocusState.swift BestieLock/Services/FocusReminderService.swift BestieLock/Services/DailyCommitmentReminder.swift tests/FocusReminderTests.swift -o "$output/reminder-tests"
"$output/reminder-tests"
