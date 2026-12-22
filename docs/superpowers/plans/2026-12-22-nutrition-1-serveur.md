# Serveur Noop Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Un serveur privé sur le VPS qui gère le compte, les aliments, les repas, les objectifs et la copie des données de l'iPhone.

**Architecture:** FastAPI dans `server/`, sur le modèle de TalkFlow. `noop.db` contient les données personnelles, `foods.db` les aliments, en lecture seule. La tâche 1 fige les schémas et le stockage, puis trois modules indépendants se construisent en parallèle.

**Tech Stack:** Python 3.12, FastAPI, Pydantic 2, SQLite (WAL, FTS5), pytest, Docker Compose. DuckDB et pyrage pour les scripts.

**Spec:** `docs/superpowers/specs/2026-12-22-nutrition-serveur-design.md`

Partie 1 sur 3. L'app (partie 2), puis la saisie en phrase, la dictée, la dépense et le coach (partie 3) auront leur plan une fois l'API en place. `POST /v1/parse` et ses limites appartiennent à la partie 3.

## Exécution

- Tâches 1 et 5 : Opus. Tâches 2, 3 et 4 : trois agents Sonnet **en parallèle**, chacun dans son worktree, sans toucher aux fichiers des autres.
- Chaque tâche est relue avant d'être fusionnée. Une tâche que Sonnet rate deux fois revient à Opus.
- Mise en ligne (tâche 5, étapes marquées **accord**) : rien ne change sur le VPS sans l'accord de Youssef à ce moment-là.

## Global Constraints

- Dépôt public : aucun secret, domaine, adresse IP ni e-mail réel. Les exemples utilisent `noop.example.com`.
- `foods.db` et les fichiers sources ne sont jamais commités ni publiés (ODbL). `server/.gitignore` exclut `*.db`, `.env`, `build/`.
- Les journaux ne contiennent ni phrase, ni repas, ni jeton, ni e-mail.
- Toute route sauf `/health` et `/v1/auth/login` exige une session. Chaque requête SQL sur des données personnelles filtre par `user_id`.
- Messages d'erreur en français, courts, tutoiement.
- Conteneur : utilisateur 10001, `read_only`, `cap_drop: ALL`, `no-new-privileges`, aucun port publié, réseau externe `deploy_pepsi_net`.
- Dates de repas `YYYY-MM-DD`, fournies par l'iPhone. Horodatages ISO 8601 en UTC.
- Glucides toujours nets. Énergie calculée : protéines 4, glucides 4, lipides 9, alcool 7.
- Commandes longues avec `tee` vers `logs/`.

Tests, depuis la racine :

```bash
(cd server && uv run --no-project --python 3.12 --with-requirements requirements-dev.txt pytest -q) 2>&1 | tee logs/server-test.log
```

## Review Focus

- Le même ajout envoyé deux fois après une coupure : une seule ligne, même réponse (tâche 3).
- Un repas à 0 h 30 heure de Paris, encore la veille en UTC : accepté et rangé au jour de l'iPhone (tâche 3).
- Un objectif changé aujourd'hui : les jours passés gardent l'ancien, les jours d'avant le premier objectif prennent le premier (tâche 3).
- Recherche « yaourts grecs », « oeuf », « œuf », `"`, `*` ou un seul caractère : résultats utiles ou liste vide, jamais d'erreur (tâche 2).
- Un identifiant d'un autre compte : 404, sans dire qu'il existe (tâches 3 et 4).

## Fichiers

| Fichier dans `server/` | Rôle | Tâche |
| --- | --- | --- |
| `app/main.py`, `config.py`, `security.py`, `store.py`, `schemas.py`, `deps.py`, `admin.py`, `routers/auth.py` | Socle et comptes | 1 |
| `tests/conftest.py`, `requirements*.txt`, `.gitignore`, `.env.example` | Socle | 1 |
| `app/foods.py`, `app/routers/foods.py`, `scripts/build_foods.py`, `data/portions.csv` | Aliments | 2 |
| `app/routers/meals.py`, `app/meals.py`, `app/routers/goals.py`, `app/goals.py` | Repas, objectifs, profil, favoris | 3 |
| `app/routers/backup.py`, `app/backup.py`, `app/nightly.py` | Copie, export, sauvegarde de nuit | 4 |
| `Dockerfile`, `docker-compose.yml`, `deploy/`, `scripts/deploy.sh`, `README.md`, `.github/workflows/server.yml` | Mise en ligne | 5 |

