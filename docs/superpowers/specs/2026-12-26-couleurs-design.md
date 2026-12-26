# Noop en couleur

Status: Nutrition style (lot 1) chosen by Youssef on 2026-12-26 from sketches. Four pages, coach panel and side menu (lot 2) approved the same day. Lots 2 to 5 (four pages, food macros, colored cards, Sleep page) were approved from their captures the same day, with a coach logo and a fully composable Home added at his request. Lots 6 to 8 wait.
Replaces the gray outlined tiles of `2026-12-23-encoche-donnees-reelles-design.md`.

## Goal

Tinted cards that say at a glance what they are about, visible macros, one clear way to add food, and a Sleep page.
Non-goals: no change to scores, stored data, BLE or the server. Actions stay ink.

## Approaches

- Nutrition entry: field plus button, **single + button (chosen)**, + in the tab bar (needs a custom bar).
- Meals: colored icons on white, **tinted cards (chosen)**.

## Tokens (light ink, light tint, dark ink, dark tint)

| Family | Ink | Tint | Dark ink | Dark tint |
|---|---|---|---|---|
| Breakfast | A8480F | FCEFE6 | FFA36B | 2A1A10 |
| Lunch | 2C6E43 | E9F4EC | 7FD09A | 11241A |
| Dinner | 3A4FAE | F0F2FD | 9DB0FF | 161B33 |
| Snacks | 87418F | F9F0FA | E0A3E8 | 28172B |
| Activity | 2558D8 | E9F0FE | 5C98FF | 101C33 |
| Recovery high | 0A7F48 | E8F6EF | 3ECF8E | 0D2419 |
| Recovery medium | 8A5A00 | FBF1DC | FFC233 | 2A2008 |
| Recovery low | C4281C | FDECEA | FF7A6E | 301513 |
| Sleep | 5A35C0 | F0ECFB | C3B2FF | 1E1833 |
| Body | 7A5638 | F6EFE8 | D9B797 | 261D15 |

Text on its tint is at least 4.5:1. High contrast needs its own values at 7:1, plus the outline.
A card without data is neutral. Color never carries meaning alone: icon and text say it too.

## Milestones (lots), one fresh branch from `origin/main` each

1. `feat/couleurs-nutrition`: tokens and a tinted card modifier; `MealSection` as a card (icon, kcal, three macro boxes), second line of `MealEntryRow` with quantity and P/G/L; empty meal on one short card; + button at the bottom (left when `leftHanded`), sheet with Chercher, Scanner, Décrire; the scanner opens directly and then follows the same path as from the search; Décrire reuses `SentenceBar` logic and `SentenceProposalView`. The meal comes from the hour and can be changed; the day is the one shown. `noopKeyboard()` gets a variant without "OK" for fields above the keyboard (Décrire, `CoachComposer`), which carry their own close button.
2. `feat/quatre-pages`: tabs Accueil, Activité, Sommeil, Nutrition. Accueil replaces Vitals; `TileEditorView` also manages coach advice, recovery, sleep, sessions, today's nutrition; saved tile choices are kept; recovery hidden without strap data. Activité: calories, steps, sessions, strain, weight. Sommeil: today's `SleepDetail` and `RecoveryDetail` at first. Coach: button at the top right of the four pages, sheet with medium and large detents, one conversation, knows the open page. Side menu from the initial at the top left of Accueil: Journal, goals, strap, Apple Health, settings last. No edge swipe (back gesture, chart paging). Pages that need a setting link to it.
3. `feat/couleurs-aliments`: `FoodRow`, food sheet, sentence proposal, skeletons.
4. `feat/couleurs-accueil`: `ScoreTiles`, `DataTiles`, `SessionsCard`, `SimplifiedHome`, `TileEditorView`. Both Accueil and Activité.
5. `feat/page-sommeil`: night, phases, recovery, need, debt, efficiency, consistency, trend with the existing periods.
6. `feat/insights`: see below.
7. `feat/couleurs-details`: `DetailPage`, `TrendSection`, energy, steps, weight, sessions, recovery.
8. `feat/couleurs-coach-reglages`: briefing measures, visual cards, proposals; icon per row in menu, settings and journal; strap and setup.

## Insights

One card per page. The iPhone decides, the AI only words figures already computed.

| Page | New fact that allows one request |
|---|---|
| Sommeil | a night not analysed yet |
| Activité | a session not analysed yet |
| Nutrition | the day from 20:00, or the day before |
| Accueil | the first opening of the morning; Monday, the past week |

- Asked when the page opens, never in the background; stored per account, page and fact; asked again only if the data changed or on a tap.
- Coach source already chosen; without one, a summary computed by `NoopCore`. Too little data: no card.
- Night: input is this night, usual values, sessions, strain, what dinner held (meals have no time). Output: what stands out, a possible cause, one thing to try. No diagnosis, no invented figure.
- Erased with the coach history of the account.

## Checks for each lot

`swift test`, Debug build, simulator in light, dark, high contrast and largest text; left-handed for lot 1. On Youssef's iPhone: barcode camera and dictation.
