from datetime import UTC, datetime, timedelta
from uuid import uuid4

import pytest

from app import meals
from app.schemas import Food
from tests.conftest import BREAD, CREAM_CHEESE

MILK = Food(
    id="off:3", source="off", name="Huile", unit="ml", grams_per_ml=0.92,
    kcal=828, protein=0, net_carbs=0, fat=92,
)


def today():
    return datetime.now(UTC).date()


def entry(**changes):
    day = today()
    body = {
        "id": str(uuid4()),
        "date": day.isoformat(),
        "meal": "breakfast",
        "eaten_at": f"{day}T08:00:00Z",
        "food_id": CREAM_CHEESE.id,
        "quantity": 1,
        "portion_label": "portion",
        "grams": 30,
    }
    return body | changes


def add(client, **changes):
    answer = client.post("/v1/entries", json=entry(**changes))
    assert answer.status_code == 201, answer.text
    return answer.json()


def day_of(client, day=None):
    answer = client.get(f"/v1/days/{day or today()}")
    assert answer.status_code == 200, answer.text
    return answer.json()


def test_an_entry_takes_its_values_from_the_food(client):
    saved = add(client)
    assert saved["food_name"] == CREAM_CHEESE.name
    assert saved["brand"] == "Exemple"
    assert saved["source"] == "off"
    assert saved["nutrients"] == {"kcal": 67.5, "protein": 1.62, "net_carbs": 1.29, "fat": 6.3, "alcohol": 0}
    assert saved["per_100"]["kcal"] == 225
    day = day_of(client)
    assert day["entries"] == [saved]
    assert day["totals"] == saved["nutrients"]
    assert day["goal"] is None


def test_an_empty_day(client):
    assert day_of(client) == {
        "date": today().isoformat(),
        "entries": [],
        "totals": {"kcal": 0, "protein": 0, "net_carbs": 0, "fat": 0, "alcohol": 0},
        "goal": None,
    }


def test_liquid_values_are_kept_for_100_grams(client, foods):
    foods.by_id[MILK.id] = MILK
    saved = add(client, food_id=MILK.id, grams=92)
    assert saved["per_100"]["kcal"] == 900
    assert saved["nutrients"]["kcal"] == 828
    assert saved["nutrients"]["fat"] == 92


def test_totals_are_rounded_after_the_sum(client, foods):
    foods.by_id["off:4"] = CREAM_CHEESE.model_copy(update={"id": "off:4", "kcal": 0.4})
    for _ in range(3):
        assert add(client, food_id="off:4", grams=1)["nutrients"]["kcal"] == 0
    assert day_of(client)["totals"]["kcal"] == 0.01


def test_unknown_food(client):
    assert client.post("/v1/entries", json=entry(food_id="off:999")).status_code == 404
    assert day_of(client)["entries"] == []


def test_a_food_that_left_the_database_can_be_added_again_from_a_saved_entry(client, foods):
    first = add(client)
    del foods.by_id[CREAM_CHEESE.id]
    again = add(client, grams=60, quantity=2)
    assert again["food_name"] == first["food_name"]
    assert again["per_100"] == first["per_100"]
    assert again["nutrients"]["kcal"] == 135
    assert len(day_of(client)["entries"]) == 2


def test_undo_puts_back_the_only_entry_of_a_food_that_left_the_database(client, foods):
    saved = add(client)
    assert client.delete(f"/v1/entries/{saved['id']}").status_code == 204
    del foods.by_id[CREAM_CHEESE.id]
    restored = add(client, food_id=CREAM_CHEESE.id, grams=saved["grams"])
    assert restored["food_name"] == saved["food_name"]
    assert restored["per_100"] == saved["per_100"]
    assert restored["nutrients"] == saved["nutrients"]
    assert day_of(client)["entries"] == [restored]


@pytest.mark.parametrize("grams", [0, 6000])
def test_grams_out_of_range(client, grams):
    assert client.post("/v1/entries", json=entry(grams=grams)).status_code == 422


def test_the_same_add_sent_twice_gives_one_line(client, foods):
    body = entry()
    first = client.post("/v1/entries", json=body)
    foods.by_id.clear()
    second = client.post("/v1/entries", json=body | {"grams": 500, "id": body["id"].upper()})
    assert (first.status_code, second.status_code) == (201, 200)
    assert second.json() == first.json()
    assert day_of(client)["entries"] == [first.json()]


