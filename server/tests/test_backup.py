from datetime import UTC, datetime, timedelta

import pytest

from tests.conftest import PASSWORD

BLOCKS = ["weights", "steps", "workouts", "journal", "coach_memory", "tiles", "whoop_days"]
DATA = {"note": "Séance d'été 🏃", "values": [1, 2.5, None, True, "3"], "nested": {"_sa_key": 1, "b": {}}}


def body(data=DATA, updated_at="2026-03-01T10:00:00Z", schema_version=1):
    return {"updated_at": updated_at, "schema_version": schema_version, "data": data}


@pytest.mark.parametrize("block", BLOCKS)
def test_a_block_comes_back_exactly(client, block):
    assert client.put(f"/v1/backup/{block}", json=body()).status_code == 204
    answer = client.get(f"/v1/backup/{block}")
    assert answer.status_code == 200
    assert answer.json() == {
        "updated_at": "2026-03-01T10:00:00.000000Z", "schema_version": 1, "data": DATA,
    }


@pytest.mark.parametrize("data", [[], {}, None, 0, "texte", False])
def test_any_json_is_accepted(client, data):
    assert client.put("/v1/backup/tiles", json=body(data)).status_code == 204
    stored = client.get("/v1/backup/tiles").json()["data"]
    assert stored == data and type(stored) is type(data)


def test_list_gives_date_and_size_without_data(client, store):
    assert client.get("/v1/backup").json() == []
    client.put("/v1/backup/weights", json=body([1, 2], updated_at="2026-03-01T12:00:00+02:00"))
    with store.read() as db:
        size = len(db.execute("SELECT payload FROM backups").fetchone()[0].encode())
    assert client.get("/v1/backup").json() == [
        {"block": "weights", "updated_at": "2026-03-01T10:00:00.000000Z", "size": size}
    ]


def test_missing_block_is_404(client):
    answer = client.get("/v1/backup/journal")
    assert answer.status_code == 404
    assert answer.json()["detail"] == "Aucune copie."


def test_unknown_block_is_422(client):
    assert client.get("/v1/backup/passwords").status_code == 422
    assert client.put("/v1/backup/passwords", json=body()).status_code == 422


def test_older_copy_is_refused_unless_forced(client):
    client.put("/v1/backup/weights", json=body("recent", updated_at="2026-03-02T00:00:00Z"))
    # Later as text, earlier in time.
    older = body("older", updated_at="2026-03-02T01:00:00+02:00")
    refused = client.put("/v1/backup/weights", json=older)
    assert refused.status_code == 409
    assert refused.json()["detail"] == "Le serveur a une copie plus récente."
    assert client.get("/v1/backup/weights").json()["data"] == "recent"
    assert client.put("/v1/backup/weights?force=true", json=older).status_code == 204
    assert client.get("/v1/backup/weights").json()["data"] == "older"


def test_same_date_again_is_accepted(client):
    assert client.put("/v1/backup/weights", json=body("a")).status_code == 204
    assert client.put("/v1/backup/weights", json=body("a")).status_code == 204


def test_date_too_far_in_the_future_is_refused(client):
    tomorrow = datetime.now(UTC) + timedelta(hours=23)
    later = datetime.now(UTC) + timedelta(days=2)
    assert client.put("/v1/backup/steps", json=body(updated_at=later.isoformat())).status_code == 422
    assert client.put("/v1/backup/steps?force=true", json=body(updated_at=later.isoformat())).status_code == 422
    assert client.put("/v1/backup/steps", json=body(updated_at=tomorrow.isoformat())).status_code == 204


@pytest.mark.parametrize(
    "change",
    [
        {"schema_version": 0},
        {"updated_at": "hier"},
        {"updated_at": "0001-01-01T00:00:00+01:00"},
        {"extra": 1},
    ],
)
def test_invalid_body_is_422(client, change):
    assert client.put("/v1/backup/steps", json=body() | change).status_code == 422


@pytest.mark.parametrize("data", ["NaN", "Infinity", "1e400", '"\\ud800"'])
def test_values_that_cannot_be_given_back_are_422(client, data):
    content = '{"updated_at": "2026-03-01T10:00:00Z", "schema_version": 1, "data": %s}' % data
    answer = client.put("/v1/backup/steps", content=content, headers={"Content-Type": "application/json"})
    assert answer.status_code == 422


