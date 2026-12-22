"""Builds foods.db from the Ciqual XML files (Anses) and the Open Food Facts Parquet file.

From `server/`:  python -m scripts.build_foods --ciqual build/ciqual2025 --off-cache build/off-fr.parquet

Both sources are untrusted data: they are only read, never run.
"""

import argparse
import csv
import datetime as dt
import html
import math
import os
import re
import sqlite3
import urllib.request
import xml.etree.ElementTree as ET
from collections.abc import Iterable, Iterator
from pathlib import Path

import duckdb

from app.foods import normalize, significant
from app.schemas import Food, Portion

OFF_URL = "https://huggingface.co/datasets/openfoodfacts/product-database/resolve/main/food.parquet"
LICENCES = (
    "Table Ciqual 2025 (Anses), doi:10.5281/zenodo.17550133, CC-BY 4.0. "
    "Open Food Facts, https://world.openfoodfacts.org, ODbL 1.0."
)
NUTRIMENTS = ("energy-kcal", "energy-kj", "proteins", "carbohydrates", "fat", "alcohol", "fiber")
OIL_GRAMS_PER_ML = 0.92

# Ciqual constituents. The second code of a pair is used when the first one is unknown.
KCAL = ("328", "333")
PROTEIN = ("25000", "25003")
CARBS = ("31000",)
FAT = ("40000",)
ALCOHOL = ("60000",)

Entry = tuple[Food, int] | tuple[Food, int, str]  # a food, its popularity, and an optional English name


def number(text: str | None) -> float | None:
    """Reads a Ciqual value: "59,7", "< 0,5" (half of it), "traces" (0), "-" (unknown)."""
    text = (text or "").strip().replace(",", ".")
    if text == "traces":
        return 0.0
    half = text.startswith("<")
    try:
        value = float(text.lstrip("< "))
    except ValueError:
        return None
    if not math.isfinite(value) or value < 0:
        return None
    return value / 2 if half else value


def computed_kcal(protein: float, carbs: float, fat: float, alcohol: float) -> float:
    return 4 * protein + 4 * carbs + 9 * fat + 7 * alcohol


def read_portions(path: Path) -> dict[str, list[Portion]]:
    portions: dict[str, list[Portion]] = {}
    with path.open(encoding="utf-8") as file:
        for row in csv.DictReader(file):
            portion = Portion(label=row["label"], grams=float(row["grams"]))
            portions.setdefault(f"ciqual:{row['ciqual_code']}", []).append(portion)
    return portions


def ciqual_unit(group: str, name: str) -> tuple[str, float]:
    """Unit and density: oils, drinks and milks are measured in millilitres."""
    words = normalize(name).split()
    if group in ("0902", "0904") and words[0] == "huile":
        return "ml", OIL_GRAMS_PER_ML
    dry = {"poudre", "soluble", "moulu", "grain", "feuille"}
    if words[0] == "lait":
        dry.add("concentre")
    if group in ("0501", "0601", "0602", "0603") and not dry.intersection(words):
        return "ml", 1.0
    return "g", 1.0


def per_unit(value: float, density: float) -> float:
    return round(value * density, 2)


