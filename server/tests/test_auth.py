import re

from app.config import Settings
from tests.conftest import PASSWORD, add_user


def log_in(client, email="alice@example.com", password=PASSWORD):
    return client.post("/v1/auth/login", json={"email": email, "password": password})


def test_login_gives_a_token_that_works_until_logout(anonymous, store):
    add_user(store, "alice@example.com")
    answer = log_in(anonymous, email=" Alice@Example.com ")
    assert answer.status_code == 200
    headers = {"Authorization": f"Bearer {answer.json()['token']}"}
    assert anonymous.post("/v1/auth/logout", headers=headers).status_code == 204
    assert anonymous.post("/v1/auth/logout", headers=headers).status_code == 401


def test_wrong_password_and_unknown_email_answer_the_same(anonymous, store):
    add_user(store, "alice@example.com")
    wrong = log_in(anonymous, password="autre-mot-de-passe")
    unknown = log_in(anonymous, email="nobody@example.com")
    assert wrong.status_code == unknown.status_code == 401
    assert wrong.json() == unknown.json()


def test_sixteenth_attempt_is_refused_even_with_the_right_password(anonymous, store):
    add_user(store, "alice@example.com")
    for _ in range(15):
        assert log_in(anonymous, password="faux").status_code == 401
    assert log_in(anonymous).status_code == 429


def test_expired_session_and_disabled_account(client, store):
    with store.write() as db:
        db.execute("UPDATE sessions SET expires_at = '2020-01-01T00:00:00.000000Z'")
    assert client.post("/v1/auth/logout").status_code == 401


def test_disabled_account_loses_access(client, anonymous, store):
    with store.write() as db:
        db.execute("UPDATE users SET disabled = 1")
    assert client.post("/v1/auth/logout").status_code == 401
    assert log_in(anonymous).status_code == 401


def test_tokens_and_passwords_are_not_stored_in_clear(client, store):
    token = client.headers["Authorization"].removeprefix("Bearer ")
    with store.read() as db:
        dump = "\n".join(db.iterdump())
    assert token not in dump
    assert PASSWORD not in dump


def test_every_route_needs_a_session(app, anonymous):
    # Read from the API description: `app.routes` does not list what routers contain.
    paths = app.openapi()["paths"]
    protected = [
        (method, path)
        for path, methods in paths.items()
        for method in methods
        if path not in {"/health", "/v1/auth/login", "/v1/auth/register", "/v1/auth/recover"}
    ]
    assert ("post", "/v1/auth/logout") in protected
    for method, path in protected:
        answer = anonymous.request(method, re.sub(r"{[^}]+}", "x", path))
        assert answer.status_code == 401, f"{method} {path}"


def test_invalid_request_does_not_repeat_what_was_sent(anonymous):
    answer = anonymous.post("/v1/auth/login", json={"email": "a@b.c", "password": "secret", "extra": 1})
    assert answer.status_code == 422
    assert "secret" not in answer.text


def test_large_body_is_refused(anonymous):
    assert log_in(anonymous, password="x" * 70_000).status_code == 413


def test_forged_address_does_not_bypass_the_limit(settings, store, app):
    from fastapi.testclient import TestClient

    outside = TestClient(app, client=("203.0.113.9", 1234))
    for index in range(15):
        outside.post(
            "/v1/auth/login",
            json={"email": f"user{index}@example.com", "password": "faux"},
            headers={"X-Real-IP": f"198.51.100.{index}"},
        )
    assert log_in(outside, email="last@example.com").status_code == 429


def test_health_reports_missing_foods(anonymous, settings):
    assert anonymous.get("/health").status_code == 503
    open(settings.foods_path, "w").close()
    assert anonymous.get("/health").status_code == 200


def test_health_gives_the_deployed_version(anonymous, settings):
    assert anonymous.get("/health").json()["version"] == "dev"
    settings.version = "abc1234-dirty"
    assert anonymous.get("/health").json()["version"] == "abc1234-dirty"


def test_version_comes_from_the_environment(monkeypatch):
    monkeypatch.setenv("NOOP_VERSION", "abc1234")
    assert Settings(_env_file=None).version == "abc1234"
