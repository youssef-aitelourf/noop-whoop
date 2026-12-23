import json
import sqlite3
import uuid
from datetime import UTC, datetime, timedelta

import pytest

from app import admin
from app.store import MIGRATIONS, Store
from scripts import restore_check

AT = "2026-03-01T10:00:00Z"


def event(number=1, at=AT, kind="message", payload=None):
    return {
        "id": str(uuid.UUID(int=number)), "at": at, "kind": kind,
        "payload": {"n": number} if payload is None else payload,
    }


def send(client, *events):
    return client.post("/v1/coach/log", json={"events": list(events)})


def read(client, **query):
    answer = client.get("/v1/coach/log", params=query)
    assert answer.status_code == 200, answer.text
    return answer.json()


def numbers(page):
    return [line["payload"]["n"] for line in page["events"]]


def test_lines_come_back_newest_first_and_untouched(client):
    payload = {"n": 2, "_sa_key": [None, 1.5], "text": "Séance 🏃"}
    sent = send(client, event(1), event(2, at="2026-03-01T12:00:00+01:00", kind="decision", payload=payload))
    assert sent.status_code == 204
    assert read(client) == {
        "events": [
            {"id": str(uuid.UUID(int=2)), "at": "2026-03-01T11:00:00.000000Z", "kind": "decision", "payload": payload},
            {"id": str(uuid.UUID(int=1)), "at": "2026-03-01T10:00:00.000000Z", "kind": "message", "payload": {"n": 1}},
        ],
        "more": False,
    }


def test_resend_is_ignored_and_never_overwrites(client):
    line = event(10) | {"id": "ABCDEF00-0000-4000-8000-00000000000A"}
    send(client, line)
    again = send(client, line | {"id": line["id"].lower(), "payload": {"n": 99}}, event(2))
    assert again.status_code == 204
    events = read(client)["events"]
    assert [item["payload"] for item in events] == [{"n": 2}, {"n": 10}]
    assert events[1]["id"] == line["id"].lower()


def test_pages_cut_inside_one_second(client):
    send(client, event(1, at="2026-03-01T09:00:00Z"), *(event(n) for n in range(2, 7)))
    seen, query = [], {"limit": 2}
    while True:
        page = read(client, **query)
        seen += numbers(page)
        if not page["more"]:
            break
        last = page["events"][-1]
        # The app writes the date without fractions and may write the id in capitals.
        query = {"limit": 2, "before": last["at"][:19] + "Z", "before_id": last["id"].upper()}
    assert seen == [6, 5, 4, 3, 2, 1]


def test_unknown_cursor_falls_back_to_the_date(client):
    send(client, event(1, at="2026-03-01T09:00:00Z"), event(2))
    page = read(client, before=AT, before_id=str(uuid.UUID(int=500)))
    assert numbers(page) == [1] and page["more"] is False
    assert numbers(read(client, before="9999-12-31T23:00:00-05:00", before_id=str(uuid.UUID(int=500)))) == [2, 1]


def test_each_account_sees_and_deletes_only_its_own(client, other_client):
    send(client, event(1), event(2))
    # The same identifier belongs to each account separately.
    send(other_client, event(1, payload={"n": 7}))
    assert numbers(read(client)) == [2, 1]
    assert numbers(read(other_client)) == [7]
    # Another account's line cannot serve as a cursor.
    assert read(other_client, before=AT, before_id=str(uuid.UUID(int=2)))["events"] == []

    assert client.delete("/v1/coach/log").status_code == 204
    assert read(client) == {"events": [], "more": False}
    assert numbers(read(other_client)) == [7]
    assert client.delete("/v1/coach/log").status_code == 204


def test_history_needs_a_session(anonymous):
    assert anonymous.get("/v1/coach/log").status_code == 401
    assert send(anonymous, event()).status_code == 401
    assert anonymous.delete("/v1/coach/log").status_code == 401


@pytest.mark.parametrize(
    "change",
    [
        {"id": "abc"},
        {"at": "hier"},
        {"at": "0001-01-01T00:00:00+01:00"},
        {"kind": "note"},
        {"payload": []},
        {"payload": "texte"},
        {"extra": 1},
    ],
)
def test_invalid_line_saves_nothing(client, change):
    assert send(client, event(1), event(2) | change).status_code == 422
    assert read(client)["events"] == []


@pytest.mark.parametrize("payload", ['{"v": NaN}', '{"v": Infinity}', '{"v": "\\ud800"}', '{"\\ud800": 1}'])
def test_unreturnable_json_is_422(client, payload):
    raw = json.dumps({"events": [event() | {"payload": "HERE"}]}).replace('"HERE"', payload)
    answer = client.post("/v1/coach/log", content=raw, headers={"Content-Type": "application/json"})
    assert answer.status_code == 422


