# Feedback after 0.1.60, then insights

Status: approved by Youssef on 2026-12-26. Lot A is released (0.1.62). Lots B and C are built together, on his request, not released yet. Replaces the "Insights" part of `2026-12-26-couleurs-design.md`.

## What he asked

- The + of a meal acts like the + at the bottom, and saves into that meal.
- A way back to today on the pages with a day.
- Home cards in a large or a small size, with different data. Base for widgets, later.
- Insights show a summary with its figures, not a ranking.
- Dictation in the coach; a coach that starts afresh each day; older messages that go further back.
- Insights on steps and calories left at 9:30, 12:30, 17:00 and 22:00. Later, a system that learns his routine.

## Found in the code

- `CoachComposer` already has a microphone, sent to the server and Gemini, but it hides as soon as text is typed.
- No DeepSeek model on OpenRouter takes audio (checked 2026-12-26): Gemini stays.
- `CoachFeed` shows a sliding 24 hours, then one day per touch.
- `SessionsCard`, `NightCard`, `MacrosCard` and `CoachCard` cannot be resized.
- There is no step goal.

## Lots, one branch and one release each

**A. Quick fixes.** The + of a meal opens a small floating menu beside it (his choice, 2026-12-26, from a screenshot of another app): Chercher, Scanner, Décrire, one per row with a colored round icon. The meal is carried through search, scan and describe. The + at the bottom keeps its tiles. Date of `DaySwitcher` becomes a button back to today when another day is shown, without moving the page. Microphone always beside the send button. `CoachFeed` starts at local midnight; older messages load by day, then continue into the server history. Nothing is erased.

Also in lot A, asked on 2026-12-26: `NutritionSummary` gets shorter on the Nutrition page (the macros keep their stacked bars, which he prefers to three side by side; the height comes from tighter rows and margins, and from eaten and burned calories sharing one line) and stays pinned under the title while the meals scroll. Same card in both places, no change of shape. A sheet or the camera covers it like the rest of the page. From the xxLarge text size, where each macro takes several lines, it scrolls away: pinned, it would fill half the screen. The card in a coach message keeps its rows.

**B. Two sizes.** Every home card has a small and a large size with its own data: small is one figure and at most 3 days, large is 7 days and the detail. Content is built in `NoopCore`, apart from the views, so that a widget can reuse it. `resizedCards` keeps working. No widget yet: it needs an app extension and shared storage, to be tried with SideStore first.

**C. The four moments.** One card on Accueil: a sentence, then the figures (steps, kcal and protein left; at 9:30 the night; at 22:00 the summary of the day). The iPhone computes, the AI only words, once per moment, when the app is opened after it. Without AI, a sentence computed on the iPhone. Steps need a goal: added to Objectifs, else his usual steps. A local notification at each moment, which can be turned off; iOS does not let the app compute in the background at a set time, so it says the summary is ready, without figures. Each moment saves its steps and kcal: the base for learning the routine.

How C was built (2026-12-26): the Coach card of Accueil becomes the point; before 9:30, or without a figure, it keeps the advice of the day. The figures of the current moment stay live. So the AI writes no digit, and its sentence gives way to a computed one as soon as the situation it was written for changes. Moments missed in the last 7 days only get their steps, read back from the pedometer. The points are part of the backup, 180 days. The four times are 9:30, 12:30, 17:00 and 22:00, on the iPhone's clock. The large weight card keeps its 30-day line: weigh-ins are too rare for 7 days.

## Not now

Widgets, routine learning, strap. The analysis of a night and of a session stays, as a card with its figures, after lot C.

## Checks

`swift test`, server tests for lot C, the Maestro flows with one more step per change, light, dark and largest text.
