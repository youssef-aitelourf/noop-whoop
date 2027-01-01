#!/usr/bin/env python3
"""Génère le source.json lu par SideStore / AltStore pour Vigie."""
import argparse
import datetime
import json
import os

APP_NAME = "Noop"  # IPA file name, kept.
DISPLAY_NAME = "Vigie"
BUNDLE_ID = "com.youssefaitelourf.noop"

p = argparse.ArgumentParser()
p.add_argument("--repo", required=True)        # owner/repo
p.add_argument("--version", required=True)     # ex. 0.1.42
p.add_argument("--build", required=True)       # ex. 42
p.add_argument("--ipa", required=True)
p.add_argument("--notes", default="Améliorations et correctifs.")
p.add_argument("--output", required=True)
a = p.parse_args()

size = os.path.getsize(a.ipa)
now = datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")
base = f"https://github.com/{a.repo}/releases/download/latest"

source = {
    "name": DISPLAY_NAME,
    "identifier": f"{BUNDLE_ID}.source",
    "iconURL": f"{base}/AppIcon.png",
    "apps": [{
        "name": DISPLAY_NAME,
        "bundleIdentifier": BUNDLE_ID,
        "developerName": "Youssef AIT ELOURF",
        "localizedDescription": "Compagnon personnel WHOOP 4.0 & Coach IA Performance (Récupération, Strain, Sommeil, Journal & Analyse physiologique).",
        "iconURL": f"{base}/AppIcon.png",
        "version": a.version,
        "versionDate": now,
        "versionDescription": a.notes,
        "downloadURL": f"{base}/{APP_NAME}.ipa",
        "size": size,
        "appPermissions": {
            "entitlements": [
                "com.apple.developer.healthkit",
            ],
            "privacy": {
                "NSBluetoothAlwaysUsageDescription": "Vigie se connecte à ton bracelet WHOOP 4.0 pour récupérer tes mesures.",
                "NSMotionUsageDescription": "Vigie lit les pas comptés par ton iPhone pour les afficher dans Vigie.",
                "NSCameraUsageDescription": "Vigie utilise l'appareil photo pour lire un code-barres ou une étiquette nutritionnelle.",
                "NSMicrophoneUsageDescription": "Vigie utilise le micro quand tu dictes ce que tu as mangé.",
                "NSSpeechRecognitionUsageDescription": "Vigie transforme ta voix en texte pour noter ton repas.",
                "NSHealthShareUsageDescription": "Vigie lit ton poids, tes pas et tes séances depuis Apple Santé pour compléter Vigie et tes dépenses.",
                "NSHealthUpdateUsageDescription": "Vigie enregistre ton poids et tes repas (calories et macros) dans Apple Santé.",
            },
        },
        "versions": [{
            "version": a.version,
            "buildVersion": str(a.build),
            "date": now,
            "localizedDescription": a.notes,
            "downloadURL": f"{base}/{APP_NAME}.ipa",
            "size": size,
            "minOSVersion": "17.0",
        }],
    }],
    "news": [],
}

os.makedirs(os.path.dirname(os.path.abspath(a.output)), exist_ok=True)
with open(a.output, "w", encoding="utf-8") as f:
    json.dump(source, f, indent=2, ensure_ascii=False)