def test_a_meal_after_midnight_in_paris_stays_on_the_iphone_day(client):
    tomorrow = today() + timedelta(days=1)
    saved = add(client, date=tomorrow.isoformat(), eaten_at=f"{tomorrow}T00:30:00+01:00")
    assert saved["date"] == tomorrow.isoformat()
    assert datetime.fromisoformat(saved["eaten_at"]) == datetime.fromisoformat(f"{today()}T23:30:00+00:00")
    assert day_of(client, tomorrow)["entries"] == [saved]
    assert day_of(client)["entries"] == []


def test_dates_outside_the_window(client):
    later = today() + timedelta(days=2)
    for changes in (
        {"date": later.isoformat()},
        {"date": "1999-12-31"},
        {"eaten_at": "0001-01-01T00:00:00+01:00"},
        {"eaten_at": "9999-12-31T23:00:00-01:00"},
        {"eaten_at": f"{today() + timedelta(days=30)}T08:00:00Z"},
    ):
        assert client.post("/v1/entries", json=entry(**changes)).status_code == 422, changes
    saved = add(client, date="2000-01-01", eaten_at="2000-01-01T00:30:00+01:00")
    assert client.patch(f"/v1/entries/{saved['id']}", json={"date": later.isoformat()}).status_code == 422
    assert day_of(client, "2000-01-01")["entries"] == [saved]


def test_entries_are_ordered_as_they_were_logged_and_say_when(client):
    first = add(client, eaten_at=f"{today()}T20:00:00Z")
    second = add(client, eaten_at=f"{today()}T07:00:00Z")
    assert [item["id"] for item in day_of(client)["entries"]] == [first["id"], second["id"]]
    changed = client.patch(f"/v1/entries/{first['id']}", json={"meal": "dinner"}).json()
    assert changed["created_at"] == first["created_at"] <= second["created_at"]


@pytest.mark.parametrize("change", ["removed", "changed"])
def test_a_change_of_quantity_uses_the_saved_values(client, foods, change):
    saved = add(client)
    if change == "removed":
        del foods.by_id[CREAM_CHEESE.id]
    else:
        foods.by_id[CREAM_CHEESE.id] = CREAM_CHEESE.model_copy(update={"kcal": 999})
    answer = client.patch(f"/v1/entries/{saved['id']}", json={"grams": 60, "quantity": 2, "meal": "lunch"})
    assert answer.status_code == 200, answer.text
    changed = answer.json()
    assert changed["nutrients"]["kcal"] == 135
    assert (changed["grams"], changed["quantity"], changed["meal"]) == (60, 2, "lunch")
    assert changed["portion_label"] == "portion"
    assert changed["eaten_at"] == saved["eaten_at"]
    assert day_of(client)["entries"] == [changed]


def test_null_and_empty_changes_change_nothing(client):
    saved = add(client)
    for body in ({}, {"grams": None, "date": None, "eaten_at": None}):
        answer = client.patch(f"/v1/entries/{saved['id']}", json=body)
        assert (answer.status_code, answer.json()) == (200, saved)


def test_a_deleted_entry_can_be_sent_again(client):
    body = entry()
    assert client.post("/v1/entries", json=body).status_code == 201
    assert client.delete(f"/v1/entries/{body['id']}").status_code == 204
    assert day_of(client)["entries"] == []
    assert client.delete(f"/v1/entries/{body['id']}").status_code == 404
    assert client.post("/v1/entries", json=body).status_code == 201


def test_another_account_cannot_see_or_touch_an_entry(client, other_client):
    saved = add(client)
    path = f"/v1/entries/{saved['id']}"
    for answer in (
        other_client.patch(path, json={"grams": 1}),
        other_client.delete(path),
        other_client.patch(f"/v1/entries/{uuid4()}", json={"grams": 1}),
    ):
        assert (answer.status_code, answer.json()) == (404, {"detail": "Repas introuvable."})
    assert day_of(other_client)["entries"] == []
    assert other_client.get("/v1/foods/recent").json() == []
    period = other_client.get("/v1/days", params={"from": today().isoformat(), "to": today().isoformat()})
    assert period.json()[0]["entry_count"] == 0

    # The same identifier is independent in the other account.
    mine = add(other_client, id=saved["id"], grams=100)
    assert mine["grams"] == 100
    assert other_client.delete(path).status_code == 204
    assert day_of(client)["entries"] == [saved]


