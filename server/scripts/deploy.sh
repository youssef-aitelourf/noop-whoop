#!/usr/bin/env bash
# Deploys server/ to the VPS: the code, the food database on request, then docker compose.
# A running server is backed up first, and comes back if the new one does not start.
# Never touches the shared Caddy.
#
# Needs NOOP_CONFIRM=noop-1 as well: this server is Noop 1, which the new app must never touch.
#   NOOP_HOST=noop-vps ./scripts/deploy.sh            # code only
#   NOOP_HOST=noop-vps ./scripts/deploy.sh --foods    # code and build/foods.db
#   NOOP_HOST=noop-vps ./scripts/deploy.sh --skip-backup  # only when the backup itself cannot work
#
# NOOP_HOST is an ssh destination, best declared in ~/.ssh/config.
set -euo pipefail

usage() {
  echo "Usage : NOOP_HOST=<hôte ssh> $0 [--foods] [--skip-backup]" >&2
  exit 2
}

FOODS=0
SKIP_BACKUP=0
for argument in "$@"; do
  case "${argument}" in
    --foods) FOODS=1 ;;
    --skip-backup) SKIP_BACKUP=1 ;;
    *) usage ;;
  esac
done
HOST="${NOOP_HOST:-}"
[[ -n "${HOST}" ]] || usage

# This server is "Noop 1": it holds the raw data of the strap. The new app has its own server.
if [[ "${NOOP_CONFIRM:-}" != noop-1 ]]; then
  echo "Ce serveur est Noop 1, à ne pas toucher : il garde les données brutes du bracelet." >&2
  echo "Avec l'accord de Youssef seulement : NOOP_CONFIRM=noop-1 NOOP_HOST=${HOST} $0" >&2
  exit 1
fi

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
REMOTE_DIR="/opt/noop/app"

if (( FOODS )) && [[ ! -f "${ROOT_DIR}/build/foods.db" ]]; then
  echo "build/foods.db manque : construis-la d'abord (voir README.md)." >&2
  exit 1
fi

# The commit that /health will show. "-dirty": server/ holds changes that are in no commit.
VERSION="$(git -C "${ROOT_DIR}" rev-parse --short HEAD 2>/dev/null || echo dev)"
if [[ "${VERSION}" != dev && -n "$(git -C "${ROOT_DIR}" status --porcelain -- .)" ]]; then
  VERSION="${VERSION}-dirty"
fi

# Stops before copying anything when the server is not ready.
ssh -o BatchMode=yes "${HOST}" bash -s <<'REMOTE'
set -eu
fail() { echo "$1 Voir « Première mise en ligne » dans README.md." >&2; exit 1; }
[ -d /opt/noop/app ] && [ -w /opt/noop/app ] || fail "/opt/noop/app manque ou n'est pas modifiable."
[ -d /opt/noop/data ] && [ "$(stat -c %u /opt/noop/data)" = 10001 ] || fail "/opt/noop/data manque ou n'appartient pas à l'utilisateur 10001."
[ -r /opt/noop/.env ] || fail "/opt/noop/.env manque ou n'est pas lisible."
docker network inspect deploy_pepsi_net >/dev/null 2>&1 || fail "Réseau Docker deploy_pepsi_net introuvable (ou pas d'accès à Docker)."
REMOTE

echo "Envoi du code vers ${HOST}:${REMOTE_DIR} ..."
# An excluded file is also never deleted on the server.
rsync -az --delete --no-owner --no-group \
  --exclude '.env' \
  --exclude '*.db' \
  --exclude '*.db-*' \
  --exclude '*.age' \
  --exclude '*.key' \
  --exclude '.venv' \
  --exclude '__pycache__' \
  --exclude '.pytest_cache' \
  --exclude '.DS_Store' \
  --exclude 'logs' \
  --exclude '/build/' \
  --exclude '/upload/' \
  "${ROOT_DIR}/" "${HOST}:${REMOTE_DIR}/"

if (( FOODS )); then
  echo "Envoi de foods.db ..."
  ssh -o BatchMode=yes "${HOST}" "mkdir -p ${REMOTE_DIR}/upload"
  rsync -z --partial --progress "${ROOT_DIR}/build/foods.db" "${HOST}:${REMOTE_DIR}/upload/foods.db"
