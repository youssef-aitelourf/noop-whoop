# Setup iOS + déploiement SideStore (Noop)

Basé sur le modèle TalkFlow pour compiler **Noop** en IPA non signée via CI et l'installer sur iPhone via **SideStore** sans compte Apple Developer payant.

## Identifiants Noop

| Paramètre | Valeur |
| :--- | :--- |
| App / Target / Scheme | `Noop` |
| Appareil cible | **iPhone 17 Pro** (OLED ProMotion 120 Hz, Dynamic Island) |
| Préfixe Bundle ID | `com.youssefaitelourf` |
| Bundle ID | `com.youssefaitelourf.noop` |
| URL Scheme OAuth WHOOP | `noop://callback` |
| Dépôt GitHub | `youssef-aitelourf/noop-whoop` (public, requis par SideStore) |
| Source SideStore | `https://github.com/youssef-aitelourf/noop-whoop/releases/download/latest/source.json` |

## Flux de publication

1. Développer sur une branche `feat/...` et valider localement :
   ```bash
   swift test --package-path Packages/NoopCore
   ./scripts/build-ipa.sh
   ```
2. Ouvrir une PR vers `main` : la CI GitHub Actions exécute `swift test` et compile `Noop.ipa`.
3. Merger dans `main` : la CI publie la release rolling `latest` avec `Noop.ipa`, `source.json` et `AppIcon.png`.
4. Dans SideStore sur l'iPhone → **Sources** → ajouter `https://github.com/youssef-aitelourf/noop-whoop/releases/download/latest/source.json`, puis installer et actualiser l'app.
5. Pour Apple Santé, activer HealthKit une fois sur le Mac : voir [healthkit-sidestore.md](healthkit-sidestore.md).

## Sécurité

- Les clés API LLM (Anthropic / OpenAI / Gemini) et les identifiants / tokens OAuth2 WHOOP 4.0 sont stockés uniquement dans le **Keychain iOS** (`NoopCore.KeychainStore`).
- Ne jamais commiter de secrets dans le dépôt ni dans l'IPA.
