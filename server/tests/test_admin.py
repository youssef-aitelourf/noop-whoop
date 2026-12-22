import io

import pytest

from app import admin
from tests.conftest import PASSWORD


@pytest.fixture
def typed(monkeypatch):
    def set_password(text: str) -> None:
        monkeypatch.setattr("sys.stdin", io.StringIO(text + "\n"))

    return set_password


def log_in(client, password):
    return client.post("/v1/auth/login", json={"email": "alice@example.com", "password": password}).status_code


def test_account_life_cycle(anonymous, store, typed, capsys):
    typed(PASSWORD)
    admin.main(["create-user", "--email", "Alice@example.com"], store)
    assert log_in(anonymous, PASSWORD) == 200

    typed("un-autre-mot-de-passe")
    admin.main(["reset-password", "--email", "alice@example.com"], store)
    assert log_in(anonymous, PASSWORD) == 401
    assert log_in(anonymous, "un-autre-mot-de-passe") == 200

    admin.main(["disable-user", "--email", "alice@example.com"], store)
    assert log_in(anonymous, "un-autre-mot-de-passe") == 401
    admin.main(["enable-user", "--email", "alice@example.com"], store)
    assert log_in(anonymous, "un-autre-mot-de-passe") == 200
    assert "mot-de-passe" not in capsys.readouterr().out


def test_short_password_and_duplicate_are_refused(store, typed):
    typed("court")
    with pytest.raises(SystemExit):
        admin.main(["create-user", "--email", "alice@example.com"], store)
    typed(PASSWORD)
    admin.main(["create-user", "--email", "alice@example.com"], store)
    typed(PASSWORD)
    with pytest.raises(SystemExit):
        admin.main(["create-user", "--email", "alice@example.com"], store)


def test_unknown_account_is_reported(store):
    with pytest.raises(SystemExit):
        admin.main(["disable-user", "--email", "nobody@example.com"], store)
