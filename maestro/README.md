# UI flows

Nine flows that [Maestro](https://maestro.dev) plays in the iOS simulator, before a release.

```bash
brew install openjdk@17 mobile-dev-inc/tap/maestro uv xcodegen
maestro/run.sh
```

| Flow | What it checks |
| :--- | :--- |
| 1-pages | The four pages, the coach above each one, the side menu and the settings |
| 2-accueil | A long press resizes, moves and removes a card; everything removed, shown, reset; kept after a restart |
| 3-jours | The day chosen on one page is the day of the others; back to today in one tap |
| 4-sommeil | The night, 3 months, back to 7 days |
| 5-seances | Adding, changing and deleting a session |
| 6-repas | Signing in, searching a food, adding it and deleting it; the + of a meal adds into that meal |
| 7-grand-texte | Dark with the largest text |
| 8-anglais | The app in English |
| 9-points | The points of the day at 17:00 and 22:00, an earlier one, the reminders declined, a step goal kept |

`-NoopTime 17:04` starts a Debug build at that time, for the points of the day only.


- `run.sh` creates its own simulator, "Noop Tests", and its own local server. Every flow starts from the same made-up
  data (`seed.py`). Never put real data here: this repository is public.
- `compare.py` compares cards without a date with `references/`. After a wanted change: `UPDATE=1 maestro/run.sh sommeil texte`,
  then look at the images before committing them.
- Reports and captures go to `build/maestro`.
- Not covered: camera, dictation, strap, Apple Health and the answers of the coach. Those are tried on the iPhone.
