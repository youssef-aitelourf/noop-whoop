"""One account from login to logout, through the public routes only."""

from datetime import UTC, datetime
from uuid import uuid4

from tests.conftest import CREAM_CHEESE, PASSWORD, add_user

EMAIL = "someone@example.com"


def test_from_login_to_logout(anonymous, store):
    client = anonymous
    add_user(store, EMAIL)
    now = datetime.now(UTC)
    today = now.date().isoformat()

    login = client.post("/v1/auth/login", json={"email": EMAIL, "password": PASSWORD})
    assert login.status_code == 200
    token = login.json()["token"]
    client.headers["Authorization"] = f"Bearer {token}"

    assert client.get("/v1/profile").status_code == 404
    profile = {"birth_date": "1990-05-17", "height_cm": 178, "sex": "unspecified"}
    assert client.put("/v1/profile", json=profile).status_code == 200
    assert client.get("/v1/profile").json() == profile

    goal = {"protein": 150, "net_carbs": 200, "fat": 70, "start_date": today}
    assert client.put("/v1/goals", json=goal).json()["kcal"] == 2030

    found = client.get("/v1/foods/search", params={"q": "fromage"}).json()
    assert [food["id"] for food in found] == [CREAM_CHEESE.id]

    entry = {
        "id": str(uuid4()),
        "date": today,
        "meal": "breakfast",
        "eaten_at": now.isoformat(),
        "food_id": found[0]["id"],
        "quantity": 1,
        "portion_label": "portion",
        "grams": 30,
    }
    added = client.post("/v1/entries", json=entry)
    assert added.status_code == 201
    assert added.json()["nutrients"]["kcal"] == 67.5

    day = client.get(f"/v1/days/{today}").json()
    assert [item["id"] for item in day["entries"]] == [entry["id"]]
    assert day["totals"]["kcal"] == 67.5
    assert day["goal"]["kcal"] == 2030

    export = client.get("/v1/export")
    assert export.status_code == 200
    data = export.json()
    assert data["email"] == EMAIL
    assert data["profile"] == profile
    assert [item["protein"] for item in data["goals"]] == [150]
    assert [item["id"] for item in data["entries"]] == [entry["id"]]
    assert token not in export.text and "password" not in export.text

    assert client.post("/v1/auth/logout").status_code == 204
    assert client.get(f"/v1/days/{today}").status_code == 401