def test_a_period_lists_every_day(client):
    start = today() - timedelta(days=2)
    add(client, date=start.isoformat())
    add(client, date=start.isoformat(), grams=70)
    add(client)
    add(client, date=(start - timedelta(days=1)).isoformat())
    answer = client.get("/v1/days", params={"from": start.isoformat(), "to": today().isoformat()})
    assert answer.status_code == 200, answer.text
    assert [(day["date"], day["entry_count"], day["totals"]["kcal"]) for day in answer.json()] == [
        (start.isoformat(), 2, 225),
        ((start + timedelta(days=1)).isoformat(), 0, 0),
        (today().isoformat(), 1, 67.5),
    ]


def test_period_limits(client):
    def period(first, last):
        return client.get("/v1/days", params={"from": first, "to": last}).status_code

    assert period("2026-01-01", "2026-01-01") == 200
    assert period("2026-01-01", "2026-04-02") == 200  # 92 days
    assert period("2026-01-01", "2026-04-03") == 422
    assert period("2026-01-02", "2026-01-01") == 422
    assert period("9999-12-31", "9999-12-31") == 200
    assert client.get("/v1/days").status_code == 422


def test_recent_foods_are_distinct_with_their_last_portion(client, foods):
    add(client, eaten_at=f"{today()}T07:00:00Z")
    add(client, food_id=BREAD.id, eaten_at=f"{today()}T08:00:00Z", grams=35, portion_label="tranche")
    add(client, eaten_at=f"{today()}T09:00:00Z", grams=60, quantity=2)
    recent = client.get("/v1/foods/recent").json()
    assert [(item["food"]["id"], item["grams"], item["quantity"]) for item in recent] == [
        (CREAM_CHEESE.id, 60, 2),
        (BREAD.id, 35, 1),
    ]
    assert recent[0]["food"] == CREAM_CHEESE.model_dump()

    del foods.by_id[CREAM_CHEESE.id]
    gone = client.get("/v1/foods/recent").json()[0]["food"]
    assert (gone["id"], gone["name"], gone["brand"], gone["kcal"], gone["unit"]) == (
        CREAM_CHEESE.id, CREAM_CHEESE.name, "Exemple", 225, "g",
    )


def test_recent_foods_stop_at_thirty(client, foods):
    for number in range(31):
        food_id = f"off:r{number}"
        foods.by_id[food_id] = CREAM_CHEESE.model_copy(update={"id": food_id})
        add(client, food_id=food_id, eaten_at=f"{today()}T08:{number:02}:00Z")
    recent = client.get("/v1/foods/recent").json()
    assert [item["food"]["id"] for item in recent] == [f"off:r{number}" for number in range(30, 0, -1)]


def test_favorites(client, other_client, foods):
    assert client.put(f"/v1/favorites/{BREAD.id}").status_code == 204
    assert client.put(f"/v1/favorites/{CREAM_CHEESE.id}").status_code == 204
    assert client.put(f"/v1/favorites/{CREAM_CHEESE.id}").status_code == 204
    assert client.put("/v1/favorites/off:999").status_code == 404
    assert [food["id"] for food in client.get("/v1/favorites").json()] == [CREAM_CHEESE.id, BREAD.id]

    assert other_client.get("/v1/favorites").json() == []
    assert other_client.delete(f"/v1/favorites/{BREAD.id}").status_code == 204
    assert len(client.get("/v1/favorites").json()) == 2

    del foods.by_id[CREAM_CHEESE.id]
    assert [food["id"] for food in client.get("/v1/favorites").json()] == [BREAD.id]
    assert client.delete(f"/v1/favorites/{CREAM_CHEESE.id}").status_code == 204
    assert client.delete(f"/v1/favorites/{BREAD.id}").status_code == 204
    assert client.get("/v1/favorites").json() == []


def test_only_the_last_deletions_are_kept(client, other_client, store, monkeypatch):
    monkeypatch.setattr(meals, "REMOVED_KEPT", 2)

    def delete_one(who):
        body = entry()
        assert who.post("/v1/entries", json=body).status_code == 201
        assert who.delete(f"/v1/entries/{body['id']}").status_code == 204
        return body["id"]

    theirs = delete_one(other_client)
    mine = [delete_one(client) for _ in range(4)]
    with store.read() as db:
        kept = [row["id"] for row in db.execute("SELECT id FROM removed_entries ORDER BY rowid")]
    assert kept == [theirs, *mine[-2:]]
