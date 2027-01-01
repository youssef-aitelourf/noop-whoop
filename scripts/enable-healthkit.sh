#!/usr/bin/env bash
# Turns HealthKit on for the App ID that SideStore uses. SideStore cannot ask Apple for it, but keeps it
# when the App ID already has it. Run once, then update Vigie in SideStore: a refresh does not sign it again.
#
#   ./scripts/enable-healthkit.sh             # the free team Xcode is signed in to
#   NOOP_TEAM_ID=XXXXXXXXXX ./scripts/enable-healthkit.sh
#
# Needs Xcode signed in (Settings > Accounts) with the Apple account used in SideStore.
# It builds an empty app with the same identifier; nothing is installed.
set -euo pipefail

command -v xcodegen >/dev/null || { echo "brew install xcodegen" >&2; exit 1; }

TEAM_ID="${NOOP_TEAM_ID:-}"
if [[ -z "${TEAM_ID}" ]]; then
  TEAMS=$(defaults read com.apple.dt.Xcode IDEProvisioningTeamByIdentifier 2>/dev/null \
    | sed -nE 's/^ *teamID = "?([A-Z0-9]{10})"?;$/\1/p' | sort -u)
  [[ $(grep -c . <<<"${TEAMS}") == 1 ]] || {
    echo "Aucune équipe Apple, ou plusieurs, dans Xcode : indique NOOP_TEAM_ID." >&2; exit 1; }
  TEAM_ID="${TEAMS}"
fi

# SideStore adds the team at the end of the identifier.
BUNDLE_ID="com.youssefaitelourf.noop.${TEAM_ID}"
WORK_DIR=$(mktemp -d)
trap 'rm -rf "${WORK_DIR}"' EXIT
cd "${WORK_DIR}"

mkdir Sources
cat > Sources/App.swift <<'SWIFT'
import SwiftUI
@main struct EmptyApp: App { var body: some Scene { WindowGroup { EmptyView() } } }
SWIFT
cat > project.yml <<YAML
name: NoopHealth
targets:
  NoopHealth:
    type: application
    platform: iOS
    deploymentTarget: "17.0"
    sources: [Sources]
    entitlements:
      path: NoopHealth.entitlements
      properties:
        com.apple.developer.healthkit: true
    settings:
      PRODUCT_BUNDLE_IDENTIFIER: ${BUNDLE_ID}
      DEVELOPMENT_TEAM: ${TEAM_ID}
      CODE_SIGN_STYLE: Automatic
      GENERATE_INFOPLIST_FILE: YES
YAML
xcodegen generate --quiet

xcodebuild -project NoopHealth.xcodeproj -scheme NoopHealth -destination "generic/platform=iOS" \
  -derivedDataPath DerivedData -allowProvisioningUpdates build

PROFILE="DerivedData/Build/Products/Debug-iphoneos/NoopHealth.app/embedded.mobileprovision"
if security cms -D -i "${PROFILE}" | grep -q "com.apple.developer.healthkit"; then
  echo "HealthKit est actif pour ${BUNDLE_ID}. Mets Vigie à jour dans SideStore."
else
  echo "Le profil d'Apple ne contient pas HealthKit." >&2
  exit 1
fi
