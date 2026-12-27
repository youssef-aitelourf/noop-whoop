import hashlib
import shutil
from collections import namedtuple

import pytest

from app import raw_archive
from app.admin import print_raw_summary
from app.raw_archive import GIB, RawArchive

CONTENT = bytes(range(256)) * 20
Usage = namedtuple("Usage", "total used free")


def digest(content: bytes) -> str:
    return hashlib.sha256(content).hexdigest()


def put(client, content=CONTENT, name=None, lane="strap", started=1_800_000_000_000, ended=1_800_000_060_000, records=60):
    return client.put(
        f"/v1/raw/{name or digest(content)}",
        params={"lane": lane, "started_ms": started, "ended_ms": ended, "records": records},
        content=content,
    )


def stored(settings):
    from pathlib import Path

    return sorted(Path(settings.raw_dir).glob("*/*/*.nraw"))


def test_a_file_comes_back_byte_for_byte(client):
    assert put(client).status_code == 204
    answer = client.get(f"/v1/raw/{digest(CONTENT)}")
    assert answer.status_code == 200 and answer.content == CONTENT
    [line] = client.get("/v1/raw").json()
    assert line["sha256"] == digest(CONTENT) and line["size"] == len(CONTENT) and line["records"] == 60


def test_the_same_file_twice_is_kept_once(client, settings):
    assert put(client).status_code == 204
    assert put(client).status_code == 204
    assert len(stored(settings)) == 1 and len(client.get("/v1/raw").json()) == 1


def test_a_file_lost_on_the_disk_is_written_again(client, settings):
    put(client)
    stored(settings)[0].unlink()
    assert put(client).status_code == 204
    assert client.get(f"/v1/raw/{digest(CONTENT)}").content == CONTENT


def test_a_damaged_file_is_refused_and_not_kept(client, settings):
    assert put(client, CONTENT + b"x", name=digest(CONTENT)).status_code == 422
    assert stored(settings) == [] and client.get("/v1/raw").json() == []


@pytest.mark.parametrize("change", [
    {"lane": "other"}, {"records": 0}, {"started": -1}, {"name": "../../etc"}, {"name": "A" * 64}, {"started": 10**20},
])
def test_wrong_descriptions_are_refused(client, change):
    assert put(client, **change).status_code in (404, 422)


def test_empty_and_too_large_files_are_refused(client):
    assert put(client, b"").status_code == 422
    assert put(client, bytes(5 * 1024 * 1024 + 1)).status_code == 413
    assert put(client, bytes(5 * 1024 * 1024)).status_code == 204


def test_one_account_cannot_see_the_files_of_another(client, other_client):
    put(client)
    assert other_client.get("/v1/raw").json() == []
    assert other_client.get("/v1/raw/summary").json() == []
    assert other_client.get(f"/v1/raw/{digest(CONTENT)}").status_code == 404
    # The same content sent by both stays with each.
    assert put(other_client).status_code == 204
    assert len(other_client.get("/v1/raw").json()) == 1 and len(client.get("/v1/raw").json()) == 1


def test_an_account_is_required(anonymous):
    assert put(anonymous).status_code == 401
    assert anonymous.get("/v1/raw").status_code == 401
    assert anonymous.get(f"/v1/raw/{digest(CONTENT)}").status_code == 401


def test_nothing_can_be_changed_or_deleted(client):
    put(client)
    path = f"/v1/raw/{digest(CONTENT)}"
    assert client.delete(path).status_code == 405
    assert client.post(path).status_code == 405 and client.patch(path).status_code == 405
    assert client.delete("/v1/raw").status_code == 405


def test_the_list_goes_page_by_page_and_by_lane(client):
    for number in range(5):
        put(client, bytes([number]) * 10, lane="stream" if number == 2 else "strap")
    first = client.get("/v1/raw", params={"limit": 3}).json()
    rest = client.get("/v1/raw", params={"limit": 3, "after": first[-1]["seq"]}).json()
    assert len(first) == 3 and len(rest) == 2
    assert len({line["sha256"] for line in first + rest}) == 5
    assert len(client.get("/v1/raw", params={"lane": "stream"}).json()) == 1


def test_the_heavy_signal_stops_before_the_rest_when_the_disk_fills(client, monkeypatch):
    monkeypatch.setattr(raw_archive.shutil, "disk_usage", lambda _: Usage(0, 0, 10 * GIB))
    assert put(client, b"signal", lane="stream").status_code == 507
    assert put(client, b"memory").status_code == 204
    monkeypatch.setattr(raw_archive.shutil, "disk_usage", lambda _: Usage(0, 0, GIB))
    assert put(client, b"more memory").status_code == 507


def test_the_index_can_be_made_again_from_the_files(client, settings, app, store, capsys, tmp_path):
    put(client)
    put(client, b"signal", lane="stream")
    before = client.get("/v1/raw").json()
    copy = tmp_path / "copy"
    shutil.copytree(settings.raw_dir, copy, ignore=shutil.ignore_patterns("raw.db*"))
    archive = RawArchive(str(copy))
    assert archive.rebuild() == 2 and archive.rebuild() == 0
    with store.read() as db:
        user_id = db.execute("SELECT id FROM users").fetchone()[0]
    again = archive.page(user_id, 0, 10, None)
    keys = ("sha256", "lane", "started_ms", "ended_ms", "records", "size")
    pick = lambda lines: sorted(tuple(line[key] for key in keys) for line in lines)
    assert pick(again) == pick(before)
    assert archive.read(user_id, digest(CONTENT)) == CONTENT
    print_raw_summary(store, "alice@example.com", archive)
    assert "strap : 1 fichiers" in capsys.readouterr().out


def test_the_archive_survives_a_restart(client, settings, foods, app):
    from fastapi.testclient import TestClient

    from app.main import create_app

    put(client)
    again = TestClient(create_app(settings, foods))
    again.headers["Authorization"] = client.headers["Authorization"]
    assert again.get(f"/v1/raw/{digest(CONTENT)}").content == CONTENT
