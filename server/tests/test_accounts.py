import sqlite3

import pytest

from app import admin
from app.security import CODE_ALPHABET, new_code, normalize_code
from app.store import MIGRATIONS, Store, utc_now
from tests.conftest import PASSWORD, sign_in

NEW_PASSWORD = "un-autre-mot-de-passe"


@pytest.fixture
def owner(app, store):
    client = sign_in(app, store, "owner@example.com")
    admin.main(["make-owner", "--email", "owner@example.com"], store)
    return client


def invite(owner):
    return owner.post("/v1/invitations").json()["code"]


def register(client, code, email="alex@example.com", password=PASSWORD, **more):
    return client.post(
        "/v1/auth/register", json={"invitation": code, "email": email, "password": password, **more}
    )


def bearer(session):
    return {"Authorization": f"Bearer {session['token']}"}


def test_invitation_opens_one_account(owner, anonymous):
    code = invite(owner)
    # Typed by hand: the case, the dash and spaces do not matter.
    answer = register(anonymous, f" {code.replace('-', ' ').lower()}", email=" Alex@Example.com", device="iPhone")
    assert answer.status_code == 201
    account = anonymous.get("/v1/account", headers=bearer(answer.json())).json()
    assert account["email"] == "alex@example.com"
    assert account["owner"] is False
    assert account["has_recovery_code"] is True
    assert [device["name"] for device in account["devices"]] == ["iPhone"]
    assert register(anonymous, code, email="second@example.com").status_code == 403
    assert owner.get("/v1/invitations").json() == []


def test_refused_registration_does_not_use_up_the_invitation(owner, anonymous):
    code = invite(owner)
    assert register(anonymous, code, email="owner@example.com").status_code == 409
    assert register(anonymous, code, password="court").status_code == 422
    assert register(anonymous, code, email="pas-un-email").status_code == 422
    assert register(anonymous, code).status_code == 201


def test_without_an_invitation_nobody_learns_which_accounts_exist(owner, anonymous):
    known = register(anonymous, "AAAA-AAAA", email="owner@example.com")
    unknown = register(anonymous, "AAAA-AAAA", email="nobody@example.com")
    assert known.status_code == unknown.status_code == 403
    assert known.json() == unknown.json()


def test_expired_and_cancelled_invitations(owner, anonymous, store):
    code = invite(owner)
    with store.write() as db:
        db.execute("UPDATE invitations SET expires_at = '2020-01-01T00:00:00.000000Z'")
    assert register(anonymous, code).status_code == 403
    assert owner.get("/v1/invitations").json() == []
    code = invite(owner)
    assert owner.delete(f"/v1/invitations/{code}").status_code == 204
    assert owner.delete(f"/v1/invitations/{code}").status_code == 404
    assert register(anonymous, code).status_code == 403


def test_guessing_is_limited(owner, anonymous):
    for _ in range(15):
        assert register(anonymous, "AAAA-AAAA").status_code == 403
    assert register(anonymous, invite(owner)).status_code == 429


def test_only_the_owner_manages_people(owner, client):
    person = owner.get("/v1/people").json()[0]
    assert person["email"] == "alice@example.com"
    calls = [
        ("GET", "/v1/invitations"), ("POST", "/v1/invitations"), ("DELETE", "/v1/invitations/AAAA-AAAA"),
        ("GET", "/v1/people"), ("POST", f"/v1/people/{person['id']}/disable"),
        ("POST", f"/v1/people/{person['id']}/enable"), ("POST", f"/v1/people/{person['id']}/recovery-code"),
    ]
    for method, path in calls:
        assert client.request(method, path).status_code == 403, path


def test_owner_cuts_and_gives_back_access(owner, client, anonymous):
    person = owner.get("/v1/people").json()[0]["id"]
    assert owner.post(f"/v1/people/{person}/disable").status_code == 204
    assert client.get("/v1/account").status_code == 401
    credentials = {"email": "alice@example.com", "password": PASSWORD}
    assert anonymous.post("/v1/auth/login", json=credentials).status_code == 401
    code = owner.post(f"/v1/people/{person}/recovery-code").json()["recovery_code"]
    recovery = {"email": "alice@example.com", "password": NEW_PASSWORD, "recovery_code": code}
    assert anonymous.post("/v1/auth/recover", json=recovery).status_code == 401
    assert owner.post(f"/v1/people/{person}/enable").status_code == 204
    assert anonymous.post("/v1/auth/recover", json=recovery).status_code == 200
    assert owner.post("/v1/people/unknown/disable").status_code == 404


def test_recovery_code_works_once_and_signs_out_everywhere(client, anonymous):
    code = client.post("/v1/account/recovery-code", json={"password": PASSWORD}).json()["recovery_code"]
    body = {"email": "alice@example.com", "password": NEW_PASSWORD, "recovery_code": code}
    assert anonymous.post("/v1/auth/recover", json=body | {"recovery_code": "AAAA"}).status_code == 401
    answer = anonymous.post("/v1/auth/recover", json=body)
    assert answer.status_code == 200
    assert answer.json()["recovery_code"] != code
    assert client.get("/v1/account").status_code == 401
    assert anonymous.post("/v1/auth/recover", json=body).status_code == 401
    credentials = {"email": "alice@example.com", "password": NEW_PASSWORD}
    assert anonymous.post("/v1/auth/login", json=credentials).status_code == 200


def test_account_without_a_recovery_code_cannot_be_recovered(client, anonymous):
    assert client.get("/v1/account").json()["has_recovery_code"] is False
    body = {"email": "alice@example.com", "password": NEW_PASSWORD, "recovery_code": "----"}
    assert anonymous.post("/v1/auth/recover", json=body).status_code == 401


