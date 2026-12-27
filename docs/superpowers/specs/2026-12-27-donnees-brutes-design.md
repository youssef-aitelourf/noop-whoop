# Noop 1 : garder toutes les données brutes du bracelet

Statut : validé par Youssef le 27 décembre 2026. Format des fichiers : `docs/raw-format.md`.

## But

L'app publiée (0.1.x, SideStore) sert dès l'arrivée du bracelet. Tout ce que le bracelet lui envoie est gardé tel quel sur le VPS, pour être relu plus tard par la nouvelle app. Une donnée qu'on ne sait pas lire aujourd'hui est gardée quand même.

Hors sujet : nouveaux écrans de santé, nouveaux calculs, import dans la nouvelle app (il sera fait dans `noop-base`).

## Noop 1 et Noop 2

| | Noop 1, ne pas toucher | Noop 2 |
| --- | --- | --- |
| App | Celle de SideStore | La nouvelle (`noop-base`) |
| API | Le serveur actuel, plus la réception des données brutes | Un autre conteneur, une autre adresse |
| Données | `/opt/noop/data` | Un autre dossier, une autre base |
| Code | `noop-whoop/server` | Une copie dans `noop-base`, avec les comptes sur invitation |

- La branche `feat/comptes-invitation` n'est donc pas fusionnée ici : elle part dans Noop 2.
- Noop 2 lit une copie des données de Noop 1. Il n'écrit jamais dedans.
- Garder le serveur actuel évite de toucher à Caddy, au DNS et à la connexion de l'app.
- Protection : étiquette Git `noop-1`, fichier `NE-PAS-TOUCHER.md` sur le VPS, règle dans `AGENTS.md`, et `deploy.sh` demande de taper `noop-1` avant d'agir.

Autre choix étudié : un troisième conteneur réservé aux données brutes. Plus isolé, mais il demande un changement de Caddy et une deuxième connexion dans l'app, sans rien garder de plus.

## Ce qui est perdu aujourd'hui

| Donnée | Aujourd'hui | Après |
| --- | --- | --- |
| Mémoire du bracelet (une mesure par seconde) | Brute 14 jours sur l'iPhone, puis effacée | Brute, gardée sur le VPS |
| Direct : pouls et intervalles entre battements | Valeurs lues seulement, brut jeté | Brut gardé |
| Pouls Bluetooth standard (`2A37`) | Ignoré quand l'autre flux marche | Brut gardé |
| Événements : porté ou non, charge, tension de la batterie | Jetés | Bruts gardés |
| Réponses du bracelet : versions, état | Lues puis jetées | Brutes gardées |
| Signal optique et mouvement à 100 Hz (paquets de type 43) | **Coupés par l'app à la connexion** | Allumés et gardés |
| Paquets abîmés ou inconnus | Jetés | Bruts gardés |

