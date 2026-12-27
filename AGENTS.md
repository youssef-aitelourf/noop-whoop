# AGENTS.md — Orchestration & Engineering Guide for Noop (iOS)

**Noop** is a native iOS 17+ SwiftUI **WHOOP 4.0** companion app and **AI Performance Coach**, built with Swift 6, XcodeGen, a local SwiftPM core package (`Packages/NoopCore`), and automated **SideStore** IPA publishing via GitHub Actions (TalkFlow deployment architecture).

It adheres 1:1 to the official **WHOOP Developer API v2** schemas so it works immediately with physiologically realistic 30-day synthetic data and transitions seamlessly to live WHOOP 4.0 OAuth2 sync on Day 1.

---

## Noop 1: do not touch

This app and its server are **Noop 1**. They record all the raw data of the strap, which exists nowhere else.

- Never delete, move or empty `/opt/noop/data`. `server/scripts/deploy.sh` needs `NOOP_CONFIRM=noop-1`, and Youssef's agreement each time.
- The new app has its own server, container, folder and database (Noop 2). It reads a copy of Noop 1 and never writes into it.
- Never change the format of `docs/raw-format.md`, and never acknowledge the strap's memory before `RawJournal.sync` returned.

---

## 1. Multi-Agent Orchestration Model Hierarchy

This repository uses a strict **Orchestrator → Implementer + Swarm** workflow via T3 Code (`delegate_task`):

| Role | Model | Provider (`providerInstanceId`) | Effort / Mode | Responsibilities |
| :--- | :--- | :--- | :--- | :--- |
| **Orchestrator (Lead)** | **Gemini 4 Neon** (`gemini-4-neon`) | `antigravity` | `thought_level: "high"` | Architecture, frozen Swift 6 models & protocols (`WhoopModels.swift`, `WhoopSports.swift`), task decomposition, file ownership boundaries, integration, `swift test`, IPA build verification & GitHub release. |
| **Primary Implementer (Core / SwiftPM / APIs)** | **Gemini 4 Carbon** (`gemini-4-carbon`) | `antigravity` | `thought_level: "high"` | `Packages/NoopCore`: WHOOP API v2 OAuth2 client, 30-day synthetic physiological simulator, analytics/baselines/impacts engine, multi-provider AI Coach service (Anthropic / OpenAI / Gemini + local engine), Keychain/persistence, and `swift test` unit tests. |
| **UI / Design System Implementer** | **Claude Sonnet 5.5** (`claude-sonnet-5-5`) | `antigravity` (Gemini subscription — **do NOT use `claudeAgent`**) | `thought_level: "high"` | Obsidian Performance SwiftUI design system (`NoopTheme.swift`), precision animated `RadialGaugeView.swift`, `@Observable` `AppState.swift`, `NoopApp.swift`, `RootTabView.swift`, and OAuth `ASWebAuthenticationSession` coordinator. |
| **Swarm Implementers (Parallel Views / Modules)** | **Composer 2.5** (`composer-2.5`) | `cursor` | `fastMode: true` | High-throughput parallel swarms for independent SwiftUI screens (`OverviewView`, `TrendsView`, `JournalView`, `CoachView`, `SettingsView`), charts, refactors, and test suites under strict disjoint file ownership. |
| **Alternative Implementer (Fallback / Fast Gemini 4)** | **Gemini 4 Hydrogen** (`gemini-4-hydrogen`) | `antigravity` | `thought_level: "high"` | Optional alternative Gemini 4 implementer for isolated Swift modules or fast iterations when Carbon or Sonnet 5.5 is unavailable. |

### Delegation & Provider Rules
1. **Provider Quota Policy**: Always route `claude-sonnet-5-5` through `providerInstanceId: "antigravity"` (Gemini subscription), NOT `claudeAgent`. Use `providerInstanceId: "cursor"` with `model: "composer-2.5"` (`fastMode: true`) for parallel swarms.
2. **Frozen Contracts First**: The Orchestrator owns and freezes `Packages/NoopCore/Sources/NoopCore/Models/WhoopModels.swift`, `WhoopSports.swift`, and `Noop/AppState.swift` signatures before fanning out parallel tracks.
3. **Disjoint File Ownership**: Parallel workers MUST NEVER edit the same files.
4. **No Nested Delegation**: Implementers do the work directly and never spawn subagents.
5. **Security (Keychain Only)**: Never commit API keys, WHOOP Client Secrets, or OAuth tokens into Git or the `.ipa`. All secrets MUST be stored exclusively in the iOS **Keychain**.

---

## 2. Project Architecture & Ownership Map

