import os
import sqlite3
import subprocess
import sys
from pathlib import Path

import pytest
from pyrage import decrypt, x25519

from app import nightly
from app.store import Store
from tests.conftest import add_user

SERVER = Path(__file__).resolve().parents[1]


@pytest.fixture
def identity() -> x25519.Identity:
    return x25519.Identity.generate()


@pytest.fixture
def ready(settings, identity):
    """A database still open by the server, and a configured recipient."""
    settings.backup_age_recipient = str(identity.to_public())
    store = Store(settings.database_path)
    add_user(store, "alice@example.com")
    with store.write() as db:
        user_id = db.execute("SELECT id FROM users").fetchone()[0]
        db.execute("INSERT INTO goals VALUES (?, '2026-03-01', 150, 200, 70)", (user_id,))
        db.execute("INSERT INTO sessions (token_hash, user_id, created_at, expires_at) VALUES ('live-token-hash', ?, 'a', 'b')", (user_id,))
        # Deleted before the backup: must not survive in the free space of the copy.
        db.execute("INSERT INTO sessions (token_hash, user_id, created_at, expires_at) VALUES ('gone-token-hash', ?, 'a', 'b')", (user_id,))
        db.execute("DELETE FROM sessions WHERE token_hash = 'gone-token-hash'")
        db.execute("INSERT INTO rate_limits VALUES ('login:ip:203.0.113.9', 1)")
    yield settings
    store.close()


def files(settings) -> list[str]:
    directory = Path(settings.backups_dir)
    return sorted(path.name for path in directory.iterdir()) if directory.exists() else []


def test_backup_decrypts_and_opens_with_the_same_rows(ready, identity, tmp_path):
    path = nightly.run(ready)
    assert path.name.startswith("noop-") and path.name.endswith(".db.age")
    assert files(ready) == [path.name]
    assert path.stat().st_mode & 0o777 == 0o600
    assert b"alice@example.com" not in path.read_bytes()

    clear = decrypt(path.read_bytes(), [identity])
    for absent in (b"live-token-hash", b"gone-token-hash", b"203.0.113.9"):
        assert absent not in clear
    restored = tmp_path / "restored.db"
    restored.write_bytes(clear)
    copy, source = sqlite3.connect(restored), sqlite3.connect(ready.database_path)
    assert copy.execute("PRAGMA integrity_check").fetchone()[0] == "ok"
    for table in ("users", "profiles", "goals", "entries", "favorites", "backups"):
        query = f"SELECT * FROM {table}"
        assert copy.execute(query).fetchall() == source.execute(query).fetchall()
    assert copy.execute("SELECT COUNT(*) FROM sessions").fetchone()[0] == 0
    assert copy.execute("SELECT COUNT(*) FROM rate_limits").fetchone()[0] == 0
    # The server's own data is left alone.
    assert source.execute("SELECT COUNT(*) FROM sessions").fetchone()[0] == 1
    copy.close()
    source.close()


def test_only_the_14_newest_are_kept(ready):
    directory = Path(ready.backups_dir)
    directory.mkdir()
    old = [f"noop-2020-01-{day:02d}.db.age" for day in range(1, 15)]
    for name in old:
        (directory / name).write_bytes(b"old")
    (directory / "autre.txt").write_text("keep")
    path = nightly.run(ready)
    assert files(ready) == sorted(["autre.txt", *old[1:], path.name])


def test_twice_the_same_day_keeps_one_file(ready):
    first = nightly.run(ready)
    assert nightly.run(ready) == first
    assert files(ready) == [first.name]


@pytest.mark.parametrize("recipient", ["", "age1faux", "AGE-SECRET-KEY-1FAUX"])
def test_without_a_public_key_nothing_is_written(ready, recipient):
    ready.backup_age_recipient = recipient
    with pytest.raises(SystemExit) as stopped:
        nightly.main(ready)
    assert "BACKUP_AGE_RECIPIENT" in stopped.value.code
    assert files(ready) == []


def test_a_failed_write_leaves_no_file(ready, monkeypatch):
    def fail(*arguments):
        raise OSError("disque plein")

    monkeypatch.setattr(nightly.os, "replace", fail)
    with pytest.raises(SystemExit) as stopped:
        nightly.main(ready)
    assert "Sauvegarde" in stopped.value.code
    assert files(ready) == []


def test_missing_database_is_not_created(settings, identity):
    settings.backup_age_recipient = str(identity.to_public())
    with pytest.raises(SystemExit):
        nightly.main(settings)
    assert not Path(settings.database_path).exists()
    assert files(settings) == []


def test_command_line_exits_with_1_and_a_french_message(ready):
    environment = os.environ | {
        "DATABASE_PATH": ready.database_path,
        "BACKUPS_DIR": ready.backups_dir,
        "BACKUP_AGE_RECIPIENT": "",
    }
    command = [sys.executable, "-m", "app.nightly"]
    result = subprocess.run(command, cwd=SERVER, env=environment, capture_output=True, text=True)
    assert result.returncode == 1
    assert "BACKUP_AGE_RECIPIENT" in result.stderr
    assert "Traceback" not in result.stderr
    assert files(ready) == []

    environment["BACKUP_AGE_RECIPIENT"] = ready.backup_age_recipient
    result = subprocess.run(command, cwd=SERVER, env=environment, capture_output=True, text=True)
    assert result.returncode == 0, result.stderr
    assert len(files(ready)) == 1