fi

echo "Construction et démarrage sur ${HOST} (version ${VERSION}) ..."
# Inside functions so that bash reads it all first; docker must not read the script as its input.
ssh -o BatchMode=yes "${HOST}" bash -s -- "${FOODS}" "${SKIP_BACKUP}" "${VERSION}" <<'REMOTE'
set -euo pipefail
healthy() {
  for _ in $(seq 1 20); do
    if docker compose exec -T noop-api python -c \
      "import urllib.request; urllib.request.urlopen('http://127.0.0.1:8000/health', timeout=3)" \
      </dev/null >/dev/null 2>&1; then
      return 0
    fi
    sleep 2
  done
  return 1
}

main() {
  local foods="$1" skip_backup="$2" image="" recreate=()
  cd /opt/noop/app

  if [[ "${skip_backup}" != 1 && -n "$(docker compose ps --status running -q noop-api </dev/null)" ]]; then
    echo "Sauvegarde chiffrée avant la mise à jour ..."
    if ! docker compose exec -T noop-api python -m app.nightly </dev/null; then
      echo "La sauvegarde a échoué : déploiement arrêté, le serveur en marche n'a pas changé." >&2
      echo "Corrige la cause (BACKUP_AGE_RECIPIENT dans /opt/noop/.env), ou relance avec --skip-backup." >&2
      return 1
    fi
  fi

  # The image of the current container is kept under another tag: the build takes its name.
  if docker container inspect noop-api </dev/null >/dev/null 2>&1; then
    image="$(docker container inspect -f '{{.Config.Image}}' noop-api </dev/null)"
    docker tag "$(docker container inspect -f '{{.Image}}' noop-api </dev/null)" noop-api:previous </dev/null
  fi

  NOOP_VERSION="$3" docker compose build </dev/null

  if [[ "${foods}" == 1 ]]; then
    # /opt/noop/data belongs to user 10001: the file goes in through a container running as that user.
    docker compose run --rm --no-deps -T noop-api sh -c \
      'umask 077 && cat > /data/foods.db.partial && mv -f /data/foods.db.partial /data/foods.db' \
      < upload/foods.db
    rm -f upload/foods.db
    # The server opens foods.db when it starts: always restart it after a new one.
    recreate=(--force-recreate)
  fi

  if docker compose up -d --remove-orphans ${recreate[@]+"${recreate[@]}"} </dev/null && healthy; then
    echo "Serveur en marche (vérifié depuis le conteneur)."
    return 0
  fi

  echo "Le nouveau serveur ne répond pas. Ses derniers messages :" >&2
  docker compose logs --tail 50 noop-api </dev/null >&2 || true
  if [[ -z "${image}" ]]; then
    echo "Aucune version précédente. Sans foods.db, /health échoue : relance avec --foods." >&2
    return 1
  fi
  echo "Retour à la version précédente ..." >&2
  docker tag noop-api:previous "${image}" </dev/null
  if docker compose up -d --no-build --force-recreate noop-api </dev/null && healthy; then
    echo "La version précédente est de nouveau en marche. Le déploiement a échoué." >&2
  else
    echo "La version précédente ne répond pas non plus : cd /opt/noop/app && docker compose logs --tail 50" >&2
    docker compose ps </dev/null >&2
  fi
  return 1
}
main "$@"
REMOTE

# Public check, with the DOMAIN of the server's .env. It fails until the Caddy block is in place.
DOMAIN=$(ssh -o BatchMode=yes "${HOST}" "sed -n 's/^DOMAIN=//p' /opt/noop/.env")
if [[ -n "${DOMAIN}" && "${DOMAIN}" != "noop.example.com" ]]; then
  if HEALTH="$(curl -fsS --max-time 10 --retry 3 "https://${DOMAIN}/health" 2>/dev/null)"; then
    SEEN="$(sed -n 's/.*"version":"\([^"]*\)".*/\1/p' <<<"${HEALTH}")"
    echo "En ligne, version ${SEEN:-inconnue}."
    [[ "${SEEN}" == "${VERSION}" ]] || echo "Attention : la version attendue était ${VERSION}." >&2
  else
    echo "Pas de réponse sur l'adresse publique : normal tant que le bloc Caddy n'est pas en place." >&2
  fi
fi
