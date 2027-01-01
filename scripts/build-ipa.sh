#!/usr/bin/env bash
set -euo pipefail

APP_NAME="Noop"
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BUILD_DIR="${ROOT_DIR}/build"
DERIVED_DATA_DIR="${BUILD_DIR}/DerivedData"
PAYLOAD_DIR="${BUILD_DIR}/Payload"
IPA_PATH="${BUILD_DIR}/${APP_NAME}.ipa"

cd "${ROOT_DIR}"
command -v xcodegen >/dev/null || { echo "brew install xcodegen" >&2; exit 1; }

xcodegen generate --spec project.yml
rm -rf "${BUILD_DIR}"
mkdir -p "${PAYLOAD_DIR}"

VERSION_FLAGS=()
[[ -n "${APP_VERSION:-}" ]] && VERSION_FLAGS+=(MARKETING_VERSION="${APP_VERSION}")
[[ -n "${BUILD_NUMBER:-}" ]] && VERSION_FLAGS+=(CURRENT_PROJECT_VERSION="${BUILD_NUMBER}")
[[ -n "${NOOP_SERVER_URL:-}" ]] && VERSION_FLAGS+=(NOOP_DEFAULT_SERVER_URL="${NOOP_SERVER_URL}")
# Vigie, which computes the day scores (e.g. vigie.example.com). Without it the iPhone computes them itself.
[[ -n "${VIGIE_URL:-}" ]] && VERSION_FLAGS+=(VIGIE_DEFAULT_URL="${VIGIE_URL}")

xcodebuild \
  -project "${APP_NAME}.xcodeproj" \
  -scheme "${APP_NAME}" \
  -configuration Release \
  -destination "generic/platform=iOS" \
  -derivedDataPath "${DERIVED_DATA_DIR}" \
  CODE_SIGNING_ALLOWED=NO \
  CODE_SIGNING_REQUIRED=NO \
  CODE_SIGN_IDENTITY="" \
  AD_HOC_CODE_SIGNING_ALLOWED=YES \
  ${VERSION_FLAGS[@]+"${VERSION_FLAGS[@]}"} \
  build

APP_PATH="${DERIVED_DATA_DIR}/Build/Products/Release-iphoneos/${APP_NAME}.app"
cp -R "${APP_PATH}" "${PAYLOAD_DIR}/"

# Fakesign de l'intérieur vers l'extérieur : extensions d'abord, puis l'app
if [[ -d "${PAYLOAD_DIR}/${APP_NAME}.app/PlugIns" ]]; then
  find "${PAYLOAD_DIR}/${APP_NAME}.app/PlugIns" -maxdepth 1 -name "*.appex" \
    -exec codesign --force --sign "-" --timestamp=none {} +
fi
codesign --force --sign "-" --timestamp=none \
  --entitlements "${ROOT_DIR}/Noop/Resources/Noop.entitlements" \
  "${PAYLOAD_DIR}/${APP_NAME}.app"

( cd "${BUILD_DIR}" && zip -qry "${IPA_PATH}" Payload )
rm -rf "${PAYLOAD_DIR}"
echo "IPA prête : ${IPA_PATH}"
