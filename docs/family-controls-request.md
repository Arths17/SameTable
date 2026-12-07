# Family Controls distribution request — prepared, not submitted

Status: physical-device blocking tests and distribution approvals **pending**. This gate applies to Screen Time release readiness, not independent product work.

Apple requires the Developer Account Holder to request distribution access for the app and applicable Screen Time extensions, then configure approved capabilities/signing. Source checked 6 December 2026: [Apple entitlement instructions](https://developer.apple.com/documentation/familycontrols/requesting-the-family-controls-entitlement), [Xcode configuration](https://developer.apple.com/documentation/xcode/configuring-family-controls). Follow the current Capability Requests flow in Certificates, Identifiers & Profiles; if Apple's form changes, use those official instructions.

## Exact existing identifiers (do not rename)
| Target | Bundle ID |
|---|---|
| BestieLock (SameTable) | com.atharvranjan.offlimits |
| OfflimitsMonitor | com.atharvranjan.offlimits.monitor |
| OfflimitsShield | com.atharvranjan.offlimits.shieldaction |
| OfflimitsShieldAction | com.atharvranjan.offlimits.OfflimitsShieldAction |

App Group: `group.com.atharvranjan.offlimits`. Entitlement: `com.apple.developer.family-controls`. The unusual extension identifiers predate SameTable 2.0 and are preserved. Verify every actual App ID's distribution capability and regenerated provisioning profile; files in this repo are not approval evidence.

## Suggested product explanation
SameTable helps people accomplish real-life goals independently and with invited friends. Screen Time is an optional personal distraction-reduction feature using individual authorization. The device owner chooses apps/categories/websites locally and explicitly starts a timed restriction on their own iPhone. They can end it immediately from SameTable or the shield. Scheduling failure removes shields. App selections/tokens are never uploaded. Friends cannot start, extend, stop or approve restrictions on another device; shared commitments and nudges are messages/progress only. No remote locking, MDM, push relay or stranger matching.

## Owner checklist
- Supply the existing Apple Team ID/account-holder details privately to Apple; never commit credentials or signing material.
- Request/check distribution access for the app and each applicable extension through Apple's current flow.
- Record request date/status per identifier and update signing after approval.
- Run docs/real-device-tests.md on a properly signed physical iPhone, including termination, offline expiry, revocation, emergency release and stale callbacks.
- Verify the archive's actual entitlements before TestFlight/App Review. Approval does not prove blocking works; a successful simulator/unsigned build proves neither.

No request, paid enrollment, submission, archive upload or publication has been performed by the agent.

## Widget addition
`com.atharvranjan.offlimits.widgets` is the separate WidgetKit/Live Activity extension. It uses the existing App Group and contains no Family Controls entitlement or remote restriction capability. Sign its App Group access for device tests; it does not replace the app/Monitor/Shield/ShieldAction distribution requests listed above. All physical-device checks remain pending.
