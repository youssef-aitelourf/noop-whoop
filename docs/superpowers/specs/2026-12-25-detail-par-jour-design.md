# Tappable days, sessions chart, coach at the bottom, number styles

Approved by Youssef on 2026-12-25. App and NoopCore only: no server, BLE, saved-state format or Nutrition page change.

## Why

- Touching a day of the "Calories dépensées" chart shows nothing about that day.
- The sessions page has no chart, unlike the calories page.
- The coach opens at the top, on the advice, instead of on the latest messages, and old days pile up.
- The figures of the cards look heavy, and their digits are spaced unevenly.

## 1. Number styles

`FigureStyle: String, CaseIterable, Identifiable` (`wide`, `regular`, `light`), kept by `AccessibilityOptions` under the
key `figureStyle`. Default `regular`, also for an unknown stored value.

| Style | French name | Weight | Width | Tracking (share of the point size) | Card title and unit weight |
|---|---|---|---|---|---|
| wide | Large | bold | expanded | 0 | semibold |
| regular | Normale | semibold | standard | -0.01 | medium |
| light | Fine | regular | standard | -0.02 | regular |

- `HeroFigure` and `TileName` follow the style, everywhere they are used.
- `HeroFigure` drops `.monospacedDigit()`: fixed-width digits leave holes around the "1", and these figures stand alone,
  leading-aligned, so nothing shifts next to them. Every other changing number keeps it.
- The tracking scales with the text size: it is computed from the scaled point size.
- iOS Bold Text must still win over the light style.
- "Affichage et accessibilité" gets a section "Chiffres" under "Apparence": three choices, each showing a sample figure
  ("2 781", formatted for the app language) in its own style with its name. One column at accessibility sizes.
  The preview card at the top follows the choice at once.

## 2. Calories: the detail of the touched day

- `TrendChart` and `TrendSection` take an optional `selection: Binding<String>?`. Nil keeps today's behaviour exactly:
  every other page and the coach's charts do not change.
- With a selection, the whole column of each day (empty days too, at least 44 pt high) is touchable in the 7-day bars,
  and the 14 and 30 day chart writes the selection. The filled bar and the bold label are the selected day's.
- `EnergyView` holds the selected day in `@State`, starting on the day it was opened for. The chart still ends on that
  opening day. Date, figure, sentence, breakdown, missing data and sessions all follow the selected day.
  "Ajouter une séance" adds to the selected day.
- Choosing a shorter period that no longer holds the selected day selects the last day again.
- The selection does not change the day of Vitals.
- VoiceOver: the chart is adjustable, one day per swipe, and says the day and its value. The audio chart stays.
- "Écouter" speaks of the selected day.

## 3. Average without the unfinished day

Calories burned today only cover the day so far, which pulls the average down. For that series, today is left out of the
average, of its caption and line, and of the minimum, maximum and average that "Écouter" says. The bar of today still
shows. The caption says so: "Moyenne des jours terminés : …". The rule is a tested function of NoopCore, next to
`PeriodStats`. When today is the only day with a value, no average shows.

## 4. Sessions page

- On top of the page: `PeriodPicker`, the same bars (active minutes per day, format of `SessionTime.duration`, zero-based,
  strain color), then the selected day: its name, its sessions, "Ajouter une séance" for that day.
- The period ends today. The page opens on the most recent day of the last 7 days that has a session, else today.
- Bars count the same entries as the history (`SessionHistory`): a workout recorded twice counts once. The points come
  from a tested NoopCore function. A day without a session is a rest day, not a missing measure: its value is nil, its
  column stays touchable, and the day then says "Aucune séance ce jour-là." The caption is the period's total
  ("3 séances · 2h 10min · 840 kcal"), not an average.
- A period without any session keeps its touchable days rather than an empty state.
- Touching a typed session edits it, its bin deletes it after asking. A WHOOP workout opens its read-only page, as now.
- The week-by-week history stays below, unchanged. The bottom bar button goes: the day's button replaces it.
- After adding, moving or deleting a session, the chart and the day follow by themselves.
- The Vitals card already opens this page; it does not change.

## 5. Coach

- Opening the page (tab or launch) lands on the end of the conversation when there is a message of the last 24 hours.
  Without one, it shows the advice from the top.
- Only the messages of the last 24 hours show. The limit is taken when the page appears and when the app comes back to
  the foreground, never while reading. A question and its answer are not separated: an answer whose question is hidden
  is hidden with it only if it is itself older than the limit; otherwise both show.
- Above the advice, when older messages exist: a button "Messages plus anciens" shows the previous day that has
  messages, then the one before at each touch. Each older day has its date as a header. The page does not jump when
  older messages appear.
- Reopening the page hides the older days again.
- Nothing is erased. What is sent to the coach does not change: it still reads the whole `coachMessages`. "Historique"
  and "Effacer la conversation" do not change; after erasing, no older messages are offered.
- A new answer still opens on its first line.
- The split (visible, older days) is a tested pure function of NoopCore, with the date and time zone passed in.

## Approaches

- Tap in place (chosen) or a new page per day: in place keeps the chart in view to go from day to day.
- Coach: sliding 24 hours (asked for) or since midnight, which would cut an evening conversation.
- Older messages: a button (chosen) or loading on scroll, which makes the page jump and is hard for VoiceOver.
- Font: a setting with three styles (asked for) rather than one choice.

## Left to the builder

File layout, names, and how the scroll position is kept.
