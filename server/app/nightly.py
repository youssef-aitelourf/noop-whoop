"""Encrypted copy of noop.db, run every night on the server: python -m app.nightly"""

import os
import sqlite3
import sys
import tempfile
from datetime import UTC, datetime
from pathlib import Path

from pyrage import RecipientError, encrypt, x25519

from app.config import Settings, get_settings

KEPT_BACKUPS = 14


def clear_copy(database_path: str) -> bytes:
    """The database without sessions nor login attempts, built in memory: nothing clear is written."""
    # Read-only: the server may be writing, and a missing database must not be created.
    source = sqlite3.connect(f"{Path(database_path).resolve().as_uri()}?mode=ro", uri=True, timeout=10)
    source.execute("PRAGMA busy_timeout = 10000")
    copy = sqlite3.connect(":memory:", isolation_level=None)
    try:
        source.backup(copy)
        copy.execute("PRAGMA temp_store = MEMORY")
        copy.execute("DELETE FROM sessions")
        copy.execute("DELETE FROM rate_limits")
        # Also erases what was deleted earlier and still sits in free pages.
        copy.execute("VACUUM")
        return copy.serialize()
    finally:
        copy.close()
        source.close()


def write_atomically(path: Path, content: bytes) -> None:
    descriptor, temporary = tempfile.mkstemp(dir=path.parent, prefix=".noop-", suffix=".tmp")
    try:
        with os.fdopen(descriptor, "wb") as file:
            os.fchmod(file.fileno(), 0o600)
            file.write(content)
            file.flush()
            os.fsync(file.fileno())
        os.replace(temporary, path)
    finally:
        Path(temporary).unlink(missing_ok=True)


def run(settings: Settings) -> Path:
    # Checked first: without a valid key, nothing is read or written.
    recipient = x25519.Recipient.from_str(settings.backup_age_recipient.strip())
    directory = Path(settings.backups_dir)
    directory.mkdir(parents=True, exist_ok=True)
    path = directory / f"noop-{datetime.now(UTC):%Y-%m-%d}.db.age"
    write_atomically(path, encrypt(clear_copy(settings.database_path), [recipient]))
    for old in sorted(directory.glob("noop-????-??-??.db.age"))[:-KEPT_BACKUPS]:
        old.unlink()
    return path


def main(settings: Settings | None = None) -> None:
    try:
        path = run(settings or get_settings())
    except RecipientError:
        sys.exit("BACKUP_AGE_RECIPIENT est vide ou invalide : il faut la clé publique age (age1...).")
    except (OSError, sqlite3.Error) as error:
        sys.exit(f"Sauvegarde impossible : {error}")
    print(f"Sauvegarde écrite : {path.name}")


if __name__ == "__main__":
    main()
