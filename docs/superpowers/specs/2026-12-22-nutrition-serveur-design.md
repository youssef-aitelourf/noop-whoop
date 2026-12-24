# Nutrition et serveur : conception

22 décembre 2026. À valider avant tout code.
« Décidé » vient de Youssef. « Mon choix » vient de Claude et peut être corrigé.

## Pourquoi

Noter ce que l'on mange aussi facilement que dans Cronometer, sans deuxième app, et donner ces données au coach.

**Réussi si :** ajouter un aliment connu prend quelques secondes, une phrase comme « 30 g de Philadelphia » remplit la bonne fiche, et l'historique revient sur un nouvel iPhone.

**Raté si :** une valeur nutritionnelle est inventée, un repas s'enregistre sans accord, ou des données d'exemple se mélangent aux vraies.

## Périmètre

Étape 2 sur 5, après la refonte.

**Dedans :** le serveur et ses comptes, l'écran de départ, l'onglet Nutrition, la recherche, la saisie en phrase, les objectifs, les calories dépensées, la copie des données.

**Dehors :** les actions du coach (étape 3) ; le code-barres, les produits créés à la main et la photo d'étiquette (étape 4) ; l'anglais (étape 5) ; les micronutriments. Rien de vide ou d'inactif n'est affiché en attendant.

## Approches étudiées

- **Tout sur le serveur (choisi par Youssef).** Une seule base à gérer, et les données ne dépendent pas du téléphone. Sans réseau ou si le VPS est arrêté, on ne peut rien ajouter.
- **iPhone d'abord, serveur en complément.** Marche sans réseau, mais demande une synchronisation dans les deux sens.
- **App sans serveur.** Écarté : pas de copie des données, et la clé du modèle d'IA resterait sur le téléphone.

## Qui garde quoi

| Donnée | Référence | Ailleurs |
| --- | --- | --- |
| Repas, favoris, objectifs, profil | Serveur | L'iPhone garde les derniers jours ouverts, en lecture |
| Poids, pas, séances, journal, mémoire du coach, cartes choisies, données WHOOP du jour | iPhone | Copie sur le serveur |
| Relevés bruts du bracelet, clés, jetons | iPhone | Jamais envoyés |
| Données d'exemple | iPhone | Jamais envoyées |

- **Mon choix :** la copie va dans un seul sens, de l'iPhone vers le serveur, par blocs datés. Le serveur les range sans les interpréter. Ils ne reviennent sur l'iPhone qu'à la connexion d'un appareil sans données.
- **Mon choix :** si l'appareil et le compte ont tous deux des données, l'app demande lesquelles garder et ne mélange rien.

## Écran de départ

**Décidé :** il s'affiche à la première connexion au compte.

1. **Connexion :** adresse du serveur, e-mail, mot de passe. L'adresse n'est ni dans le code ni dans le dépôt.
2. **Profil :** âge, taille, sexe, poids. « Ne pas préciser » est possible pour le sexe : le calcul prend alors la moyenne des deux formules.
3. **Objectifs :** les macros, préremplies à 150 g de protéines, 200 g de glucides nets et 70 g de lipides, avec les calories en direct.
4. **Pas :** l'autorisation d'iOS.

- Un compte qui a déjà un profil saute les étapes 2 et 3. Un écran quitté en route reprend à l'étape manquante.
- « Plus tard » ferme l'écran. Vitals et Coach marchent sans compte, et Nutrition propose de se connecter.
- Tout se modifie ensuite dans Réglages, dans une page « Compte Noop » et une page « Objectifs ».
- Se déconnecter efface les repas gardés en lecture sur l'iPhone, pas les données dont l'iPhone est la référence.

## Page Nutrition

Troisième onglet, entre Vitals et Coach, même style que Vitals.

```
Nutrition                       [réglages]
‹  Mardi 22 décembre  ›

1 240 sur 2 030 kcal        2 340 dépensées
████████████░░░░░░░░
Protéines      Glucides nets     Lipides
78 / 150 g     124 / 200 g       44 / 70 g

[ Petit-déjeuner   420 kcal, 3 aliments  + ]
[ Déjeuner         690 kcal, 4 aliments  + ]
[ Dîner            Rien pour l'instant   + ]
[ Snacks           130 kcal, 1 aliment   + ]

( Dis ce que tu as mangé            micro )
```

