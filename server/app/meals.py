"""Entries, days, recent foods and favorites. Every query is limited to one account.

An entry keeps its own values, for 100 g, so a change of the food database leaves the past alone.
"""

import sqlite3
from datetime import date, datetime, timedelta
from uuid import UUID

from fastapi import HTTPException

from app import custom_foods
from app.foods import FoodSource
from app.goals import goal_for, list_goals, today_utc
from app.schemas import Day, DayTotals, Entry, EntryIn, EntryPatch, Food, Nutrients, RecentFood
from app.store import Store, to_utc_text, utc_now

NUTRIENTS = tuple(Nutrients.model_fields)
FIRST_DATE = date(2000, 1, 1)
MAX_PERIOD_DAYS = 92
RECENT_LIMIT = 30
# Deletions kept per account, enough to put back a food that left the database.
REMOVED_KEPT = 200


def _check_date(day: date) -> str:
    # The date comes from the iPhone, which can already be on tomorrow's UTC date.
    if not FIRST_DATE <= day <= today_utc() + timedelta(days=1):
        raise HTTPException(422, "Date impossible.")
    return day.isoformat()


def _check_time(moment: datetime) -> str:
    # One day of slack on each side of the accepted dates, for time zones.
    if not FIRST_DATE - timedelta(days=1) <= moment.date() <= today_utc() + timedelta(days=2):
        raise HTTPException(422, "Heure impossible.")
    return to_utc_text(moment)


def _amounts(row: sqlite3.Row) -> dict[str, float]:
    """Unrounded nutrients of one entry."""
    return {name: row[f"{name}_100"] * row["grams"] / 100 for name in NUTRIENTS}


def _rounded(values: dict[str, float]) -> Nutrients:
    return Nutrients(**{name: round(value, 2) for name, value in values.items()})


def _totals(rows: list[sqlite3.Row]) -> Nutrients:
    amounts = [_amounts(row) for row in rows]
    return _rounded({name: sum(item[name] for item in amounts) for name in NUTRIENTS})


def _entry(row: sqlite3.Row) -> Entry:
    return Entry(
        **{name: row[name] for name in Entry.model_fields if name not in ("nutrients", "per_100")},
        nutrients=_rounded(_amounts(row)),
        per_100=_rounded({name: row[f"{name}_100"] for name in NUTRIENTS}),
    )


def _find(db: sqlite3.Connection, user_id: str, entry_id: UUID) -> sqlite3.Row | None:
    return db.execute(
        "SELECT * FROM entries WHERE user_id = ? AND id = ?", (user_id, str(entry_id))
    ).fetchone()


def add_entry(store: Store, foods: FoodSource, user_id: str, body: EntryIn) -> tuple[Entry, bool]:
    """The entry, and whether it is new. A repeated send returns what was saved the first time."""
    with store.write() as db:
        row = _find(db, user_id, body.id)
        if row is not None:
            return _entry(row), False
        day = _check_date(body.date)
        eaten_at = _check_time(body.eaten_at)
        food = foods.get(body.food_id)
        saved = None if food is not None else _saved_food_row(db, user_id, body.food_id, body.id)
        if food is None and saved is None:
            raise HTTPException(404, "Aliment introuvable.")
        # The app always sends grams: values for 100 ml become values for 100 g.
        if food is not None:
            per_gram = food.grams_per_ml if (food.unit == "ml" and food.grams_per_ml > 0) else 1
            food_id, food_name, brand, source = food.id, food.name, food.brand, food.source
            per_100 = {name: getattr(food, name) / per_gram for name in NUTRIENTS}
        else:
            food_id, food_name, brand, source = saved["food_id"], saved["food_name"], saved["brand"], saved["source"]
            per_100 = {name: saved[f"{name}_100"] for name in NUTRIENTS}
        values = {
            "user_id": user_id,
            "id": str(body.id),
            "date": day,
            "meal": body.meal,
            "eaten_at": eaten_at,
            "created_at": utc_now(),
            "food_id": food_id,
            "food_name": food_name,
            "brand": brand,
            "source": source,
            "quantity": body.quantity,
            "portion_label": body.portion_label,
            "grams": body.grams,
        } | {f"{name}_100": per_100[name] for name in NUTRIENTS}
        columns = ", ".join(values)
        marks = ", ".join(f":{name}" for name in values)
        db.execute(f"INSERT INTO entries ({columns}) VALUES ({marks})", values)
        return _entry(_find(db, user_id, body.id)), True


def change_entry(store: Store, user_id: str, entry_id: UUID, patch: EntryPatch) -> Entry:
    changes = patch.model_dump(exclude_none=True)
    if "date" in changes:
        changes["date"] = _check_date(changes["date"])
    if "eaten_at" in changes:
        changes["eaten_at"] = _check_time(changes["eaten_at"])
    with store.write() as db:
        if _find(db, user_id, entry_id) is None:
            raise HTTPException(404, "Repas introuvable.")
        if changes:
            # Column names come from the fields of EntryPatch, never from the request.
            assignments = ", ".join(f"{name} = :{name}" for name in changes)
            db.execute(
                f"UPDATE entries SET {assignments} WHERE user_id = :user_id AND id = :id",
                changes | {"user_id": user_id, "id": str(entry_id)},
            )
        return _entry(_find(db, user_id, entry_id))


