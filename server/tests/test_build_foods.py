import csv
import json
import sqlite3
from pathlib import Path

import duckdb
import pytest

from app.foods import SQLiteFoodSource
from scripts import build_foods

SERVER = Path(__file__).parent.parent

# code: (name, english, sub-group, {constituent: value})
CIQUAL = {
    13005: ("Banane, pulpe, crue", "Banana, pulp, raw", "0204", {"328": "90,5", "25000": "1,06", "31000": "19,7", "40000": "< 0,5"}),
    17270: ("Huile d'olive vierge extra", "Olive oil, extra virgin", "0902", {"328": "900", "25000": "traces", "31000": "0", "40000": "100"}),
    18066: ("Eau minérale", "Mineral water", "0601", {"25003": "0", "31000": "0", "40000": "0"}),
    2000: ("Sans lipides connus", "No known fat", "0204", {"328": "50", "25000": "1", "31000": "10", "40000": "-"}),
}

GOOD = {"energy-kcal": 225, "proteins": 5.4, "carbohydrates": 4.3, "fat": 21}


def product(code, name="Produit", nutriments=GOOD, **other):
    return {
        "code": code,
        "product_name": [{"lang": "main", "text": name}],
        "brands": "Marque, Autre",
        "countries_tags": ["en:france"],
        "nutriments": [{"name": key, "100g": value, "unit": "g"} for key, value in nutriments.items()],
        "serving_quantity": None,
        "serving_size": None,
        "product_quantity_unit": "g",
        "unique_scans_n": 1,
        "obsolete": False,
    } | other


def write_ciqual(folder: Path) -> Path:
    folder.mkdir()
    foods = "".join(
        f"<ALIM><alim_code> {code} </alim_code><alim_nom_fr> {name} </alim_nom_fr>"
        f"<alim_nom_eng> {english} </alim_nom_eng>"
        f"<alim_ssgrp_code> {group} </alim_ssgrp_code></ALIM>"
        for code, (name, english, group, _) in CIQUAL.items()
    )
    values = "".join(
        f"<COMPO><alim_code> {code} </alim_code><const_code> {const} </const_code>"
        f"<teneur> {value.replace('<', '&lt;')} </teneur></COMPO>"
        for code, (_, _, _, constituents) in CIQUAL.items()
        for const, value in constituents.items()
    )
    (folder / "alim_2025_11_03.xml").write_text(f"<TABLE>{foods}</TABLE>", encoding="utf-8")
    (folder / "compo_2025_11_03.xml").write_text(f"<TABLE>{values}</TABLE>", encoding="utf-8")
    return folder


def write_off(path: Path, products: list[dict]) -> Path:
    lines = path.with_suffix(".jsonl")
    lines.write_text("\n".join(json.dumps(item) for item in products), encoding="utf-8")
    columns = """{code: 'VARCHAR', product_name: 'STRUCT(lang VARCHAR, "text" VARCHAR)[]', brands: 'VARCHAR',
        countries_tags: 'VARCHAR[]', nutriments: 'STRUCT("name" VARCHAR, "100g" FLOAT, unit VARCHAR)[]',
        serving_quantity: 'VARCHAR', serving_size: 'VARCHAR', product_quantity_unit: 'VARCHAR',
        unique_scans_n: 'INTEGER', obsolete: 'BOOLEAN'}"""
    duckdb.execute(f"COPY (SELECT * FROM read_json('{lines}', columns={columns})) TO '{path}' (FORMAT parquet)")
    return path


@pytest.fixture
def built(tmp_path: Path):
    def build(products: list[dict], portions: str = "ciqual_code,label,grams\n13005,banane,120\n17270,cuillère à soupe,9\n"):
        (tmp_path / "portions.csv").write_text(portions, encoding="utf-8")
        output = tmp_path / "foods.db"
        build_foods.build(
            write_ciqual(tmp_path / "ciqual"), write_off(tmp_path / "off.parquet", products),
            tmp_path / "portions.csv", output,
        )
        return SQLiteFoodSource(output)

    return build


def test_ciqual_values(built):
    source = built([])
    banana = source.get("ciqual:13005")
    assert (banana.kcal, banana.protein, banana.net_carbs, banana.fat) == (90.5, 1.06, 19.7, 0.25)
    assert [(p.label, p.grams) for p in banana.portions] == [("banane", 120)]
    assert source.get("ciqual:2000") is None  # "-" means unknown
    assert [food.id for food in source.search("banana")] == ["ciqual:13005"]
    assert source.get("ciqual:13005").name == "Banane, pulpe, crue"


def test_ciqual_liquids(built):
    source = built([])
    oil = source.get("ciqual:17270")  # per 100 g in Ciqual, per 100 ml here
    assert (oil.unit, oil.grams_per_ml, oil.kcal, oil.fat, oil.protein) == ("ml", 0.92, 828, 92, 0)
    water = source.get("ciqual:18066")
    assert (water.unit, water.grams_per_ml, water.kcal) == ("ml", 1.0, 0)