def test_data_is_required(client):
    answer = client.put("/v1/backup/steps", json={"updated_at": "2026-03-01T10:00:00Z", "schema_version": 1})
    assert answer.status_code == 422


def test_blocks_may_reach_5_mb_and_no_more(client):
    assert client.put("/v1/backup/journal", json=body("x" * 5_000_000)).status_code == 204
    assert client.put("/v1/backup/journal", json=body("x" * 5 * 1024 * 1024)).status_code == 413


def test_an_account_does_not_see_the_blocks_of_another(client, other_client):
    client.put("/v1/backup/weights", json=body("alice"))
    assert other_client.get("/v1/backup").json() == []
    assert other_client.get("/v1/backup/weights").status_code == 404
    # Neither refused by Alice's newer date nor able to overwrite her copy.
    older = body("bob", updated_at="2026-01-01T00:00:00Z")
    assert other_client.put("/v1/backup/weights", json=older).status_code == 204
    assert client.get("/v1/backup/weights").json()["data"] == "alice"


def fill_account(store, email, mark):
    with store.write() as db:
        user_id = db.execute("SELECT id FROM users WHERE email = ?", (email,)).fetchone()[0]
        db.execute("INSERT INTO profiles VALUES (?, '1990-05-01', 180, 'male')", (user_id,))
        db.execute("INSERT INTO goals VALUES (?, '2026-03-01', 150, 200, 70)", (user_id,))
        db.execute(
            "INSERT INTO entries VALUES (?, ?, '2026-03-01', 'lunch', '2026-03-01T11:00:00Z',"
            " '2026-03-01T11:00:00.000000Z', 'ciqual:2', ?, NULL, 'ciqual', 1, 'tranche', 35, 245, 9, 44, 2, 0)",
            (user_id, f"entry-{mark}", f"Pain {mark}"),
        )
        db.execute(
            "INSERT INTO favorites VALUES (?, ?, '2026-03-01T11:00:00.000000Z')", (user_id, f"off:{mark}")
        )


def test_export_holds_everything_of_the_account_and_no_secret(client, other_client, store):
    fill_account(store, "alice@example.com", "alice")
    fill_account(store, "bob@example.com", "bob")
    client.put("/v1/backup/weights", json=body([70.5]))
    other_client.put("/v1/backup/steps", json=body("bob-steps"))

    answer = client.get("/v1/export")
    assert answer.status_code == 200
    assert answer.headers["content-disposition"] == 'attachment; filename="noop-export.json"'
    export = answer.json()
    assert set(export) == {"exported_at", "email", "profile", "goals", "entries", "favorites", "custom_foods", "backup", "coach_model", "coach_log"}
    assert export["email"] == "alice@example.com"
    assert export["profile"] == {"birth_date": "1990-05-01", "height_cm": 180, "sex": "male"}
    assert export["goals"] == [{"start_date": "2026-03-01", "protein": 150, "net_carbs": 200, "fat": 70}]
    assert [entry["food_name"] for entry in export["entries"]] == ["Pain alice"]
    assert export["entries"][0]["kcal_100"] == 245
    assert export["favorites"] == [{"food_id": "off:alice", "created_at": "2026-03-01T11:00:00.000000Z"}]
    assert export["backup"] == {
        "weights": {"updated_at": "2026-03-01T10:00:00.000000Z", "schema_version": 1, "data": [70.5]}
    }

    token = client.headers["Authorization"].removeprefix("Bearer ")
    with store.read() as db:
        secrets = [row[0] for row in db.execute("SELECT password_hash FROM users")]
        secrets += [row[0] for row in db.execute("SELECT token_hash FROM sessions")]
        secrets += [row[0] for row in db.execute("SELECT id FROM users")]
    assert len(secrets) == 6
    for secret in [*secrets, token, PASSWORD, "bob"]:
        assert secret not in answer.text


def test_export_of_an_empty_account(client):
    export = client.get("/v1/export").json()
    assert export["profile"] is None
    assert export["goals"] == export["entries"] == export["favorites"] == []
    assert export["backup"] == {}
