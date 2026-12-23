import uuid

import pytest

PRODUCT = {
    "name": "Crème dessert café", "brand": "Exemple", "kcal": 130, "protein": 3, "net_carbs": 20, "fat": 4,
    "portion_label": "pot", "portion_grams": 125, "barcode": "3017620422003",
}


def add(client, **values):
    body = {"id": str(uuid.uuid4())} | PRODUCT | values
    return client.put("/v1/custom-foods", json=body)


def test_added_product_can_be_found_and_eaten(client):
    food = add(client).json()
    assert food["source"] == "custom" and food["portions"] == [{"label": "pot", "grams": 125}]
    assert client.get("/v1/foods/barcode/3017620422003").json()["id"] == food["id"]
    entry = {
        "id": str(uuid.uuid4()), "date": "2026-01-05", "meal": "snack", "eaten_at": "2026-01-05T15:00:00Z",
        "food_id": food["id"], "quantity": 1, "portion_label": "pot", "grams": 125,
    }
    assert client.post("/v1/entries", json=entry).json()["nutrients"]["kcal"] == 162.5
    assert client.put(f"/v1/favorites/{food['id']}").status_code == 204

    assert [recent["food"]["id"] for recent in client.get("/v1/foods/recent").json()] == [food["id"]]

    # Removing the product leaves the meal, with its own values.
    assert client.delete(f"/v1/custom-foods/{food['id']}").status_code == 204
    assert client.get("/v1/favorites").json() == []
    assert client.get("/v1/foods/recent").json() == []
    assert client.get("/v1/days/2026-01-05").json()["totals"]["kcal"] == 162.5
    assert client.delete(f"/v1/custom-foods/{food['id']}").status_code == 404


def test_products_belong_to_one_account(app, client, other_client):
    from app.custom_foods import AccountFoods

    food = add(client).json()
    assert other_client.get("/v1/foods/barcode/3017620422003").status_code == 404
    assert other_client.put(f"/v1/favorites/{food['id']}").status_code == 404
    assert other_client.delete(f"/v1/custom-foods/{food['id']}").status_code == 404
    with app.state.store.read() as db:
        users = {row["email"]: row["id"] for row in db.execute("SELECT id, email FROM users")}
    mine = AccountFoods(app.state.store, app.state.foods, users["alice@example.com"])
    theirs = AccountFoods(app.state.store, app.state.foods, users["bob@example.com"])
    assert [found.id for found in mine.search("creme desserts")] == [food["id"]]
    assert mine.search("") == [] or all(found.source != "custom" for found in mine.search(""))
    assert theirs.search("creme dessert") == []


def test_same_identifier_replaces(client):
    identifier = str(uuid.uuid4())
    add(client, id=identifier)
    add(client, id=identifier, kcal=140)
    assert client.get("/v1/foods/barcode/3017620422003").json()["kcal"] == 140
    assert len(client.get("/v1/export").json()["custom_foods"]) == 1


def test_short_and_long_barcodes(client):
    add(client, barcode="0012345678905")
    assert client.get("/v1/foods/barcode/012345678905").status_code == 200


@pytest.mark.parametrize(
    "values",
    [{"name": ""}, {"kcal": -1}, {"kcal": 1001}, {"protein": 60, "net_carbs": 60}, {"portion_grams": None},
     {"barcode": "12"}, {"protein": None}],
)
def test_impossible_products(client, values):
    assert add(client, **values).status_code == 422
