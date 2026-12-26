import sqlite3
import threading
from collections.abc import Iterator
from contextlib import contextmanager
from datetime import UTC, datetime
from pathlib import Path

# One entry per schema version. Never edit a published entry: add a new one.
MIGRATIONS = [
    """
    CREATE TABLE users (
        id TEXT PRIMARY KEY,
        email TEXT NOT NULL UNIQUE,
        password_hash TEXT NOT NULL,
        created_at TEXT NOT NULL,
        disabled INTEGER NOT NULL DEFAULT 0
    );
    CREATE TABLE sessions (
        token_hash TEXT PRIMARY KEY,
        user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
        created_at TEXT NOT NULL,
        expires_at TEXT NOT NULL
    );
    CREATE INDEX sessions_user ON sessions(user_id);
    CREATE TABLE rate_limits (bucket TEXT NOT NULL, at REAL NOT NULL);
    CREATE INDEX rate_limits_bucket ON rate_limits(bucket, at);
    CREATE TABLE profiles (
        user_id TEXT PRIMARY KEY REFERENCES users(id) ON DELETE CASCADE,
        birth_date TEXT NOT NULL,
        height_cm REAL NOT NULL,
        sex TEXT NOT NULL
    );
    CREATE TABLE goals (
        user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
        start_date TEXT NOT NULL,
        protein REAL NOT NULL,
        net_carbs REAL NOT NULL,
        fat REAL NOT NULL,
        PRIMARY KEY (user_id, start_date)
    );
    CREATE TABLE entries (
        user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
        id TEXT NOT NULL,
        date TEXT NOT NULL,
        meal TEXT NOT NULL,
        eaten_at TEXT NOT NULL,
        created_at TEXT NOT NULL,
        food_id TEXT NOT NULL,
        food_name TEXT NOT NULL,
        brand TEXT,
        source TEXT NOT NULL,
        quantity REAL NOT NULL,
        portion_label TEXT NOT NULL,
        grams REAL NOT NULL,
        kcal_100 REAL NOT NULL,
        protein_100 REAL NOT NULL,
        net_carbs_100 REAL NOT NULL,
        fat_100 REAL NOT NULL,
        alcohol_100 REAL NOT NULL,
        PRIMARY KEY (user_id, id)
    );
    CREATE INDEX entries_day ON entries(user_id, date);
    CREATE TABLE favorites (
        user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
        food_id TEXT NOT NULL,
        created_at TEXT NOT NULL,
        PRIMARY KEY (user_id, food_id)
    );
    CREATE TABLE backups (
        user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
        block TEXT NOT NULL,
        updated_at TEXT NOT NULL,
        payload TEXT NOT NULL,
        PRIMARY KEY (user_id, block)
    );
    """,
    """
    CREATE TABLE custom_foods (
        user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
        id TEXT NOT NULL,
        barcode TEXT,
        search_text TEXT NOT NULL,
        food TEXT NOT NULL,
        created_at TEXT NOT NULL,
        PRIMARY KEY (user_id, id)
    );
    CREATE INDEX custom_foods_barcode ON custom_foods(user_id, barcode);
    """,
    """
    CREATE TABLE removed_entries (
        user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
        id TEXT NOT NULL,
        date TEXT NOT NULL,
        meal TEXT NOT NULL,
        eaten_at TEXT NOT NULL,
        created_at TEXT NOT NULL,
        food_id TEXT NOT NULL,
        food_name TEXT NOT NULL,
        brand TEXT,
        source TEXT NOT NULL,
        quantity REAL NOT NULL,
        portion_label TEXT NOT NULL,
        grams REAL NOT NULL,
        kcal_100 REAL NOT NULL,
        protein_100 REAL NOT NULL,
        net_carbs_100 REAL NOT NULL,
        fat_100 REAL NOT NULL,
        alcohol_100 REAL NOT NULL,
        PRIMARY KEY (user_id, id)
    );
    CREATE INDEX removed_entries_food ON removed_entries(user_id, food_id);
    """,
    """
    CREATE TABLE coach_settings (
        user_id TEXT PRIMARY KEY REFERENCES users(id) ON DELETE CASCADE,
        model TEXT NOT NULL
    );
    """,
    """
    CREATE TABLE coach_log (
        seq INTEGER PRIMARY KEY AUTOINCREMENT,
        user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
        id TEXT NOT NULL,
        at TEXT NOT NULL,
        kind TEXT NOT NULL,
        payload TEXT NOT NULL,
        UNIQUE (user_id, id)
    );
    CREATE INDEX coach_log_newest ON coach_log(user_id, at, seq);
    """,
    """
    ALTER TABLE users ADD COLUMN owner INTEGER NOT NULL DEFAULT 0;
    ALTER TABLE users ADD COLUMN recovery_hash TEXT;
    ALTER TABLE sessions ADD COLUMN id TEXT;
    ALTER TABLE sessions ADD COLUMN device TEXT;
    ALTER TABLE sessions ADD COLUMN last_seen_at TEXT;
    UPDATE sessions SET id = lower(hex(randomblob(16)));
    CREATE UNIQUE INDEX sessions_id ON sessions(id);
    CREATE TABLE invitations (
        code TEXT PRIMARY KEY,
        created_by TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
        created_at TEXT NOT NULL,
        expires_at TEXT NOT NULL
    );
    """,
]


def utc_now() -> str:
    """Fixed-width UTC timestamp: comparing two of them as text compares the times."""
    return to_utc_text(datetime.now(UTC))


def to_utc_text(moment: datetime) -> str:
    if moment.tzinfo is None:
        moment = moment.replace(tzinfo=UTC)
    return moment.astimezone(UTC).strftime("%Y-%m-%dT%H:%M:%S.%fZ")


class Store:
    """Personal data. One connection shared by every request, one request at a time."""

    def __init__(self, path: str) -> None:
        if path != ":memory:":
            Path(path).parent.mkdir(parents=True, exist_ok=True)
        self._lock = threading.RLock()
        self._connection = sqlite3.connect(path, check_same_thread=False, isolation_level=None)
        self._connection.row_factory = sqlite3.Row
        self._connection.execute("PRAGMA busy_timeout = 10000")
        self._connection.execute("PRAGMA journal_mode = WAL")
        self._connection.execute("PRAGMA foreign_keys = ON")
        self._migrate()

    def _migrate(self) -> None:
        with self._lock:
            self._connection.execute("BEGIN IMMEDIATE")
            try:
                version = self._connection.execute("PRAGMA user_version").fetchone()[0]
                for number, script in enumerate(MIGRATIONS[version:], start=version + 1):
                    for statement in script.split(";"):
                        stmt = statement.strip()
                        if stmt:
                            self._connection.execute(stmt)
                    self._connection.execute(f"PRAGMA user_version = {number}")
            except BaseException:
                self._connection.execute("ROLLBACK")
                raise
            self._connection.execute("COMMIT")

    @contextmanager
    def read(self) -> Iterator[sqlite3.Connection]:
        with self._lock:
            yield self._connection

    @contextmanager
    def write(self) -> Iterator[sqlite3.Connection]:
        """One transaction: everything is saved, or nothing if the block raises."""
        with self._lock:
            self._connection.execute("BEGIN IMMEDIATE")
            try:
                yield self._connection
            except BaseException:
                self._connection.execute("ROLLBACK")
                raise
            self._connection.execute("COMMIT")

    def close(self) -> None:
        with self._lock:
            self._connection.close()
