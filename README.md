# Noop

Une app iPhone (iOS 17 et plus, SwiftUI) qui accompagne un bracelet **WHOOP 4.0**, avec un suivi de la nutrition et un coach de performance en français.

## Ce que fait l'app

- **Vitals** : récupération, sommeil, strain, cœur, pas, poids, séances et tendances. Les chiffres viennent du bracelet (Bluetooth), du compte WHOOP, de l'iPhone et d'Apple Santé. Ce qui manque est indiqué, jamais inventé. Des données d'exemple permettent de découvrir l'app sans bracelet.
- **Nutrition** : repas et macros du jour, recherche d'aliments (Ciqual et Open Food Facts), code-barres, lecture d'étiquette, saisie en phrase, produits ajoutés à la main, favoris et objectifs.
- **Coach** : il répond à partir de tes données et propose des actions (repas, séances, objectifs...). **Il ne change jamais rien sans ton accord** : tu valides, corriges ou refuses chaque proposition.
- **Apple Santé** : Noop y lit le poids, les pas, les séances, le sommeil et le cœur, et y enregistre tes repas.
- **Serveur privé** : ton propre serveur garde les comptes, les repas, les objectifs, l'historique du coach et une copie des données de l'iPhone, avec une sauvegarde chiffrée. Il fournit la recherche d'aliments et la saisie en phrase.

## Calories dépensées

- Quand WHOOP (bracelet ou compte) a mesuré la journée, **sa mesure passe en premier**.
- Sinon, **Noop calcule lui-même** : le repos (poids, taille, âge, sexe), la marche (les pas) et les séances.
- **Aucune calorie d'Apple Santé n'est utilisée.** D'une séance enregistrée là-bas, Noop garde le sport, l'heure, la durée et les pas, puis calcule ses calories.

## Installer sur iPhone (SideStore)

Dans **SideStore** → **Sources** → `+`, ajouter :

```text
https://github.com/youssef-aitelourf/noop-whoop/releases/download/latest/source.json
```

Puis installer Noop depuis cette source. Détails : [installation SideStore](docs/ios-sidestore-setup.md). Pour Apple Santé, une manipulation est nécessaire une seule fois sur un Mac : [Apple Santé avec SideStore](docs/healthkit-sidestore.md).

## Développer et tester

Une fois :

```bash
brew install xcodegen
cp .env.example .env   # clés pour le Mac seulement, jamais commitées
```

Tests de la logique (`Packages/NoopCore`) :

```bash
swift test --package-path Packages/NoopCore
```

App dans le simulateur :

```bash
xcodegen generate --spec project.yml
xcodebuild -project Noop.xcodeproj -scheme Noop -configuration Debug \
  -destination 'platform=iOS Simulator,name=iPhone 17 Pro' \
  -derivedDataPath build/SimDerivedData build
```

IPA (efface d'abord `build/`) :

```bash
./scripts/build-ipa.sh
```

Tests et serveur local :

```bash
cd server
uv run --no-project --python 3.12 --with-requirements requirements-dev.txt pytest -q
./scripts/dev.sh
```

Chaque PR lance les tests Swift, les tests du serveur et la construction de l'IPA. Après le merge dans `main`, la release `latest` lue par SideStore n'est publiée que si tout passe.

## Documentation

- [Serveur : tests, mise en ligne, sauvegardes](server/README.md)
- [Installation SideStore](docs/ios-sidestore-setup.md)
- [Apple Santé avec SideStore](docs/healthkit-sidestore.md)
- [Test de la liaison avec le bracelet](docs/whoop-link-test.md)
- [Consignes du projet](AGENTS.md)
