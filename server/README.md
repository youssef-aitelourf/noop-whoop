# Serveur Noop

FastAPI et SQLite : comptes, aliments, repas, objectifs, historique du coach, copie des données de l'iPhone. `noop.db` contient les données personnelles, `foods.db` les aliments. Sur le VPS, un conteneur `noop-api` sans port publié, derrière le Caddy partagé.

Dépôt public : ni secret, ni vraie adresse, ni vrai e-mail ici. `foods.db` et les fichiers sources ne sont jamais commités ni publiés (ODbL).

## Noop 1 : ne pas toucher

Ce serveur est **Noop 1**, celui de l'app publiée dans SideStore. Il garde les données brutes du bracelet, qui n'existent nulle part ailleurs. La nouvelle app a son propre serveur (Noop 2), avec un autre conteneur, un autre dossier et une autre base. Elle lit une copie de Noop 1 et n'écrit jamais dedans.

- Ne jamais effacer, déplacer ni vider `/opt/noop/data`.
- `deploy.sh` refuse de partir sans `NOOP_CONFIRM=noop-1`, à n'utiliser qu'avec l'accord de Youssef.

Les commandes partent du dossier `server/`, sauf mention contraire.

## Tests et serveur local

```bash
uv run --no-project --python 3.12 --with-requirements requirements-dev.txt pytest -q
./scripts/dev.sh   # http://localhost:8765, compte de test décrit dans le script
```

## Construire `foods.db`

Il faut les fichiers XML de la table Ciqual 2025 (`doi:10.5281/zenodo.17550133`) dans `build/ciqual2025/`. Les produits Open Food Facts sont lus en ligne la première fois, puis gardés dans `build/off-fr.parquet`.

```bash
uv run --no-project --python 3.12 --with-requirements requirements-dev.txt \
  python -m scripts.build_foods --ciqual build/ciqual2025 --off-cache build/off-fr.parquet
```

## Première mise en ligne

Sur le VPS, une seule fois, avec l'utilisateur qui déploiera (il doit pouvoir lancer Docker) :

```bash
sudo install -d -m 755 -o "$USER" -g "$(id -gn)" /opt/noop /opt/noop/app
sudo install -d -m 700 -o 10001 -g 10001 /opt/noop/data
install -m 600 /dev/null /opt/noop/.env
```

Remplir `/opt/noop/.env` à partir de `.env.example` : `DOMAIN`, `BACKUP_AGE_RECIPIENT`, `OPENROUTER_API_KEY` (sans elle, la saisie en phrase, la voix et le coach sont désactivés). `COACH_MODEL` choisit le modèle du coach par défaut ; chaque compte peut en choisir un autre dans l'app. `VOICE_MODEL` choisit le modèle qui transcrit la voix.

Depuis le Mac, avec `noop-vps` défini dans `~/.ssh/config` :

```bash
NOOP_CONFIRM=noop-1 NOOP_HOST=noop-vps ./scripts/deploy.sh --foods   # la première fois, et après chaque nouvelle base
NOOP_CONFIRM=noop-1 NOOP_HOST=noop-vps ./scripts/deploy.sh           # code seul
```

## Déployer

`deploy.sh`, dans l'ordre :

1. Si le serveur tourne, il lance la sauvegarde chiffrée (`python -m app.nightly`) et s'arrête si elle échoue. `--skip-backup` la saute, seulement quand la sauvegarde elle-même ne peut pas marcher (par exemple `BACKUP_AGE_RECIPIENT` invalide et c'est ce qu'on corrige).
2. Il garde l'image en cours sous le nom `noop-api:previous`, puis construit la nouvelle.
3. Si le nouveau serveur ne répond pas, il remet l'image précédente, la vérifie et sort en erreur. Le code envoyé et un nouveau `foods.db` restent en place.
4. Il affiche la version vue sur l'adresse publique.

La version est le commit court du code déployé, avec `-dirty` si `server/` contient des changements non commités. `/health` la renvoie dans `version` (`dev` en local).

## Compte

Créer le compte, sur le VPS (mot de passe demandé sans écho, 12 caractères au moins) :

```bash
cd /opt/noop/app
docker compose exec noop-api python -m app.admin create-user --email someone@example.com
```

Aussi : `reset-password`, `disable-user`, `enable-user`.

## Saisie en phrase

`/v1/parse` renvoie pour chaque aliment un champ `time` (`"HH:MM"`, sur 24 h) quand la phrase donne une heure, sinon `null`. L'app peut le renvoyer dans `current` pour qu'une correction le garde.

## Données brutes

