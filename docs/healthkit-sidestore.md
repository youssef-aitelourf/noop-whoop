# Apple Santé avec SideStore

Vérifié sur iPhone le 23 décembre 2026, avec la version 0.1.25 et un compte Apple gratuit.

## Le problème

iOS n'ouvre Apple Santé que si trois éléments sont réunis :

1. Les textes d'autorisation dans `Info.plist` (`project.yml`).
2. L'autorisation `com.apple.developer.healthkit` dans l'app. L'IPA publiée la contient.
3. Un profil de signature fourni par Apple qui contient lui aussi HealthKit.

Avec Xcode, ajouter HealthKit au projet règle les trois : Xcode l'active aussi chez Apple.
SideStore signe lui-même l'app sur l'iPhone et ne demande pas HealthKit à Apple. Le profil reçu ne le contient pas,
et SideStore retire alors l'autorisation de l'app. L'app affiche : « le profil de signature de cette app ne contient
pas l'autorisation HealthKit ». Aucun réglage du projet ni de l'IPA ne peut corriger ce point.

Comportement lu dans le code de SideStore 0.6.3, 0.7.0-alpha et celui du 16 décembre 2026.

## La solution

HealthKit s'active sur l'identifiant de l'app (App ID) chez Apple, pas dans une version de Noop. Il suffit donc de
l'activer une fois avec Xcode, sur l'identifiant que SideStore utilise : `com.youssefaitelourf.noop.<équipe>`.
SideStore reçoit ensuite un profil avec HealthKit et garde l'autorisation.

`scripts/enable-healthkit.sh` le fait : il compile une app vide avec cet identifiant et HealthKit, laisse Xcode
mettre l'identifiant à jour, puis vérifie le profil reçu. Il n'installe rien.

## Marche à suivre

1. Dans Xcode > Settings > Accounts, être connecté avec **le même compte Apple que dans SideStore**.
2. Sur le Mac :
   ```bash
   ./scripts/enable-healthkit.sh
   ```
   Avec plusieurs équipes dans Xcode, indiquer la bonne : `NOOP_TEAM_ID=XXXXXXXXXX ./scripts/enable-healthkit.sh`.
3. Dans SideStore, **mettre à jour** Noop. Un rafraîchissement ne signe pas l'app de nouveau avec ses autorisations.
4. Dans Noop, Réglages > Apple Santé, activer l'accès. iOS demande quelles données partager.

Il n'y a rien à refaire à chaque version.

## Si l'erreur revient

| Cause possible | Quoi faire |
| :--- | :--- |
| SideStore utilise un autre compte Apple que Xcode | Se connecter avec le même compte, puis reprendre à l'étape 2 |
| L'identifiant a expiré ou a été recréé (compte gratuit) | Relancer le script, puis mettre à jour Noop |
| Noop a seulement été rafraîchi | Le mettre à jour, ou le réinstaller par-dessus sans le supprimer |
| SideStore a changé sa façon de nommer l'identifiant | Comparer l'identifiant affiché par SideStore à `BUNDLE_ID` dans le script |

Solution de secours : installer Noop avec Xcode, l'iPhone relié au Mac. Avec un compte gratuit, c'est à refaire tous
les 7 jours.

## À ne pas faire

- Mettre les accès du compte Apple dans GitHub Actions pour automatiser cette étape : le dépôt est public.
- Écrire l'identifiant d'équipe Apple dans le dépôt : le script le lit dans Xcode.