def test_batch_size_and_clock(client):
    assert send(client).status_code == 422
    assert send(client, *(event(n) for n in range(101))).status_code == 422
    later = (datetime.now(UTC) + timedelta(days=2)).isoformat()
    refused = send(client, event(1), event(2, at=later))
    assert refused.status_code == 422
    assert "futur" in refused.json()["detail"]
    assert read(client)["events"] == []
    soon = (datetime.now(UTC) + timedelta(hours=23)).isoformat()
    assert send(client, event(2, at=soon)).status_code == 204


def test_large_batches_pass_and_huge_lines_do_not(client):
    assert send(client, *(event(n, payload={"n": n, "t": "a" * 20_000}) for n in range(100))).status_code == 204
    assert len(read(client)["events"]) == 100
    assert len(read(client, limit=200)["events"]) == 100
    assert send(client, event(500, payload={"t": "a" * 200_000})).status_code == 413
    too_much = [event(n, payload={"t": "a" * 190_000}) for n in range(600, 630)]
    assert send(client, *too_much).status_code == 413


@pytest.mark.parametrize(
    "query",
    [
        {"limit": 0},
        {"limit": 201},
        {"before": AT},
        {"before_id": str(uuid.UUID(int=1))},
        {"before": "hier", "before_id": str(uuid.UUID(int=1))},
        {"before": AT, "before_id": "abc"},
    ],
)
def test_invalid_query_is_422(client, query):
    assert client.get("/v1/coach/log", params=query).status_code == 422


def test_export_has_the_history_oldest_first(client, other_client):
    send(client, event(2), event(1, at="2026-03-01T09:00:00Z"), event(3))
    send(other_client, event(4))
    history = client.get("/v1/export").json()["coach_log"]
    assert [line["payload"] for line in history] == [{"n": 1}, {"n": 2}, {"n": 3}]
    assert history[0] == {
        "id": str(uuid.UUID(int=1)), "at": "2026-03-01T09:00:00.000000Z", "kind": "message", "payload": {"n": 1},
    }


def test_admin_prints_the_latest_lines_and_keeps_the_session(client, store, capsys):
    message = {"message": {"role": "user", "content": "Bonjour\ncoach\x1b[2J"}}
    action = {"weight": {"_0": 72.5}}
    send(
        client,
        event(1, at="2026-03-01T08:00:00Z"),
        event(2, at="2026-03-01T09:00:00Z", payload=message),
        event(3, kind="decision", payload={"outcome": "accepted", "action": action}),
        event(4, at="2026-03-01T11:00:00Z", kind="decision", payload={"surprise": True}),
    )
    admin.main(["coach-log", "--email", "Alice@example.com", "--limit", "3"], store)
    assert capsys.readouterr().out == (
        "2026-03-01 09:00:00 UTC  user : Bonjour\n    coach\ufffd[2J\n"
        '2026-03-01 10:00:00 UTC  accepted : {"weight":{"_0":72.5}}\n'
        '2026-03-01 11:00:00 UTC  decision : {"surprise":true}\n'
    )
    assert client.get("/v1/coach/log").status_code == 200


def test_admin_on_an_empty_or_unknown_account(client, store, capsys):
    admin.main(["coach-log", "--email", "alice@example.com"], store)
    assert capsys.readouterr().out == "Historique vide.\n"
    with pytest.raises(SystemExit):
        admin.main(["coach-log", "--email", "nobody@example.com"], store)
    with pytest.raises(SystemExit):
        admin.main(["coach-log", "--email", "alice@example.com", "--limit", "0"], store)


def test_database_of_the_previous_version_is_migrated(tmp_path):
    path = tmp_path / "old.db"
    db = sqlite3.connect(path)
    db.executescript("".join(MIGRATIONS[:4]) + "PRAGMA user_version = 4;")
    db.execute("INSERT INTO users VALUES ('u', 'alice@example.com', 'x', '2026', 0)")
    db.execute("INSERT INTO coach_settings VALUES ('u', 'model')")
    db.commit()
    db.close()
    # An old copy can still be checked.
    assert "coach_log" not in restore_check.count_rows(path)

    store = Store(str(path))
    with store.write() as db:
        assert db.execute("PRAGMA user_version").fetchone()[0] == len(MIGRATIONS)
        assert db.execute("SELECT model FROM coach_settings").fetchone()[0] == "model"
        db.execute(
            "INSERT INTO coach_log (user_id, id, at, kind, payload) VALUES ('u', 'i', 'a', 'message', '{}')"
        )
        # The history goes with the account.
        db.execute("DELETE FROM users")
        assert db.execute("SELECT count(*) FROM coach_log").fetchone()[0] == 0
    store.close()