L'iPhone envoie des fichiers à `PUT /v1/raw/{sha256}` avec `lane`, `started_ms`, `ended_ms` et `records`. Le serveur vérifie l'empreinte, écrit le fichier dans `/data/raw/<compte>/<jour de réception>/`, puis répond : l'iPhone peut alors effacer sa copie. Aucune route ne modifie ni n'efface. `GET /v1/raw` donne la liste par pages (`after`, `limit`, `lane`), `GET /v1/raw/{sha256}` un fichier.

- `strap` : mémoire du bracelet, pouls, événements, réponses. `stream` : signal optique et mouvement. `app` : copie des données de l'app.
- Format des fichiers : `docs/raw-format.md`. `scripts/read_raw.py` les relit.
- `raw.db` n'est qu'un index, refait à partir des noms de fichiers par `raw-summary`.
- Sous 20 Go libres, `stream` est refusé ; sous 2 Go, tout est refusé et l'iPhone garde ses fichiers.

```bash
docker compose exec noop-api python -m app.admin raw-summary --email someone@example.com
```

La sauvegarde de nuit ne contient pas ces fichiers. Deuxième copie, en clair, à garder hors du dépôt :

```bash
NOOP_HOST=noop-vps ./scripts/copy_raw.sh ~/Noop-donnees-brutes
```

## Voix

`/v1/voice` reçoit un enregistrement WAV (16 kHz, mono, 16 bits) en base64 (3 Mo au plus une fois décodé), `purpose` (`meal` ou `coach`) et `language` (`fr` ou `en`), et renvoie `{"text": "..."}`, vide si rien n'est compréhensible. Un enregistrement où aucune voix ne ressort du bruit n'est pas envoyé au modèle, qui inventerait une phrase. L'audio part vers OpenRouter avec des fournisseurs qui ne conservent rien ; le serveur ne garde ni l'audio ni le texte. Chaque envoi compte dans la limite quotidienne de la saisie en phrase.

## Historique du coach

L'iPhone envoie une ligne par message et par décision à `/v1/coach/log` (ajout, lecture page par page, effacement). L'export du compte la contient, et les journaux du serveur n'en gardent pas le contenu. Pour la lire sur le VPS, du plus ancien au plus récent, sans déconnecter le compte :

```bash
cd /opt/noop/app
docker compose exec noop-api python -m app.admin coach-log --email someone@example.com --limit 50
```

## Caddy

Ajouter le bloc de `deploy/Caddyfile.noop-snippet` au Caddyfile partagé, avec le vrai sous-domaine à la place de `noop.example.com`. Avant : sauvegarder le fichier et le vérifier avec `caddy validate`. L'administration du Caddy partagé est coupée, il faut donc le redémarrer : les autres sites sont coupés quelques secondes. `deploy.sh` ne le fait jamais.

## Sauvegardes

Créer la paire de clés sur le Mac. La clé privée n'en sort pas ; seule la clé publique (`age1...`) va dans `.env`. Sans la clé privée, les sauvegardes sont illisibles : en garder une copie ailleurs. `-pq=false` crée une clé X25519 classique, compatible avec `pyrage` 1.3 (`age` 1.4+ génère par défaut une clé post-quantique refusée par `pyrage`).

```bash
brew install age
mkdir -p ~/.config/noop && age-keygen -pq=false -o ~/.config/noop/age.key
```

Chaque nuit, par la crontab du VPS (`crontab -e`). La commande écrit `/opt/noop/data/backups/noop-AAAA-MM-JJ.db.age` et garde 14 fichiers.

```cron
15 3 * * * cd /opt/noop/app && docker compose exec -T noop-api python -m app.nightly >> /opt/noop/backup.log 2>&1
```

## Restauration

Depuis le Mac, rapporter une copie puis la vérifier. Le script la déchiffre, l'ouvre avec SQLite et affiche seulement le nombre de lignes par table.

```bash
ssh noop-vps 'cd /opt/noop/app && docker compose exec -T noop-api ls /data/backups'
mkdir -p build
ssh noop-vps 'cd /opt/noop/app && docker compose exec -T noop-api cat /data/backups/noop-AAAA-MM-JJ.db.age' > build/noop.db.age
uv run --no-project --python 3.12 --with-requirements requirements.txt \
  python -m scripts.restore_check build/noop.db.age --identity ~/.config/noop/age.key
```

Pour remettre la base en service, ajouter `--output build/restored.db` à la dernière commande, puis :

```bash
ssh noop-vps 'cd /opt/noop/app && docker compose stop noop-api && docker compose run --rm --no-deps -T noop-api sh -c "umask 077 && cat > /data/noop.db.partial && rm -f /data/noop.db-wal /data/noop.db-shm && mv /data/noop.db.partial /data/noop.db" && docker compose up -d' < build/restored.db
rm build/restored.db   # copie en clair
```

Les sessions ne sont pas sauvegardées : il faut se reconnecter après une restauration.
