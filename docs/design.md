# Offlimits design

## The one idea: a padlock hasp on a hall pass
Friends locking each other out is a physical, slightly mischievous act: someone snaps a latch shut on your thing. So the whole app is built around one object, **the latch**: a heavy horizontal bolt that slides across a slot. Open = bolt retracted, shown in ink on paper. Locked = bolt thrown, shown in signal orange. Everything else is quiet paper and ink, so the latch is the only loud thing.

Not parental controls: no shields, no dashboards, no graphs of "screen time". Friends are people with names, not "devices".

## Palette (5 colors + their dark variants)
| Role | Light | Dark |
|---|---|---|
| Paper (background) | `#F3EEE4` | `#14120E` |
| Ink (text, bolt open) | `#17140F` | `#F1EBDD` |
| Latch orange (locked, primary action) | `#E8431A` | `#FF6A3D` |
| Moss (free / accepted) | `#2E6B4E` | `#6FBF98` |
| Slate (secondary text, rules) | `#6B6558` | `#A39C8B` |
Contrast: Ink on Paper and white on Latch orange both exceed 4.5:1 in light mode (checked when the colors were picked; re-check with Accessibility Inspector). Latch orange as *text* on paper is only used at 20pt+ bold.
No gradients. No glass. No shadows except one hard offset shadow on the bolt.

## Type scale
Use the system fonts so Dynamic Type works with `Font.TextStyle` everywhere.
- **Display**: New York serif (`.design(.serif)`), `.largeTitle` bold. Only for the time left and the name of whoever blocked you.
- **Title**: SF, `.title2` semibold.
- **Body**: SF, `.body`.
- **Label**: SF, `.footnote`, uppercase tracking, Slate. For small section labels only.
- **Time**: SF monospaced digits, so counting down doesn't wobble.
No custom font files. Sizes scale with Dynamic Type; layouts reflow to a vertical stack at accessibility sizes.

## Layout rules
- Lists, not card grids. Friends are rows separated by hairlines, left-aligned. Rows show the name, one status line ("locked by you, 22 min left") and a trailing latch glyph.
- Left-aligned text. Centered text only on the full-screen block moment.
- Standard iOS: `TabView` (Friends, Groups, History, Settings), `NavigationStack`, sheets for sending a block, system `Toggle`, `Picker`, confirmation dialogs for destructive things. Swipe actions on friend rows (mute, remove).
- Icons: SF Symbols, one weight. No emoji as icons. No sparkles.
- The latch is drawn with SwiftUI shapes (a rounded slot and a rounded bolt), no images.

## Signature moment
**Sending:** pick friend, pick time, then press and hold the bolt button for 0.6s (stops accidental sends). The bolt slides across the slot with a heavy ease, the phone does one firm haptic (`.rigid`), the friend's row flips to orange. Reduce Motion: no slide; the bolt state swaps with a fade and the haptic stays.
**Receiving:** the blocked-app shield and the in-app "You're locked" screen show the sender's name in serif Display, the time left in monospaced digits, the optional message in quotes, and an "I really need this" emergency button in small text at the bottom. Entering the screen runs the same bolt animation once.

## Voice (copy)
Short, specific, text-message style. Examples:
- "Maya locked Instagram. 22 min left."
- "Send a lock" / "Lock it" / "Unlock"
- "Maya hasn't said you can lock them." / "You decide that after."
- "Ask Maya to unlock" / "Asked. Waiting on Maya."
- "That's your 2 for today."
Avoid: "unlock your potential", "stay focused", "journey", exclamation strings.

## Accessibility
- Dynamic Type through text styles; no fixed heights on text containers.
- Every row is one VoiceOver element with a combined label ("Maya. You locked her. 22 minutes left."). Latch graphic is hidden from VoiceOver; state is spoken in text.
- Countdown announces on minute changes, not every second (`accessibilityValue` updated per minute).
- Dark mode via the palette table, using Asset-free `Color(light:dark:)` helper.
- Reduce Motion respected for the bolt slide, screen transitions and any pulsing.
- Minimum 44pt hit targets. Color is never the only signal (locked rows also say "locked").
- Press-and-hold has an accessibility action "Send lock" so VoiceOver / Switch Control users don't have to hold.

## Screens
1. Welcome / sign in
2. Pick username
3. Friends (list, requests on top, add-by-code)
4. Friend detail (lock them if they said yes, let them lock you, mute/remove/report)
5. Send a lock (sheet)
6. "Let them lock me" (choose apps, say yes once)
6b. Groups: members, and who in the group may lock me
7. Locked screen (what you see when blocked)
8. Unlock asks from people I locked ("Maya wants out")
9. History
10. Settings (my blockable apps, blocking on/off, report, delete account, contact)