### Task 1: Socle et comptes

**Interfaces — Produces (figées) :**

```python
# schemas.py
Meal = Literal["breakfast", "lunch", "dinner", "snack"]
class Portion(BaseModel):      label: str; grams: float
class Food(BaseModel):         # valeurs pour 100 g ou 100 ml
    id: str                    # "ciqual:19024" ou "off:3017620422003"
    source: Literal["ciqual", "off"]; name: str; brand: str | None
    kcal: float; protein: float; net_carbs: float; fat: float; alcohol: float = 0
    unit: Literal["g", "ml"]; grams_per_ml: float = 1.0; portions: list[Portion]
class EntryIn(BaseModel):      # grams : 0 < g <= 5000
    id: UUID; date: date; meal: Meal; eaten_at: datetime
    food_id: str; quantity: float; portion_label: str; grams: float
class EntryPatch(BaseModel):   # tous facultatifs : date, meal, eaten_at, quantity, portion_label, grams
class Nutrients(BaseModel):    kcal: float; protein: float; net_carbs: float; fat: float; alcohol: float
class Entry(BaseModel):        # EntryIn + food_name, brand, source, nutrients, per_100: Nutrients
class GoalIn(BaseModel):       protein: float; net_carbs: float; fat: float; start_date: date
class Goal(GoalIn):            kcal: float
class Profile(BaseModel):      birth_date: date; height_cm: float; sex: Literal["male", "female", "unspecified"]
class Day(BaseModel):          date: date; entries: list[Entry]; totals: Nutrients; goal: Goal | None
class DayTotals(BaseModel):    date: date; totals: Nutrients; goal: Goal | None; entry_count: int

# deps.py
def current_user(...) -> User           # 401 « Connexion requise » ou « Session expirée »
def get_store(request) -> Store
def get_foods(request) -> FoodSource    # remplaçable dans les tests

# store.py
class Store:
    def read(self) -> ContextManager[sqlite3.Connection]
    def write(self) -> ContextManager[sqlite3.Connection]   # une transaction, annulée en cas d'erreur

# foods.py (protocole posé ici, réalisé en tâche 2)
class FoodSource(Protocol):
    def get(self, food_id: str) -> Food | None
    def search(self, query: str, limit: int = 40) -> list[Food]
```

Tables de `noop.db`, toutes créées ici : `users`, `sessions`, `rate_limits`, `profiles`, `goals (user_id, start_date, …)`, `entries (user_id, id, …, valeurs pour 100)`, `favorites (user_id, food_id, …)`, `backups (user_id, block, updated_at, payload)`. Clés primaires préfixées par `user_id` pour les données personnelles. `PRAGMA user_version` numérote les migrations.

- [ ] **Step 1 :** écrire `tests/test_auth.py` : bon mot de passe → jeton ; mauvais mot de passe et e-mail inconnu → 401 avec le même message ; 16e essai en 5 minutes → 429 ; jeton expiré ou déconnecté → 401 ; compte désactivé → 401 ; toute route de `app.routes` hors `/health` et login répond 401 sans jeton.
- [ ] **Step 2 :** lancer les tests, vérifier l'échec.
- [ ] **Step 3 :** écrire le socle. Reprendre de TalkFlow le hachage PBKDF2 (600 000 tours), le hachage des jetons, la durée de 90 jours, la limite 15 essais / 5 minutes par IP et par compte, et `X-Real-IP` accepté seulement depuis les proxys de confiance. `/health` vérifie la base et la présence de `foods.db`. Corps limité à 64 Ko, 5 Mo pour `/v1/backup`.
- [ ] **Step 4 :** `python -m app.admin create-user --email …` : mot de passe lu sans écho, 12 caractères minimum, jamais affiché. `reset-password` et `disable-user` aussi. Tester par `tests/test_admin.py`.
- [ ] **Step 5 :** monter des routeurs vides pour les tâches 2 à 4, afin que `main.py` ne change plus. Tests verts, commit.

### Task 2: Aliments

**Files:** `app/foods.py`, `app/routers/foods.py`, `scripts/build_foods.py`, `data/portions.csv`, `tests/test_foods.py`, `tests/test_build_foods.py`

