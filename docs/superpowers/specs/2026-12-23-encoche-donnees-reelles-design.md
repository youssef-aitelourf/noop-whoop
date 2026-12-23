# Noop: "L'encoche" look and real data

Chosen by Youssef on 2026-12-23 from 17 sketches: 03, 06, 08, 09, 13, 14, 15, 16. Not chosen: 01, 02, 04, 05, 07.
17 is undecided: with high contrast the Nutrition page keeps the layout of 06, without patterns.
10, 11, 12 (food search, food sheet, scanner) were not discussed: they keep their layout and take the new tokens.
Replaces the colors and the "no outline" rule of `2026-12-23-ui-premium-design.md`; its spacing, radii, Dynamic Type,
44 pt, motion and skeleton rules stay. The sketches are local images, never committed.

Must keep: French and English, VoiceOver labels, iOS 17, everything fixed in PR 9 to 11 (exact calories, coach through
the server, ended session). No change in `Noop/BLE`, `Whoop4Protocol` or `server/`.
New fields of `PersistedNoopState` and `HealthKitSyncPreferences` are optional.

## 1. Real data only ("Mes données")

- Two sources are offered: **Mes données** (`DataMode.phone`) and **Exemples** (`.synthetic`).
  Saved `.bluetooth` and `.live` modes become `.phone`. A new install still starts with Exemples.
- With Mes données, example data is never shown, never used as a fallback and never sent to the coach.
  WHOOP data is used when there is some: the strap's, else the WHOOP account's. `snapshot.mode` keeps saying which
  one it is (`.bluetooth`, `.live`), and is `.phone` when there is none.
- Apple Health fills what WHOOP does not give, day by day over 30 days: steps, distance, weight, workouts (already
  read), and now sleep (time asleep, stages when present), resting heart rate, HRV, blood oxygen, breathing rate,
  wrist temperature at night, active and resting energy. A WHOOP value always wins for its day.
- Apple Health gives HRV as SDNN, WHOOP as RMSSD: never mixed in a trend, an average or a comparison. Shown as "VFC (SDNN)".
- Recovery and strain only come from WHOOP. Noop never computes them from phone data.
  Sleep without WHOOP shows the time slept, without a score.
- Every missing value says why, in words: "Avec le bracelet" (recovery, strain), "Apple Santé n'est pas activé",
  "Rien dans Apple Santé". iOS does not say whether reading was refused: the text never claims it was.
  A missing value is never 0 and never a default (no 75.4 kg, no 97 % oxygen, no average for missing history).
- The last 30 days can be opened, with or without data. Weight shows the last entry, or nothing.
- The coach gets only what exists, with its source, and is told that the rest is unknown. The local engine does the same.
- The server backup receives WHOOP days only when there are some.

## 2. Tokens

| Token | Light | Dark | High contrast light / dark |
|---|---|---|---|
| background | FFFFFF | 000000 | same |
| card (filled) | F1F1F5 | 161619 | FFFFFF / 000000 with an outline |
| cardElevated | E4E4EB | 28282E | same as normal |
| outline (tiles, 1.5 pt) | 0A0A0C 34 % | FFFFFF 42 % | 000000 / FFFFFF, 2 pt |
| separator | 0A0A0C 13 % | FFFFFF 15 % | 000000 / FFFFFF |
| track | E4E4EB | 28282E | with a 1 pt outline |
| textPrimary, accent (actions) | 0A0A0C | FFFFFF | 000000 / FFFFFF |
| onAccent | FFFFFF | 0A0A0C | same |
| textSecondary | 55555F | B6B6C0 | 1C1C22 / FFFFFF |
| textMuted | 656570 | 94949F | 1C1C22 / FFFFFF |
| recoveryGreen | 0A7F48 | 3ECF8E | 00572F / 6BF0B5 |
| recoveryYellow | 8A5A00 | FFC233 | 6B4600 / FFD84D |
| recoveryRed | C4281C | FF7A6E | same |
| strain | 2C63EC | 5C98FF | 1F57E0 / 5C98FF |
| sleep | 5A35C0 | C3B2FF | same |
| protein, carbs, fat | C83363, 956300, 007893 | FF7A9C, F2C230, 3FB6C9 | A3123F, 6B4600, 005468 / FFA3BA, FFD84D, 7FE0EF |

