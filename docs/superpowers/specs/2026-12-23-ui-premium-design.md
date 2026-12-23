# Noop: premium iOS look

> Colors, outlines and screen layouts are replaced by `2026-12-23-encoche-donnees-reelles-design.md`.

Approved by Youssef on 2026-12-23. Replaces the colors and the outlined cards of `2026-12-22-refonte-design.md`.
Navigation, features, wording and data do not change.

## Why

The app looks basic: outlines do the work of surfaces, nothing answers a touch, everything has the same weight,
buttons and radii vary from screen to screen, and there is no light mode.

## Tokens

All in `Noop/Theme/`. Views never write a hex value, a raw radius or a spacing outside the scale.

| Token | Light | Dark |
|---|---|---|
| background | F2F2F7 | 000000 |
| card | FFFFFF | 1C1C1E |
| cardElevated (field, inner element) | F2F2F7 | 2C2C2E |
| separator | black 5 % | white 10 % |
| track (empty part of a bar) | black 8 % | white 12 % |
| textPrimary | 0B1220 | F5F7FA |
| textSecondary | 565F6D | A3ABB8 |
| textMuted | 656D7A | 8E96A3 |
| accent, recoveryGreen | 0E7A4B | 45D18C |
| onAccent (text on accent) | FFFFFF | 0B1220 |
| strainCyan (strain, protein) | 0A66C2 | 55ADFF |
| sleepLavender (sleep, fat) | 6A4FD0 | A897FF |
| recoveryYellow (warning, carbs) | 8F5A00 | F5B700 |
| recoveryRed (alert) | C81E3A | FF6B7C |

- The app follows the iPhone's light or dark setting. The camera screens stay dark.
- `accent` is the only color of actions. The other colors only carry data or a state.
- Spacing: 4, 8, 12, 16, 24, 32. Card padding 16 (20 for a hero card), screen margin 20, gap between cards 16.
- Radius, continuous: card 24, inner element 16, small element 12, buttons and pills capsule.
- Text: system font, Dynamic Type everywhere. Hero figure 48 semibold tight (scaled), page title largeTitle bold tight,
  section title3 semibold, row body, detail subheadline, note footnote. Nothing smaller than footnote.
  Every changing figure has monospaced digits. No other font family.

## Components

- **Card:** surface contrast only, no outline, no shadow in dark, at most a very soft one in light.
- **Buttons:** one `ButtonStyle` family: primary (accent capsule, 50 pt high), secondary (soft fill), destructive, icon (circle, 44 pt).
  Pressed: scale 0.97, 150 ms. The same press effect applies to tappable cards. Disabled stays readable.
- **Row:** 44 pt at least, hairline between rows of a same card, never around them.
- **Field:** cardElevated fill, no outline, accent ring when focused.
- **Loading:** skeleton with the shape of the content (`redacted` + soft pulse). A spinner only inside a busy button.
- **Empty state:** SF Symbol, one sentence, one action when there is one.
- **Bars:** glass on iOS 26 and later (system bars, `glassEffect` for our floating ones), `.ultraThinMaterial` before.
  The tabs are at the top, on one line with the settings (`MainTopBar`), in place of the large titles.
- **Motion:** spring `snappy`; figures use `.contentTransition(.numericText())`. Reduce Motion: no scale, no pulse, no movement.
- **Haptics:** `sensoryFeedback` for a completed action (success), a changed selection, a refused action. Never on plain navigation.

## Screens

1. **Navigation, Vitals:** tabs and settings button in one bar at the top; day switcher; three scores in one hero card,
   figures larger than labels, rounded bar; data tiles without outline, icon in the data color, system font.
2. **Nutrition:** calories as the hero figure with the remaining amount, the bar and the three macros in one card;
   the four meals as rows of one card with their "+"; the sentence field in a glass bar at the bottom.
3. **Food search, food sheet, proposal, product form:** same card, field and button; main action in a bottom bar.
4. **Coach:** one menu instead of four icons; a short summary instead of the row of chips; quieter bubbles; glass composer.
5. **Detail pages, log pages, settings, setup, journal, strap.**

## Must keep

French and English, VoiceOver labels, the largest text sizes, 44 pt targets, all behaviors fixed in PR 9
(product form above the keyboard, full-height proposal at the largest sizes, Return sends).
No change in `Noop/BLE`, `Whoop4Protocol`, the server or `NoopCore` logic. iOS 17 stays supported.
