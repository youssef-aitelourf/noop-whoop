"""Raw data of the strap and of the app, kept exactly as sent. Part of "Noop 1": nothing here edits or deletes.

The files are the archive. `raw.db` is only their index: every file name says what the index knows,
so `rebuild` can make it again from the folder.
"""

import hashlib
import os
import re
import shutil
import sqlite3
import tempfile
import threading
from datetime import UTC, datetime
from pathlib import Path
from typing import Any, Literal

from fastapi import HTTPException

from app.store import utc_now

# strap: memory, heart rate, events, replies. stream: optical signal and movement. app: copy of the app's data.
Lane = Literal["strap", "stream", "app"]

GIB = 1024**3
# The heavy signal stops first, so that the rest always has room.
STREAM_FREE_BYTES = 20 * GIB
MIN_FREE_BYTES = 2 * GIB

NAME = re.compile(r"(strap|stream|app)-(\d+)-(\d+)-(\d+)-([0-9a-f]{64})\.nraw")
USER_FOLDER = re.compile(r"[0-9a-f-]{36}")

SCHEMA = """
CREATE TABLE IF NOT EXISTS files (
    seq INTEGER PRIMARY KEY AUTOINCREMENT,
    user_id TEXT NOT NULL,
    sha256 TEXT NOT NULL,
    lane TEXT NOT NULL,
    started_ms INTEGER NOT NULL,
    ended_ms INTEGER NOT NULL,
    records INTEGER NOT NULL,
    size INTEGER NOT NULL,
    received_at TEXT NOT NULL,
    path TEXT NOT NULL,
    UNIQUE (user_id, sha256)
)
"""


class RawArchive:
    def __init__(self, folder: str) -> None:
        self.folder = Path(folder)
        self.folder.mkdir(parents=True, exist_ok=True, mode=0o700)
        self._lock = threading.Lock()
        self._db = sqlite3.connect(self.folder / "raw.db", check_same_thread=False, isolation_level=None)
        self._db.row_factory = sqlite3.Row
        self._db.execute("PRAGMA journal_mode = WAL")
        self._db.execute("PRAGMA synchronous = FULL")
        self._db.execute(SCHEMA)

    def close(self) -> None:
        with self._lock:
            self._db.close()

    def free_bytes(self) -> int:
        return shutil.disk_usage(self.folder).free

    def add(
        self, user_id: str, sha256: str, lane: Lane, started_ms: int, ended_ms: int, records: int, content: bytes
    ) -> bool:
        """True when the file is new. Returns only once it is on the disk: the iPhone then deletes its copy."""
        if hashlib.sha256(content).hexdigest() != sha256:
            raise HTTPException(422, "Fichier abîmé pendant l'envoi.")
        with self._lock:
            row = self._db.execute(
                "SELECT path, size FROM files WHERE user_id = ? AND sha256 = ?", (user_id, sha256)
            ).fetchone()
            if row is not None and self._is_whole(row):
                return False
            free = self.free_bytes()
            if free < MIN_FREE_BYTES or (lane == "stream" and free < STREAM_FREE_BYTES):
                raise HTTPException(507, "Plus assez de place sur le serveur.")
            # Filed by the day it arrived: the clock of a phone can be wrong.
            now = datetime.now(UTC)
            name = f"{lane}-{started_ms}-{ended_ms}-{records}-{sha256}.nraw"
            path = Path(row["path"]) if row is not None else Path(user_id, f"{now:%Y-%m-%d}", name)
            self._write(self.folder / path, content)
            self._db.execute(
                """INSERT OR IGNORE INTO files
                   (user_id, sha256, lane, started_ms, ended_ms, records, size, received_at, path)
                   VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)""",
                (user_id, sha256, lane, started_ms, ended_ms, records, len(content), utc_now(), str(path)),
            )
        return row is None

    def _is_whole(self, row: sqlite3.Row) -> bool:
        try:
            return (self.folder / row["path"]).stat().st_size == row["size"]
        except FileNotFoundError:
            return False

    def _write(self, path: Path, content: bytes) -> None:
        path.parent.mkdir(parents=True, exist_ok=True, mode=0o700)
        descriptor, temporary = tempfile.mkstemp(dir=path.parent, prefix=".partial-")
        try:
            with os.fdopen(descriptor, "wb") as file:
                file.write(content)
                file.flush()
                os.fsync(file.fileno())
            os.replace(temporary, path)
        finally:
            Path(temporary).unlink(missing_ok=True)
        # The names too, up to the archive's own folder: a new day is a new folder.
        for folder in (path.parent, path.parent.parent, self.folder):
            descriptor = os.open(folder, os.O_RDONLY)
            try:
                os.fsync(descriptor)
            finally:
                os.close(descriptor)

    def page(self, user_id: str, after: int, limit: int, lane: Lane | None) -> list[dict[str, Any]]:
        with self._lock:
            rows = self._db.execute(
                """SELECT seq, sha256, lane, started_ms, ended_ms, records, size, received_at FROM files
                   WHERE user_id = ? AND seq > ? AND (? IS NULL OR lane = ?) ORDER BY seq LIMIT ?""",
                (user_id, after, lane, lane, limit),
            ).fetchall()
        return [dict(row) for row in rows]

    def summary(self, user_id: str) -> list[dict[str, Any]]:
        with self._lock:
            rows = self._db.execute(
                """SELECT lane, COUNT(*) AS files, SUM(size) AS bytes, SUM(records) AS records,
                          MIN(started_ms) AS started_ms, MAX(ended_ms) AS ended_ms, MAX(received_at) AS received_at
                   FROM files WHERE user_id = ? GROUP BY lane ORDER BY lane""",
                (user_id,),
            ).fetchall()
        return [dict(row) for row in rows]

    def read(self, user_id: str, sha256: str) -> bytes:
        with self._lock:
            row = self._db.execute(
                "SELECT path FROM files WHERE user_id = ? AND sha256 = ?", (user_id, sha256)
            ).fetchone()
        if row is None:
            raise HTTPException(404, "Fichier inconnu.")
        return (self.folder / row["path"]).read_bytes()

    def rebuild(self) -> int:
        """Adds to the index the files it does not know. Returns how many."""
        added = 0
        with self._lock:
            for path in sorted(self.folder.glob("*/*/*.nraw"), key=lambda path: (path.parent.name, path.name)):
                match = NAME.fullmatch(path.name)
                user_id = path.parent.parent.name
                if match is None or not USER_FOLDER.fullmatch(user_id):
                    continue
                lane, started, ended, records, sha256 = match.groups()
                stat = path.stat()
                received = datetime.fromtimestamp(stat.st_mtime, UTC).strftime("%Y-%m-%dT%H:%M:%S.%fZ")
                added += self._db.execute(
                    """INSERT OR IGNORE INTO files
                       (user_id, sha256, lane, started_ms, ended_ms, records, size, received_at, path)
                       VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)""",
                    (
                        user_id, sha256, lane, int(started), int(ended), int(records), stat.st_size, received,
                        str(path.relative_to(self.folder)),
                    ),
                ).rowcount
        return added
