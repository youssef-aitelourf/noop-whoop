#!/usr/bin/env bash
# Deploys server/ to the VPS: the code, the food database on request, then docker compose.
# Never touches the shared Caddy.
#
#   NOOP_HOST=noop-vps ./scripts/deploy.sh            # code only
#   NOOP_HOST=noop-vps ./scripts/deploy.sh --foods    # code and build/foods.db
#
# NOOP_HOST is an ssh destination, best declared in ~/.ssh/config.
set -euo pipefail

usage() {
  echo "Usage : NOOP_HOST=<hôte ssh> $0 [--foods]" >&2
  exit 2
}

FOODS=0
for argument in "$@"; do
  case "${argument}" in
    --foods) FOODS=1 ;;
    *) usage ;;
  esac
done
HOST="${NOOP_HOST:-}"
[[ -n "${HOST}" ]] || usage

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
REMOTE_DIR="/opt/noop/app"

if (( FOODS )) && [[ ! -f "${ROOT_DIR}/build/foods.db" ]]; then
  echo "build/foods.db manque : construis-la d'abord (voir README.md)." >&2
  exit 1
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

echo "Construction et démarrage sur ${HOST} ..."
# Inside a function so that bash reads it all first; docker must not read the script as its input.
ssh -o BatchMode=yes "${HOST}" bash -s -- "${FOODS}" <<'REMOTE'
set -euo pipefail
main() {
  cd /opt/noop/app
  docker compose build </dev/null

  if [[ "$1" == 1 ]]; then
    # /opt/noop/data belongs to user 10001: the file goes in through a container running as that user.
    docker compose run --rm --no-deps -T noop-api sh -c \
      'umask 077 && cat > /data/foods.db.partial && mv -f /data/foods.db.partial /data/foods.db' \
      < upload/foods.db
    rm -f upload/foods.db
    # The server opens foods.db when it starts: always restart it after a new one.
    docker compose up -d --force-recreate --remove-orphans </dev/null
  else
    docker compose up -d --remove-orphans </dev/null
  fi

  for _ in $(seq 1 20); do
    if docker compose exec -T noop-api python -c \
      "import urllib.request; urllib.request.urlopen('http://127.0.0.1:8000/health', timeout=3)" \
      </dev/null >/dev/null 2>&1; then
      echo "Serveur en marche (vérifié depuis le conteneur)."
      return 0
    fi
    sleep 2
  done
  echo "Le serveur ne répond pas. Sans foods.db, /health échoue : relance avec --foods." >&2
  echo "Sinon : cd /opt/noop/app && docker compose logs --tail 50" >&2
  docker compose ps </dev/null >&2
  return 1
}
main "$@"
REMOTE

# Public check, with the DOMAIN of the server's .env. It fails until the Caddy block is in place.
DOMAIN=$(ssh -o BatchMode=yes "${HOST}" "sed -n 's/^DOMAIN=//p' /opt/noop/.env")
if [[ -n "${DOMAIN}" && "${DOMAIN}" != "noop.example.com" ]]; then
  if curl -fsS --max-time 10 --retry 3 "https://${DOMAIN}/health" >/dev/null 2>&1; then
    echo "En ligne : https://${DOMAIN}/health"
  else
    echo "Pas de réponse sur https://${DOMAIN}/health : normal tant que le bloc Caddy n'est pas en place." >&2
  fi
fi