**Interfaces — Produces :** `SQLiteFoodSource(path) : FoodSource` ; `GET /v1/foods/search?q=&limit=` → `list[Food]` ; `GET /v1/foods/{id}` → `Food` ou 404.

`foods.db` : table `foods` (colonnes de `Food`, `popularity`, `search_text`), table `portions`, index FTS5 `foods_fts` avec `prefix='2 3 4'`, table `meta` (date, sources, licences).

- [ ] **Step 1 :** écrire `tests/test_foods.py` avec une petite base créée dans le test : les entrées du Review Focus ; « yaourt grec » trouve « Yaourt à la grecque » ; Ciqual avant Open Food Facts à pertinence égale ; produit le plus scanné d'abord ; recherche par marque (« philadelphia »).
- [ ] **Step 2 :** vérifier l'échec, puis écrire `normalize(text) -> str` (minuscules, sans accents, `œ` → `oe`, `s` et `x` finaux retirés au-delà de 3 lettres), utilisée à la construction et à la recherche. Les mots sont cités avant d'être passés à FTS5, le dernier est un préfixe.
- [ ] **Step 3 :** écrire `tests/test_build_foods.py` avec de petits fichiers factices : fiche gardée si nom, calories et trois macros présents et vendue en France ; écartée si `obsolete`, si la somme des macros dépasse 105 g, ou si l'énergie s'écarte de plus de 25 % et de 20 kcal du calcul 4/4/9/7 ; « traces » et « < 0,5 » de Ciqual lus 0 et 0,25 ; « - » veut dire absent, donc fiche écartée si c'est une macro.
- [ ] **Step 4 :** écrire `build_foods.py`. Ciqual 2025 depuis `doi:10.57745/RDMHWY` après lecture de sa licence, sinon la version 2020 en XML. Open Food Facts : `food.parquet` du dépôt Hugging Face `openfoodfacts/product-database`, lu par DuckDB en ne prenant que les colonnes utiles. Sortie `server/build/foods.db`, écrite sous un nom provisoire puis renommée.
- [ ] **Step 5 :** remplir `portions.csv` (`ciqual_code,label,grams`) pour une centaine d'aliments courants : œufs, fruits, pains, cuillères d'huile, de sucre et de miel, verre et bol de lait, portions de riz et de pâtes cuits. Un test vérifie que chaque code existe dans la base construite, s'il y en a une.
- [ ] **Step 6 :** construire la vraie base et noter dans le rapport sa taille, le nombre d'aliments par source et le temps de 20 recherches. Attendu : moins de 100 ms chacune. Commit.

### Task 3: Repas, objectifs, profil et favoris

**Files:** `app/meals.py`, `app/goals.py`, `app/routers/meals.py`, `app/routers/goals.py`, `tests/test_meals.py`, `tests/test_goals.py`

**Interfaces — Produces :**

| Route | Réponse |
| --- | --- |
| `POST /v1/entries` (`EntryIn`) | 201 `Entry`, ou 200 avec l'entrée existante si l'`id` est déjà à ce compte |
| `PATCH`, `DELETE /v1/entries/{id}` | `Entry`, 204 |
| `GET /v1/days/{date}` | `Day`, vide si rien n'est noté |
| `GET /v1/days?from=&to=` | `list[DayTotals]`, 92 jours au plus |
| `GET /v1/foods/recent` | 30 derniers aliments distincts, avec leur dernière portion |
| `GET /v1/favorites`, `PUT`, `DELETE /v1/favorites/{food_id}` | `list[Food]`, 204 |
| `GET`, `PUT /v1/goals` | `list[Goal]`, `Goal` |
| `GET`, `PUT /v1/profile` | `Profile`, 404 tant qu'il n'est pas rempli |

- [ ] **Step 1 :** écrire les tests : 30 g d'un aliment à 225 kcal pour 100 g donnent 67,5 kcal ; aliment inconnu → 404 ; `grams` à 0 ou 6000 → 422 ; les entrées du Review Focus ; une date au-delà du lendemain UTC → 422.
- [ ] **Step 2 :** tester aussi : changer la quantité recalcule depuis les valeurs enregistrées, même si l'aliment a disparu ou changé dans `foods.db` ; un favori disparu de la base est absent de la liste sans erreur ; supprimer puis renvoyer le même `id` recrée l'entrée.
- [ ] **Step 3 :** tester les objectifs : 150 / 200 / 70 → 2 030 kcal ; +5 g de protéines → 2 050 ; deux changements le même jour gardent le dernier ; `start_date` hors de la veille au lendemain UTC → 422.
- [ ] **Step 4 :** vérifier l'échec, écrire les modules, tests verts, commit. `/v1/foods/recent` est déclaré dans `routers/meals.py`, monté avant `routers/foods.py`.

