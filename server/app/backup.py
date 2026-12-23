"""Copy of the data the iPhone owns. The server files each block away without reading it."""

import json
from datetime import UTC, datetime, timedelta
from typing import Annotated, Any, Literal

from fastapi import HTTPException
from pydantic import AfterValidator, Field

from app.schemas import Input
from app.store import Store, to_utc_text, utc_now

BackupBlock = Literal["weights", "steps", "workouts", "journal", "coach_memory", "tiles", "whoop_days"]

# A wrong clock on the phone must not block every later copy.
MAX_CLOCK_LEAD = timedelta(days=1)


def plausible_date(moment: datetime) -> datetime:
    if moment.tzinfo is None:
        moment = moment.replace(tzinfo=UTC)
    # Early years cannot be converted to UTC or do not sort as text.
    if moment < datetime(1970, 1, 1, tzinfo=UTC):
        raise ValueError("date too old")
    return moment


def compact(value: Any) -> str:
    return json.dumps(value, ensure_ascii=False, allow_nan=False, separators=(",", ":"))


def returnable(data: Any) -> Any:
    # NaN, infinity and lone surrogates are read by the parser but could never be sent back.
    compact(data).encode()
    return data


PlausibleDate = Annotated[datetime, AfterValidator(plausible_date)]


class BackupIn(Input):
    updated_at: PlausibleDate
    schema_version: Annotated[int, Field(ge=1)]
    data: Annotated[Any, AfterValidator(returnable)]


def put_block(store: Store, user_id: str, block: BackupBlock, body: BackupIn, force: bool) -> None:
    if body.updated_at > datetime.now(UTC) + MAX_CLOCK_LEAD:
        raise HTTPException(422, "Date de copie dans le futur. Vérifie l'heure de ton iPhone.")
    updated_at = to_utc_text(body.updated_at)
    payload = compact({"schema_version": body.schema_version, "data": body.data})
    with store.write() as db:
        row = db.execute(
            "SELECT updated_at FROM backups WHERE user_id = ? AND block = ?", (user_id, block)
        ).fetchone()
        # The same date is accepted: it is a resend after a cut.
        if row and row["updated_at"] > updated_at and not force:
            raise HTTPException(409, "Le serveur a une copie plus récente.")
        db.execute(
            "INSERT OR REPLACE INTO backups (user_id, block, updated_at, payload) VALUES (?, ?, ?, ?)",
            (user_id, block, updated_at, payload),
        )


def list_blocks(store: Store, user_id: str) -> list[dict[str, Any]]:
    """`size` is the number of bytes stored for the block."""
    with store.read() as db:
        rows = db.execute(
            """SELECT block, updated_at, length(CAST(payload AS BLOB)) AS size
               FROM backups WHERE user_id = ? ORDER BY block""",
            (user_id,),
        ).fetchall()
    return [dict(row) for row in rows]


def _block_body(updated_at: str, payload: str) -> dict[str, Any]:
    return {"updated_at": updated_at, **json.loads(payload)}


def get_block(store: Store, user_id: str, block: BackupBlock) -> dict[str, Any]:
    with store.read() as db:
        row = db.execute(
            "SELECT updated_at, payload FROM backups WHERE user_id = ? AND block = ?", (user_id, block)
        ).fetchone()
    if row is None:
        raise HTTPException(404, "Aucune copie.")
    return _block_body(row["updated_at"], row["payload"])


def export_account(store: Store, user_id: str, email: str) -> dict[str, Any]:
    """Everything the account owns. Never reads `users` or `sessions`, where the secrets are."""

    def own_rows(query: str) -> list[dict[str, Any]]:
        rows = [dict(row) for row in db.execute(query, (user_id,))]
        for row in rows:
            row.pop("user_id", None)
        return rows

    with store.read() as db:
        profile = own_rows("SELECT * FROM profiles WHERE user_id = ?")
        goals = own_rows("SELECT * FROM goals WHERE user_id = ? ORDER BY start_date")
        entries = own_rows("SELECT * FROM entries WHERE user_id = ? ORDER BY date, eaten_at, id")
        favorites = own_rows("SELECT * FROM favorites WHERE user_id = ? ORDER BY created_at, food_id")
        custom = own_rows("SELECT * FROM custom_foods WHERE user_id = ? ORDER BY created_at, id")
        blocks = own_rows("SELECT * FROM backups WHERE user_id = ? ORDER BY block")
        coach = own_rows("SELECT * FROM coach_settings WHERE user_id = ?")
        log = own_rows("SELECT id, at, kind, payload FROM coach_log WHERE user_id = ? ORDER BY at, seq")
    return {
        "exported_at": utc_now(),
        "email": email,
        "profile": profile[0] if profile else None,
        "goals": goals,
        "entries": entries,
        "favorites": favorites,
        "coach_model": coach[0]["model"] if coach else None,
        "coach_log": [row | {"payload": json.loads(row["payload"])} for row in log],
        "custom_foods": [json.loads(row["food"]) | {"barcode": row["barcode"]} for row in custom],
        "backup": {row["block"]: _block_body(row["updated_at"], row["payload"]) for row in blocks},
    }
