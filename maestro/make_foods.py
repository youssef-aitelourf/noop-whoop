#!/usr/bin/env python3
"""Writes a tiny food database for the flows, where the real foods.db is not available (GitHub).

make_foods.py <new file>, with server/requirements-dev.txt
The real one is never published (see server/README.md). Here only the names are real: every figure is made up.
"""
import pathlib
import sys

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent.parent / "server"))
from app.schemas import Food, Portion  # noqa: E402
from scripts.build_foods import write_database  # noqa: E402

output = pathlib.Path(sys.argv[1])
if output.exists():
    sys.exit(f"{output} exists already: it may be the real database, it is left as it is")


def food(code, name, kcal, protein, net_carbs, fat, portion):
    return Food(
        id=f"ciqual:{code}", source="ciqual", name=name, kcal=kcal, protein=protein, net_carbs=net_carbs, fat=fat,
        portions=[Portion(label=portion, grams=100)],
    )


output.parent.mkdir(parents=True, exist_ok=True)
print(write_database(output, [
    # Flow 6 and seed_server.py look for this one.
    (food(13005, "Banane, chair sans peau, crue", 90, 1, 20, 0.5, "banane"), 3),
    (food(1, "Pain complet", 240, 9, 45, 2, "tranche"), 2),
    (food(2, "Riz blanc, cuit", 130, 3, 28, 0.5, "bol"), 1),
]))