- **Décidé :** quatre repas, un « + » pour chacun, objectif fixe, dépense affichée à côté sans modifier l'objectif.
- Toucher un repas ouvre sa liste. Toucher un aliment ouvre sa fiche pour le modifier ou le supprimer. Une suppression peut être annulée.
- Au-dessus d'un objectif, la barre reste pleine et le chiffre dit de combien il est dépassé. Pas de rouge ni de reproche.
- Le jour suivant est bloqué à aujourd'hui, comme dans Vitals.

## Recherche et fiche

- Le « + » ouvre la recherche avec trois listes : Tous, Récents, Favoris. Récents s'affiche avant toute saisie.
- **Mon choix :** les aliments de base d'abord, puis les produits de marque, du plus au moins scanné. Les accents et les fautes de pluriel ne gênent pas.
- **Décidé :** la fiche montre d'où viennent les calories, avec une barre et un pourcentage pour les protéines, les glucides et les lipides.
- **Mon choix :** hors du « + » d'un repas, l'app propose le repas selon l'heure : petit-déjeuner avant 11 h, déjeuner jusqu'à 15 h, snacks jusqu'à 18 h 30, puis dîner.
- La fiche règle la quantité, la portion et le repas. L'heure du repas n'est ni demandée ni montrée (décidé le 24 décembre) : la fiche d'un aliment dit seulement quand il a été enregistré. Tout se recalcule en direct. La source est indiquée.
- Un repas enregistré garde ses propres valeurs : une mise à jour de la base ne change pas le passé.

**Calculs :**
- Calories d'un aliment : la valeur de la base. À défaut, 4 kcal par gramme de protéines et de glucides, 9 pour les lipides, 7 pour l'alcool.
- Pourcentages : part de chaque macro dans la somme calculée avec 4, 4 et 9. Une ligne Alcool s'ajoute s'il y en a. Les pourcentages arrondis font toujours 100.
- Glucides nets : les bases européennes excluent déjà les fibres, il n'y a rien à retirer.
- Millilitres : 1 ml vaut 1 g, sauf pour les huiles, à 0,92 g.

**Portions.** Ciqual donne seulement des valeurs pour 100 g. La portion vient, dans l'ordre : du produit lui-même (Open Food Facts), d'une petite table maison pour les aliments courants (œuf, banane, tranche de pain, cuillère), sinon des grammes.

## Saisie en phrase

1. Youssef écrit ou dicte une phrase.
2. Le modèle en tire une liste : nom, marque, quantité, unité, repas éventuel.
3. Le serveur cherche chaque aliment dans la base.
4. Le modèle choisit parmi les résultats trouvés, ou répond qu'aucun ne convient.
5. L'app montre la proposition. « Ajouter » enregistre, « Changer » ouvre les autres résultats, et une réponse comme « non, le light » relance avec la proposition en cours.

- **Décidé :** rien n'est enregistré sans accord.
- **Décidé :** les valeurs viennent de la base, jamais du modèle. Le serveur n'accepte que des identifiants qu'il vient de proposer.
- Si la quantité manque, le modèle peut estimer un poids. Il est marqué « estimé ».
- Un aliment introuvable est signalé, et les autres restent proposés.
- **Modèle :** `deepseek/deepseek-v4.1-flash-1214` par OpenRouter, changeable sans mise à jour de l'app. Le modèle reçoit la phrase, le repas et l'heure, sans nom ni donnée de santé. La requête demande à OpenRouter d'écarter les fournisseurs qui conservent les données ; à vérifier pour ce modèle.
- **Mon choix :** la dictée utilise la reconnaissance vocale d'iOS, sur l'appareil quand il le permet. Deux autorisations à ajouter : micro et reconnaissance vocale.

## Objectifs

- **Décidé :** les macros se règlent en grammes, les calories s'en déduisent avec un aperçu en direct. 5 g de protéines en plus font 20 kcal de plus.
- Un changement vaut à partir du jour même. Les jours passés gardent leur ancien objectif, et ceux d'avant le premier objectif utilisent le premier.
- Le coach pourra les changer sur demande, avec accord, à l'étape 3.

