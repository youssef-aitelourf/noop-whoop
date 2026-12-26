# Round button in the bar, square cards, natural check-in

Status: plan approved by Youssef on 2026-12-26. Three lots, one version. Replaces lot C of `2026-12-26-retours-jalon-6-design.md`.

## What he asked

- Colors in the check-in, and a check-in that is natural, not scheduled.
- Square cards that are really square.
- The top of the app must not be transparent.
- One round + in the middle of the bar, set in an arc, on every page. Its menu also adds an activity and opens the coach. Perfectly symmetrical.

## Bar

- `NoopTabBar` is our own bar: two tabs, the button, two tabs. `NotchedBar` draws the left half and mirrors it, so both halves cannot differ. The + is drawn, not a symbol, whose own margins are uneven.
- Check of symmetry: capture, crop the button and the notch, compare with the mirror image. Zero pixel of difference on iPhone 17 Pro Max, under 0.1 % on iPhone SE (edge smoothing at 2x).
- The coach button at the top of the pages is gone: the coach is in the menu.
- Navigation bars have the solid color of the page.
- Hidden while typing.
- `BarRoom` keeps the room under the pages, on the UIKit controller of the tab: `safeAreaInset` around a `NavigationStack` does not reach its pages, and their last lines stayed behind the button.

## Square cards

Small cards are as high as they are wide, and grow only from the largest text sizes, where nothing may be cut.

## Check-in

- A moment comes from what is recorded: waking up, a meal, a session, the step goal, the evening near the usual bedtime. `DayTraces` in `NoopCore` finds them; nothing is asked and nothing is scheduled.
- Each moment has its color. Chips go back to the earlier ones.
- The iPhone computes the figures. The AI writes one sentence per moment, four a day at most.
- No notification. Those of the previous versions are taken away once, ten seconds after the start: `UNUserNotificationCenter` can hold back the first screen when it is called at launch.
- The old points with a fixed hour stay readable on their days.

Later: learning the routine, and the end of sleep from the strap as the waking time.
