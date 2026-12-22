# Refonte de Noop : conception

22 décembre 2026. À valider avant tout code.
« Décidé » vient de Youssef. « Mon choix » vient de Claude et peut être corrigé.

## Pourquoi

À l'ouverture, l'app attaque d'informations : grands cercles, VFC, FC au repos, charge, capteurs, sommeil, activités, tout sur une page. La refonte montre l'essentiel d'un coup d'œil, et le détail s'ouvre au toucher.

**Réussi si :** les trois mesures et les données choisies tiennent à l'écran d'un iPhone 17 Pro sans défiler, et chaque détail est à un toucher.

**Raté si :** l'accueil se remplit à nouveau, ou si des données déjà enregistrées disparaissent à la mise à jour.

## Périmètre

C'est la première de cinq étapes. Chacune aura son propre document.

| Étape | Contenu |
| --- | --- |
| **1. Refonte (ce document)** | Navigation, Vitals, détails, réglages, poids, pas, textes prêts pour deux langues |
| 2. Serveur et Nutrition | API Docker sur le VPS, repas, recherche, calories et macros, saisie en phrase |
| 3. Coach qui agit | Accès à toutes les données, propositions sur les objectifs, le poids et les repas |
| 4. Code-barres | Scan, nouveaux produits, photo d'étiquette |
| 5. Anglais | Traduction et choix de la langue, coach compris |

**Hors de cette étape :** l'onglet Nutrition, les objectifs, le serveur, les actions du coach, le choix de la langue, le Bluetooth et le calcul des scores. Rien de vide ou d'inactif n'est affiché en attendant.

## Approches étudiées

- **Nouveaux écrans sur le moteur actuel (choisi par Youssef).** Code propre, moteur intact. Le résultat complet n'arrive qu'à la fin de l'étape.
- **Modifier les écrans actuels petit à petit.** Changements visibles plus tôt, mais mélange de styles et vieux code à nettoyer.
- **Tout réécrire.** Écarté : le moteur convient, et le Bluetooth ne peut pas être vérifié sans bracelet.

## Navigation

- **Décidé :** trois onglets à terme, Vitals, Nutrition et Coach. À cette étape, la barre montre Vitals et Coach.
- **Décidé :** Aujourd'hui, Tendances, Journal et Réglages ne sont plus des onglets.
- **Décidé :** un bouton en haut à droite de chaque onglet ouvre les réglages en pleine page.
- **Mon choix :** le bouton de réglages du coach ouvre la même page.

## Page Vitals

Référence : maquette `vitals-v2.html`, écran 2.

```
Vitals                          [réglages]
‹  Mardi 22 décembre  ›

Récupération                         78 %
████████████████░░░░
Strain                               11,2
██████████░░░░░░░░░░
Sommeil                              72 %
██████████████░░░░░░

Données                          Modifier
[ 2 513          ]  [ 8 240          ]
[ kcal dépensées ]  [ Pas            ]
[ 33,4 °C        ]  [ 75,4 kg        ]
[ Température    ]  [ Poids          ]
```

### Mesures

- **Décidé :** une ligne et une barre fine par mesure. Toute la ligne est touchable.
- Récupération et sommeil sont remplis sur 100, strain sur 21.
- **Mon choix :** la barre de récupération garde vert, jaune ou rouge selon la zone actuelle (seuils 67 et 34). Strain reste bleu, sommeil violet.
- **Mon choix :** sans score, la ligne affiche « En attente » ou « Pas de données » et une barre vide, jamais 0.

### Jour affiché

- **Mon choix :** des flèches changent de jour. La bande de sept jours disparaît.
- **Mon choix :** quand l'app utilise des données synthétiques, « Données d'exemple » s'affiche sous la date. Avec le bracelet, cette ligne montre l'état de la connexion. La toucher ouvre la page Bracelet.

### Données

- **Décidé :** cartes entourées comme sur Fitbit ou Google Health, grand chiffre et libellé dessous. Modifier permet de choisir les cartes.
- Au départ : kcal dépensées, pas, température, poids.
- Disponibles aussi : VFC, FC au repos, oxygène du sang, respiration.
- **Mon choix :** l'ordre est fixe, et une valeur absente s'affiche « – ».
- Les valeurs suivent le jour affiché. `snapshot.healthMonitor` ne décrit que le dernier jour : les cartes doivent lire le `DaySummary` sélectionné.

## Pages de détail

- **Décidé :** Récupération, Strain et Sommeil ouvrent chacun leur page. Les tendances y vont, sur 7, 14 ou 30 jours.
- Chaque page montre, dans cet ordre : la valeur du jour, une phrase courte, le choix de période, un graphique, puis le détail.
- **Mon choix :** la période s'ouvre sur 7 jours. Le graphique se termine au jour affiché, et un jour sans donnée laisse un vide.

| Page | Détail |
| --- | --- |
| Récupération | VFC et FC au repos avec leur écart à la moyenne, oxygène, respiration, température |
| Strain | Cible du jour, activités, zones de FC, puis Charge et Vigilance (mon choix) |
| Sommeil | Durée et besoin, phases, efficacité, dette de sommeil |

**Mon choix :** toucher une carte de données ouvre le même type de page, avec son graphique.

## Poids

