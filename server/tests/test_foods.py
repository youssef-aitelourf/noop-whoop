import sqlite3
from concurrent.futures import ThreadPoolExecutor

import pytest
from fastapi.testclient import TestClient

from app.foods import EmptyFoodSource, SQLiteFoodSource, normalize, open_food_source
from app.main import create_app
from app.schemas import Food, Portion
from tests.conftest import sign_in
from scripts import build_foods


def food(food_id, name, brand=None, portions=()):
    return Food(
        id=food_id, source=food_id.split(":")[0], name=name, brand=brand,
        kcal=100, protein=5, net_carbs=10, fat=4, portions=list(portions),
    )


# (food, popularity)
FOODS = [
    (food("ciqual:1", "Yaourt à la grecque, nature"), 5),
    (food("ciqual:2", "Yaourt au lait entier, nature"), 9),
    (food("ciqual:3", "Oeuf, cru", portions=[Portion(label="œuf", grams=55)]), 3),
    (food("ciqual:4", "Riz blanc, cuit"), 2),
    (food("ciqual:5", "Gâteau de riz"), 0),
    (food("off:1", "Yaourt grec", "Exemple"), 50),
    (food("off:2", "Yaourt à la grecque", "Autre"), 900),
    (food("off:3", "Original", "Philadelphia"), 700),
    (food("off:4", "Philadelphia ail et fines herbes", "Philadelphia"), 40),
    (food("off:5", "Cheesecake au Philadelphia", "Gourmand"), 5000),
    (food("off:6", "Œufs frais plein air", "Ferme"), 100),
]


@pytest.fixture
def database(tmp_path):
    path = tmp_path / "foods.db"
    build_foods.write_database(path, FOODS)
    return path


@pytest.fixture
def source(database):
    return SQLiteFoodSource(database)


def ids(results):
    return [item.id for item in results]


def test_normalize():
    assert normalize("Œufs à la Crème, d'ici !") == "oeuf a la creme d ici"
    assert normalize("Yaourts grecs, riz, noix") == "yaourt grec riz noi"
    assert normalize('"*():^-') == ""


def test_get(source):
    assert source.get("ciqual:3") == FOODS[2][0]
    assert source.get("off:999") is None


@pytest.mark.parametrize("query", ["yaourt grec", "yaourts grecs", "YAOURT  GREC", "grec yaourt"])
def test_greek_yogurt(source, query):
    results = ids(source.search(query))
    assert results[0] == "ciqual:1"  # basic food first
    assert results[1:3] == ["off:2", "off:1"]  # then the most scanned


@pytest.mark.parametrize("query", ["oeuf", "œuf", "Œufs", "oeu"])
def test_eggs(source, query):
    assert ids(source.search(query)) == ["ciqual:3", "off:6"]


def test_name_that_starts_with_the_query_wins(source):
    assert ids(source.search("riz")) == ["ciqual:4", "ciqual:5"]


def test_basic_food_with_words_apart_beats_brand_products(tmp_path):
    path = tmp_path / "bread.db"
    build_foods.write_database(path, [
        (food("off:1", "Pain complet aux noix", "Exemple"), 900),
        (food("ciqual:1", "Pain de mie complet"), 0),
        (food("ciqual:2", "Farine pour pain complet"), 0),
    ])
    assert ids(SQLiteFoodSource(path).search("pain complet")) == ["ciqual:1", "off:1", "ciqual:2"]


def test_another_word_is_not_an_ending(tmp_path):
    path = tmp_path / "milk.db"
    build_foods.write_database(path, [
        (food("ciqual:1", "Laitue, crue"), 9),
        (food("off:1", "Lait entier", "Exemple"), 5),
    ])
    assert ids(SQLiteFoodSource(path).search("lait")) == ["off:1", "ciqual:1"]


def test_common_basic_food_found_after_its_family_name(tmp_path):
    path = tmp_path / "steak.db"
    build_foods.write_database(path, [
        (food("off:1", "Steak haché", "Exemple"), 900),
        (food("ciqual:1", "Boeuf, steak haché 15% MG cuit"), 5),
        (food("ciqual:2", "Sauce pour steak haché"), 0),
    ])
    assert ids(SQLiteFoodSource(path).search("steak haché")) == ["ciqual:1", "off:1", "ciqual:2"]


def test_common_basic_food_first(source):
    assert ids(source.search("yaourt"))[:2] == ["ciqual:2", "ciqual:1"]


def test_brand_search_most_scanned_first(source):
    assert ids(source.search("philadelphia")) == ["off:3", "off:4", "off:5"]


def test_falls_back_to_any_word(source):
    assert ids(source.search("philadelphia saumon"))[0] == "off:3"
    assert source.search("xyzzy") == []


@pytest.mark.parametrize("query", [
    "", " ", '"', "*", "a", "é", '"yaourt', "yaourt*", "AND", "OR NOT", "NEAR(", "name:riz", "^riz", "-riz",
    "d'", "l'", "😀", "\x00", "a" * 500, "riz " * 100,
])
def test_no_query_raises(source, query):
    assert isinstance(source.search(query), list)


def test_single_character_is_empty(source):
    assert source.search("y") == []


def test_limit(source):
    assert len(source.search("yaourt", limit=2)) == 2


def test_read_only_and_usable_from_threads(source):
    with pytest.raises(sqlite3.OperationalError):
        source._connection().execute("DELETE FROM foods")
    with ThreadPoolExecutor(8) as pool:
        results = list(pool.map(lambda _: ids(source.search("riz")), range(50)))
    assert results == [["ciqual:4", "ciqual:5"]] * 50


