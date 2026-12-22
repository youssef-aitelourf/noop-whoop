"""Macro goals and profile. Every query is limited to one account."""

from datetime import UTC, date, datetime, timedelta

from fastapi import HTTPException

from app.schemas import Goal, GoalIn, Profile
from app.store import Store

MIN_AGE = 10
MAX_AGE = 120


def today_utc() -> date:
    return datetime.now(UTC).date()


def _goal(start_date: str, protein: float, net_carbs: float, fat: float) -> Goal:
    kcal = 4 * protein + 4 * net_carbs + 9 * fat
    return Goal(
        start_date=start_date,
        protein=round(protein, 2),
        net_carbs=round(net_carbs, 2),
        fat=round(fat, 2),
        kcal=round(kcal, 2),
    )


def list_goals(store: Store, user_id: str) -> list[Goal]:
    """Oldest first."""
    with store.read() as db:
        rows = db.execute(
            "SELECT start_date, protein, net_carbs, fat FROM goals WHERE user_id = ? ORDER BY start_date",
            (user_id,),
        ).fetchall()
    return [_goal(**dict(row)) for row in rows]


def goal_for(goals: list[Goal], day: date) -> Goal | None:
    """The latest goal started by that day. Days before the first goal use the first one."""
    started = [goal for goal in goals if goal.start_date <= day]
    if started:
        return started[-1]
    return goals[0] if goals else None


def set_goal(store: Store, user_id: str, goal: GoalIn) -> Goal:
    # The iPhone's date can be one day away from the UTC date.
    if abs((goal.start_date - today_utc()).days) > 1:
        raise HTTPException(422, "Un objectif commence aujourd'hui.")
    values = (goal.start_date.isoformat(), goal.protein, goal.net_carbs, goal.fat)
    with store.write() as db:
        db.execute(
            """INSERT INTO goals (user_id, start_date, protein, net_carbs, fat) VALUES (?, ?, ?, ?, ?)
               ON CONFLICT (user_id, start_date) DO UPDATE SET
               protein = excluded.protein, net_carbs = excluded.net_carbs, fat = excluded.fat""",
            (user_id, *values),
        )
    return _goal(*values)


def get_profile(store: Store, user_id: str) -> Profile:
    with store.read() as db:
        row = db.execute(
            "SELECT birth_date, height_cm, sex FROM profiles WHERE user_id = ?", (user_id,)
        ).fetchone()
    if row is None:
        raise HTTPException(404, "Profil à compléter.")
    return Profile(**dict(row))


def set_profile(store: Store, user_id: str, profile: Profile) -> Profile:
    today, born = today_utc(), profile.birth_date
    age = today.year - born.year - ((today.month, today.day) < (born.month, born.day))
    if not MIN_AGE <= age <= MAX_AGE:
        raise HTTPException(422, "Vérifie ta date de naissance.")
    with store.write() as db:
        db.execute(
            """INSERT INTO profiles (user_id, birth_date, height_cm, sex) VALUES (?, ?, ?, ?)
               ON CONFLICT (user_id) DO UPDATE SET
               birth_date = excluded.birth_date, height_cm = excluded.height_cm, sex = excluded.sex""",
            (user_id, born.isoformat(), profile.height_cm, profile.sex),
        )
    return profile
