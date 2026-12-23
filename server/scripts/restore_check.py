"""Proves that a nightly backup can be read back, on the computer that holds the private key.

From `server/`:  python -m scripts.restore_check noop-2026-01-31.db.age --identity ~/.config/noop/age.key

Prints row counts only: no e-mail, no meal. The clear copy is deleted, unless `--output` keeps it.
"""

import argparse
import os
import sqlite3
import sys
import tempfile
from pathlib import Path

from pyrage import DecryptError, IdentityError, decrypt, x25519

TABLES = (
    "users",
    "profiles",
    "goals",
    "entries",
    "favorites",
    "custom_foods",
    "backups",
    "coach_settings",
    "coach_log",
    "removed_entries",
)
# Added later: a backup made before does not have them.
RECENT_TABLES = ("coach_settings", "coach_log", "removed_entries")


def read_identities(path: Path) -> list[x25519.Identity]:
    """A file made by `age-keygen`: comment lines, then the private key."""
    lines = (line.strip() for line in path.read_text(encoding="utf-8").splitlines())
    keys = [line for line in lines if line.startswith("AGE-SECRET-KEY-")]
    if not keys:
        sys.exit("Aucune clé privée age dans ce fichier.")
    return [x25519.Identity.from_str(key) for key in keys]


def count_rows(database: Path) -> dict[str, int]:
    db = sqlite3.connect(database)
    try:
        if db.execute("PRAGMA integrity_check").fetchone()[0] != "ok":
            raise sqlite3.DatabaseError("integrity_check a échoué")
        present = {row[0] for row in db.execute("SELECT name FROM sqlite_master WHERE type = 'table'")}
        tables = [table for table in TABLES if table in present or table not in RECENT_TABLES]
        return {table: db.execute(f"SELECT COUNT(*) FROM {table}").fetchone()[0] for table in tables}
    finally:
        db.close()


def restore(backup: Path, identity: Path, output: Path) -> dict[str, int]:
    clear = decrypt(backup.read_bytes(), read_identities(identity))
    # Never over an existing file, and readable by its owner only.
    descriptor = os.open(output, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600)
    try:
        with os.fdopen(descriptor, "wb") as file:
            file.write(clear)
        return count_rows(output)
    except BaseException:
        output.unlink(missing_ok=True)
        raise


def main(arguments: list[str] | None = None) -> None:
    parser = argparse.ArgumentParser(prog="scripts.restore_check")
    parser.add_argument("backup", type=Path, help="noop-YYYY-MM-DD.db.age")
    parser.add_argument("--identity", type=Path, required=True, help="private age key file")
    parser.add_argument("--output", type=Path, help="keep the restored database here")
    options = parser.parse_args(arguments)
    try:
        if options.output:
            counts = restore(options.backup, options.identity, options.output)
        else:
            with tempfile.TemporaryDirectory() as directory:
                counts = restore(options.backup, options.identity, Path(directory) / "noop.db")
    except FileExistsError:
        sys.exit("Le fichier de sortie existe déjà. Rien n'a changé.")
    except (DecryptError, IdentityError):
        sys.exit("Déchiffrement impossible : mauvaise clé ou fichier abîmé.")
    except (OSError, sqlite3.Error) as error:
        sys.exit(f"Restauration impossible : {error}")
    print("Sauvegarde lisible : " + ", ".join(f"{table}={count}" for table, count in counts.items()))


if __name__ == "__main__":
    main()