def read_ciqual(folder: Path, portions: dict[str, list[Portion]]) -> list[Entry]:
    values: dict[str, dict[str, float]] = {}
    wanted = {*KCAL, *PROTEIN, *CARBS, *FAT, *ALCOHOL}
    for _, element in ET.iterparse(next(folder.glob("compo_*.xml"))):
        if element.tag != "COMPO":
            continue
        constituent = element.findtext("const_code", "").strip()
        value = number(element.findtext("teneur"))
        if constituent in wanted and value is not None:
            values.setdefault(element.findtext("alim_code", "").strip(), {})[constituent] = value
        element.clear()

    # The order of portions.csv says which basic foods are the most common.
    popularity = {food_id: len(portions) - index for index, food_id in enumerate(portions)}
    entries = []
    for element in ET.parse(next(folder.glob("alim_[0-9]*.xml"))).getroot():
        code = element.findtext("alim_code", "").strip()
        name = " ".join(element.findtext("alim_nom_fr", "").split())
        english = " ".join(element.findtext("alim_nom_eng", "").split())
        found = values.get(code, {})
        first = {
            key: next((found[c] for c in codes if c in found), None)
            for key, codes in (("kcal", KCAL), ("protein", PROTEIN), ("carbs", CARBS), ("fat", FAT), ("alcohol", ALCOHOL))
        }
        protein, carbs, fat = first["protein"], first["carbs"], first["fat"]
        if not name or protein is None or carbs is None or fat is None:
            continue
        alcohol = first["alcohol"] or 0.0
        kcal = first["kcal"] if first["kcal"] is not None else computed_kcal(protein, carbs, fat, alcohol)
        unit, density = ciqual_unit(element.findtext("alim_ssgrp_code", "").strip(), name)
        food_id = f"ciqual:{code}"
        food = Food(
            id=food_id, source="ciqual", name=name,
            kcal=per_unit(kcal, density), protein=per_unit(protein, density),
            net_carbs=per_unit(carbs, density), fat=per_unit(fat, density),
            alcohol=per_unit(alcohol, density), unit=unit, grams_per_ml=density,
            portions=portions.get(food_id, []),
        )
        entries.append((food, popularity.get(food_id, 0), english))
    return entries


def resolve(url: str) -> str:
    """Follows the redirect once. Hugging Face limits calls to its own address, and each range read
    would count as one; the signed address it redirects to (valid about an hour) is not limited so."""
    with urllib.request.urlopen(urllib.request.Request(url, headers={"Range": "bytes=0-0"}), timeout=60) as answer:
        return answer.geturl()


def extract_off(source: str, destination: Path) -> None:
    """Keeps the products sold in France, and only the columns used here. Reads remote files by range."""
    db = open_duckdb()
    if source.startswith("http"):
        db.execute("INSTALL httpfs; LOAD httpfs")
        db.execute("SET http_retries = 5; SET http_retry_wait_ms = 2000; SET http_retry_backoff = 2")
        db.execute("SET http_timeout = 120; SET enable_http_metadata_cache = true")
        source = resolve(source)
    names = ", ".join(f"'{name}'" for name in NUTRIMENTS)
    partial = destination.with_name(destination.name + ".partial")
    db.execute(
        f"""COPY (
            SELECT code, product_name, brands, countries_tags,
                   list_transform(list_filter(nutriments, lambda n: n.name IN ({names})),
                                  lambda n: {{'name': n.name, '100g': n."100g", 'unit': n.unit}}) AS nutriments,
                   serving_quantity, serving_size, product_quantity_unit, unique_scans_n, obsolete
            FROM read_parquet(?)
            WHERE list_contains(countries_tags, 'en:france') AND obsolete IS NOT TRUE
        ) TO '{quoted(partial)}' (FORMAT parquet, COMPRESSION zstd)""",
        [source],
    )
    db.close()
    os.replace(partial, destination)


def open_duckdb() -> duckdb.DuckDBPyConnection:
    db = duckdb.connect()
    db.execute("SET memory_limit = '4GB'; SET preserve_insertion_order = false")
    return db


def quoted(path: Path) -> str:
    return str(path).replace("'", "''")


def read_off(path: Path, min_scans: int = 0) -> Iterator[Entry]:
    """Products from the extracted file, the most scanned first."""
    db = open_duckdb()
    cursor = db.execute(
        f"""SELECT * FROM read_parquet('{quoted(path)}')
            WHERE list_contains(countries_tags, 'en:france') AND obsolete IS NOT TRUE
                  AND coalesce(unique_scans_n, 0) >= ?
            ORDER BY coalesce(unique_scans_n, 0) DESC, code""",
        [min_scans],
    )
    columns = [column[0] for column in cursor.description]
    while batch := cursor.fetchmany(10_000):
        for values in batch:
            record = dict(zip(columns, values))
            food = off_food(record)
            if food:
                yield food, record["unique_scans_n"] or 0
    db.close()


