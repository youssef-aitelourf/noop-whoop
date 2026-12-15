# Noop — Personal WHOOP 4.0 Performance OS (iOS)

Compagnon natif **iOS 17+** (optimisé **iPhone 17 Pro**, Swift 6 + SwiftUI + Swift Charts) pour **WHOOP 4.0**, avec **simulateur physiologique 30 jours** (100% aligné sur les schémas officiels WHOOP Developer API v2), **Journal & Analyse d'Impacts**, **Coach IA Performance** (Gemini / Anthropic / OpenAI + moteur local), stockage sécurisé **Keychain iOS**, et déploiement automatique via **SideStore**.

## Installer sur iPhone (SideStore)

Dans **SideStore** → **Sources** → `+` → ajouter :

```text
https://github.com/youssef-aitelourf/noop-whoop/releases/download/latest/source.json
```

## Développement & Workflow CI

Voir [AGENTS.md](AGENTS.md) et [docs/ios-sidestore-setup.md](docs/ios-sidestore-setup.md) :

```bash
git switch -c feat/ma-fonction
swift test --package-path Packages/NoopCore
./scripts/build-ipa.sh
git push -u origin feat/ma-fonction
gh pr create
```

Chaque PR lance automatiquement `swift test` + génération XcodeGen + compilation `Noop.ipa`. Le merge dans `main` publie la release rolling `latest` (`Noop.ipa`, `source.json`, `AppIcon.png`) lue par SideStore.
