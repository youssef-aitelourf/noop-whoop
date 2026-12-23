"""Shift-left regression tests for audit findings (sentences, meals, foods, custom_foods, deps, restore_check)."""

from app.foods import _kcal_incoherent
from app.schemas import Food, Portion
from app.sentences import ReadItem, _in_plain_unit, _matching_portion, _proposed, CurrentItem
from scripts.restore_check import RECENT_TABLES, TABLES


def _item(**kwargs) -> ReadItem:
    defaults = dict(keep=None, name="test", brand=None, amount=1, unit="g", piece_name=None, grams_each=100, meal=None)
    defaults.update(kwargs)
    return ReadItem(**defaults)


def test_proposed_clamping_keeps_quantity_and_grams_in_sync() -> None:
    item = _item(name="pommes de terre", amount=6, unit="kg")
    proposed = _proposed(item, None, [])
    assert proposed.grams == 5000.0
    assert proposed.quantity == 5000.0
    assert proposed.portion_label == "g"


def test_matching_portion_does_not_match_substring_of_food_name() -> None:
    compote = Food(
        id="ciqual:1",
        name="Compote de pomme",
        source="ciqual",
        unit="g",
        kcal=70,
        protein=0.3,
        net_carbs=15,
        fat=0.1,
        portions=[Portion(label="gourde", grams=90)],
    )
    # "pot" is a substring of "compote" but NOT a word in "compote de pomme"
    assert _matching_portion(compote, "pot") is None
    assert _matching_portion(compote, "") is None
    assert _matching_portion(compote, "gourde") == Portion(label="gourde", grams=90)


def test_in_plain_unit_guards_zero_grams_per_ml_and_clamps_quantity() -> None:
    drink = Food(
        id="custom:1",
        name="Boisson test",
        source="custom",
        unit="ml",
        grams_per_ml=0.0,
        kcal=40,
        protein=0,
        net_carbs=10,
        fat=0,
    )
    proposed = _proposed(_item(name="boisson test", amount=200, unit="ml"), drink, [])
    replaced = CurrentItem(
        query="boisson test",
        food_id="custom:1",
        quantity=1,
        portion_label="verre",
        grams=5000,
        estimated=False,
    )
    updated = _in_plain_unit(proposed, _item(name="boisson test", amount=2, unit="piece"), replaced)
    assert updated.grams == 5000.0
    assert updated.quantity <= 10000


def test_kcal_incoherent_flags_kj_as_kcal_inflation() -> None:
    row = {"source": "off", "kcal": 400.0, "protein": 5.0, "net_carbs": 12.0, "fat": 3.0, "alcohol": 0.0}
    assert _kcal_incoherent(row) is True


def test_delete_missing_custom_food_does_not_remove_ciqual_favorite(client, foods) -> None:
    food_id = next(iter(foods.by_id.keys()))
    assert client.put(f"/v1/favorites/{food_id}").status_code == 204
    res = client.delete(f"/v1/custom-foods/{food_id}")
    assert res.status_code == 404
    favs = client.get("/v1/favorites").json()
    assert any(f["id"] == food_id for f in favs)


def test_restore_check_includes_coach_log_and_removed_entries() -> None:
    assert "coach_log" in TABLES
    assert "removed_entries" in TABLES
    assert "coach_log" in RECENT_TABLES
    assert "removed_entries" in RECENT_TABLES
