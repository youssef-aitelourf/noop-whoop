# Long periods, swiping between periods, sleep card

Approved by Youssef on 2026-12-25. App and NoopCore only: no server, BLE or Nutrition page change.

## Why

- Charts stop at 30 days, and only show the latest ones. He wants 3 months, 6 months and a year, and to swipe from week to week as in Apple Health.
- Apple Health is only read 30 days back, so a longer chart would be empty.
- The sleep card hides itself on a day without a night.

## 1. Two years of Apple Health

- Once, a sync reads the last 730 days: steps, distance, weight, workouts, sleep, heart, breathing, temperature. Later syncs read 30 days, as now.
- `HealthKitSyncPreferences` gains an optional field that says which kinds were read this far. A kind turned on later gets its own long read. It is only set after that read succeeded and was saved: a locked iPhone or a failure tries again at the next sync. A failure of the long read never prevents the usual 30 days.
- The merge rules do not change: what was entered in Noop is never replaced, what was deleted does not come back, the same effort counts once.
- `phoneDays` is kept 730 days instead of 90.
- The long read does not block the screen and is not run twice at once. Nothing is requested from the user again.
- What the coach is sent must not grow: a test holds that old days, sessions and weights leave its payload unchanged.

## 2. Periods

`TrendPeriod`: 7, 14 and 30 days, 3 months, 6 months, 1 year. Short labels "7 j", "14 j", "30 j", "3 m", "6 m", "1 an", spoken in full. 44 pt targets, readable at the largest text size (two rows if needed). Same picker on calories, sessions, sleep, steps, weight and every metric or tile page.

- 7, 14, 30: one bar or point per day, unchanged.
- 3 months: 13 bars of 7 days. 6 months: 26 bars of 7 days. The last bar ends on the last day of the period. 1 year: 12 calendar months, the last one being the month of the last day, even unfinished.
- A bar is the average per day with a value; for sessions, the total of active minutes. Days without a value do not count as zero. Calories of today, unfinished, stay out of the average. Weight, temperature and other tight values keep the line and points.
- A bar without any value stays empty and touchable.
- Touching a bar shows its value and its dates ("14 – 20 déc. · 2 345 kcal par jour"). Under the chart, the detail of a day gives way to the summary of the bar: value, number of days measured, total for sessions, and a button "Voir jour par jour" that opens the 7 days, or the 30 days for a month, ending on that bar's last day.
- Over weeks and months, the top of the page is the average of the period, not a single day that could contradict the chart.
- Listen, table, audio chart and caption follow the period and speak of weeks or months.

## 3. Moving in time

- Above the chart: the dates of the period between two arrows (44 pt, labelled). Swiping the chart right goes to the previous period, left to the next.
- Periods are rolling: "7 jours" ends today, and each step moves by a whole period, without overlap. A year moves by 12 months.
- It stops at today, and at the period that holds the first known value of that series.
- The swipe is horizontal only: it must not disturb vertical scrolling, the touch of a bar, or the system's back gesture from the left edge. The next period slides in; with Reduce Motion it changes without sliding.
- The scale is computed for the shown period.
- After a move, the last day (or bar) with a value of the new period is selected, else its last day.
- Changing the length keeps the selected day: in the period that ends today when it holds that day, else in one that ends on the selected day's bar.
- VoiceOver: the arrows move the period; a swipe on the chart still moves by one day or bar.
- Pages opened from Vitals for a past day start with a period ending on that day, and can go forward to today.
- Charts in the coach's messages do not change.

## 4. Calories without invented days

In charts, a day before the first day with steps or a session has no calories: the estimate would only be the resting part. Averages leave it out. The Vitals tile and the energy balance do not change.

## 5. Sleep

- The card is always on Vitals and on the simplified home, in the same place among the scores, with or without a strap. It shows the time slept (or the score, when there is one, as now) and the last 7 nights as small bars, in the style of the sessions card.
- Without a night that day: "Pas de données de sommeil". When Apple Health is off or its sleep reading is off, the page offers a button that opens that setting. When it is on, the page says that a watch, the iPhone or another app must record the sleep in Apple Health. Apple does not say whether reading was refused: never claim it was.
- The page has the same chart as the others: touch a night to see its phases, all periods, swiping. The time slept is the series; with a sleep score the page keeps the score chart as now.
- Never a zero for a missing night.

## Approaches

- Page by page swiping (chosen) or free scrolling as in Apple Health: a page always holds a whole period, the averages and the bar selection stay clear, and vertical scrolling is safer.
- Weekly and monthly bars (chosen) or one bar per day: 365 bars cannot be touched.
- Rolling periods (chosen) or calendar weeks: a calendar week is nearly empty on Monday.
- One long read (chosen) or reading on demand while swiping: the charts also work without waiting, and the coach and the account keep one source.

## Left to the builder

File layout and names. The grouping, period moves, limits, first known day and long-read decisions are pure and tested in NoopCore.