def clean(text: str | None, length: int) -> str:
    text = html.unescape(text or "").replace("\\'", "'").replace('\\"', '"')
    return " ".join(text.split())[:length].strip()


def off_food(record: dict) -> Food | None:
    """One product, or None when it is incomplete or incoherent."""
    code = (record["code"] or "").strip()
    texts = {item["lang"]: clean(item["text"], 200) for item in record["product_name"] or []}
    name = next((text for text in (texts.get("fr"), texts.get("main"), *texts.values()) if text), "")
    if not re.fullmatch(r"[0-9A-Za-z_-]{1,40}", code) or not normalize(name):
        return None

    values = {}
    for item in record["nutriments"] or []:
        value = item["100g"]
        if value is not None and math.isfinite(value):
            values[item["name"]] = value
    kcal = values.get("energy-kcal")
    if kcal is None and "energy-kj" in values:
        kcal = values["energy-kj"] / 4.184
    protein, carbs, fat = (values.get(key) for key in ("proteins", "carbohydrates", "fat"))
    if kcal is None or protein is None or carbs is None or fat is None:
        return None
    alcohol = values.get("alcohol", 0) * 0.789  # given in % vol
    fiber = max(values.get("fiber", 0), 0)
    if min(kcal, protein, carbs, fat, alcohol) < 0 or kcal > 930 or protein + carbs + fat > 105:
        return None
    # Fibre also brings about 2 kcal per gram: without it, bran and the like would be refused.
    computed = computed_kcal(protein, carbs, fat, alcohol)
    gaps = [(abs(kcal - energy), energy) for energy in (computed, computed + 2 * fiber)]
    if all(gap > 20 and gap > 0.25 * energy for gap, energy in gaps):
        return None
    if computed > 10 and kcal < computed * 0.85 and (computed - kcal) > 8:
        return None

    unit = "ml" if (record["product_quantity_unit"] or "").lower() in ("ml", "l") else "g"
    density = 1.0
    per_100_factor = 1.0
    if normalize(name).split()[0] == "huile" and fat >= 80:
        unit, density = "ml", OIL_GRAMS_PER_ML
        if fat > 95:  # labelled per 100 g
            per_100_factor = OIL_GRAMS_PER_ML

    portions = []
    try:
        quantity = float(record["serving_quantity"] or "")
    except ValueError:
        quantity = 0
    if 1 <= quantity <= 1000:
        portions = [Portion(label="portion", grams=round(quantity * density, 1))]

    return Food(
        id=f"off:{code}", source="off", name=name,
        brand=clean((record["brands"] or "").split(",")[0], 80) or None,
        kcal=per_unit(kcal, per_100_factor), protein=per_unit(protein, per_100_factor),
        net_carbs=per_unit(carbs, per_100_factor), fat=per_unit(fat, per_100_factor),
        alcohol=per_unit(alcohol, per_100_factor), unit=unit, grams_per_ml=density, portions=portions,
    )


SCHEMA = """
CREATE TABLE foods (
    rowid INTEGER PRIMARY KEY,
    id TEXT NOT NULL UNIQUE,
    source TEXT NOT NULL,
    name TEXT NOT NULL,
    brand TEXT,
    kcal REAL NOT NULL,
    protein REAL NOT NULL,
    net_carbs REAL NOT NULL,
    fat REAL NOT NULL,
    alcohol REAL NOT NULL,
    unit TEXT NOT NULL,
    grams_per_ml REAL NOT NULL,
    popularity INTEGER NOT NULL,
    search_text TEXT NOT NULL,
    search_brand TEXT NOT NULL
);
CREATE TABLE portions (
    food_id TEXT NOT NULL, position INTEGER NOT NULL, label TEXT NOT NULL, grams REAL NOT NULL,
    PRIMARY KEY (food_id, position)
) WITHOUT ROWID;
CREATE VIRTUAL TABLE foods_fts USING fts5(name, brand, content='', prefix='2 3 4');
CREATE TABLE meta (key TEXT PRIMARY KEY, value TEXT NOT NULL);
"""


