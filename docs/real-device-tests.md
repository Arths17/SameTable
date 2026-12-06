# Screen Time verification gate — not yet run

Use a physical iPhone with correct signing for app and all three extensions. Record iOS version, build, results and actual Family Controls distribution status. Simulator only verifies the mock flow.

- Authorize individual access; cancel/deny and retry. Pick an app, a category and a web domain; confirm tokens stay local and shield only selected items.
- Start solo and table focus; kill the app, background, lock the phone, go offline, reopen before and after expiry. Timer/goal/outcome recover; shields lift when expired without network.
- Test 15/25/240-minute intervals and joining a table with under 15 minutes left. Observe warning-window fallback and natural end while the app is killed. Check timezone/DST changes and manual clock changes (local timing is self-reported, not tamper-proof).
- Immediate unlock in app **and shield secondary button**. Reopen the blocked app, relaunch SameTable, wait for callbacks: restrictions must stay off. Ending early must never reapply blocking while answering the outcome.
- Deny/revoke Screen Time in Settings during focus; reopen SameTable; session continues unblocked. Reauthorize; previous release must not relock.
- Start a new session after ending an old one; delayed old callbacks must not end or change the new restriction.
- Host closes the shared table: another device's locally chosen timer/restrictions must continue until its owner stops them or local expiry.
- Force schedule-registration failure during development: shields roll back and UI reports the failure. No unattended restriction may remain.
- Check account switch/deletion while focused; previous account's goals/history never appear under the next account. Guest work stays separate.

Apple references: [minimum 15 minutes](https://developer.apple.com/documentation/deviceactivity/deviceactivitycenter/monitoringerror/intervaltooshort), [callback delivery while device is used](https://developer.apple.com/documentation/deviceactivity/deviceactivitycenter), [monitoring](https://developer.apple.com/documentation/deviceactivity/deviceactivitycenter/startmonitoring(_:during:events:)). No claim of legal compliance or App Review acceptance.

## Optional local session-end reminder (independent of Screen Time)
- Default is off. Starting focus must not request notification permission. Turn the option on in Settings explicitly; test Allow, Don't Allow and later revocation in iPhone Settings.
- With permission, start focus and background/terminate SameTable. Verify one generic reminder near the scheduled end; no private goal, table or friend appears on the Lock Screen.
- Finish early, check out, turn reminders off, sign out or delete the account: pending reminder must be removed. Unlocking apps without finishing focus should retain the session reminder.
- Relaunch before/after expiry; no duplicate or stale reminder. Change account/session while authorization or scheduling is pending; the earlier reminder must not reappear.
- Verify system Focus modes, Scheduled Summary, sound preferences and time-zone/clock changes. OS delivery can be delayed/suppressed; never promise an exact alarm. This checklist is pending and does not block independent development.