## Calories dépensées

**Décidé :** un total, et au toucher le détail entre repos, pas et sport.

| Situation | Calcul |
| --- | --- |
| Données du bracelet ou de WHOOP ce jour-là | Leur total, qui comprend déjà tout. Le détail montre « Sport » et « Reste de la journée » |
| Sinon, profil rempli | Repos + vie quotidienne + pas + sport |
| Sinon | Rien dans Nutrition. Vitals garde sa valeur d'exemple, signalée comme telle |

- **Repos :** formule de Mifflin-St Jeor, comptée jusqu'à l'heure actuelle pour aujourd'hui.
- **Vie quotidienne :** une part du repos, pour la digestion, la station debout et les petits gestes, selon la réponse à « Hors sport, tu passes tes journées comment ? » : 20 % assis (par défaut), 30 % debout, 45 % travail physique. Des personnes qui ne marchent pas dépensent 1,21 fois leur repos (Black et al., 1996). Le calcul du bracelet garde 20 %, car la fréquence cardiaque montre déjà une partie de l'effort.
- **Calibrage (avec accord) :** sur les 28 jours finissant hier, dépense réelle = calories mangées en moyenne − pente du poids (kg/jour) × 7700. Il faut 6 pesées sur 14 jours d'écart au moins et 12 jours de repas complets (80 % de la période) ; rien n'est proposé au-delà de ±300 kcal, ni hors de 0,7 à 1,4 fois le calcul. La correction s'ajoute aux seuls jours estimés ; changer la réponse ci-dessus, l'âge, la taille ou le sexe la retire. Un jour sans pas reçus n'entre pas dans le calcul.
- **Bracelet :** la même base, puis la formule de Keytel et al. (2005) selon la fréquence cardiaque, le poids, l'âge et le sexe dès 60 % de la FC max (passage progressif depuis 45 %). La FC max est celle saisie dans les réglages, sinon 208 − 0,7 × âge (Tanaka et al., 2001).
- **Pas :** formule de Ludlow et Weyand (2016) selon la taille, environ 0,59 kcal par kilo et par kilomètre, avec la distance de l'iPhone, ou celle estimée avec la taille si elle ne couvre pas les pas. Les pas faits pendant une séance sont retirés.
- **Sport :** sans bracelet, rien ne mesure les séances. **Mon choix :** un bouton « Ajouter une séance » dans ce détail, avec le sport, l'heure et la durée. Le calcul utilise l'intensité habituelle du sport, moins le repos déjà compté.
- La carte « kcal dépensées » de Vitals montre le même chiffre. Le mot « estimées » reste visible.

## Coach

Le coach actuel reçoit en plus les totaux du jour et des sept derniers jours, avec les objectifs. Il répond toujours par du texte : ses actions viennent à l'étape 3.

## Serveur

**Décidé :** sur le VPS, avec Docker, sur le modèle de TalkFlow.

- FastAPI, SQLite, un conteneur sans droits root, aucun port publié, derrière le Caddy partagé. Le code est dans `server/`, dans ce dépôt public, sans secret ni adresse.
- **Comptes :** créés en ligne de commande sur le VPS, aucune inscription publique. Mots de passe hachés, jetons de session hachés et limités dans le temps, tentatives de connexion limitées. Le jeton est dans le trousseau de l'iPhone.
- **Deux fichiers séparés :** `noop.db` pour les données personnelles, `foods.db` pour les aliments, reconstructible à tout moment.
- **Limites :** taille des requêtes et nombre de phrases par jour, pour qu'une erreur ne coûte pas cher. Les journaux ne contiennent ni phrases, ni repas, ni jetons.

| Route | Rôle |
| --- | --- |
| `POST /v1/auth/login`, `POST /v1/auth/logout` | Session |
| `GET`, `PUT /v1/profile` | Âge, taille, sexe |
| `GET`, `PUT /v1/goals` | Macros, avec leur date de début |
| `GET /v1/foods/search`, `GET /v1/foods/{id}` | Recherche et fiche |
| `GET /v1/foods/recent`, `PUT`, `DELETE /v1/favorites/{id}` | Récents et favoris |
| `GET /v1/days/{date}` | Repas, totaux et objectif d'un jour |
| `GET /v1/days?from=&to=` | Totaux et objectifs d'une période, pour le coach |
| `POST /v1/entries`, `PATCH`, `DELETE /v1/entries/{id}` | Aliments mangés |
| `POST /v1/parse` | Phrase, et proposition en cours s'il s'agit d'une correction, vers proposition. N'enregistre rien |
| `GET`, `PUT /v1/backup/{bloc}` | Copie des données de l'iPhone |
| `GET /v1/export` | Toutes les données du compte |

