#!/usr/bin/env bash
# Second copy of the raw data, from the VPS to this Mac. Only adds: nothing is deleted on either side.
#   NOOP_HOST=noop-vps ./scripts/copy_raw.sh ~/Noop-donnees-brutes
set -euo pipefail

HOST="${NOOP_HOST:-}"
TARGET="${1:-}"
[[ -n "${HOST}" && -n "${TARGET}" ]] || { echo "Usage : NOOP_HOST=<hôte ssh> $0 <dossier>" >&2; exit 2; }

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
mkdir -p "${TARGET}"
TARGET="$(cd "${TARGET}" && pwd)"
case "${TARGET}/" in
  "${ROOT_DIR}"/*) echo "Choisis un dossier hors du dépôt : ces données sont personnelles." >&2; exit 1 ;;
esac
chmod 700 "${TARGET}"

WORK="$(mktemp -d)"
trap 'rm -rf "${WORK}"' EXIT
remote() { ssh -o BatchMode=yes "${HOST}" "cd /opt/noop/app && docker compose exec -T noop-api $1"; }

remote "sh -c 'cd /data/raw && find . -name \"*.nraw\" -type f'" </dev/null | LC_ALL=C sort >"${WORK}/there"
(cd "${TARGET}" && find . -name '*.nraw' -type f) | LC_ALL=C sort >"${WORK}/here"
LC_ALL=C comm -23 "${WORK}/there" "${WORK}/here" >"${WORK}/missing"
COUNT="$(wc -l <"${WORK}/missing" | tr -d ' ')"
echo "Sur le serveur : $(wc -l <"${WORK}/there" | tr -d ' ') fichiers. À copier : ${COUNT}."
if (( COUNT > 0 )); then
  # Unpacked aside first: a cut connection must not leave half a file under its final name.
  mkdir -p "${TARGET}/.incoming"
  remote "tar -C /data/raw -cf - -T -" <"${WORK}/missing" | tar -C "${TARGET}/.incoming" -xf -
fi

# Every file is checked against the SHA-256 in its name, then put in place.
if [[ -d "${TARGET}/.incoming" ]]; then
  python3 - "${TARGET}" <<'PYTHON'
import hashlib, pathlib, sys

target = pathlib.Path(sys.argv[1])
incoming = target / ".incoming"
copied = damaged = 0
for path in sorted(incoming.rglob("*.nraw")):
    if hashlib.sha256(path.read_bytes()).hexdigest() != path.stem.rsplit("-", 1)[-1]:
        damaged += 1
        path.unlink()
        continue
    place = target / path.relative_to(incoming)
    place.parent.mkdir(parents=True, exist_ok=True)
    path.replace(place)
    copied += 1
print(f"Copiés et vérifiés : {copied}. Abîmés, à recopier : {damaged}.")
sys.exit(1 if damaged else 0)
PYTHON
fi