def insertion_order(entry: Entry) -> tuple:
    food, popularity = entry[0], entry[1]
    return (food.source != "ciqual", -popularity, len(significant(normalize(food.name).split())), food.name, food.id)


def write_database(path: Path, entries: Iterable[Entry]) -> dict[str, int]:
    """Writes under a temporary name, then renames. Row ids must follow `insertion_order`,
    so `entries` are sorted here unless they already come in that order (a generator)."""
    if isinstance(entries, list):
        entries = sorted(entries, key=insertion_order)
    partial = path.with_name(path.name + ".partial")
    partial.unlink(missing_ok=True)
    db = sqlite3.connect(partial)
    db.executescript(SCHEMA)
    counts = {"ciqual": 0, "off": 0}
    for entry in entries:
        food, popularity = entry[0], entry[1]
        also = entry[2] if len(entry) > 2 else ""
        search_text = normalize(" ".join(part for part in (food.name, also) if part))
        search_brand = normalize(food.brand or "")
        values = food.model_dump(exclude={"portions"}) | {
            "popularity": popularity, "search_text": search_text, "search_brand": search_brand
        }
        cursor = db.execute(
            f"INSERT OR IGNORE INTO foods ({', '.join(values)}) VALUES ({', '.join('?' * len(values))})",
            list(values.values()),
        )
        if not cursor.rowcount:
            continue
        counts[food.source] += 1
        db.execute(
            "INSERT INTO foods_fts (rowid, name, brand) VALUES (?, ?, ?)", (cursor.lastrowid, search_text, search_brand)
        )
        db.executemany(
            "INSERT INTO portions VALUES (?, ?, ?, ?)",
            [(food.id, position, portion.label, portion.grams) for position, portion in enumerate(food.portions)],
        )
    db.executemany(
        "INSERT INTO meta VALUES (?, ?)",
        [
            ("built_at", dt.datetime.now(dt.UTC).isoformat(timespec="seconds")),
            ("sources", f"ciqual={counts['ciqual']}, off={counts['off']}"),
            ("licences", LICENCES),
        ],
    )
    db.execute("INSERT INTO foods_fts (foods_fts) VALUES ('optimize')")
    db.commit()
    db.execute("VACUUM")
    db.close()
    os.replace(partial, path)
    return counts


def build(ciqual: Path, off: str | Path, portions: Path, output: Path,
          off_cache: Path | None = None, min_scans: int = 0) -> dict[str, int]:
    output.parent.mkdir(parents=True, exist_ok=True)
    cache = off_cache or output.with_name("off-fr.parquet")
    if off_cache is None or not cache.is_file():
        print(f"Reading Open Food Facts from {off}", flush=True)
        extract_off(str(off), cache)
    basic = sorted(read_ciqual(ciqual, read_portions(portions)), key=insertion_order)
    print(f"Ciqual: {len(basic)} foods. Writing {output}", flush=True)

    def entries() -> Iterator[Entry]:
        yield from basic
        yield from read_off(cache, min_scans)

    counts = write_database(output, entries())
    if off_cache is None:
        cache.unlink()
    return counts


def main() -> None:
    server = Path(__file__).resolve().parent.parent
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--ciqual", type=Path, required=True, help="folder with the Ciqual XML files")
    parser.add_argument("--off", default=OFF_URL, help="Open Food Facts Parquet file or URL")
    parser.add_argument("--off-cache", type=Path, help="keep the extracted French products here, and reuse them")
    parser.add_argument("--portions", type=Path, default=server / "data/portions.csv")
    parser.add_argument("--output", type=Path, default=server / "build/foods.db")
    parser.add_argument("--min-scans", type=int, default=0)
    args = parser.parse_args()
    counts = build(args.ciqual, args.off, args.portions, args.output, args.off_cache, args.min_scans)
    print(f"Done: {counts}, {args.output.stat().st_size / 1e6:.0f} MB", flush=True)


if __name__ == "__main__":
    main()
