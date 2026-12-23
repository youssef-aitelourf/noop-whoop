"""The coach's history: one line per message or decision, only ever added.

The iPhone writes the lines. Their content is kept as is and never written to the server's logs.
"""

import json
from datetime import UTC, datetime
from typing import Annotated, Any, Literal
from uuid import UUID

from fastapi import HTTPException
from pydantic import AfterValidator, Field

from app.backup import MAX_CLOCK_LEAD, PlausibleDate, compact, returnable
from app.schemas import Input
from app.store import Store, to_utc_text

MAX_PAYLOAD_BYTES = 200 * 1000


class Event(Input):
    id: UUID
    at: PlausibleDate
    kind: Literal["message", "decision"]
    payload: Annotated[dict[str, Any], AfterValidator(returnable)]


class EventsIn(Input):
    events: Annotated[list[Event], Field(min_length=1, max_length=100)]


def append(store: Store, user_id: str, events: list[Event]) -> None:
    """All or nothing. A line already stored is left as it was: the phone resends after a cut."""
    latest = datetime.now(UTC) + MAX_CLOCK_LEAD
    rows = []
    for event in events:
        if event.at > latest:
            raise HTTPException(422, "Date d'historique dans le futur. Vérifie l'heure de ton iPhone.")
        payload = compact(event.payload)
        if len(payload.encode()) > MAX_PAYLOAD_BYTES:
            raise HTTPException(413, "Une ligne de l'historique est trop volumineuse.")
        rows.append((user_id, str(event.id), to_utc_text(event.at), event.kind, payload))
    with store.write() as db:
        db.executemany(
            """INSERT INTO coach_log (user_id, id, at, kind, payload) VALUES (?, ?, ?, ?, ?)
               ON CONFLICT (user_id, id) DO NOTHING""",
            rows,
        )


def _event(row: Any) -> dict[str, Any]:
    return {"id": row["id"], "at": row["at"], "kind": row["kind"], "payload": json.loads(row["payload"])}


def page(
    store: Store, user_id: str, before: datetime | None = None, before_id: UUID | None = None, limit: int = 100
) -> dict[str, Any]:
    """Newest first. `before` and `before_id` name the last line already received."""
    where, values = "user_id = ?", [user_id]
    with store.read() as db:
        if before is not None:
            cursor = db.execute(
                "SELECT at, seq FROM coach_log WHERE user_id = ? AND id = ?", (user_id, str(before_id))
            ).fetchone()
            if cursor:
                # Several lines can share a second: the order of arrival separates them.
                where += " AND (at, seq) < (?, ?)"
                values += [cursor["at"], cursor["seq"]]
            else:
                where += " AND at < ?"
                # The last years cannot all be converted to UTC.
                values.append(to_utc_text(min(before, datetime(9999, 1, 1, tzinfo=UTC))))
        rows = db.execute(
            f"SELECT id, at, kind, payload FROM coach_log WHERE {where} ORDER BY at DESC, seq DESC LIMIT ?",
            (*values, limit + 1),
        ).fetchall()
    return {"events": [_event(row) for row in rows[:limit]], "more": len(rows) > limit}


def delete(store: Store, user_id: str) -> None:
    with store.write() as db:
        db.execute("DELETE FROM coach_log WHERE user_id = ?", (user_id,))