- Colors only carry data. Actions are black in light mode, white in dark mode.
- High contrast follows the iPhone and can be forced in the app (trait override on the windows).
- Hero figures use the expanded width of the system font (`.fontWidth(.expanded)`), monospaced digits.
- **NotchBar:** 12 pt bar; a 3 pt vertical mark for an average, a bracket for a target range.
- **State:** always a shape and a word: ▲ haute, ◆ moyenne, ▼ basse; strain ▼ sous la cible, ◆ dans la cible,
  ▲ au-dessus; sleep ▲ suffisant (85 % or more), ◆ court (70 to 84), ▼ très court. `StateMark`.
- **MacroBadge:** P, G, L in a small rounded square (P, C, F in English).

## 3. Screens

- **Vitals (03):** outlined tiles. Recovery full width, outlined in its state color: figure, state, last 7 days as
  small bars. Strain ("sur 21", bar with the target) and sleep (time slept, bar, % of the need) side by side.
  Then the chosen data tiles, two per row; weight full width with its 30-day line. HRV and resting heart rate show
  their usual range (average ± standard deviation of the last 30 days, from 7 values up) with today's point; steps and
  other tiles a small 7-day line. "Organiser" adds, removes and moves tiles, by dragging or with buttons.
  Without a strap: recovery and strain become one quiet tile, "Récupération et strain, avec le bracelet", that opens the
  strap page; phone data moves up.
- **Very large text (16):** one column; name, figure, state and bar stacked. Nothing abbreviated.
- **Nutrition (06):** the whole day on one page. Summary card: calories left, eaten / goal, burned link, three macro
  rows (badge, name, bar, eaten / goal). Then each meal: name, calories, "+", and its foods in rows (name, quantity,
  calories). Tapping a food opens it to edit or delete; long press also deletes; undo stays. No meal page any more.
  The sentence field stays at the bottom with scan and dictation.
- **Coach (08):** at the top, one short piece of advice computed on the iPhone, a line of reasons, the measures behind
  it with their bars, then questions as rows. Missing measures are said, not drawn. Below, the conversation. The page
  opens at the top unless the last message is less than one hour old.
- **Proposal (09):** outlined card with a Before / After / Difference table. Accepter, then Modifier and Refuser.
  Modifier opens the values to correct them, then saves them as accepted. Nothing changes without a tap.
- **Recovery (13):** figure, state, sentence, period, chart. Up to 7 days: outlined bars (today filled) with the value
  above and the state shape inside, average line and its caption. Longer periods: plain bars, value of the touched day.
  "Écouter" reads the period aloud; "Voir en tableau" lists days and values. The other detail pages take the same page.
- **Weight (14):** last weight, change over the period, 30 days by default, thick smoothed line (exponential) with
  weigh-ins as circles, from 5 weigh-ins up, points only before. Rows with a "…" menu to delete. "Noter mon poids" at
  the bottom opens the entry as a sheet.
- **Display and accessibility (15):** new settings page with a live preview. Simplified home (one score at a time,
  large), high contrast, "Écouter" button, messages without a time limit, vibrations, "+" buttons on the left, and a
  link to the iPhone's settings. No pattern option while 17 is undecided.

## 4. Accessibility everywhere

Banners stay 10 s with VoiceOver, or until closed with the option; same for "Annuler". VoiceOver announces banners,
coach answers and scanned products. Charts have a descriptor (`AXChartDescriptorRepresentable`) with a summary. Where
text size is capped, the large content viewer is available. All haptics go through one modifier that the option turns off.