def test_changing_the_password_keeps_this_device_only(client, anonymous):
    credentials = {"email": "alice@example.com", "password": PASSWORD, "device": "Autre"}
    other = bearer(anonymous.post("/v1/auth/login", json=credentials).json())
    change = {"current_password": "faux", "password": NEW_PASSWORD}
    assert client.post("/v1/account/password", json=change).status_code == 403
    change["current_password"] = PASSWORD
    assert client.post("/v1/account/password", json=change | {"password": "court"}).status_code == 422
    assert client.post("/v1/account/password", json=change).status_code == 204
    assert client.get("/v1/account").status_code == 200
    assert anonymous.get("/v1/account", headers=other).status_code == 401


def test_signing_out_a_device(client, other_client, anonymous):
    credentials = {"email": "alice@example.com", "password": PASSWORD, "device": "Autre"}
    other = bearer(anonymous.post("/v1/auth/login", json=credentials).json())
    devices = client.get("/v1/account").json()["devices"]
    assert [device["current"] for device in devices] == [True, False]
    path = f"/v1/account/devices/{devices[1]['id']}"
    assert other_client.delete(path).status_code == 404
    assert client.delete(path).status_code == 204
    assert anonymous.get("/v1/account", headers=other).status_code == 401


def test_deleting_an_account_leaves_nothing_and_touches_nobody_else(client, other_client, store):
    for one in (client, other_client):
        goal = {"start_date": utc_now()[:10], "protein": 150, "net_carbs": 200, "fat": 70}
        assert one.put("/v1/goals", json=goal).status_code < 300
        copy = {"updated_at": "2026-01-01T00:00:00Z", "schema_version": 1, "data": []}
        assert one.put("/v1/backup/weights", json=copy).status_code == 204
    with store.read() as db:
        user_id = db.execute("SELECT id FROM users WHERE email = 'alice@example.com'").fetchone()[0]
    assert client.post("/v1/account/delete", json={"password": "faux"}).status_code == 403
    assert client.post("/v1/account/delete", json={"password": PASSWORD}).status_code == 204
    assert client.get("/v1/account").status_code == 401
    with store.read() as db:
        dump = "\n".join(db.iterdump())
    assert user_id not in dump
    assert "alice@example.com" not in dump
    assert len(other_client.get("/v1/export").json()["goals"]) == 1


def test_every_table_of_an_account_is_deleted_with_it(store):
    with store.read() as db:
        tables = [row[0] for row in db.execute("SELECT name FROM sqlite_master WHERE type = 'table'")]
        for table in tables:
            columns = {row["name"] for row in db.execute(f"PRAGMA table_info({table})")}
            if "user_id" in columns:
                links = {(row["from"], row["on_delete"]) for row in db.execute(f"PRAGMA foreign_key_list({table})")}
                assert ("user_id", "CASCADE") in links, table


def test_owner_cannot_leave_people_behind(owner, client):
    assert owner.post("/v1/account/delete", json={"password": PASSWORD}).status_code == 409
    assert client.post("/v1/account/delete", json={"password": PASSWORD}).status_code == 204
    assert owner.post("/v1/account/delete", json={"password": PASSWORD}).status_code == 204


def test_recovery_code_is_not_stored_in_clear(client, store):
    code = client.post("/v1/account/recovery-code", json={"password": PASSWORD}).json()["recovery_code"]
    with store.read() as db:
        assert code not in "\n".join(db.iterdump())


def test_codes_are_easy_to_copy():
    assert not set("01OIL") & set(CODE_ALPHABET)
    code = new_code(4)
    assert normalize_code(code.lower().replace("-", " ")) == code


def test_update_keeps_the_account_its_meals_and_its_sessions(tmp_path):
    """A database of version 0.1.70, opened by this version."""
    path = str(tmp_path / "old.db")
    old = sqlite3.connect(path)
    for script in MIGRATIONS[:5]:
        old.executescript(script)
    old.execute("PRAGMA user_version = 5")
    old.execute("INSERT INTO users VALUES ('u', 'alice@example.com', 'hash', '2026-01-01', 0)")
    old.execute("INSERT INTO sessions VALUES ('t1', 'u', '2026-01-01', '2099-01-01')")
    old.execute("INSERT INTO sessions VALUES ('t2', 'u', '2026-01-01', '2099-01-01')")
    old.execute("INSERT INTO goals VALUES ('u', '2026-01-01', 150, 200, 70)")
    old.execute(
        """INSERT INTO entries VALUES ('u', 'e', '2026-01-01', 'lunch', 'x', 'x', 'off:1', 'Pain', NULL, 'off',
           2, 'tranche', 70, 245, 9, 44, 2, 0)"""
    )
    tables = [row[0] for row in old.execute("SELECT name FROM sqlite_master WHERE type = 'table' AND name != 'sessions' AND name != 'users'")]
    before = {table: old.execute(f"SELECT * FROM {table}").fetchall() for table in tables}
    old.commit()
    old.close()

    store = Store(path)
    with store.read() as db:
        after = {table: [tuple(row) for row in db.execute(f"SELECT * FROM {table}")] for table in tables}
        assert after == before
        assert len(before["entries"]) == 1
        user = db.execute("SELECT * FROM users").fetchone()
        assert (user["email"], user["password_hash"], user["owner"]) == ("alice@example.com", "hash", 0)
        sessions = db.execute("SELECT token_hash, id FROM sessions").fetchall()
    assert {row["token_hash"] for row in sessions} == {"t1", "t2"}
    assert len({row["id"] for row in sessions}) == 2
    store.close()
