# SameTable engineering instructions

Native Swift/SwiftUI iOS app; existing Xcode project/target BestieLock and bundle IDs stay intact. Evolve the app; reuse working screens, Nib, the nook and bundled Caveat. Product: **Lock In Together** — focus, private accountability, cooperative progression. See docs/design.md and docs/roadmap.md.

- Firebase Auth + Firestore, Spark only. No Functions, paid infrastructure, SDK additions, Firebase upgrade, tracking, replay, remote fonts or spending.
- Device owner alone authorizes, starts and ends Screen Time restrictions. Always allow an immediate safety release. Never restore remote locks, push relay, stranger matching, public feeds or anonymous chat. Preserve remote-locking branch.
- Preserve age screening (13+), private groups, block/report, account deletion and rules. Never use client fields for authorization or purchase entitlement. No legal compliance claims; unresolved issues go in docs/compliance.md.
- Local solo work must function offline; persist lifecycle changes before presenting success. Partition local records by account. Never upload guest history silently. Bound listeners and retries; avoid writes while focusing alone.
- Keep warm paper/ink, green/amber/brown, native controls, Dynamic Type, VoiceOver and Reduce Motion. No emoji icons, excessive cards, glass or competitive/shaming mechanics.
- Build app and extensions, run focused lifecycle tests and Firebase emulator rules tests. Simulator blocking is a mock; only real-device tests and distribution approval can validate Screen Time shipping readiness.
- Commit and push every successfully implemented and tested milestone to https://github.com/Arths17/SameTable.git; verify the remote and each push. Routine pushes are authorized. Preserve existing history and remote-locking; never force-push, rewrite shared history or delete branches without approval. Never commit credentials, secrets, provisioning profiles, build artifacts or unrelated Xcode user state. Firebase rules/index deployments, purchases/App Store publication, spending and destructive migrations still require explicit approval.
- Read targeted files, batch related changes, keep output/docs concise. Report changed/passed/remaining/needed involvement per milestone. Use subagents only when materially helpful.
- When interacting with Cloudflare, use cf CLI unless the project has Wrangler configuration.

- Screen Time physical-device verification is a release gate for blocking only; continue independent roadmap development while it remains pending. A completed push is a milestone record, not a reason to stop.