@pytest.mark.parametrize("group, name, unit", [
    ("0603", "Vin blanc sec", "ml"),
    ("0602", "Jus d'orange, à base de concentré", "ml"),
    ("0501", "Lait entier, UHT", "ml"),
    ("0501", "Lait en poudre, entier", "g"),
    ("0501", "Lait concentré sucré, entier", "g"),
    ("0602", "Café, moulu", "g"),
    ("0902", "Huile d'olive vierge extra", "ml"),
    ("0902", "Matière grasse végétale solide", "g"),
])
def test_ciqual_units(group, name, unit):
    assert build_foods.ciqual_unit(group, name)[0] == unit


def test_off_keeps_a_complete_french_product(built):
    source = built([product(
        "3017620422003", serving_quantity="30", serving_size="30 g",
        product_name=[{"lang": "main", "text": "Cream cheese"}, {"lang": "fr", "text": "  Fromage  frais "}],
    )])
    food = source.get("off:3017620422003")
    assert (food.name, food.brand, food.source, food.unit) == ("Fromage frais", "Marque", "off", "g")
    assert (food.kcal, food.protein, food.net_carbs, food.fat) == (225, 5.4, 4.3, 21)
    assert [(p.label, p.grams) for p in food.portions] == [("portion", 30)]


@pytest.mark.parametrize("change", [
    {"obsolete": True},
    {"countries_tags": ["en:belgium"]},
    {"product_name": []},
    {"nutriments": {k: v for k, v in GOOD.items() if k != "energy-kcal"}},
    {"nutriments": {k: v for k, v in GOOD.items() if k != "proteins"}},
    {"nutriments": {k: v for k, v in GOOD.items() if k != "carbohydrates"}},
    {"nutriments": {k: v for k, v in GOOD.items() if k != "fat"}},
    {"nutriments": {"energy-kcal": 500, "proteins": 40, "carbohydrates": 40, "fat": 30}},
    {"nutriments": GOOD | {"energy-kcal": 400}},
    {"nutriments": {"energy-kcal": 41.1, "proteins": 9.0, "carbohydrates": 3.4, "fat": 0.1}},
    {"nutriments": GOOD | {"fat": -1}},
])
def test_off_drops_incomplete_or_incoherent_products(built, change):
    if isinstance(change.get("nutriments"), dict):
        record = product("1", nutriments=change["nutriments"])
    else:
        record = product("1", **change)
    assert built([record]).get("off:1") is None


def test_off_energy_from_kilojoules_fibre_and_alcohol(built):
    source = built([
        product("1", nutriments={"energy-kj": 941.4, "proteins": 5.4, "carbohydrates": 4.3, "fat": 21}),
        product("2", nutriments={"energy-kcal": 200, "proteins": 15, "carbohydrates": 20, "fat": 4, "fiber": 40}),
        product("3", product_quantity_unit="ml",
                nutriments={"energy-kcal": 43, "proteins": 0.5, "carbohydrates": 3, "fat": 0, "alcohol": 5}),
    ])
    assert source.get("off:1").kcal == 225
    assert source.get("off:2").kcal == 200  # fibre explains the gap with 4/4/9
    beer = source.get("off:3")
    assert (beer.unit, beer.alcohol) == ("ml", 3.95)  # % vol becomes grams


def test_off_names_are_cleaned(built):
    food = built([product("1", name="Huile d\\'olive &quot;bio&quot;")]).get("off:1")
    assert food.name == "Huile d'olive \"bio\""


def test_off_oil_is_counted_per_100_ml(built):
    oil = {"energy-kcal": 900, "proteins": 0, "carbohydrates": 0, "fat": 100}
    food = built([product("1", name="Huile de colza", nutriments=oil, serving_quantity="10")]).get("off:1")
    assert (food.unit, food.grams_per_ml, food.kcal, food.fat) == ("ml", 0.92, 828, 92)
    assert food.portions[0].grams == 9.2


def test_meta_and_no_temporary_file(built, tmp_path):
    built([product("1")])
    with sqlite3.connect(tmp_path / "foods.db") as db:
        meta = dict(db.execute("SELECT key, value FROM meta"))
    assert "ODbL" in meta["licences"] and "CC-BY" in meta["licences"] and meta["built_at"]
    assert [path.name for path in tmp_path.glob("foods.db*")] == ["foods.db"]


def test_portions_file_is_well_formed():
    with (SERVER / "data/portions.csv").open(encoding="utf-8") as file:
        rows = list(csv.DictReader(file))
    assert len({row["ciqual_code"] for row in rows}) >= 90
    assert all(0 < float(row["grams"]) <= 1000 and 0 < len(row["label"]) <= 60 for row in rows)
    assert len({(row["ciqual_code"], row["label"]) for row in rows}) == len(rows)


def test_portions_codes_exist_in_the_built_database():
    database = SERVER / "build/foods.db"
    if not database.is_file():
        pytest.skip("no built database")
    with (SERVER / "data/portions.csv").open(encoding="utf-8") as file:
        codes = {f"ciqual:{row['ciqual_code']}" for row in csv.DictReader(file)}
    source = SQLiteFoodSource(database)
    assert sorted(code for code in codes if source.get(code) is None) == []