La mémoire du bracelet contient, selon son format : pouls, intervalles (d'où vient la VFC), mouvement, contact avec la peau, température, valeurs optiques rouge et infrarouge, lumière ambiante, courant des LED, respiration et qualité du signal. Ce sont des valeurs de capteur, pas des degrés ni des pourcentages.

## iPhone

1. **Journal brut**, écrit avant toute lecture : chaque notification Bluetooth telle que reçue, avec son canal, l'heure de l'iPhone en millisecondes et un numéro d'ordre. Les commandes envoyées, connexions et coupures y sont aussi. Une erreur dans notre décodeur ne peut donc rien faire perdre.
2. **Fichiers d'environ 1 Mo**, fermés aussi toutes les 10 minutes, compressés, avec une empreinte SHA-256. Un fichier coupé par un arrêt de l'app reste lisible jusqu'au dernier paquet complet.
3. **Mémoire du bracelet** : l'accord d'effacement part seulement quand le journal et SQLite sont écrits sur le disque. Si un paquet du lot est abîmé, l'app le redemande avant d'accepter.
4. **Flux optique et mouvement** : commande 63 à `01`, une fois la mémoire du bracelet lue pour ne pas la ralentir. Réglage « Signal complet », allumé par défaut.
5. **Lectures en plus à la connexion**, sans rien modifier dans le bracelet : versions (7), plage de mémoire (34), batterie détaillée (98), position (84).
6. **Envoi en arrière-plan**, tant que le bracelet connecté garde l'app éveillée, et à chaque ouverture : mémoire, pouls et événements par tout réseau ; signal complet en Wi-Fi seulement, réglable.
7. **Effacement sur l'iPhone** seulement après confirmation du serveur avec la même empreinte. Mémoire, pouls et événements restent 14 jours de plus.
8. **Place** : sous 3 Go libres, l'app coupe le signal complet et prévient. Elle ne coupe jamais le reste.
9. **Données de l'app** : une fois par jour, copie de l'état complet (journal, séances, poids, jours calculés, résumés Apple Santé, conversation du coach). Les mesures décodées n'y sont pas : elles se recalculent depuis le brut. Jamais les clés ni les jetons.
10. **Réglages > Données brutes** : dernier paquet reçu, dernier envoi, taille en attente, erreurs, « Envoyer maintenant ». Une notification si rien n'est parti depuis 24 h.

## Serveur

- `PUT /v1/raw/{empreinte}` : reçoit un fichier, vérifie l'empreinte, l'écrit, puis répond. Le même envoi deux fois ne crée pas de double.
- `GET /v1/raw/summary`, `GET /v1/raw` (liste par pages) et `GET /v1/raw/{empreinte}` : pour l'import futur.
- Aucune route pour modifier ou effacer. La suppression du compte ne se fait qu'à la main sur le VPS.
- Fichiers dans `/data/raw/<compte>/<jour>/`, index dans `raw.db`, séparé de `noop.db`.
- Un compte ne voit que ses fichiers, avec un test qui le prouve.
- Sous 20 Go libres sur le VPS, le serveur refuse le signal complet mais accepte encore le reste.

## Volume estimé

| | Par jour | Par semaine |
| --- | --- | --- |
| Mémoire, pouls, événements | 10 à 20 Mo | 70 à 140 Mo |
| Signal complet | environ 330 Mo avant compression | environ 2,3 Go |

Calcul fait avec deux paquets de 1,9 Ko par seconde, relevés publics, à mesurer sur le vrai bracelet. Le VPS a 182 Go libres.

**Deuxième copie** : les sauvegardes de nuit ne prennent que `noop.db`. Un script copie en plus les fichiers bruts vers le Mac, chaque semaine et avant tout changement sur le VPS.

## Limites

- Le signal complet existe seulement en direct. iPhone trop loin, Bluetooth coupé ou app fermée de force : cette partie est perdue. La mémoire du bracelet, elle, est rattrapée à la reconnexion, tant que le bracelet l'a encore.
- Le signal complet use plus la batterie du bracelet et de l'iPhone. À mesurer.
- D'autres flux internes existent (R7, R9, R19), mais leur commande exacte n'est pas connue. On n'envoie pas de commande au hasard au bracelet.
- Les scores calculés par WHOOP (récupération, effort, sommeil) ne sont pas dans le bracelet.
- La réponse 35 contient des clés du bracelet : ces 54 octets sont masqués avant l'enregistrement. C'est la seule exception volontaire.
- Les mesures d'origine d'Apple Santé restent dans Apple Santé, que la nouvelle app pourra relire. Seuls les résumés déjà faits par l'app sont copiés.
- Une seule app à la fois peut tenir le bracelet. Ce que l'app WHOOP officielle a déjà récupéré n'est plus disponible.

## Étapes

1. Branche `feat/donnees-brutes` depuis `main`. Serveur : réception, index, tests.
2. `NoopCore` : journal brut, fichiers, file d'envoi, tests avec coupures, disque plein, doubles et paquets abîmés.
3. App : branchement dans `Whoop4BLEManager`, envoi en arrière-plan, page de réglages. Un parcours Maestro avec des paquets inventés.
4. **Preuve de relecture** : un fichier reçu par le serveur local est redonné au décodeur de NOOP 12 (`WhoopProtocol`), et on retrouve les mêmes valeurs.
5. Avec l'accord de Youssef : déploiement du serveur, fusion, version 0.1.71 dans SideStore, étiquette `noop-1`.
6. À l'arrivée du bracelet, contrôle de 10 minutes : chaque type de paquet arrive sur le VPS, la mémoire se vide, le débit et la batterie sont relevés. Nouveau contrôle après la première nuit.

`docs/whoop-link-test.md` conseillait de couper le direct pour économiser la batterie : ce plan le remplace tant que Noop 1 sert à collecter.