- **Décidé :** pouvoir enregistrer son poids.
- **Mon choix :** toucher la carte Poids ouvre l'historique et la saisie. Une valeur par jour, la nouvelle remplace l'ancienne. Virgule et point acceptés, entre 30 et 300 kg.
- Le dernier poids saisi remplace celui des données (75,4 kg codé en dur avec le bracelet) partout : affichage, coach et calcul du bracelet. Dans ce calcul, le poids ne joue que sur la dépense au repos des périodes sans mesure ; changer la formule est hors de cette étape.
- **Mon choix :** les calculs et le coach utilisent le dernier poids pour tous les jours. Sur un jour passé, la carte montre le poids connu ce jour-là. Les calories déjà calculées par WHOOP ou par les données d'exemple ne changent pas.

## Pas

- Le code ne gère pas les pas. **Mon choix :** les lire avec le podomètre de l'iPhone (Core Motion).
- L'iPhone ne garde que sept jours : l'app enregistre chaque total pour construire l'historique.
- L'autorisation est demandée quand on touche la carte Pas, pas au lancement. Sans autorisation, la carte affiche « Activer ». Après un refus, sa page explique comment l'autoriser dans les réglages d'iOS.
- Les pas ne comptent que quand l'iPhone est sur soi. Le simulateur n'en fournit pas.

## Réglages

**Décidé :** une page complète. **Mon choix**, le classement :

| Groupe | Lignes |
| --- | --- |
| Bracelet et données | Bracelet, source des données, compte WHOOP |
| Profil | Poids |
| Coach | Fournisseur, modèle et clé, mémoire |
| Application | Journal, mise à jour SideStore |

- Chaque ligne ouvre sa page. Toutes les fonctions actuelles sont conservées.
- **Décidé :** le Journal reste en option. **Mon choix :** il est désactivé par défaut. Activé, il s'ouvre depuis cette ligne.
- **Mon choix :** Journal désactivé, le coach ne reçoit pas les habitudes, et ses suggestions n'en parlent pas. Les entrées déjà écrites sont conservées et reviennent à la réactivation.

## Coach

- L'écran, la conversation et la mémoire actuels sont conservés, avec les nouvelles couleurs.
- **Mon choix :** un seul coach et une seule mémoire. Nutrition s'y ajoutera à l'étape 2.
- À cette étape, il lit les données du bracelet et le poids, et répond sans rien modifier. Les actions, toujours soumises à l'accord de Youssef, arrivent à l'étape 3.
- **Mon choix :** l'enregistrement du poids passe par une seule fonction, que le coach pourra réutiliser.

## Style

- **Décidé :** maquette A pour les barres, B pour les cartes.
- Fond `#101725`, cartes `#182133`, contours `#2D3950`, texte `#EEF2F8`, texte secondaire `#9BA8BD`.
- Récupération `#45D18C`, strain `#55ADFF`, sommeil `#A897FF`. Jaune et rouge actuels conservés.
- Police du système, sauf les cartes de données en Avenir Next Condensed, déjà présente dans iOS.
- L'app reste sombre et en portrait. Les textes suivent la taille choisie dans iOS, et VoiceOver lit chaque mesure avec sa valeur.

## Textes prêts pour deux langues

- Les textes des nouveaux écrans vont dans un catalogue de textes Xcode, avec le français comme langue source.
- Les nombres et les dates passent par le format de la langue de l'app, jamais par un format français écrit à la main.
- Les libellés français de `NoopCore` et les consignes du coach attendent l'étape 5.

## Contraintes techniques

- **Ne rien effacer à la mise à jour.** `NoopPersistence.loadState` renvoie un état vide si un champ obligatoire manque, et l'app l'enregistrerait ensuite. Tout nouveau champ de `PersistedNoopState` est donc optionnel, avec un test qui relit un ancien fichier.
- **Date bloquée.** Les données synthétiques sont créées une fois puis relues, donc « aujourd'hui » reste au jour de leur création. À l'ouverture et au retour dans l'app, si leur dernier jour est passé, elles sont recréées. Le journal n'est pas touché.
- **Bluetooth.** `Noop/BLE` et `Whoop4Protocol` ne changent pas.
- **Logique testable.** Séries de tendances, valeurs des cartes et règles du poids vont dans `NoopCore`, avec des tests.
- `NOOP_INITIAL_TAB` suit les nouveaux onglets.
- Podomètre : ajouter le texte d'autorisation dans `project.yml`.
- `OverviewView`, `TrendsView` et `RadialGaugeView` sont supprimés quand plus rien ne les utilise.
- Mettre à jour `Noop/AGENTS.md`, qui décrit les anciens écrans et couleurs.

## Vérification

- Tests de `NoopCore`, dont ancien fichier d'état, jours manquants et remplacement du poids.
- Compilation, puis parcours complet dans le simulateur iPhone 17 Pro : Vitals, trois détails, périodes, poids, choix des cartes, réglages, journal, coach.
- Vérifier aussi : aucun score, grande taille de texte, données synthétiques anciennes.
- Restera à vérifier sur ton iPhone : les pas. Avec le bracelet : la température et les données en direct.

## Laissé au constructeur

Découpage des fichiers, animations, icônes, formulation exacte des phrases, et type de graphique par mesure.
