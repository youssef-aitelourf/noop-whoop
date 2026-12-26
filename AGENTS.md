# AGENTS.md: Noop, the published app and its server

This repository holds two things:

- **The server** (`server/`), still actively developed: accounts, foods, meals, coach, backups.
- **The published iPhone app** (`Noop/`, `Packages/NoopCore/`), version 0.1.x in SideStore. It stays in service until the
  new app replaces it, and only gets urgent fixes.

**The new app is in the private repository `noop-base`**, a fork of NOOP 12. Clone it next to this one. Its
`docs-noop/` folder holds the state of the project, the full plan and Youssef's instructions. Read
`../noop-base/docs-noop/LISEZ-MOI.md` before any work. The nutrition and coach code here is the source for steps 2 and 3.

## How to work

1. Say what you will touch before changing anything. New screens need sketches, a plan and Youssef's agreement.
2. One new branch per piece of work, from `main`: `feat/<short-name>` or `fix/<short-name>`. Never commit to `main`.
3. Write the tests with the code. After a fix, replay only what was fixed.
4. Open a PR against `main` and wait for the CI to be green.
5. **Ask before merging, deploying the server or changing Caddy.** A merge publishes the app in SideStore by itself.
   Once Youssef agrees to a release, finish it: merge, deploy the matching server, check both.

Talk to Youssef in simple French, with "tu". Say plainly what was not tested. Code and commits are in English.
Two agents never edit the same file.

## This repository is public

- No secret, password, server address, e-mail, health data, personal capture or food database. Use `noop.example.com`.
- Add files one by one. No `git add -A`, no force push, no history rewriting.
- Never delete `server/build/`: it holds the food database and its sources, which are not in Git.
- App keys go in the Keychain through Settings, never in the code, `UserDefaults` or the IPA. Mac keys go in `.env`.
- Never log strap frames, serial numbers, tokens or keys.

## Map

| Path | Role |
| --- | --- |
| `server/app/` | FastAPI and SQLite. Routes in `routers/`, database and migrations in `store.py` |
| `server/scripts/` | `dev.sh` (local server), `deploy.sh` (VPS), `build_foods.py`, `restore_check.py` |
| `Packages/NoopCore/` | Swift 6 logic: nutrition, energy, coach, strap decoding, scores. Tested on the Mac |
| `Noop/` | SwiftUI app, iOS 17. State in `AppState.swift`, tokens and shared components in `Theme/` |
| `Noop/BLE/` | The only Bluetooth central. Read `docs/whoop-link-test.md` before touching it |
| `maestro/` | UI flows with made-up data |
| `scripts/` | IPA, SideStore source, Apple Health activation |
| `docs/superpowers/specs/` | Design notes of each lot |

## Commands

```bash
(cd server && uv run --no-project --python 3.12 --with-requirements requirements-dev.txt pytest -q)
(cd server && ./scripts/dev.sh)
swift test --package-path Packages/NoopCore
./scripts/build-ipa.sh
maestro/run.sh
```

- The server runs on Linux or Mac. The app needs a Mac with Xcode 26.
- `build-ipa.sh` deletes the root `build/` folder first.
- One Xcode build at a time, never during Maestro. Turn the simulator off after the tests. Long output goes to `logs/`.
- Deploy, with agreement: `cd server && NOOP_HOST=<ssh alias> ./scripts/deploy.sh`. It backs up first and rolls back if
  the new server does not answer. Details, backups and restoring: `server/README.md`.

## Rules

**Server**
- Every request checks who owns the data. A test proves that one account cannot read another's.
- Migrations only add. Existing accounts and their data are always kept, and a test proves it.
- Public routes are rate limited. Passwords, tokens and codes are stored as hashes only.
- Deploy a server that still works with the published app.

**Data**
- Never invent a value: missing data is shown as missing. Food values come from Ciqual or Open Food Facts, never from the model.
- Calories burned are computed by the app. Apple Health calories are never used.
- The coach proposes, Youssef accepts, edits or refuses.
- New fields in `PersistedNoopState` are optional: a missing required one resets the whole saved state.
- If the coach receives a new field, change `docs/coach-variables-spec.md` and `CoachTelemetryBuilder` together.

**App**
- French and English. Figures use `.monospacedDigit()`. Light, dark, high contrast and the largest text are all checked.
- Keep the bundle id `com.youssefaitelourf.noop` and the scheme `noop://`: SideStore updates and Apple Health depend on them.
- Strap: acknowledge a history batch only after it is saved. The link has never run on a real strap.
- CI uses Xcode 26.6: a local variable must not be named like a method called in its own initial value.

## Releases

`build-ipa.yml` runs the server tests, the Swift tests and the IPA on each PR. On `main` it also publishes `Noop.ipa` and
`source.json` to the `latest` release, which SideStore reads. That is why this repository must stay public.
Apple Health with SideStore: `docs/healthkit-sidestore.md`.