L'app crée l'identifiant de chaque ajout : un envoi répété après une coupure ne crée pas de doublon. Le jour d'un repas est celui de l'iPhone, pas celui du serveur.

## Bases d'aliments

- **Ciqual (Anses) :** 3 484 aliments dans la version de novembre 2025. La version 2020 est sous Licence Ouverte ; à confirmer pour 2025, sinon on part de 2020.
- **Open Food Facts :** copie complète au format Parquet, 4,9 millions de produits et 7,9 Go. Un script en garde les produits vendus en France, avec un nom, les calories et les trois macros. Les fiches incohérentes sont écartées.
- La base est construite par un script lancé à la main, puis envoyée sur le VPS. Aucun appel à Open Food Facts pendant une recherche.
- Les sources et leurs licences sont citées dans Réglages. La licence d'Open Food Facts (ODbL) impose des conditions si la base dérivée est publiée : elle reste donc privée, hors du dépôt et des releases.

## Sauvegardes

- Une copie chiffrée de `noop.db` chaque nuit sur le VPS, 14 jours gardés. La clé pour la lire reste sur le Mac.
- **Mon choix :** l'app garde aussi un export complet, renouvelé chaque semaine, visible dans l'app Fichiers. Il protège d'une panne du VPS. Ce fichier est lisible par qui a l'iPhone déverrouillé.
- La restauration est essayée une fois avant de dire que l'étape est finie.

## Quand ça se passe mal

- **Pas de réseau ou serveur arrêté :** les jours déjà ouverts restent lisibles, avec la mention « Hors ligne ». L'ajout échoue avec un message clair, et la fiche ou la phrase saisie est gardée.
- **Modèle indisponible :** la recherche marche toujours, et l'app la propose.
- **Session expirée :** l'app redemande le mot de passe sans effacer quoi que ce soit.
- **Mise à jour :** les données déjà sur l'iPhone sont conservées. Tout nouveau champ enregistré est facultatif.

## Mise en ligne

Ce que Youssef devra faire, au moment voulu :
1. Créer un sous-domaine pour Noop.
2. Lancer une fois une commande `sudo` qui crée `/opt/noop`.
3. Mettre la clé OpenRouter dans le fichier `.env` du VPS.
4. Créer son compte, avec un mot de passe qu'il choisit.

Le Caddy partagé a son interface d'administration coupée : ajouter Noop demande de le redémarrer, donc une coupure de quelques secondes pour TalkFlow et Pepsi. Sa configuration est vérifiée et sauvegardée avant, et le redémarrage attend l'accord de Youssef.

## Ordre de construction

1. **Serveur :** comptes, aliments, repas, objectifs, copie, export, mise en ligne.
2. **App :** écran de départ, onglet Nutrition, recherche, fiche, objectifs.
3. **Compléments :** saisie en phrase, dictée, calories dépensées, coach.

Chaque partie a sa pull request. L'onglet Nutrition n'est publié qu'une fois le serveur en ligne.

## Vérification

- **Serveur :** tests des comptes, de l'accès aux seules données de son compte, des repas, des objectifs dans le temps, des envois répétés et de la recherche. Le modèle est simulé dans les tests, ajoutés à GitHub Actions.
- **Phrases :** environ 40 phrases réelles en français, avec l'aliment et la quantité attendus, lancées à la main sur le vrai modèle avant publication.
- **NoopCore :** tests des calculs, des pourcentages, de la dépense et du changement de jour.
- **App :** parcours complet dans le simulateur, en grands caractères et avec le serveur coupé.
- **iPhone :** pas, dictée et réseau mobile, par Youssef.

## Laissé à la réalisation

Le détail des tables, la table des portions, les seuils de cohérence des produits, l'intensité de chaque sport et la formulation des consignes au modèle.
