# UI flows

Twelve flows that [Maestro](https://maestro.dev) plays in the iOS simulator, before a release.

```bash
brew install openjdk@17 mobile-dev-inc/tap/maestro uv xcodegen
maestro/run.sh
```

| Flow | What it checks |
| :--- | :--- |
| 1-pages | The four pages, the menu of the + and its coach on each one, the side menu and the settings |
| 2-accueil | A long press resizes, moves and removes a card; everything removed, shown, reset; kept after a restart |
| 3-jours | The day chosen on one page is the day of the others; back to today in one tap |
| 4-sommeil | The night, 3 months, back to 7 days |
| 5-seances | Adding, changing and deleting a session |
| 6-repas | Signing in, searching a food, adding it and deleting it; the + of a meal adds into that meal |
| 7-grand-texte | Dark with the largest text |
| 8-anglais | The app in English |
| 9-check-in | The check-in at waking up, after a session added from the +, in the evening, on earlier days; a step goal kept |
| 10-donnees-brutes | Made-up packets left open by a stopped app are found again, sent, and read back from the server byte for byte |
| 11-calcul-serveur | The day scores come from Vigie (`vigie_stub.py`): « Calculé à … » under the rings, without any strap data on the iPhone |
| 12-calcul-serveur-hors-ligne | Vigie unreachable, strap data on the iPhone (`seed_strap.py`): its own figures, « Calcul hors ligne » in orange |

`-NoopTime 17:04` starts a Debug build at that time, for the check-in only.
`-NoopVigieURL http://localhost:8866` points a Debug build at another Vigie; release builds take `VIGIE_URL` at build time.


- `run.sh` creates its own simulator, "Noop Tests", and its own local server. Every flow starts from the same made-up
  data (`seed.py`). Never put real data here: this repository is public.
- `compare.py` compares cards without a date with `references/`. After a wanted change: `UPDATE=1 maestro/run.sh sommeil texte`,
  then look at the images before committing them.
- Reports and captures go to `build/maestro`.
- Not covered: camera, dictation, strap, Apple Health and the answers of the coach. Those are tried on the iPhone.

## On GitHub

Not confirmed yet: 8 flows of 12 passed in the first run, the others were too slow. `.github/workflows/maestro.yml` builds the app once, then plays the
flows in four jobs on GitHub's Macs, on a push to `ci/**`, `refonte/**` or `feat/**`.

- A new flow also goes in `shards.txt`, otherwise the workflow fails: `python3 maestro/shards.py` checks it.
- The food database is a tiny made-up one (`make_foods.py`): the real one is never published.
- `github_wait.py` makes the flows wait for the tab bar after each launch, in the job only. The checks stay the same.
- `github_simulator.sh` stops the push service of the simulator, which loops there, and keeps a started simulator for
  the next runs. What used the processor is at the end of each job.
- After a failure, the logs and images are in the artifacts of the run for three days. Never draw the references again
  only to turn a run green: look at the images first.