def _saved_food_row(
    db: sqlite3.Connection, user_id: str, food_id: str, entry_id: UUID
) -> sqlite3.Row | None:
    """A food that left the database, taken from a remaining entry or from the last deletion."""
    row = db.execute(
        """SELECT * FROM entries WHERE user_id = ? AND food_id = ?
           ORDER BY eaten_at DESC, created_at DESC LIMIT 1""",
        (user_id, food_id),
    ).fetchone()
    if row is not None:
        return row
    return db.execute(
        """SELECT * FROM removed_entries WHERE user_id = ? AND (id = ? OR food_id = ?)
           ORDER BY CASE WHEN id = ? THEN 0 ELSE 1 END, eaten_at DESC, created_at DESC LIMIT 1""",
        (user_id, str(entry_id), food_id, str(entry_id)),
    ).fetchone()


def delete_entry(store: Store, user_id: str, entry_id: UUID) -> None:
    with store.write() as db:
        row = _find(db, user_id, entry_id)
        if row is None:
            raise HTTPException(404, "Repas introuvable.")
        db.execute("INSERT OR REPLACE INTO removed_entries SELECT * FROM entries WHERE user_id = ? AND id = ?",
                   (user_id, str(entry_id)))
        db.execute("DELETE FROM entries WHERE user_id = ? AND id = ?", (user_id, str(entry_id)))
        db.execute(
            """DELETE FROM removed_entries WHERE user_id = :user_id AND rowid NOT IN (
                   SELECT rowid FROM removed_entries WHERE user_id = :user_id ORDER BY rowid DESC LIMIT :kept
               )""",
            {"user_id": user_id, "kept": REMOVED_KEPT},
        )


def _rows_by_day(store: Store, user_id: str, first: date, last: date) -> dict[str, list[sqlite3.Row]]:
    with store.read() as db:
        rows = db.execute(
            """SELECT * FROM entries WHERE user_id = ? AND date BETWEEN ? AND ?
               ORDER BY date, eaten_at, created_at""",
            (user_id, first.isoformat(), last.isoformat()),
        ).fetchall()
    days: dict[str, list[sqlite3.Row]] = {}
    for row in rows:
        days.setdefault(row["date"], []).append(row)
    return days


def get_day(store: Store, user_id: str, day: date) -> Day:
    rows = _rows_by_day(store, user_id, day, day).get(day.isoformat(), [])
    return Day(
        date=day,
        entries=[_entry(row) for row in rows],
        totals=_totals(rows),
        goal=goal_for(list_goals(store, user_id), day),
    )


def get_period(store: Store, user_id: str, first: date, last: date) -> list[DayTotals]:
    count = (last - first).days + 1
    if not 1 <= count <= MAX_PERIOD_DAYS:
        raise HTTPException(422, f"Choisis une période de 1 à {MAX_PERIOD_DAYS} jours.")
    rows = _rows_by_day(store, user_id, first, last)
    goals = list_goals(store, user_id)
    period = []
    for offset in range(count):
        day = first + timedelta(days=offset)
        entries = rows.get(day.isoformat(), [])
        period.append(
            DayTotals(date=day, totals=_totals(entries), goal=goal_for(goals, day), entry_count=len(entries))
        )
    return period


def _saved_food(row: sqlite3.Row) -> Food:
    """A food that left the database, rebuilt from an entry: its values are for 100 g."""
    return Food(
        id=row["food_id"],
        source=row["source"],
        name=row["food_name"],
        brand=row["brand"],
        **{name: round(row[f"{name}_100"], 2) for name in NUTRIENTS},
    )


def recent_foods(store: Store, foods: FoodSource, user_id: str) -> list[RecentFood]:
    with store.read() as db:
        rows = db.execute(
            """SELECT * FROM (
                   SELECT *, ROW_NUMBER() OVER (
                       PARTITION BY food_id ORDER BY eaten_at DESC, created_at DESC
                   ) AS place
                   FROM entries WHERE user_id = ?
               ) WHERE place = 1 ORDER BY eaten_at DESC, created_at DESC LIMIT ?""",
            (user_id, RECENT_LIMIT),
        ).fetchall()
    recents = []
    for row in rows:
        food = foods.get(row["food_id"])
        # A product the user deleted is not offered again. Past meals keep their own values.
        if food is None and row["food_id"].startswith(custom_foods.PREFIX):
            continue
        recents.append(
            RecentFood(
                food=food or _saved_food(row),
                quantity=row["quantity"],
                portion_label=row["portion_label"],
                grams=row["grams"],
            )
        )
    return recents


def list_favorites(store: Store, foods: FoodSource, user_id: str) -> list[Food]:
    """Newest first. A food that left the database is not listed."""
    with store.read() as db:
        rows = db.execute(
            "SELECT food_id FROM favorites WHERE user_id = ? ORDER BY created_at DESC", (user_id,)
        ).fetchall()
    return [food for row in rows if (food := foods.get(row["food_id"]))]


def add_favorite(store: Store, foods: FoodSource, user_id: str, food_id: str) -> None:
    if foods.get(food_id) is None:
        raise HTTPException(404, "Aliment introuvable.")
    with store.write() as db:
        db.execute(
            "INSERT OR IGNORE INTO favorites (user_id, food_id, created_at) VALUES (?, ?, ?)",
            (user_id, food_id, utc_now()),
        )


def remove_favorite(store: Store, user_id: str, food_id: str) -> None:
    with store.write() as db:
        db.execute("DELETE FROM favorites WHERE user_id = ? AND food_id = ?", (user_id, food_id))
