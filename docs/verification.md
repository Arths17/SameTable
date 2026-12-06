# Verification — 6 December 2026

## Phase 1
- Debug iOS Simulator build, app + Monitor/Shield/ShieldAction: passed.
- Unsigned Release iPhoneOS build including extensions: passed. This verifies compilation, not signing, entitlement approval or physical blocking.
- `./tests/run-focus-tests.sh`: passed lifecycle, expiry, early-release persistence, overlap refusal, elapsed minutes, offline journal/outbox, write/corruption errors, account/guest isolation, account deletion, legacy decoding, earned progress and age screening.
- `tests/run-simulator-checks.sh APP_PATH UDID`: passed actual AppModel + MockBackend controller recovery, repeated completion and table snapshot races. Uses isolated temporary journals; no live Firebase.
- `cd firebase-tests && npm test`: **42/42 passed**. Existing rules/schema unchanged; demo-project emulator only. Fixed test runner to avoid the standalone Firebase CLI's bundled Node treating `--test` as a filename.
- Simulator Home visually inspected. Native GUI automation connection could not access Simulator; screenshots were captured with simctl. No claim of interactive VoiceOver/device verification.
- `git diff --check`: passed.

## Outstanding manual release gates
Physical iPhone checks in docs/real-device-tests.md; Family Controls distribution approval for actual bundle IDs; VoiceOver, accessibility sizes, smallest screens, device offline/revocation tests; real support contact, report-response process and legal/privacy review. No rules deployment or live data migration performed.

## Compatibility and limits
Existing server data and Firebase versions untouched. Solo records stay local, guest/account histories stay separate, no cross-device solo sync. Unowned legacy pending table seats recover without applying restrictions. Host closure no longer stops another user's locally chosen timer/blocking. Offline table answers may remain pending after revoked membership or deletion; they remain visible locally instead of being lost. Current queue retries at most five answers per pass; listeners are not added for solo focus.