def test_open_food_source(tmp_path, database):
    assert isinstance(open_food_source(str(database)), SQLiteFoodSource)
    assert isinstance(open_food_source(str(tmp_path / "absent.db")), EmptyFoodSource)


@pytest.fixture
def api(settings, database):
    app = create_app(settings, SQLiteFoodSource(database))
    return sign_in(app, app.state.store, "alice@example.com")


def test_search_route(api):
    response = api.get("/v1/foods/search", params={"q": "œuf", "limit": 1})
    assert response.status_code == 200
    assert [item["id"] for item in response.json()] == ["ciqual:3"]
    assert response.json()[0]["portions"] == [{"label": "œuf", "grams": 55}]
    assert api.get("/v1/foods/search", params={"q": '"*'}).json() == []


def test_culinary_synonyms_find_potato_and_chicken_breast(tmp_path):
    path = tmp_path / "synonyms.db"
    build_foods.write_database(path, [
        (food("ciqual:1", "Pomme de terre, sans peau, crue"), 10),
        (food("ciqual:2", "Patate douce, crue"), 10),
        (food("ciqual:3", "Poulet, filet sans peau grillé/poêlé"), 20),
        (food("off:1", "Poitrine de poulet", "Charcuterie"), 5),
        (food("off:2", "Croustillant Chocolat", "Bjorg"), 100),
    ])
    src = SQLiteFoodSource(path)
    assert ids(src.search("patate crue"))[0] == "ciqual:1"
    assert ids(src.search("patate douce crue"))[0] == "ciqual:2"
    assert ids(src.search("poitrine de poulet"))[0] == "ciqual:3"
    assert ids(src.search("crunchy chocolate bjorg"))[0] == "off:2"


def test_coherent_off_kcal_ranks_above_underreported_duplicate(tmp_path):
    path = tmp_path / "skyr.db"
    bad = Food(id="off:bad", source="off", name="Skyr nature", brand="Danone", kcal=41.1, protein=9.0, net_carbs=3.4, fat=0.1)
    good = Food(id="off:good", source="off", name="Skyr nature", brand="Danone", kcal=57.0, protein=10.0, net_carbs=3.9, fat=0.2)
    build_foods.write_database(path, [(bad, 200), (good, 50)])
    results = SQLiteFoodSource(path).search("skyr nature danone")
    assert [item.id for item in results] == ["off:good"]


@pytest.mark.parametrize("limit", [0, 61])
def test_search_limit_bounds(api, limit):
    assert api.get("/v1/foods/search", params={"q": "riz", "limit": limit}).status_code == 422


def test_food_route(api):
    assert api.get("/v1/foods/ciqual:3").json()["name"] == "Oeuf, cru"
    missing = api.get("/v1/foods/off:999")
    assert (missing.status_code, missing.json()["detail"]) == (404, "Aliment introuvable.")


def test_routes_need_a_session(settings, database):
    client = TestClient(create_app(settings, SQLiteFoodSource(database)))
    assert client.get("/v1/foods/search?q=riz").status_code == 401
    assert client.get("/v1/foods/ciqual:3").status_code == 401


@pytest.fixture
def numbered(tmp_path):
    path = tmp_path / "numbers.db"
    build_foods.write_database(path, [
        (food("ciqual:1", "Boeuf, steak haché 15% MG cru"), 90),
        (food("ciqual:2", "Boeuf, steak haché 5% MG cru"), 10),
        (food("ciqual:3", "Lait à 1,5% de matière grasse"), 80),
        (food("ciqual:4", "Skyr 0%"), 0),
        (food("ciqual:5", "Banane, crue"), 9),
        (food("ciqual:6", "Poulet, filet, cru"), 9),
        (food("ciqual:7", "Lait entier"), 9),
        (food("off:1", "Steak haché 50% végétal"), 5000),
        (food("off:2", "Bannane"), 3),
        (food("off:3", "Oeufs surprise 2", "Ferme"), 100),
        (food("ciqual:8", "Oeuf, cru"), 9),
        (food("ciqual:9", "Lait à 5%"), 1),
        (food("off:4", "Original", "Banene"), 1),
    ])
    return SQLiteFoodSource(path)


@pytest.mark.parametrize("query, first", [
    ("steak haché 5%", "ciqual:2"), ("steak haché 15%", "ciqual:1"), ("skyr 0%", "ciqual:4"),
    ("lait 1,5%", "ciqual:3"), ("lait 1.5", "ciqual:3"),
])
def test_the_number_asked_for_comes_first(numbered, query, first):
    assert ids(numbered.search(query))[0] == first


def test_a_number_is_a_whole_word(numbered):
    # "5" is not "50", nor the end of "1,5".
    assert ids(numbered.search("steak haché 5%"))[0] == "ciqual:2"
    assert ids(numbered.search("lait 5%"))[0] == "ciqual:9"


def test_a_number_nobody_has_still_gives_results(numbered):
    assert set(ids(numbered.search("steak haché 7%"))) == {"ciqual:1", "ciqual:2", "off:1"}


def test_a_count_of_pieces_is_not_a_number_to_find(numbered):
    assert ids(numbered.search("2 oeufs"))[0] == "ciqual:8"


def test_a_typing_mistake_is_corrected_and_the_typed_word_kept(numbered):
    assert ids(numbered.search("bannane")) == ["ciqual:5", "off:2"]
    # "chiken" is one letter from the English "chicken", then translated.
    assert ids(numbered.search("chiken"))[0] == "ciqual:6"
    assert numbered._corrected("banan") == "banan"  # the start of a known word


def test_a_brand_is_not_corrected(numbered):
    # "banene" is one letter from "banane", but it is a brand.
    assert ids(numbered.search("banene")) == ["off:4"]
