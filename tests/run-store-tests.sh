#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
output="$(mktemp -d)"
trap 'rm -rf "$output"' EXIT
xcrun swiftc -parse-as-library BestieLock/Domain/StoreEntitlementPolicy.swift tests/StorePolicyTests.swift -o "$output/store-tests"
"$output/store-tests"
