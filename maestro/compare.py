#!/usr/bin/env python3
"""Compares cards of the captures with their reference images, in maestro/references.

compare.py <captures folder> <flow> [--update]
Only cards without a date or a time: they have to look the same every day.
"""
import pathlib
import sys

from PIL import Image, ImageChops

# Flow, capture: card -> left, top, right, bottom in points, on an iPhone 17 Pro.
CARDS = {
    ("4-sommeil", "nuit"): {"nuit": (20, 176, 382, 455), "vfc-et-fc": (20, 562, 382, 736)},
    ("7-grand-texte", "sommeil"): {"nuit-sombre-grand-texte": (20, 176, 382, 780)},
}
SCALE = 3
# A pixel differs above this gap, out of 255; a card above this share of its pixels.
GAP, SHARE = 24, 0.001

captures, flow, update = pathlib.Path(sys.argv[1]), sys.argv[2], "--update" in sys.argv
references = pathlib.Path(__file__).parent / "references"
references.mkdir(exist_ok=True)
failed = False
for (wanted, capture), cards in CARDS.items():
    if wanted != flow:
        continue
    page = Image.open(next(captures.rglob(f"takeScreenshot/{capture}.png"))).convert("RGB")
    for name, box in cards.items():
        card = page.crop([side * SCALE for side in box])
        reference = references / f"{name}.png"
        if update:
            card.save(reference, optimize=True)
            continue
        if not reference.exists():
            print(f"no reference for {name}: UPDATE=1 maestro/run.sh {flow}")
            failed = True
            continue
        gaps = ImageChops.difference(card, Image.open(reference).convert("RGB")).convert("L")
        share = sum(gaps.histogram()[GAP + 1:]) / (card.width * card.height)
        if share > SHARE:
            card.save(captures / f"{name}-new.png")
            print(f"{name} changed: {share:.2%} of its pixels, see {captures}/{name}-new.png")
            failed = True
sys.exit(failed)