### Task 4: Copie des données, export et sauvegarde

**Files:** `app/backup.py`, `app/routers/backup.py`, `app/nightly.py`, `tests/test_backup.py`, `tests/test_nightly.py`

**Interfaces — Produces :**
- `BackupBlock = Literal["weights", "steps", "workouts", "journal", "coach_memory", "tiles", "whoop_days"]`
- `PUT /v1/backup/{block}` corps `{updated_at, schema_version, data}` → 204 ; 409 si le serveur a plus récent, sauf `?force=true`.
- `GET /v1/backup` → liste `{block, updated_at, size}` ; `GET /v1/backup/{block}` → le corps, ou 404.
- `GET /v1/export` → un JSON avec profil, objectifs, repas, favoris et blocs. Jamais de mot de passe ni de jeton.
- `python -m app.nightly` → `/data/backups/noop-YYYY-MM-DD.db.age`, 14 fichiers gardés.

- [ ] **Step 1 :** écrire les tests : aller-retour exact d'un bloc ; bloc inconnu → 422 ; plus de 5 Mo → 413 ; plus ancien → 409 ; un compte ne voit pas les blocs d'un autre ; l'export contient tout et aucun secret.
- [ ] **Step 2 :** écrire `test_nightly.py` : la sauvegarde se déchiffre avec la clé privée et s'ouvre dans SQLite avec les mêmes lignes ; le 15e fichier fait disparaître le plus ancien ; sans clé publique, la commande échoue et ne laisse aucun fichier en clair.
- [ ] **Step 3 :** vérifier l'échec, écrire les modules avec l'API de sauvegarde de `sqlite3` et `pyrage` (`BACKUP_AGE_RECIPIENT` dans `.env`), tests verts, commit.

### Task 5: Assemblage et mise en ligne

- [ ] **Step 1 :** fusionner les trois branches. Écrire `tests/test_journey.py` : connexion, profil, objectifs, recherche, ajout, jour, export, déconnexion.
- [ ] **Step 2 :** `Dockerfile`, `docker-compose.yml` (conteneur `noop-api`, mémoire 512 Mo, `/opt/noop/data:/data`), `deploy/Caddyfile.noop-snippet` avec `noop.example.com`, `scripts/deploy.sh` (envoi du code, puis de `foods.db` sur demande), `README.md`.
- [ ] **Step 3 :** `.github/workflows/server.yml` : tests sur Ubuntu quand `server/` change. `build-ipa.yml` ne change pas.
- [ ] **Step 4 :** relecture de toute la branche par un agent Opus neuf, avec une attention particulière aux comptes et au filtrage par `user_id`. Corriger, relancer les tests.
- [ ] **Step 5 (accord) :** Youssef crée le sous-domaine et lance la commande `sudo` qui crée `/opt/noop/app` et `/opt/noop/data`. Il écrit lui-même les valeurs secrètes de `.env`.
- [ ] **Step 6 (accord) :** envoyer le code et `foods.db`, construire l'image, vérifier `/health` depuis le réseau Docker. À ce stade, rien n'est public.
- [ ] **Step 7 (accord) :** sauvegarder le Caddyfile partagé, ajouter le bloc Noop, le valider avec `caddy validate` dans un conteneur jetable, puis redémarrer `pepsi-caddy`. Vérifier tout de suite que TalkFlow, Pepsi et Noop répondent en HTTPS. Au moindre échec, remettre l'ancien fichier et redémarrer.
- [ ] **Step 8 (accord) :** Youssef crée son compte. Ajouter la sauvegarde de nuit à la crontab de l'utilisateur, la lancer une fois, et restaurer cette copie sur le Mac pour prouver qu'elle marche.
- [ ] **Step 9 :** pull request vers `main`, si Youssef le demande. Elle ne change pas l'app, mais la fusion publie quand même une version SideStore identique.