```text
noop-whoop/
├── AGENTS.md                                      # Orchestration & engineering contract
├── docs/ios-sidestore-setup.md                    # iOS + SideStore deployment reference
├── docs/whoop-link-test.md                        # WHOOP 4.0 link: keep, change after capture, raw export
├── project.yml                                    # XcodeGen specification (Noop / com.youssefaitelourf.noop)
├── scripts/
│   ├── build-ipa.sh                               # Unsigned Release build + fakesign + IPA packaging
│   └── generate-source.py                         # SideStore / AltStore source.json generator
├── .github/workflows/build-ipa.yml                # CI: swift test → XcodeGen → IPA → rolling "latest" Release
├── Packages/NoopCore/                             # Swift 6 local package (testable via `swift test` on macOS)
│   ├── Package.swift
│   ├── Sources/NoopCore/
│   │   ├── Models/WhoopModels.swift               # Frozen WHOOP API v2 + Noop domain models (Orchestrator)
│   │   ├── Sports/WhoopSports.swift               # WHOOP sport_id & Habit catalogs (Orchestrator)
│   │   ├── Synthetic/SyntheticWhoopGenerator.swift # 30-day biologically coherent data engine (Carbon)
│   │   ├── Analytics/NoopAnalyticsEngine.swift    # Baselines, Strain Target, Health Monitor, Impacts (Carbon)
│   │   ├── WHOOP/WhoopAPIClient.swift             # Official WHOOP API v2 OAuth2 + paginated sync (Carbon)
│   │   ├── Coach/NoopCoachService.swift           # AI Coach (Anthropic / OpenAI / Gemini + Local) (Carbon)
│   │   └── Storage/
│   │       ├── KeychainStore.swift                # Security.framework Keychain wrapper (Carbon)
│   │       └── NoopPersistence.swift              # Local JSON persistence in Application Support (Carbon)
│   └── Tests/NoopCoreTests/
│       └── NoopCoreTests.swift                    # Unit tests for models, synthetic, analytics & coach (Carbon)
└── Noop/                                          # Native iOS 17+ SwiftUI application
    ├── NoopApp.swift                              # App entry point (Sonnet 5.5 via Antigravity)
    ├── AppState.swift                             # @Observable @MainActor app state + OAuth helper (Sonnet 5.5)
    ├── Theme/NoopTheme.swift                      # Obsidian Performance palette & card styles (Sonnet 5.5)
    ├── Components/RadialGaugeView.swift           # WHOOP-style animated arc gauges (Sonnet 5.5)
    ├── Views/
    │   ├── RootTabView.swift                      # 5-tab dark navigation shell (Sonnet 5.5)
    │   ├── OverviewView.swift                     # Aujourd'hui: Gauges, Health Monitor, Sleep, Workouts (Composer 2.5)
    │   ├── TrendsView.swift                       # Swift Charts 7j/14j/30j trends (Composer 2.5)
    │   ├── JournalView.swift                      # Daily check-in + diverging Impact Analysis (Composer 2.5)
    │   ├── CoachView.swift                        # Noop AI Coach chat workspace (Composer 2.5)
    │   └── SettingsView.swift                     # Simulator, Keychain API Key & WHOOP 4.0 OAuth2 (Composer 2.5)
    └── Resources/
        ├── Info.plist                             # Custom URL scheme `noop://` + dark UI config
        └── Assets.xcassets/AppIcon.appiconset/AppIcon.png # 1024×1024 app icon
```

---

## 3. WHOOP API v2 & SideStore Standards

- **Bundle ID**: `com.youssefaitelourf.noop`
- **OAuth Redirect URI (iOS Custom Scheme)**: `noop://callback` (also editable in Settings if needed)
- **WHOOP Base URL**: `https://api.prod.whoop.com/developer/v2`
- **OAuth2 Auth URL**: `https://api.prod.whoop.com/oauth/oauth2/auth`
- **OAuth2 Token URL**: `https://api.prod.whoop.com/oauth/oauth2/token`
- **Required Scopes**: `read:recovery read:cycles read:sleep read:workout read:profile read:body_measurement offline`
- **SideStore Source URL**: `https://github.com/youssef-aitelourf/noop-whoop/releases/download/latest/source.json`
- **Repository Visibility**: Public (required so SideStore can download `source.json` and `Noop.ipa` without authentication).

---

## 4. Visual & UX Standards (Obsidian Performance)

- **Target Device**: **iPhone 17 Pro** (6.3" OLED ProMotion 120 Hz, Dynamic Island, Portrait primary). Optimize safe areas, Dynamic Island clearance, crisp true-black OLED contrast, and 120 Hz spring animations.
- **Language**: Primary UI and Coach responses in **French** (natural athletic French; standard terms like Recovery, Strain, HRV/VFC, RHR, SpO2, REM, SWS kept crisp).
- **Palette**:
  - Canvas background: `#090A0D`
  - Card surface: `#111319` with 1px border `#1D212B`
  - Recovery Green (`>= 67%`): `#16E065`
  - Recovery Yellow (`34–66%`): `#F5B700`
  - Recovery Red (`<= 33%`): `#FF2E4C`
  - Strain Cyan: `#00A8FF`
  - Sleep Lavender: `#8B7CFF`
- **Typography**: SF Pro Rounded / Default with `.monospacedDigit()` on every physiological figure.

---

## 5. Git, PR & CI/CD Workflow (Mandatory)

- **Never push feature changes directly to `main`** (except initial repository bootstrap).
- For every change:
  1. Create a feature branch: `git switch -c feat/<short-name>` (or `fix/...`).
  2. Validate locally before pushing:
     - `swift test --package-path Packages/NoopCore` — all tests green with 0 Swift 6 concurrency errors.
     - `./scripts/build-ipa.sh` — XcodeGen + Release iOS build + fakesign + `build/Noop.ipa` succeeds cleanly.
     - `python3 scripts/generate-source.py ...` — generates valid `source.json` matching SideStore schema.
  3. Push the branch and open a Pull Request targeting `main` (`gh pr create`).
  4. Wait for the GitHub Actions CI job (`Test, Build & Publish SideStore Source` → `build-ipa`) to pass green.
  5. Merge the PR into `main` once CI passes — the `publish-release` job then automatically updates the rolling `latest` GitHub Release (`Noop.ipa`, `source.json`, `AppIcon.png`) for SideStore.
