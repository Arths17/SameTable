# SameTable: standing rules

Project: iOS app for small friend study groups. Xcode project, target and bundle ID are still named BestieLock / com.atharvranjan.offlimits. Firebase Spark only ($0, no Cloud Functions). Local commits only, never push. Ask before deploying rules or anything that costs money. Never put keys or passwords in the app, Git or chat.

## Privacy and platform rules
- No third-party script, SDK or tracker loads before consent. Today there are none beyond Firebase Auth and Firestore.
- No session replay or screen recording, ever.
- Fonts are bundled with the app (Caveat, SIL OFL). No remote font loading.
- No marketing email or texts without a stored consent record.
- When a subscribe button is added, show the renewal terms beside it.
- Describe features. Never clone another app's characters, art or layouts. Everything is original.
- Self-lock only: nobody can lock, unlock or approve anything on another person's phone, and there is no remote-lock code path.
- We are a general-audience app for ages 13 and over. The age screen stores nothing about under-13s.
- Don't claim legal compliance. Flag anything that needs a lawyer in docs/compliance.md.

## Working rules
- Be cheap with tokens: grep, don't re-read; quiet builds and tests; short status at milestones.
- Never skip correctness, rules tests or security checks to save tokens.
